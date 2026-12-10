import Foundation
import AVFoundation

/// 在线神经网络语音（调用自建 TTS 服务器，edge-tts / Azure 神经网络音色）
///
/// 核心机制：**句子级流水线预取**
/// 1. 按标点把文本切成句子
/// 2. 播放第 N 句时，后台并行合成 N+1 … N+prefetchDepth
/// 3. 每句音频带三元组校验（session / 音色 / 语速），任何不匹配立即丢弃
///
/// 设计约束（务必保持）：
/// - 句子队列**只属于当前一次朗读**，绝不跨章追加
/// - 每次 speak() 都递增 session，旧请求的回包一律作废
/// - 音色/语速在请求发出时就固化进 URL，回包按索引放回，不会串台
final class RemoteTTS: NSObject {

    static let shared = RemoteTTS()
    private override init() {
        super.init()
    }

    /// 服务端地址
    static let defaultBaseURL = "http://106.55.30.37:8765"
    var baseURL: String = RemoteTTS.defaultBaseURL

    /// 预取深度：播放当前句时，往后预合成几句
    /// 网络不稳时可以加大（内存占用 = 句数 × 30KB 左右）
    var prefetchDepth: Int = 5
    /// 单次请求超时（秒）。网络差时适当加大
    var requestTimeout: TimeInterval = 20
    /// 同一句最大重试次数
    var maxRetries: Int = 2

    private let audioQueue = DispatchQueue(label: "com.weixing.remotetts.audio", qos: .userInteractive)
    private let netQueue = DispatchQueue(label: "com.weixing.remotetts.net",
                                         qos: .userInitiated, attributes: .concurrent)

    private var player: AVAudioPlayer?
    private var isPlaying = false
    private var isPaused = false

// MARK: - 朗读会话状态（全部只属于一次 speak）

    private var sentences: [String] = []
    /// 每句在原文中的起始偏移
    private var sentenceOffsets: [Int] = []
    /// 每句在原文中的实际长度（不含首尾空白）
    private var sentenceLengths: [Int] = []
    /// 本次朗读的原文（用于计算偏移）
    private var sourceText: String = ""
    private var cache: [Int: Data] = [:]
    private var inflight: Set<Int> = []
    private var retryCount: [Int: Int] = [:]
    private var currentIndex: Int = 0
    /// 会话代号：每次 speak/stop 都 +1，旧回调自动作废
    private var session: Int = 0
    /// 本次会话的音色与语速（固化，避免中途变化导致串台）
    private var sessionVoice: String = ""
    private var sessionSpeed: Float = 1.0

    var onFinished: (() -> Void)?
    var onFallback: (() -> Void)?
    /// (当前句索引, 总句数)
    var onSentenceIndex: ((Int, Int) -> Void)?
    /// 正在朗读的句子在原文中的字符范围（用于原文实时高亮）
    var onCharRange: ((NSRange) -> Void)?

    // MARK: - 可用性探测

    private var serverReachable: Bool?
    private var lastProbeAt: Date?
    private var consecutiveFailures: Int = 0

    func isAvailable(completion: @escaping (Bool) -> Void) {
        if let reachable = serverReachable,
           let at = lastProbeAt,
           Date().timeIntervalSince(at) < 20 {
            completion(reachable)
            return
        }
        guard let url = URL(string: "\(baseURL)/health") else {
            serverReachable = false
            completion(false)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5.0
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let started = Date()
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let ok = status == 200 && data != nil
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            AppLog.tts("[TTS] health: status=\(status) ms=\(ms) ok=\(ok) err=\(error?.localizedDescription ?? "-")")
            DispatchQueue.main.async {
                self?.serverReachable = ok
                self?.lastProbeAt = Date()
                completion(ok)
            }
        }.resume()
    }

    func markUnreachable() {
        serverReachable = false
        lastProbeAt = Date()
    }

    // MARK: - 文本切句

