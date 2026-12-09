import Foundation
import AVFoundation

#if canImport(SherpaOnnx)

/// 离线神经网络语音合成（基于 sherpa-onnx 的 VITS/Piper 中文模型）
///
/// 模型文件不随源码库分发，需放在 App Bundle 的 TTSModels/ 目录下：
///   TTSModels/xiao_ya/zh_CN-xiao_ya-medium.onnx  + lexicon.txt / tokens.txt / *.fst
///   TTSModels/chaowen/zh_CN-chaowen-medium.onnx  + lexicon.txt / tokens.txt / *.fst
///
/// 若模型不存在，会自动回退到系统 AVSpeechSynthesizer（见 TTSPlayer）。
final class LocalTTS {

    /// 可用的离线音色
    struct Voice {
        let id: String
        let displayName: String
        /// Bundle 内的模型子目录名
        let directory: String
        /// onnx 文件名（不含扩展名）
        let modelName: String
        /// 语速缩放（不同模型语速基准不同）
        let speedFactor: Float

        static let all: [Voice] = [
            Voice(id: "xiao_ya", displayName: "小雅（女声）", directory: "xiao_ya", modelName: "zh_CN-xiao_ya-medium", speedFactor: 1.0),
            Voice(id: "chaowen", displayName: "超文（男声）", directory: "chaowen", modelName: "zh_CN-chaowen-medium", speedFactor: 1.0)
        ]

        static func named(_ id: String) -> Voice? {
            all.first { $0.id == id }
        }
    }

    static let shared = LocalTTS()
    private init() {}

    private var engine: SherpaOnnxOfflineTtsWrapper?
    private var loadedVoiceID: String?
    private let audioQueue = DispatchQueue(label: "com.weixing.localtts.audio", qos: .userInteractive)
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var isPlaying = false

    /// 朗读进度回调（0~1）
    var onProgress: ((NSRange) -> Void)?
    /// 一段播放完成
    var onFinished: (() -> Void)?

    // MARK: - 可用性

    /// 模型是否已随 App 打包
    static func isModelBundled(_ voice: Voice) -> Bool {

        let name = voice.modelName
        if Bundle.main.path(forResource: name, ofType: "onnx", inDirectory: "TTSModels/\(voice.directory)") != nil {
            return true
        }
        // XcodeGen folder 引用可能把子目录摊平，做一次兜底查找
        if let root = Bundle.main.resourcePath {
            let flat = "\(root)/TTSModels/\(voice.directory)/\(name).onnx"
            return FileManager.default.fileExists(atPath: flat)
        }
        return false
        #else
        return false

    }

    var isAvailable: Bool {

        return Voice.all.contains { LocalTTS.isModelBundled($0) }
        #else
        return false

    }

    // MARK: - 引擎

    private func makeEngine(for voice: Voice) -> SherpaOnnxOfflineTtsWrapper? {
        guard let dir = ttsModelDirectory(for: voice) else {
            return nil
        }
        let modelPath = dir.appendingPathComponent("\(voice.modelName).onnx").path
        guard FileManager.default.fileExists(atPath: modelPath) else { return nil }

        let config = sherpaOnnxOfflineTtsConfig(
            model: sherpaOnnxOfflineTtsModelConfig(
                vits: sherpaOnnxOfflineTtsVitsModelConfig(
                    model: modelPath,
                    lexicon: dir.appendingPathComponent("lexicon.txt").path,
                    tokens: dir.appendingPathComponent("tokens.txt").path,
                    dataDir: "",
                    dictDir: "",
                    noiseScale: 0.667,
                    noiseScaleW: 0.8,
                    lengthScale: 1.0
                ),
                numThreads: 2,
                debug: 0,
                provider: "cpu"
            ),
            ruleFsts: ruleFstPaths(in: dir),
            ruleFars: "",
            maxNumSentences: 1
        )
        return SherpaOnnxOfflineTtsWrapper(config: config)
    }

    private func ttsModelDirectory(for voice: Voice) -> URL? {
        if let root = Bundle.main.resourceURL {
            let candidate = root.appendingPathComponent("TTSModels/\(voice.directory)")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        if let path = Bundle.main.path(forResource: "TTSModels", ofType: nil) {
            return URL(fileURLWithPath: path).appendingPathComponent(voice.directory)
        }
        return nil
    }

    private func ruleFstPaths(in dir: URL) -> String {
        let fm = FileManager.default
        var paths: [String] = []
        for name in ["date.fst", "number.fst", "phone.fst"] {
            let p = dir.appendingPathComponent(name).path
            if fm.fileExists(atPath: p) {
                paths.append(p)
            }
        }
        return paths.joined(separator: ",")
    }

    // MARK: - 播放

    /// 合成并播放一段文本（返回是否成功启动）
    @discardableResult
    func speak(text: String,
               voiceID: String,
               rate: Float,
               onProgress: @escaping (NSRange) -> Void,
               onFinished: @escaping () -> Void) -> Bool {

        guard let voice = Voice.named(voiceID), LocalTTS.isModelBundled(voice) else {
            return false
        }
        if engine == nil || loadedVoiceID != voiceID {
            engine = makeEngine(for: voice)
            loadedVoiceID = voiceID
        }
        guard let engine = engine else { return false }

        let speed = max(0.5, min(3.0, rate * voice.speedFactor))
        guard let audio = engine.generate(text, sid: 0, speed: speed) else { return false }
        let samples = audio.samples
        let sampleRate = Int(audio.sampleRate)
        guard samples.count > 0, sampleRate > 0 else { return false }

        self.onProgress = onProgress
        self.onFinished = onFinished
        playPCM(Float32Samples: samples, sampleRate: sampleRate)
        return true
        #else
        return false

    }

    private func playPCM(Float32Samples samples: [Float], sampleRate: Int) {
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            self.stopInternal()

            guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                                frameCapacity: AVAudioFrameCount(samples.count)) else {
                return
            }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            if let channel = buffer.floatChannelData?[0] {
                samples.withUnsafeBufferPointer { src in
                    channel.update(from: src.baseAddress!, count: samples.count)
                }
            }

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            do {
                try engine.start()
            } catch {
                return
            }
            self.audioEngine = engine
            self.playerNode = player
            self.isPlaying = true

            player.scheduleBuffer(buffer, at: nil, options: []) { [weak self] in
                guard let self = self else { return }
                self.audioQueue.async {
                    if self.isPlaying {
                        self.isPlaying = false
                        self.stopInternal()
                        DispatchQueue.main.async {
                            self.onFinished?()
                        }
                    }
                }
            }
            player.play()
        }
    }

    func pause() {
        playerNode?.pause()
    }

    func resume() {
        playerNode?.play()
    }

    func stop() {
        isPlaying = false
        audioQueue.async { [weak self] in
            self?.stopInternal()
        }
    }

    private func stopInternal() {
        playerNode?.stop()
        audioEngine?.stop()
        playerNode = nil
        audioEngine = nil
    }
}
#else

/// 未集成 sherpa-onnx 时的空实现（回退到系统语音）
final class LocalTTS {
    struct Voice {
        let id: String
        let displayName: String
        static let all: [Voice] = []
        static func named(_ id: String) -> Voice? { nil }
    }
    static let shared = LocalTTS()
    private init() {}
    var isAvailable: Bool { false }
    static func isModelBundled(_ voice: Voice) -> Bool { false }
    @discardableResult
    func speak(text: String, voiceID: String, rate: Float,
               onProgress: @escaping (NSRange) -> Void,
               onFinished: @escaping () -> Void) -> Bool { false }
    func pause() {}
    func resume() {}
    func stop() {}
}

#endif