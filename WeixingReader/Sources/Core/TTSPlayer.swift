import AVFoundation

/// 听书控制器
///
/// 三重音源，按优先级自动选择：
///   1. 在线神经网络语音（RemoteTTS → 自建 edge-tts 服务器）—— 最自然，需联网
///   2. 内置离线模型（LocalTTS → 小雅/超文 Piper）—— 离线可用
///   3. 系统语音（AVSpeechSynthesizer）—— 最后兜底
final class TTSPlayer: NSObject, @unchecked Sendable {

    private let synthesizer = AVSpeechSynthesizer()
    private var baseOffset: Int = 0

    var onRange: ((NSRange) -> Void)?
    var onChapterFinished: (() -> Void)?
    var onStateChanged: ((Bool) -> Void)?

    var isSpeaking: Bool {
        switch currentEngine {
        case .remote: return RemoteTTS.shared.playing
        case .local: return localPlaying
        case .system: return synthesizer.isSpeaking
        }
    }

    var isPaused: Bool { synthesizer.isPaused }

    /// 当前使用的音源
    enum Engine { case remote, local, system }
    private(set) var currentEngine: Engine = .system

    /// 兼容旧属性名
    var usingSystemVoice: Bool { currentEngine == .system }

    /// 引擎变化回调（UI 可据此显示当前音源）
    var onEngineChanged: ((Engine) -> Void)?

    /// 当前引擎的可读名称
    var engineDescription: String {
        switch currentEngine {
        case .remote: return "在线语音"
        case .local: return "离线模型"
        case .system: return "系统语音"
        }
    }

