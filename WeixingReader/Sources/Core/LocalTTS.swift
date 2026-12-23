import Foundation
import AVFoundation

/// 离线神经网络语音合成（基于 sherpa-onnx 的 VITS / Piper 中文模型）
///
/// 模型文件不随源码库分发，放在 App Bundle 的 TTSModels/ 目录下：
///   TTSModels/xiao_ya/zh_CN-xiao_ya-medium.onnx + lexicon.txt / tokens.txt / *.fst
///   TTSModels/chaowen/zh_CN-chaowen-medium.onnx + lexicon.txt / tokens.txt / *.fst
///
/// 未链接 sherpa 框架或模型缺失时，`isAvailable` 为 false，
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
        /// 语速缩放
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

    /// 一段播放完成（供上层续读下一段）
    var onFinished: (() -> Void)?

    private var tts: WeixingTTS?
    private var loadedVoiceID: String?

    private let audioQueue = DispatchQueue(label: "com.weixing.localtts.audio", qos: .userInteractive)
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var isPlaying = false
    /// 是否处于暂停状态（可读）
    var isPaused: Bool { !isPlaying }

    // MARK: - 可用性

    /// 编译时是否链接了 sherpa-onnx
    static var isCompiledWithSherpa: Bool {
        WeixingTTS.isCompiledWithSherpa()
    }

    /// 指定音色的模型是否已随 App 打包
    static func isModelBundled(_ voice: Voice) -> Bool {
        return modelDirectory(for: voice) != nil
    }

    /// 指定音色是否真正可用（框架 + 模型都具备）
    static func isVoiceReady(_ voice: Voice) -> Bool {
        return isCompiledWithSherpa && isModelBundled(voice)
    }

    var isAvailable: Bool {
        guard LocalTTS.isCompiledWithSherpa else { return false }
        return Voice.all.contains { LocalTTS.isModelBundled($0) }
    }

    // MARK: - 目录查找

    private static func modelDirectory(for voice: Voice) -> URL? {
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent("TTSModels/\(voice.directory)"),
            Bundle.main.resourceURL?.appendingPathComponent(voice.directory),
            Bundle.main.bundleURL.appendingPathComponent("TTSModels/\(voice.directory)")
        ]
        for case let url? in candidates {
            let onnx = url.appendingPathComponent("\(voice.modelName).onnx")
            if FileManager.default.fileExists(atPath: onnx.path) {
                return url
            }
        }
        return nil
    }

    // MARK: - 引擎

    private func engine(for voice: Voice) -> WeixingTTS? {
        if let existing = tts, loadedVoiceID == voice.id {
            return existing
        }
        tts?.destroy()
        tts = nil
        loadedVoiceID = nil

        guard let dir = LocalTTS.modelDirectory(for: voice) else { return nil }
        let modelPath = dir.appendingPathComponent("\(voice.modelName).onnx").path
        let lexiconPath = dir.appendingPathComponent("lexicon.txt").path
        let tokensPath = dir.appendingPathComponent("tokens.txt").path

        var ruleFsts: [String] = []
        for name in ["date.fst", "number.fst", "phone.fst"] {
            let p = dir.appendingPathComponent(name).path
            if FileManager.default.fileExists(atPath: p) {
                ruleFsts.append(p)
            }
        }

        guard let created = WeixingTTS(modelPath: modelPath,
                                       lexiconPath: lexiconPath,
                                       tokensPath: tokensPath,
                                       ruleFstPaths: ruleFsts,
                                       numThreads: 2,
                                       noiseScale: 0.667,
                                       noiseScaleW: 0.8,
                                       lengthScale: 1.0) else {
            return nil
        }
        tts = created
        loadedVoiceID = voice.id
        return created
    }

    // MARK: - 播放

    /// 合成并播放一段文本；返回 false 表示不可用（上层应回退到系统语音）
    @discardableResult
    func speak(text: String,
               voiceID: String,
               rate: Float,
               onFinished: @escaping () -> Void) -> Bool {
        guard LocalTTS.isCompiledWithSherpa,
              let voice = Voice.named(voiceID),
              let engine = engine(for: voice) else {
            return false
        }
        let speed = max(0.5, min(3.0, rate * voice.speedFactor))
        guard let audio = engine.generate(withText: text, speakerId: 0, speed: speed),
              audio.samples.count > 0 else {
            return false
        }

        self.onFinished = onFinished
        playPCM(samples: audio.samples, sampleRate: Int(audio.sampleRate))
        return true
    }

    private func playPCM(samples: [NSNumber], sampleRate: Int) {
        audioQueue.async { [weak self] in
            guard let self = self, sampleRate > 0, !samples.isEmpty else { return }
            self.stopInternal()

            guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                                frameCapacity: AVAudioFrameCount(samples.count)) else {
                return
            }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            if let channel = buffer.floatChannelData?[0] {
                let count = samples.count
                for i in 0..<count {
                    channel[i] = samples[i].floatValue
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