    /// 按中文标点切句，并**同时返回每句在原文中的 UTF-16 偏移与长度**。
    ///
    /// 关键点：偏移是在切句过程中同步记录的，不做事后字符串匹配，
    /// 因此不会因为空白/重复文本导致错位。
    static func splitSentencesWithRanges(_ text: String, maxLength: Int = 80)
        -> (sentences: [String], offsets: [Int], lengths: [Int]) {
        var sentences: [String] = []
        var offsets: [Int] = []
        var lengths: [Int] = []

        let hard: Set<Character> = ["。", "！", "？", "…", "\n", "!", "?", "\r"]
        let soft: Set<Character> = ["；", "，", "、", ";", ","]

        // 以 UTF-16 视角遍历，偏移天然与 NSAttributedString / NSRange 一致
        let ns = text as NSString
        var i = 0
        var segStart = -1          // 当前句在原文中的起点
        var lastSoftBreak = -1     // 最后一个软断点（逗号等）的位置

        func flush(upTo end: Int) {
            guard segStart >= 0, end > segStart else { return }
            // 去掉首尾空白
            var s = segStart, e = end
            while s < e, isSpace(ns.character(at: s)) { s += 1 }
            while e > s, isSpace(ns.character(at: e - 1)) { e -= 1 }
            guard e > s else { segStart = -1; lastSoftBreak = -1; return }
            sentences.append(ns.substring(with: NSRange(location: s, length: e - s)))
            offsets.append(s)
            lengths.append(e - s)
            segStart = -1
            lastSoftBreak = -1
        }

        while i < ns.length {
            let ch = ns.character(at: i)
            let scalar = UnicodeScalar(UInt32(ch))
            let c: Character? = scalar.map { Character($0) }

            if segStart < 0, !isSpace(ch) {
                segStart = i
            }
            guard let chC = c else { i += 1; continue }

            if soft.contains(chC) {
                lastSoftBreak = i
            }

            if hard.contains(chC), segStart >= 0 {
                let segLen = i + 1 - segStart
                if segLen >= 6 {
                    flush(upTo: i + 1)
                }
            } else if segStart >= 0, i + 1 - segStart >= maxLength {
                // 超长：优先在软断点切
                if lastSoftBreak > segStart, lastSoftBreak - segStart > maxLength / 2 {
                    flush(upTo: lastSoftBreak + 1)
                } else {
                    flush(upTo: i + 1)
                }
            }
            i += 1
        }
        flush(upTo: ns.length)

        return (sentences, offsets, lengths)
    }

    private static func isSpace(_ ch: unichar) -> Bool {
        return ch == 0x20 || ch == 0x09 || ch == 0x0A || ch == 0x0D || ch == 0x3000
    }

    /// 兼容旧接口：仅返回句子文本
    static func splitSentences(_ text: String, maxLength: Int = 80) -> [String] {
        return splitSentencesWithRanges(text, maxLength: maxLength).sentences
    }
    // MARK: - 朗读会话状态（全部只属于一次 speak）

    private var sentences: [String] = []
    /// 每句在原文中的起始偏移
    private var sentenceOffsets: [Int] = []
    /// 每句在原文中的实际长度（不含首尾空白）
    private var sentenceLengths: [Int] = []
    /// 本次朗读的原文（用于计算偏移）
    private var sourceText: String = ""
    private var cache: [Int: Data] = [:]
    private var inflight: Set<Int> = []
    private var retryCount: [Int: Int] = [:]
    private var currentIndex: Int = 0
    /// 会话代号：每次 speak/stop 都 +1，旧回调自动作废
    private var session: Int = 0
    /// 本次会话的音色与语速（固化，避免中途变化导致串台）
    private var sessionVoice: String = ""
    private var sessionSpeed: Float = 1.0

    var onFinished: (() -> Void)?
    var onFallback: (() -> Void)?
    /// (当前句索引, 总句数)
    var onSentenceIndex: ((Int, Int) -> Void)?
    /// 正在朗读的句子在原文中的字符范围（用于原文实时高亮）
    var onCharRange: ((NSRange) -> Void)?

    // MARK: - 可用性探测

    private var serverReachable: Bool?
    private var lastProbeAt: Date?
    private var consecutiveFailures: Int = 0

    func isAvailable(completion: @escaping (Bool) -> Void) {
        if let reachable = serverReachable,
           let at = lastProbeAt,
           Date().timeIntervalSince(at) < 20 {
            completion(reachable)
            return
        }
        guard let url = URL(string: "\(baseURL)/health") else {
            serverReachable = false
            completion(false)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5.0
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let started = Date()
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let ok = status == 200 && data != nil
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            AppLog.tts("[TTS] health: status=\(status) ms=\(ms) ok=\(ok) err=\(error?.localizedDescription ?? "-")")
            DispatchQueue.main.async {
                self?.serverReachable = ok
                self?.lastProbeAt = Date()
                completion(ok)
            }
        }.resume()
    }

