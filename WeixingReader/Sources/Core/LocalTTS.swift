import Foundation
import AVFoundation

/// 离线神经网络语音合成（基于 sherpa-onnx 的 VITS/Piper 中文模型）
///
/// 模型文件不随源码库分发，需放在 App Bundle 的 TTSModels/ 目录下：
///   TTSModels/xiao_ya/zh_CN-xiao_ya-medium.onnx  + lexicon.txt / tokens.txt / *.fst
///   TTSModels/chaowen/zh_CN-chaowen-medium.onnx  + lexicon.txt / tokens.txt / *.fst
///
/// 若未集成 sherpa-onnx 框架或模型缺失，`isAvailable` 返回 false，
/// TTSPlayer 会自动回退到系统 AVSpeechSynthesizer。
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
            Voice(id: "xiao_ya",
                  displayName: "小雅（女声）",
                  directory: "xiao_ya",
                  modelName: "zh_CN-xiao_ya-medium",
                  speedFactor: 1.0),
            Voice(id: "chaowen",
                  displayName: "超文（男声）",
                  directory: "chaowen",
                  modelName: "zh_CN-chaowen-medium",
                  speedFactor: 1.0)
        ]

        static func named(_ id: String) -> Voice? {
            all.first { $0.id == id }
        }
    }

    static let shared = LocalTTS()
    private init() {}

    /// 朗读进度回调
    var onProgress: ((NSRange) -> Void)?
    /// 一段播放完成
    var onFinished: (() -> Void)?

    #if canImport(SherpaOnnx)
    private var engine: SherpaOnnxOfflineTtsWrapper?
    private var loadedVoiceID: String?
    #endif

    private let audioQueue = DispatchQueue(label: "com.weixing.localtts.audio", qos: .userInteractive)
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var isPlaying = false

    // MARK: - 可用性

    /// 模型是否已随 App 打包
    static func isModelBundled(_ voice: Voice) -> Bool {
        for base in ["TTSModels/\(voice.directory)", voice.directory] {
            if Bundle.main.path(forResource: voice.modelName, ofType: "onnx", inDirectory: base) != nil {
                return true
            }
        }
        if let root = Bundle.main.resourcePath {
            let paths = [
                "\(root)/TTSModels/\(voice.directory)/\(voice.modelName).onnx",
                "\(root)/\(voice.directory)/\(voice.modelName).onnx"
            ]
            for p in paths where FileManager.default.fileExists(atPath: p) {
                return true
            }
        }
        return false
    }

    var isAvailable: Bool {
        #if canImport(SherpaOnnx)
        return Voice.all.contains { LocalTTS.isModelBundled($0) }
        #else
        return false
        #endif
    }

    // MARK: - 播放

    /// 合成并播放一段文本；返回 false 表示不可用（调用方应回退到系统语音）
    @discardableResult
    func speak(text: String,
               voiceID: String,
               rate: Float,
               onProgress: @escaping (NSRange) -> Void,
               onFinished: @escaping () -> Void) -> Bool {
        #if canImport(SherpaOnnx)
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
        guard !samples.isEmpty, sampleRate > 0 else { return false }

        self.onProgress = onProgress
        self.onFinished = onFinished
        playPCM(samples: samples, sampleRate: sampleRate)
        return true
        #else
        return false
        #endif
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

    // MARK: - 音频输出

    private func playPCM(samples: [Float], sampleRate: Int) {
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
                    guard let base = src.baseAddress else { return }
                    channel.update(from: base, count: samples.count)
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
                    guard self.isPlaying else { return }
                    self.isPlaying = false
                    self.stopInternal()
                    DispatchQueue.main.async {
                        self.onFinished?()
                    }
                }
            }
            player.play()
        }
    }

    private func stopInternal() {
        playerNode?.stop()
        audioEngine?.stop()
        playerNode = nil
        audioEngine = nil
    }

    #if canImport(SherpaOnnx)
    // MARK: - 引擎构建

    private func makeEngine(for voice: Voice) -> SherpaOnnxOfflineTtsWrapper? {
        guard let dir = modelDirectory(for: voice) else { return nil }
        let modelPath = dir.appendingPathComponent("\(voice.modelName).onnx").path
        guard FileManager.default.fileExists(atPath: modelPath) else { return nil }

        let vits = sherpaOnnxOfflineTtsVitsModelConfig(
            model: modelPath,
            lexicon: dir.appendingPathComponent("lexicon.txt").path,
            tokens: dir.appendingPathComponent("tokens.txt").path,
            dataDir: "",
            dictDir: ""
        )
        let modelConfig = sherpaOnnxOfflineTtsModelConfig(
            vits: vits,
            numThreads: 2,
            debug: 0,
            provider: "cpu"
        )
        let config = sherpaOnnxOfflineTtsConfig(
            model: modelConfig,
            ruleFsts: ruleFstPaths(in: dir),
            ruleFars: "",
            maxNumSentences: 1
        )
        return SherpaOnnxOfflineTtsWrapper(config: config)
    }

    private func modelDirectory(for voice: Voice) -> URL? {
        if let root = Bundle.main.resourceURL {
            for name in ["TTSModels/\(voice.directory)", voice.directory] {
                let candidate = root.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    return candidate
                }
            }
        }
        return nil
    }

    private func ruleFstPaths(in dir: URL) -> String {
        var paths: [String] = []
        for name in ["date.fst", "number.fst", "phone.fst"] {
            let p = dir.appendingPathComponent(name).path
            if FileManager.default.fileExists(atPath: p) {
                paths.append(p)
            }
        }
        return paths.joined(separator: ",")
    }
    #endif
}