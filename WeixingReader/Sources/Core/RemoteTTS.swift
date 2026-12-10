import Foundation
import AVFoundation

/// 在线神经网络语音（调用自建 TTS 服务器，edge-tts / Azure 神经网络音色）
///
/// 相比本地 Piper 小模型，音质接近真人。需要联网；
/// 网络不可用时由 TTSPlayer 自动回退到 LocalTTS（内置离线模型）。
final class RemoteTTS: NSObject {

    static let shared = RemoteTTS()
    private override init() {
        super.init()
    }

    /// 服务端地址
    static let defaultBaseURL = "http://106.55.30.37:8765"
    var baseURL: String = RemoteTTS.defaultBaseURL

    private let audioQueue = DispatchQueue(label: "com.weixing.remotetts", qos: .userInteractive)
    private var player: AVAudioPlayer?
    private var currentTask: URLSessionDataTask?
    private var isPlaying = false

    /// 一段播放完成
    var onFinished: (() -> Void)?
    /// 网络失败 → 请求上层回退
    var onFallback: (() -> Void)?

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

    // MARK: - 朗读

    /// 请求服务器合成并播放。返回 false 表示请求没能发出（参数问题）。
    @discardableResult
    func speak(text: String,
               voiceID: String,
               speed: Float,
               onFinished: @escaping () -> Void) -> Bool {
        stop()
        guard let url = makeURL(text: text, voiceID: voiceID, speed: speed) else {
            return false
        }
        self.onFinished = onFinished

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard error == nil, status == 200, let data = data, data.count > 1000 else {
                DispatchQueue.main.async {
                    self.markUnreachable()
                    self.onFallback?()
                }
                return
            }
            self.audioQueue.async { [weak self] in
                guard let self = self else { return }
                do {
                    let player = try AVAudioPlayer(data: data)
                    player.delegate = self
                    player.prepareToPlay()
                    self.player = player
                    self.isPlaying = true
                    player.play()
                } catch {
                    DispatchQueue.main.async {
                        self.markUnreachable()
                        self.onFallback?()
                    }
                }
            }
        }
        currentTask = task
        task.resume()
        return true
    }

    private func makeURL(text: String, voiceID: String, speed: Float) -> URL? {
        var components = URLComponents(string: "\(baseURL)/tts")
        let clipped = String(text.prefix(1200))
        components?.queryItems = [
            URLQueryItem(name: "text", value: clipped),
            URLQueryItem(name: "voice", value: voiceID),
            URLQueryItem(name: "speed", value: String(format: "%.2f", speed))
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
        currentTask?.cancel()
        currentTask = nil
        isPlaying = false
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
        DispatchQueue.main.async { [weak self] in
            self?.onFinished?()
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        isPlaying = false
        DispatchQueue.main.async { [weak self] in
            self?.onFallback?()
        }
    }
}