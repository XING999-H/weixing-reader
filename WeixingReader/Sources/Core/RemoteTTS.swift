import Foundation
import AVFoundation

/// 在线神经网络语音（调用自建 TTS 服务器，edge-tts / Azure 神经网络音色）
///
/// 关键设计：**句子级预取**
/// 把长文本切成句子，边播边按顺序往后预取（默认预取 2 句）。
/// 这样除了第一句需要等服务器合成，后续句子基本无缝衔接。
final class RemoteTTS: NSObject {

    static let shared = RemoteTTS()
    private override init() {
        super.init()
    }

    /// 服务端地址
    static let defaultBaseURL = "http://106.55.30.37:8765"
    var baseURL: String = RemoteTTS.defaultBaseURL

    /// 预取深度（往后预合成几句）
    var prefetchDepth: Int = 2

    private let audioQueue = DispatchQueue(label: "com.weixing.remotetts.audio", qos: .userInteractive)
    private let netQueue = DispatchQueue(label: "com.weixing.remotetts.net", qos: .userInitiated, attributes: .concurrent)

    private var player: AVAudioPlayer?
    private var isPlaying = false

    /// 句子队列
    private var sentences: [String] = []
    /// 已缓存音频（索引 → MP3 数据）
    private var cache: [Int: Data] = [:]
    /// 正在请求中的索引
    private var inflight: Set<Int> = []
    /// 当前播放索引
    private var currentIndex: Int = 0
    /// 当前音色/语速（缓存失效判断用）
    private var cacheVoice: String = ""
    private var cacheSpeed: Float = 1.0
    /// 会话代号：stop() 后旧请求的回调自动作废
    private var session: Int = 0

    var onFinished: (() -> Void)?
    var onFallback: (() -> Void)?
    /// 当前朗读到第几句（用于高亮/进度）
    var onSentenceIndex: ((Int, Int) -> Void)?

    // MARK: - 可用性探测

    private var serverReachable: Bool?
    private var lastProbeAt: Date?