    func markUnreachable() {
        serverReachable = false
        lastProbeAt = Date()
    }

    // MARK: - 文本切句

    /// 按中文标点切句。目标长度 30~80 字，兼顾合成速度与语调连贯。
    static func splitSentences(_ text: String, maxLength: Int = 80) -> [String] {
        var result: [String] = []
        var buffer = ""

        let hard: Set<Character> = ["。", "！", "？", "…", "\n", "!", "?", "\r"]
        let soft: Set<Character> = ["；", "，", "、", ";", ","]

        func flush() {
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { result.append(trimmed) }
            buffer = ""
        }

        func splitAtSoft() -> Bool {
            // 从尾部往前找软断点
            guard let idx = buffer.lastIndex(where: { soft.contains($0) }) else { return false }
            let head = String(buffer[buffer.startIndex...idx])
            let tail = String(buffer[buffer.index(after: idx)...])
            buffer = head
            flush()
            buffer = tail
            return true
        }

        for ch in text {
            buffer.append(ch)
            if hard.contains(ch), buffer.count >= 6 {
                // 连续标点（如「……」「。」「」」）合并到同一句
                flush()
            } else if buffer.count >= maxLength {
                if !splitAtSoft() { flush() }
            }
        }
        flush()
        return result
    }

// MARK: - 朗读

    @discardableResult
    func speak(text: String, voiceID: String, speed: Float, onFinished: @escaping () -> Void) -> Bool {
        stop()
        session += 1
        let mySession = session

        sourceText = text
        let parsed = RemoteTTS.splitSentencesWithRanges(text)
        sentences = parsed.sentences
        sentenceOffsets = parsed.offsets
        sentenceLengths = parsed.lengths
        guard !sentences.isEmpty else { return false }

        sessionVoice = voiceID
        sessionSpeed = speed
        currentIndex = 0
        self.onFinished = onFinished
        consecutiveFailures = 0

        AppLog.tts("[TTS] speak start: voice=\(voiceID) speed=\(speed) sentences=\(sentences.count) session=\(mySession)")

        // 先探测服务器
        guard let probeURL = URL(string: "\(baseURL)/health") else { return false }
        var probe = URLRequest(url: probeURL)
        probe.timeoutInterval = 5.0
        probe.cachePolicy = .reloadIgnoringLocalCacheData

        let probeStart = Date()
        URLSession.shared.dataTask(with: probe) { [weak self] data, response, error in
            guard let self = self, self.session == mySession else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let ok = status == 200 && data != nil
            let ms = Int(Date().timeIntervalSince(probeStart) * 1000)
            AppLog.tts("[TTS] speak probe: status=\(status) ms=\(ms) ok=\(ok) err=\(error?.localizedDescription ?? "-")")
            DispatchQueue.main.async {
                guard self.session == mySession else { return }
                self.serverReachable = ok
                self.lastProbeAt = Date()
                if !ok {
                    AppLog.tts("[TTS] probe failed → fallback")
                    self.onFallback?()
                    return
                }
                self.prefetchWindow(from: 0)
                self.requestAndPlay(index: 0, mySession: mySession)
            }
        }.resume()
        return true
    }

    /// 预取 [index, index+prefetchDepth) 区间
    private func prefetchWindow(from index: Int) {
        guard index >= 0 else { return }
        let end = min(index + prefetchDepth, sentences.count)
        guard index < end else { return }
        for i in index..<end where cache[i] == nil && !inflight.contains(i) {
            requestAudio(at: i)
        }
    }

