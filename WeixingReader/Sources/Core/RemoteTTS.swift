import Foundation
import AVFoundation

/// 在线神经网络语音（调用自建 TTS 服务器，edge-tts / Azure 神经网络音色）
///
/// 核心机制：句子级流水线预取
/// 1. 按标点切句，同时记录每句在原文中的 UTF-16 偏移与长度
/// 2. 播放第 N 句时，后台并行合成 N+1 … N+prefetchDepth
/// 3. 每句音频带 session 校验，旧请求的回包一律丢弃
final class RemoteTTS: NSObject {

    static let shared = RemoteTTS()
    private override init() { super.init() }

    static let defaultBaseURL = "http://106.55.30.37:8765"
    var baseURL: String = RemoteTTS.defaultBaseURL

    var prefetchDepth: Int = 5
    /// 三批缓冲：当前批（正在播）、预备批、预预备批
    /// 每批句子数（约 1 章 = 3 批）
    /// 每批目标字符数（约 1200 字 ≈ 1.8 MB 音频）
    private let batchCharTarget: Int = 2000

    /// 每个句子属于第几批（按字符数累积）
    private var sentenceBatch: [Int] = []

    private func buildBatchIndex() -> [Int] {
        var result: [Int] = []
        var batch = 0
        var acc = 0
        for s in sentenceLengths {
            if acc > 0 && acc + s > batchCharTarget {
                batch += 1
                acc = 0
            }
            result.append(batch)
            acc += s
        }
        return result
    }

    private var batchCount: Int {
        (sentenceBatch.last ?? 0) + 1
    }
    /// 已预取到的最远句子索引（避免重复扫描）
    private var prefetchedUpTo: Int = -1
    /// 最大并发合成数（避免一次发出几十个请求）
    private let maxConcurrentRequests: Int = 5
    /// 补货定时器：定期检查三批缓冲是否填满
    private var refillTimer: Timer?
    var requestTimeout: TimeInterval = 12
    var maxRetries: Int = 2
    /// 是否启用动态音调起伏（让朗读更有感情）
    var expressivePitchEnabled: Bool = true

    private let audioQueue = DispatchQueue(label: "com.weixing.remotetts.audio", qos: .userInteractive)

    private var player: AVAudioPlayer?
    private var isPlaying = false
    private(set) var isPaused = false

    // MARK: - 会话状态

    private var sentences: [String] = []
    private var sentenceOffsets: [Int] = []
    private var sentenceLengths: [Int] = []
    private var cache: [Int: Data] = [:]
    private var inflight: Set<Int> = []
    private var retryCount: [Int: Int] = [:]
    private var currentIndex: Int = 0
    private var session: Int = 0
    private var sessionVoice: String = ""
    private var sessionSpeed: Float = 1.0

    var onFinished: (() -> Void)?
    var onFallback: (() -> Void)?
    var onSentenceIndex: ((Int, Int) -> Void)?
    var onCharRange: ((NSRange) -> Void)?

    // MARK: - 可用性

    private var serverReachable: Bool?
    private var lastProbeAt: Date?

    func isAvailable(completion: @escaping (Bool) -> Void) {
        let mySession = session
        if let reachable = serverReachable,
           let at = lastProbeAt,
           Date().timeIntervalSince(at) < 20 {
            if self.session == mySession { completion(reachable) }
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
                guard let self = self, self.session == mySession else { return }
            DispatchQueue.main.async {
                self.serverReachable = ok
                self.lastProbeAt = Date()
                if self.session == mySession { completion(ok) }
            }
        }.resume()
    }

    func markUnreachable() {
        serverReachable = false
        lastProbeAt = Date()
    }

    // MARK: - 切句（同步记录偏移）