    func isAvailable(completion: @escaping (Bool) -> Void) {
        if let reachable = serverReachable,
           let at = lastProbeAt,
           Date().timeIntervalSince(at) < 30 {
            completion(reachable)
            return
        }
        guard let url = URL(string: "\(baseURL)/health") else {
            serverReachable = false
            completion(false)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3.0
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200 && data != nil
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

    /// 按中文标点切句，每句控制在合理长度（服务端单次上限 1200 字）
    static func splitSentences(_ text: String, maxLength: Int = 120) -> [String] {
        var result: [String] = []
        var buffer = ""

        let terminators: Set<Character> = ["。", "！", "？", "…", "\n", "；", "!", "?", ";"]
        let softBreaks: Set<Character> = ["，", "、", ","]

        func flush() {
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { result.append(trimmed) }
            buffer = ""
        }

        for ch in text {
            buffer.append(ch)
            if terminators.contains(ch) && buffer.count >= 8 {
                flush()
            } else if buffer.count >= maxLength {
                // 超长：找最后一个软断点
                if let idx = buffer.lastIndex(where: { softBreaks.contains($0) }),
                   buffer.distance(from: buffer.startIndex, to: idx) > maxLength / 2 {
                    let cut = buffer.index(after: idx)
                    let head = String(buffer[buffer.startIndex..<cut])
                    let tail = String(buffer[cut...])
                    buffer = head
                    flush()
                    buffer = tail
                } else {
                    flush()
                }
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

        sentences = RemoteTTS.splitSentences(text)
        guard !sentences.isEmpty else { return false }

        cacheVoice = voiceID
        cacheSpeed = speed
        cache.removeAll()
        inflight.removeAll()
        currentIndex = 0
        self.onFinished = onFinished

        // 先探测服务器，可达才开始
        guard let probeURL = URL(string: "\(baseURL)/health") else { return false }
        var probe = URLRequest(url: probeURL)
        probe.timeoutInterval = 3.0
        probe.cachePolicy = .reloadIgnoringLocalCacheData

        URLSession.shared.dataTask(with: probe) { [weak self] data, response, _ in
            guard let self = self, self.session == mySession else { return }
            let ok = (response as? HTTPURLResponse)?.statusCode == 200 && data != nil
            DispatchQueue.main.async {
                guard self.session == mySession else { return }
                self.serverReachable = ok
                self.lastProbeAt = Date()
                if !ok {
                    self.onFallback?()
                    return
                }
                // 预取前 N 句，命中后立即播放第 0 句
                self.prefetchWindow(from: 0)
                self.awaitAndPlay(index: 0)
            }
        }.resume()
        return true
    }

    /// 追加额外文本到队列尾部（用于预取下一章开头，不改变当前播放位置）
    func prefetchExtra(text: String) {
        guard !text.isEmpty, !sentences.isEmpty else { return }
        let extra = RemoteTTS.splitSentences(text)
        guard !extra.isEmpty else { return }
        let base = sentences.count
        sentences.append(contentsOf: extra)
        // 只预取新增的这几句
        for i in base..<sentences.count {
            if cache[i] == nil && !inflight.contains(i) {
                requestAudio(at: i)
            }
        }
    }

    /// 预取 [index, index + depth) 区间内尚未缓存的句子
    private func prefetchWindow(from index: Int) {
        let end = min(index + prefetchDepth, sentences.count)
        guard index < end else { return }
        for i in index..<end {
            if cache[i] != nil || inflight.contains(i) { continue }
            requestAudio(at: i)
        }
    }

    /// 请求某句音频
    private func requestAudio(at index: Int) {
        guard index >= 0, index < sentences.count else { return }
        guard let url = makeURL(text: sentences[index]) else { return }
        inflight.insert(index)
        let mySession = session

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self, self.session == mySession else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            self.audioQueue.async {
                self.inflight.remove(index)
                guard self.session == mySession else { return }
                if error == nil, status == 200, let data = data, data.count > 1000 {
                    self.cache[index] = data
                    DispatchQueue.main.async {
                        self.markReachable()
                        self.playIfReady(index: index)
                    }
                } else {
                    DispatchQueue.main.async {
                        self.markUnreachable()
                        // 只有正在等的这句失败才降级
                        if index == self.currentIndex {
                            self.onFallback?()
                        }
                    }
                }
            }
        }.resume()
    }

    private func markReachable() {
        if serverReachable != true {
            serverReachable = true
            lastProbeAt = Date()
        }
    }

    /// 若音频就绪且轮到它播放，则播放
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
            p.play()
            onSentenceIndex?(index, sentences.count)
            // 边播边预取后续
            prefetchWindow(from: index + 1)
        } catch {
            markUnreachable()
            onFallback?()
        }
    }

    /// 等待某句就绪；若还没好就等回调
    private func awaitAndPlay(index: Int) {
        guard index < sentences.count else {
            finishAll()
            return
        }
        currentIndex = index
        prefetchWindow(from: index)
        if cache[index] != nil {
            playIfReady(index: index)
        } else {
            // 还在请求中；若既无缓存也无 inflight（异常），重新请求
            if !inflight.contains(index) {
                requestAudio(at: index)
            }
        }
    }

    private func finishAll() {
        isPlaying = false
        onFinished?()
    }

    private func makeURL(text: String) -> URL? {
        var components = URLComponents(string: "\(baseURL)/tts")
        components?.queryItems = [
            URLQueryItem(name: "text", value: String(text.prefix(1200))),
            URLQueryItem(name: "voice", value: cacheVoice),
            URLQueryItem(name: "speed", value: String(format: "%.2f", cacheSpeed))
        ]
        return components?.url
    }

    // MARK: - 控制

    func pause() {
        audioQueue.async { [weak self] in
            self?.player?.pause()
            self?.isPlaying = false
        }
    }

    func resume() {
        audioQueue.async { [weak self] in
            self?.player?.play()
            self?.isPlaying = true
        }
    }

    func stop() {
        session += 1
        isPlaying = false
        sentences = []
        cache.removeAll()
        inflight.removeAll()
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
        let next = currentIndex + 1
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if next < self.sentences.count {
                self.awaitAndPlay(index: next)
            } else {
                self.finishAll()
            }
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        isPlaying = false
        DispatchQueue.main.async { [weak self] in
            self?.onFallback?()
        }
    }
}