    /// 请求某句音频
    private func requestAudio(at index: Int) {
        guard index >= 0, index < sentences.count, session > 0 else { return }
        let mySession = session
        guard let url = makeURL(text: sentences[index], voice: sessionVoice, speed: sessionSpeed) else { return }

        inflight.insert(index)
        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let started = Date()
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            // 回包到达时先校验会话，避免旧请求污染新会话
            guard self.session == mySession else { return }

            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let good = error == nil && status == 200 && (data?.count ?? 0) > 500

            self.audioQueue.async {
                guard self.session == mySession else { return }
                self.inflight.remove(index)

                if good, let data = data {
                    AppLog.tts("[TTS] audio[\(index)] ok \(data.count)B \(ms)ms")
                    self.cache[index] = data
                    self.consecutiveFailures = 0
                    DispatchQueue.main.async {
                        guard self.session == mySession else { return }
                        self.playIfReady(index: index)
                    }
                } else {
                    let tries = (self.retryCount[index] ?? 0) + 1
                    self.retryCount[index] = tries
                    AppLog.tts("[TTS] audio[\(index)] FAIL status=\(status) tries=\(tries) err=\(error?.localizedDescription ?? "-")")

                    if tries <= self.maxRetries {
                        // 指数退避后重试同一句
                        let delay = Double(tries) * 0.8
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            guard self.session == mySession else { return }
                            self.requestAudio(at: index)
                        }
                    } else {
                        DispatchQueue.main.async {
                            guard self.session == mySession else { return }
                            self.consecutiveFailures += 1
                            // 只有正在等的那句彻底失败才降级
                            if index == self.currentIndex {
                                AppLog.tts("[TTS] giving up on current sentence → fallback")
                                self.markUnreachable()
                                self.onFallback?()
                            }
                        }
                    }
                }
            }
        }.resume()
    }

    /// 请求并尝试播放某句（若已在缓存则直接播）
    private func requestAndPlay(index: Int, mySession: Int) {
        guard session == mySession, index < sentences.count else { return }
        currentIndex = index
        prefetchWindow(from: index)
        if cache[index] != nil {
            playIfReady(index: index)
        } else if !inflight.contains(index) {
            requestAudio(at: index)
        }
        // 若在请求中，等回调 playIfReady
    }

    /// 若音频就绪且轮到它，则播放
    private func playIfReady(index: Int) {
        guard index == currentIndex,
              let data = cache[index],
              !isPlaying else { return }
        cache.removeValue(forKey: index)

        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.prepareToPlay()
            player = p
            isPlaying = true
            isPaused = false
            p.play()
            AppLog.tts("[TTS] play[\(index)]/\(sentences.count)")
            onSentenceIndex?(index, sentences.count)
            // 回调该句在原文中的字符范围，供原文实时高亮
            if index < sentenceOffsets.count {
                let start = sentenceOffsets[index]
                let len = index < sentenceLengths.count
                    ? sentenceLengths[index]
                    : sentences[index].utf16.count
                onCharRange?(NSRange(location: start, length: len))
            }
            // 边播边预取后续
            prefetchWindow(from: index + 1)
        } catch {
            AppLog.tts("[TTS] AVAudioPlayer init failed: \(error.localizedDescription)")
            markUnreachable()
            onFallback?()
        }
    }

    private func finishAll() {
        guard isPlaying || currentIndex < sentences.count else { return }
        isPlaying = false
        AppLog.tts("[TTS] finished all sentences")
        onFinished?()
    }

    private func makeURL(text: String, voice: String, speed: Float) -> URL? {
        var components = URLComponents(string: "\(baseURL)/tts")
        components?.queryItems = [
            URLQueryItem(name: "text", value: String(text.prefix(1200))),
            URLQueryItem(name: "voice", value: voice),
            URLQueryItem(name: "speed", value: String(format: "%.2f", speed))
        ]
        return components?.url
    }

    // MARK: - 控制

    func pause() {
        audioQueue.async { [weak self] in
            self?.player?.pause()
            self?.isPlaying = false
            self?.isPaused = true
        }
    }

    func resume() {
        audioQueue.async { [weak self] in
            guard let self = self, let p = self.player else { return }
            p.play()
            self.isPlaying = true
            self.isPaused = false
        }
    }

    func stop() {
        session += 1
        isPlaying = false
        isPaused = false
        sentences = []
        sentenceOffsets = []
        sentenceLengths = []
        cache.removeAll()
        inflight.removeAll()
        retryCount.removeAll()
        currentIndex = 0
        audioQueue.async { [weak self] in
            self?.player?.stop()
            self?.player = nil
        }
    }

    var playing: Bool { isPlaying }
}

extension RemoteTTS: AVAudioPlayerDelegate {

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        let mySession = session
        let next = currentIndex + 1
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.session == mySession else { return }
            if next < self.sentences.count {
                self.requestAndPlay(index: next, mySession: mySession)
            } else {
                self.finishAll()
            }
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        AppLog.tts("[TTS] decode error: \(error?.localizedDescription ?? "-")")
        isPlaying = false
        DispatchQueue.main.async { [weak self] in
            self?.onFallback?()
        }
    }
}