    /// 按中文标点切句，同时返回每句在原文中的 UTF-16 偏移与长度。
    /// 偏移在切句过程中同步记录，不做事后字符串匹配，因此不会错位。
    static func splitSentencesWithRanges(_ text: String, maxLength: Int = 80)
        -> (sentences: [String], offsets: [Int], lengths: [Int]) {
        var result: [String] = []
        var offsets: [Int] = []
        var lengths: [Int] = []

        let hard: Set<Character> = ["。", "！", "？", "…", "\n", "!", "?", "\r"]
        let soft: Set<Character> = ["；", "，", "、", ";", ","]

        let ns = text as NSString
        var i = 0
        var segStart = -1
        var lastSoftBreak = -1

        func isSpace(_ ch: unichar) -> Bool {
            ch == 0x20 || ch == 0x09 || ch == 0x0A || ch == 0x0D || ch == 0x3000
        }

        func flush(upTo end: Int) {
            guard segStart >= 0, end > segStart else { return }
            var s = segStart, e = end
            while s < e, isSpace(ns.character(at: s)) { s += 1 }
            while e > s, isSpace(ns.character(at: e - 1)) { e -= 1 }
            guard e > s else {
                segStart = -1
                lastSoftBreak = -1
                return
            }
            result.append(ns.substring(with: NSRange(location: s, length: e - s)))
            offsets.append(s)
            lengths.append(e - s)
            segStart = -1
            lastSoftBreak = -1
        }

        while i < ns.length {
            let ch = ns.character(at: i)
            let scalar = UnicodeScalar(UInt32(ch))
            let c: Character? = scalar.map { Character($0) }

            if segStart < 0, !isSpace(ch) { segStart = i }
            guard let chC = c else {
                i += 1
                continue
            }

            if soft.contains(chC) { lastSoftBreak = i }

            if hard.contains(chC), segStart >= 0 {
                if i + 1 - segStart >= 6 { flush(upTo: i + 1) }
            } else if segStart >= 0, i + 1 - segStart >= maxLength {
                if lastSoftBreak > segStart, lastSoftBreak - segStart > maxLength / 2 {
                    flush(upTo: lastSoftBreak + 1)
                } else {
                    flush(upTo: i + 1)
                }
            }
            i += 1
        }
        flush(upTo: ns.length)
        return (result, offsets, lengths)
    }

    static func splitSentences(_ text: String, maxLength: Int = 80) -> [String] {
        splitSentencesWithRanges(text, maxLength: maxLength).sentences
    }

    // MARK: - 朗读

    @discardableResult
    func speak(text: String, voiceID: String, speed: Float, matchText: String? = nil, leadingTitle: String = "", onFinished: @escaping () -> Void) -> Bool {
        stop()
        session += 1
        let mySession = session

        let parsed = RemoteTTS.splitSentencesWithRanges(text)
        sentences = parsed.sentences
        sentenceOffsets = parsed.offsets
        sentenceLengths = parsed.lengths
        guard !sentences.isEmpty else { return false }

        sessionVoice = voiceID
        sessionSpeed = speed
        currentIndex = 0
        sentenceBatch = buildBatchIndex()
        // 导入预取好的下一章音频（跨章无缝）
        if !nextChapterCache.isEmpty, !nextChapterSentences.isEmpty {
                let matched = (nextChapterText ?? "") == (matchText ?? text)
            if matched {
                // 新章开头的章节标题是额外的一句（预取缓存按原文正文切分），复用缓存要整体后移一位
                if !leadingTitle.isEmpty, sentences.first?.hasPrefix(leadingTitle) == true {
                    cache.removeAll()
                    for (k, v) in nextChapterCache { cache[k + 1] = v }
                } else {
                    cache = nextChapterCache
                }
                retryCount.removeAll()
                AppLog.tts("[TTS] reused \(cache.count) prefetched audio chunks")
                // 检查前 3 句是否都在（保证开场无延迟）
                var headMissing = 0
                for i in 0..<min(3, sentences.count) where cache[i] == nil { headMissing += 1 }
                if headMissing > 0 {
                    AppLog.tts("[TTS] head missing \(headMissing) sentences, prefetch now")
                    for i in 0..<min(3, sentences.count) where cache[i] == nil {
                        requestAudio(at: i)
                    }
                }
            }
            nextChapterCache.removeAll()
            nextChapterInflight.removeAll()
            nextChapterSentences = []
            nextChapterPrefetching = false
        }
        startRefillTimer()
        self.onFinished = onFinished

        AppLog.tts("[TTS] speak voice=\(voiceID) speed=\(speed) sentences=\(sentences.count) session=\(mySession)")

        guard let probeURL = URL(string: "\(baseURL)/health") else { return false }
        var probe = URLRequest(url: probeURL)
        probe.timeoutInterval = 12.0   // 合成较慢时给足时间，避免误判掉线
        probe.cachePolicy = .reloadIgnoringLocalCacheData

        let probeStart = Date()
        // 探测带重试：网络抖动时不要立刻回退到系统机械音
        probeAttempt = 0
        runProbe(mySession: mySession, probeStart: probeStart)
        return true
    }