    private func setEngine(_ engine: Engine) {
        let changed = (currentEngine != engine)
        currentEngine = engine
        if changed {
            AppLog.tts("[TTS] engine -> \(engineDescription)")
            onEngineChanged?(engine)
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: NSNotification.Name("WeixingTTSEngineChanged"), object: nil)
            }
        }
    }

    private var localPlaying = false
    private var currentVoiceID: String = ""
    private var currentRate: Float = 1.0
    private var currentText: String = ""
    private var currentOffset: Int = 0

    override init() {
        super.init()
        synthesizer.delegate = self
        // 在线语音失败 → 回退
        RemoteTTS.shared.onFallback = { [weak self] in
            guard let self = self, self.currentEngine == .remote else { return }
            self.fallbackToLocalOrSystem()
        }
        // 预取深度：网络不稳时加大，抵消抖动
        RemoteTTS.shared.prefetchDepth = 5
        RemoteTTS.shared.requestTimeout = 20
        RemoteTTS.shared.maxRetries = 2
    }

    // MARK: - 音色列表

    /// 微信读书风格 4 个在线音色
    static let onlineVoices: [(id: String, name: String)] = [
        ("ai_female_2025a", "AI女声 2025A"),
        ("ai_female_2025b", "AI女声 2025B"),
        ("ai_male_2025a", "AI男生 2025A"),
        ("ai_male_2025b", "AI男生 2025B")
    ]

    /// 离线音色（回退用）
    static var offlineVoices: [LocalTTS.Voice] {
        LocalTTS.Voice.all.filter { LocalTTS.isVoiceReady($0) }
    }

    /// 在线音色 id → 离线回退音色 id
    static func offlineVoiceID(for voiceID: String) -> String {
        let isMale = voiceID.contains("male") && !voiceID.contains("female")
        if isMale, LocalTTS.Voice.named("chaowen") != nil, LocalTTS.isVoiceReady(LocalTTS.Voice.named("chaowen")!) {
            return "chaowen"
        }
        return "xiao_ya"
    }

    static var defaultVoiceID: String { "ai_female_2025a" }

    // MARK: - 系统语音（兜底）

    static func allChineseVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("zh") }
    }

    static func systemVoice(for voiceID: String) -> AVSpeechSynthesisVoice? {
        let candidates = allChineseVoices()
        let wantMale = voiceID.contains("male") && !voiceID.contains("female")
        if #available(iOS 13.0, *) {
            if wantMale, let male = candidates.first(where: { $0.gender == .male }) {
                return male
            }
            if !wantMale, let female = candidates.first(where: { $0.gender == .female }) {
                return female
            }
        }
        return AVSpeechSynthesisVoice(language: "zh-CN") ?? candidates.first
    }

    static func systemPitch(for voiceID: String) -> Float {
        voiceID.contains("male") && !voiceID.contains("female") ? 0.88 : 1.06
    }

    static func avRate(fromMultiplier multiplier: Float) -> Float {
        let clamped = min(max(multiplier, 0.5), 3.0)
        return min(0.5 + (clamped - 1.0) * 0.16, 0.92)
    }

    // MARK: - 朗读

    func speak(chapterText: String,
               from startOffset: Int,
               rate: Float = 1.0,
               voiceID: String? = nil) {
        stop()
        let nsText = chapterText as NSString
        guard nsText.length > 0 else { return }
        let offset = max(0, min(startOffset, nsText.length - 1))
        let remaining = nsText.substring(from: offset)

        baseOffset = offset
        currentText = chapterText
        currentOffset = offset
        currentVoiceID = voiceID ?? TTSPlayer.defaultVoiceID
        currentRate = rate

        // 1) 在线神经网络语音（先探测，不可达直接跳过）
        RemoteTTS.shared.isAvailable { [weak self] reachable in
            guard let self = self else { return }
            if reachable, self.startRemote(remaining) {
                return
            }
            // 2) 离线模型
            if self.startLocal(remaining) {
                return
            }
            // 3) 系统语音
            self.startSystem(remaining)
        }
    }

    /// 在线语音
    private func startRemote(_ text: String) -> Bool {
        let started = RemoteTTS.shared.speak(
            text: text,
            voiceID: currentVoiceID,
            speed: currentRate
        ) { [weak self] in
            guard let self = self, self.currentEngine == .remote else { return }
            self.onChapterFinished?()
        }
        if started {
            setEngine(.remote)
            localPlaying = false
            onStateChanged?(true)
        }
        return started
    }

    /// 离线模型
    private func startLocal(_ text: String) -> Bool {
        let offlineID = TTSPlayer.offlineVoiceID(for: currentVoiceID)
        guard LocalTTS.shared.isAvailable,
              let voice = LocalTTS.Voice.named(offlineID),
              LocalTTS.isVoiceReady(voice) else {
            return false
        }
        let started = LocalTTS.shared.speak(
            text: text,
            voiceID: offlineID,
            rate: currentRate
        ) { [weak self] in
            guard let self = self, self.currentEngine == .local else { return }
            self.localPlaying = false
            self.onChapterFinished?()
        }
        if started {
            setEngine(.local)
            localPlaying = true
            onStateChanged?(true)
        }
        return started
    }

    /// 系统语音
    private func startSystem(_ text: String) {
        setEngine(.system)
        localPlaying = false
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = TTSPlayer.systemVoice(for: currentVoiceID)
        utterance.rate = TTSPlayer.avRate(fromMultiplier: currentRate)
        utterance.pitchMultiplier = TTSPlayer.systemPitch(for: currentVoiceID)
        utterance.volume = 1.0
        utterance.postUtteranceDelay = 0.12
        synthesizer.speak(utterance)
        onStateChanged?(true)
    }

    /// 在线失败时降级
    private func fallbackToLocalOrSystem() {
        AppLog.tts("[TTS] online failed, falling back")
        RemoteTTS.shared.stop()
        let nsText = currentText as NSString
        guard nsText.length > currentOffset else { return }
        let remaining = nsText.substring(from: currentOffset)
        if startLocal(remaining) { return }
        startSystem(remaining)
    }

    /// 切换音色：朗读中则从当前位置用新音色重读
    func switchVoice(to voiceID: String) {
        let wasSpeaking = isSpeaking || isPaused
        let text = currentText
        let offset = currentOffset
        let rate = currentRate
        if wasSpeaking {
            stop()
            if !text.isEmpty {
                speak(chapterText: text, from: offset, rate: rate, voiceID: voiceID)
            }
        } else {
            currentVoiceID = voiceID
        }
    }

    func pause() {
        switch currentEngine {
        case .remote:
            RemoteTTS.shared.pause()
        case .local:
            LocalTTS.shared.pause()
            localPlaying = false
        case .system:
            guard synthesizer.isSpeaking, !synthesizer.isPaused else { return }
            synthesizer.pauseSpeaking(at: .word)
        }
        onStateChanged?(false)
    }

    func resume() {
        switch currentEngine {
        case .remote:
            RemoteTTS.shared.resume()
        case .local:
            LocalTTS.shared.resume()
            localPlaying = true
        case .system:
            guard synthesizer.isPaused else { return }
            synthesizer.continueSpeaking()
        }
        onStateChanged?(true)
    }

    func stop() {
        RemoteTTS.shared.stop()
        LocalTTS.shared.stop()
        localPlaying = false
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        onStateChanged?(false)
    }

    func togglePause() {
        if isPaused {
            resume()
        } else if isSpeaking {
            pause()
        }
    }
}

extension TTSPlayer: AVSpeechSynthesizerDelegate {

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           willSpeakRangeOfSpeechString characterRange: NSRange,
                           utterance: AVSpeechUtterance) {
        let absolute = NSRange(location: baseOffset + characterRange.location, length: characterRange.length)
        DispatchQueue.main.async { [weak self] in
            self?.onRange?(absolute)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard currentEngine == .system else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onChapterFinished?()
        }
    }
}