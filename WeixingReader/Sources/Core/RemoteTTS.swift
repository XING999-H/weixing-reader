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
    var requestTimeout: TimeInterval = 20
    var maxRetries: Int = 2

    private let audioQueue = DispatchQueue(label: "com.weixing.remotetts.audio", qos: .userInteractive)

    private var player: AVAudioPlayer?
    private var isPlaying = false
    private var isPaused = false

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
    func speak(text: String, voiceID: String, speed: Float, onFinished: @escaping () -> Void) -> Bool {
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
        URLSession.shared.dataTask(with: probe) { [weak self] data, response, error in
            guard let self = self, self.session == mySession else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let ok = status == 200 && data != nil
            let ms = Int(Date().timeIntervalSince(probeStart) * 1000)
            AppLog.tts("[TTS] probe attempt=\(self.probeAttempt)/\(self.probeMaxAttempts) status=\(status) ms=\(ms) ok=\(ok) err=\(error?.localizedDescription ?? "-")")
            if !ok && self.probeAttempt < self.probeMaxAttempts {
                // 重试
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
                    self.onFallback?()
                    return
                }
                self.prefetchWindow(from: 0)
                self.requestAndPlay(index: 0, mySession: mySession)
            }
        }.resume()
    }

    private func prefetchWindow(from index: Int) {
        guard index >= 0 else { return }
        let end = min(index + prefetchDepth, sentences.count)
        guard index < end else { return }
        for i in index..<end where cache[i] == nil && !inflight.contains(i) {
            requestAudio(at: i)
        }
    }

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
            guard let self = self, self.session == mySession else { return }

            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let good = error == nil && status == 200 && (data?.count ?? 0) > 500

            self.audioQueue.async {
                guard self.session == mySession else { return }
                self.inflight.remove(index)

                if good, let data = data {
                    AppLog.tts("[TTS] audio[\(index)] ok \(data.count)B \(ms)ms")
                    self.cache[index] = data
                    DispatchQueue.main.async {
                        guard self.session == mySession else { return }
                        self.playIfReady(index: index)
                    }
                } else {
                    let tries = (self.retryCount[index] ?? 0) + 1
                    self.retryCount[index] = tries
                    AppLog.tts("[TTS] audio[\(index)] FAIL status=\(status) tries=\(tries)")

                    if tries <= self.maxRetries {
                        let delay = Double(tries) * 0.8
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            guard self.session == mySession else { return }
                            self.requestAudio(at: index)
                        }
                    } else {
                        DispatchQueue.main.async {
                            guard self.session == mySession else { return }
                            if index == self.currentIndex {
                                AppLog.tts("[TTS] giving up -> fallback")
                                self.markUnreachable()
                                self.onFallback?()
                            }
                        }
                    }
                }
            }
        }.resume()
    }

    private func requestAndPlay(index: Int, mySession: Int) {
        guard session == mySession, index < sentences.count else { return }
        currentIndex = index
        prefetchWindow(from: index)
        if cache[index] != nil {
            playIfReady(index: index)
        } else if !inflight.contains(index) {
            requestAudio(at: index)
        }
    }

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
            if index < sentenceOffsets.count {
                let start = sentenceOffsets[index]
                let len = index < sentenceLengths.count ? sentenceLengths[index] : sentences[index].utf16.count
                onCharRange?(NSRange(location: start, length: len))
            }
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