    private var probeAttempt = 0
    private let probeMaxAttempts = 3

    private func runProbe(mySession: Int, probeStart: Date) {
        probeAttempt += 1
        guard let probeURL = URL(string: "\(baseURL)/health") else { return }
        var probe = URLRequest(url: probeURL)
        probe.timeoutInterval = 12.0
        probe.cachePolicy = .reloadIgnoringLocalCacheData

        // 关键优化：探测请求与首句音频请求并行发出，
        // 不再串行等待探测完成，首字出声可省掉一次网络往返。
        if probeAttempt == 1 {
            prefetchWindow(from: 0)
            requestAudio(at: 0)
        }

        URLSession.shared.dataTask(with: probe) { [weak self] data, response, error in
            guard let self = self, self.session == mySession else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let ok = status == 200 && data != nil
            let ms = Int(Date().timeIntervalSince(probeStart) * 1000)
            AppLog.tts("[TTS] probe attempt=\(self.probeAttempt)/\(self.probeMaxAttempts) status=\(status) ms=\(ms) ok=\(ok) err=\(error?.localizedDescription ?? "-")")
            if !ok && self.probeAttempt < self.probeMaxAttempts {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    guard self.session == mySession else { return }
                    self.runProbe(mySession: mySession, probeStart: Date())
                }
                return
            }
            DispatchQueue.main.async {
                guard self.session == mySession else { return }
                self.serverReachable = ok
                self.lastProbeAt = Date()
                if !ok {
                    AppLog.tts("[TTS] probe failed after \(self.probeAttempt) attempts -> fallback")
                    return
                }
                // 首句音频已在并行请求中，这里只补充其余预取
                self.prefetchWindow(from: 0)
            }
        }.resume()
    }

    private func startRefillTimer() {
        refillTimer?.invalidate()
        refillTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self, self.session > 0, !self.sentences.isEmpty else { return }
            let idx = self.currentIndex
            guard idx < self.sentences.count else { return }
            self.prefetchWindow(from: idx)
        }
    }

    // MARK: - 跨章预取（解决章节切换时降级成机械音）

    /// 下一章文本（由外部注入）
    private var nextChapterText: String?
    /// 下一章已预取的音频：sentences[i] = 第 i 句，data[i] = 音频
    private var nextChapterSentences: [String] = []
    private var nextChapterOffsets: [Int] = []
    private var nextChapterLengths: [Int] = []
    private var nextChapterCache: [Int: Data] = [:]
    private var nextChapterInflight: Set<Int> = []
    private var nextChapterPrefetching = false

    /// 注入下一章文本并开始后台预取
    func prepareNextChapter(_ text: String?, voiceID: String, speed: Float) {
        nextChapterText = text
        nextChapterCache.removeAll()
        nextChapterInflight.removeAll()
        nextChapterSentences = []
        nextChapterOffsets = []
        nextChapterLengths = []
        guard let text = text, !text.isEmpty else {
            nextChapterPrefetching = false
            return
        }
        let parsed = RemoteTTS.splitSentencesWithRanges(text)
        nextChapterSentences = parsed.sentences
        nextChapterOffsets = parsed.offsets
        nextChapterLengths = parsed.lengths
        nextChapterPrefetching = true
        AppLog.tts("[TTS] prepareNextChapter sentences=\(nextChapterSentences.count)")
        prefetchNextChapter(voiceID: voiceID, speed: speed)
    }

    /// 取下章已缓存的音频（若有）
    func cachedNextChapterAudio(at index: Int) -> Data? {
        nextChapterCache[index]
    }

    /// 取下一章的句子信息
    var nextChapterSentenceInfo: (sentences: [String], offsets: [Int], lengths: [Int], cache: [Int: Data]) {
        (nextChapterSentences, nextChapterOffsets, nextChapterLengths, nextChapterCache)
    }

    /// 后台预取下一章（最多保留 60 句 ≈ 一章开头部分）
    private func prefetchNextChapter(voiceID: String, speed: Float) {
        guard nextChapterPrefetching, !nextChapterSentences.isEmpty else { return }
        // 预取下一章前 60 句（约 3-5 分钟），换章更稳
        let limit = min(60, nextChapterSentences.count)
        var launched = 0
        for i in 0..<limit where nextChapterCache[i] == nil && !nextChapterInflight.contains(i) {
            if launched >= 2 || nextChapterInflight.count >= 2 { break }
            launchNextChapterRequest(index: i, voiceID: voiceID, speed: speed)
            launched += 1
        }
    }

    private func launchNextChapterRequest(index: Int, voiceID: String, speed: Float) {
        guard index >= 0, index < nextChapterSentences.count else { return }
        let mySession = session
        let pitchOffset = expressivePitchEnabled ? dynamicPitch(for: nextChapterSentences[index], index: index) : 0
        guard let baseURL = makeURL(text: nextChapterSentences[index], voice: voiceID, speed: speed, pitch: pitchOffset), let url = URL(string: baseURL.absoluteString + "&priority=prefetch") else { return }
        nextChapterInflight.insert(index)
        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let good = error == nil && status == 200 && (data?.count ?? 0) > 500
            self.audioQueue.async {
                guard self.session == mySession else { return }
                self.nextChapterInflight.remove(index)
                if good, let data = data {
                    self.nextChapterCache[index] = data
                }
                // 继续补货
                DispatchQueue.main.async {
                    self.prefetchNextChapter(voiceID: voiceID, speed: speed)
                }
            }
        }.resume()
    }

    /// 后台预取：未暂停且会话有效时主动补足接下来的句子。
    func ensureBackgroundPrefetch() {
        guard session > 0, !isPaused, !sentences.isEmpty else { return }
        prefetchWindow(from: max(0, currentIndex))
    }

    private func prefetchWindow(from index: Int) {
        guard index >= 0, index < sentences.count, !sentenceBatch.isEmpty else { return }
        let cur = sentenceBatch[min(index, sentenceBatch.count - 1)]
        prefetchBatch(cur, from: index)
        prefetchBatch(cur + 1, from: 0)
        if isBatchMostlyReady(cur + 1) {
            prefetchBatch(cur + 2, from: 0)
        }
        if isBatchMostlyReady(cur + 2) {
            prefetchBatch(cur + 3, from: 0)
        }
    }

    /// 预取指定批次的句子
    private func prefetchBatch(_ batch: Int, from startOffset: Int) {
        guard !isPaused else { return }
        guard !sentenceBatch.isEmpty else { return }
        let start = max(0, startOffset)
        for i in start..<sentenceBatch.count where sentenceBatch[i] == batch {
            guard cache[i] == nil && !inflight.contains(i) else { continue }
            if inflight.count >= maxConcurrentRequests { return }
            requestAudio(at: i)
        }
    }

    /// 判断某批是否已就绪过半
    private func isBatchMostlyReady(_ batch: Int) -> Bool {
        guard !sentenceBatch.isEmpty else { return true }
        var total = 0
        var ready = 0
        for i in 0..<sentenceBatch.count where sentenceBatch[i] == batch {
            total += 1
            if cache[i] != nil || inflight.contains(i) { ready += 1 }
        }
        guard total > 0 else { return true }
        return Double(ready) >= Double(total) * 0.5
    }
    /// 备用音色：主音色失败时切换到同语种的其他音色
    private func backupVoice(for voice: String) -> String {
        let map: [String: String] = [
            "ai_female_2025a": "xiaoxiao",
            "ai_female_2025b": "xiaoyi",
            "ai_male_2025a": "yunyang",
            "ai_male_2025b": "yunxi",
            "xiaoxiao": "ai_female_2025a",
            "xiaoyi": "xiaoxuan",
            "yunyang": "ai_male_2025a",
            "yunxi": "ai_male_2025b"
        ]
        return map[voice] ?? ""
    }

    private func requestAudio(at index: Int, voiceOverride: String? = nil) {
        guard index >= 0, index < sentences.count, session > 0 else { return }
        // 同一句只允许一个在途请求，避免看门狗/重试叠加重复请求
        guard !inflight.contains(index) else { return }
        let mySession = session
        // 每句按内容做音调起伏，避免整章平淡
        let pitchOffset = expressivePitchEnabled ? dynamicPitch(for: sentences[index], index: index) : 0
        let effectiveVoice = voiceOverride ?? sessionVoice
        guard let url = makeURL(text: sentences[index], voice: effectiveVoice, speed: sessionSpeed, pitch: pitchOffset) else { return }

        inflight.insert(index)
        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let started = Date()
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self, self.session == mySession else { return }

            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let good = error == nil && status == 200 && (data?.count ?? 0) > 500

            self.audioQueue.async {
                guard self.session == mySession else { return }
                self.inflight.remove(index)

                if good, let data = data {
                    AppLog.tts("[TTS] audio[\(index)] ok \(data.count)B \(ms)ms")
                    // 音频成功即说明服务可达，清除失败探测留下的不可达缓存
                    self.serverReachable = true
                    self.lastProbeAt = Date()
                    self.cache[index] = data
                    DispatchQueue.main.async {
                        guard self.session == mySession else { return }
                        self.playIfReady(index: index)
                        // 立即补满预取窗口（不等 2s 定时器，减少急用时断粮）
                        self.prefetchWindow(from: max(0, self.currentIndex))
                    }
                } else {
                    let tries = (self.retryCount[index] ?? 0) + 1
                    self.retryCount[index] = tries
                    AppLog.tts("[TTS] audio[\(index)] FAIL status=\(status) tries=\(tries)")
                    AppLog.tts("[TTS] audio[\(index)] retrying in background; do NOT stop other sentences")
                    // 在线朗读不应因为一次超时而被整段打断：按退避继续从当前句重试，
                    // 前几次正常用主音色，之后轮用同语言的备用音色。
                    let delay = min(2.5, 0.35 + Double(min(tries, 6)) * 0.35)
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        guard self.session == mySession, !self.isPaused else { return }
                        self.markUnreachable()
                        if tries >= self.maxRetries {
                            let backup = self.backupVoice(for: self.sessionVoice)
                            if !backup.isEmpty, tries % 2 == 1 {
                                self.requestAudio(at: index, voiceOverride: backup)
                                return
                            }
                        }
                        self.requestAudio(at: index)
                    }
                }
            }
        }.resume()
    }

    private func requestAndPlay(index: Int, mySession: Int) {
        guard session == mySession, index < sentences.count else { return }
        // 暂停期间不自动请求/播放下一句
        guard !isPaused else { return }
        currentIndex = index
        prefetchWindow(from: index)
        if cache[index] != nil {
            playIfReady(index: index)
        } else {
            if !inflight.contains(index) {
                requestAudio(at: index)
            }
            // 看门狗：1.5 秒后仍未开始播放则重试，防止请求丢失导致卡死
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self = self, self.session == mySession,
                      index == self.currentIndex else { return }
                guard !self.isPaused else { return }
                if let p = self.player, p.isPlaying { return }
                AppLog.tts("[TTS] watchdog index=\(index)")
                if self.cache[index] != nil {
                    self.playIfReady(index: index)
                } else if !self.inflight.contains(index) {
                    self.requestAudio(at: index)
                }
            }
        }
    }

    private func playIfReady(index: Int) {
        guard index == currentIndex,
              let data = cache[index] else { return }
        // 暂停状态绝不自动恢复播放（否则暂停后仍会高亮翻页）
        if isPaused { return }
        // 只有确实有播放器在播时才跳过（避免竞态卡死）
        if let p = player, p.isPlaying { return }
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
            if index < sentenceOffsets.count {
                let start = sentenceOffsets[index]
                let len = index < sentenceLengths.count ? sentenceLengths[index] : sentences[index].utf16.count
                onCharRange?(NSRange(location: start, length: len))
            }
            prefetchWindow(from: index + 1)
        } catch {
            AppLog.tts("[TTS] AVAudioPlayer init failed: \(error.localizedDescription)")
            markUnreachable()
            let retryIndex = index
            let retrySession = session
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self = self, self.session == retrySession else { return }
                self.requestAudio(at: retryIndex)
            }
        }
    }

    private func finishAll() {
        // 暂停期间不算读完
        if isPaused { return }
        AppLog.tts("[TTS] finishAll called isPlaying=\(isPlaying) currentIndex=\(currentIndex) count=\(sentences.count) hasCallback=\(onFinished != nil)")
        guard isPlaying || currentIndex < sentences.count else {
            AppLog.tts("[TTS] finishAll guard blocked")
            return
        }
        isPlaying = false
        AppLog.tts("[TTS] finished all sentences")
        onFinished?()
    }

    private func makeURL(text: String, voice: String, speed: Float, pitch: Int = 0) -> URL? {
        var components = URLComponents(string: "\(baseURL)/tts")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "text", value: String(text.prefix(1200))),
            URLQueryItem(name: "voice", value: voice),
            URLQueryItem(name: "speed", value: String(format: "%.2f", speed))
        ]
        if pitch != 0 {
            items.append(URLQueryItem(name: "pitch", value: String(pitch)))
        }
        components?.queryItems = items
        return components?.url
    }

    /// 根据句子内容计算音调偏移（制造抑扬顿挫）
    /// 当前朗读风格的起伏倍率与基础音调
    var stylePitchFactor: Double = 1.0
    var styleBasePitch: Int = 0

    /// 根据句子内容计算音调偏移（制造抑扬顿挫）
    /// 原则：**只降不升**，避免声音变尖；上限 +2Hz，下限 -6Hz
    private func dynamicPitch(for sentence: String, index: Int) -> Int {
        let s = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return 0 }
        var pitch = 0
        // 句尾语气：只在轻微范围内调整
        if let last = s.last {
            switch last {
            case "？", "?":
                pitch += 1        // 疑问轻微上扬（不再 +4）
            case "！", "!":
                pitch += 1        // 感叹保持力度，但不尖锐
            case "…":
                pitch -= 1        // 省略低回
            default:
                break
            }
        }
        // 对白：保持自然，不额外提高
        // 长句沉稳、短句略降（避免短句发尖）
        let len = s.count
        if len > 45 {
            pitch -= 2
        } else if len < 12 {
            pitch -= 1
        }
        // 句间微差异：只在 -1 ~ 0 之间
        pitch -= (index % 2)
        // 应用风格倍率 + 基础偏移
        let scaled = Double(pitch) * min(stylePitchFactor, 1.6) + Double(styleBasePitch)
        // 关键：上限压到 +2，下限 -6，避免变尖
        return max(-6, min(2, Int(scaled.rounded())))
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
        refillTimer?.invalidate()
        refillTimer = nil
        session += 1
        isPlaying = false
        isPaused = false
        sentences = []
        sentenceOffsets = []
        sentenceLengths = []
        cache.removeAll()
        inflight.removeAll()
        retryCount.removeAll()
        sentenceBatch = []
        currentIndex = 0
        audioQueue.async { [weak self] in
            self?.player?.stop()
            self?.player = nil
        }
    }

    var playing: Bool { isPlaying }

    /// 真实播放状态：直接查 AVAudioPlayer，不依赖 delegate 回调是否触发
    /// 用于兜底判断"最后一句是否真的播完了"
    var actuallyPlaying: Bool {
        if let p = player {
            return p.isPlaying
        }
        // 还没有 player 但已经标记在播放 → 正在请求中
        return isPlaying && currentIndex < sentences.count
    }

    /// 是否已读到本章最后一句话
    var isAtLastSentence: Bool {
        guard !sentences.isEmpty else { return false }
        return currentIndex >= sentences.count - 1
    }

    /// 强制收尾：当 delegate 回调丢失时，由外部调用把本章标记为读完
    func forceFinishIfNeeded() {
        guard isPlaying, let p = player, !p.isPlaying else { return }
        AppLog.tts("[TTS] forceFinish (delegate lost) index=\(currentIndex)/\(sentences.count)")
        finishAll()
    }
}

extension RemoteTTS: AVAudioPlayerDelegate {

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        let mySession = session
        let next = currentIndex + 1
        AppLog.tts("[TTS] didFinishPlaying next=\(next)/\(sentences.count) ")
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.session == mySession else { return }
            if next < self.sentences.count {
                self.requestAndPlay(index: next, mySession: mySession)
                // 每读完一句，立刻把预取窗口向后推进（保持提前 4 批）
                self.prefetchWindow(from: next)
            } else {
                self.finishAll()
            }
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        AppLog.tts("[TTS] decode error: \(error?.localizedDescription ?? "-")")
        isPlaying = false
        DispatchQueue.main.async { [weak self] in
            // 仅重试当前句，不停止整个朗读链；将坏块丢弃并重新请求。
            guard let self = self else { return }
            self.isPlaying = false
            let retryIndex = self.currentIndex
            self.cache.removeValue(forKey: retryIndex)
            self.requestAudio(at: retryIndex)
        }
    }
}
