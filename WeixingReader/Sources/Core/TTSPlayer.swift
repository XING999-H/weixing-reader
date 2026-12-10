import AVFoundation

/// 听书控制器
///
/// 音色来源统一为 `LocalTTS.Voice`（小雅 / 超文 —— 内置的离线神经网络语音包）。
/// 如果设备上模型缺失或未链接 sherpa 框架，则自动回退到系统 AVSpeechSynthesizer。
final class TTSPlayer: NSObject, @unchecked Sendable {

    private let synthesizer = AVSpeechSynthesizer()
    private var baseOffset: Int = 0

    /// 当前朗读到的章节内字符范围
    var onRange: ((NSRange) -> Void)?
    /// 本章朗读结束
    var onChapterFinished: (() -> Void)?
    /// 朗读状态变化
    var onStateChanged: ((Bool) -> Void)?

    var isSpeaking: Bool {
        if usingSystemVoice {
            return synthesizer.isSpeaking
        }
        return localPlaying
    }

    var isPaused: Bool { synthesizer.isPaused }

    /// 当前是否在使用系统语音（而非离线模型）
    private(set) var usingSystemVoice = true
    private var localPlaying = false
    private var currentVoiceID: String = ""
    private var currentRate: Float = 1.0
    private var currentText: String = ""
    private var currentOffset: Int = 0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    // MARK: - 音色列表（供 UI 直接使用）

    /// 可选的音色列表。优先返回内置神经网络语音；若不可用则返回系统语音兜底项。
    static func availableVoices() -> [LocalTTS.Voice] {
        let bundled = LocalTTS.Voice.all.filter { LocalTTS.isVoiceReady($0) }
        if !bundled.isEmpty {
            return bundled
        }
        // 兜底：模型缺失时仍展示选项，但会在朗读时回退系统语音
        return LocalTTS.Voice.all
    }

    /// 默认音色 id
    static var defaultVoiceID: String {
        let voices = availableVoices()
        return voices.first?.id ?? "xiao_ya"
    }

    // MARK: - 系统语音解析（回退用）

    static func allChineseVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("zh") }
    }

    /// 按性别偏好挑一个系统语音（小雅→女声，超文→男声）
    static func systemVoice(for voiceID: String) -> AVSpeechSynthesisVoice? {
        let candidates = allChineseVoices()
        let wantMale = voiceID.contains("chaowen") || voiceID.contains("male")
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

    /// 系统语音的音高（让小雅听起来偏女、超文偏男）
    static func systemPitch(for voiceID: String) -> Float {
        voiceID.contains("chaowen") || voiceID.contains("male") ? 0.88 : 1.06
    }

    /// 倍速值 → AVSpeechUtterance.rate
    static func avRate(fromMultiplier multiplier: Float) -> Float {
        let clamped = min(max(multiplier, 0.5), 3.0)
        return min(0.5 + (clamped - 1.0) * 0.16, 0.92)
    }

    // MARK: - 朗读

    /// 从章节文本的 startOffset 处开始朗读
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

        // 1) 优先使用内置离线神经网络语音
        if LocalTTS.shared.isAvailable,
           LocalTTS.Voice.named(currentVoiceID) != nil,
           LocalTTS.isVoiceReady(LocalTTS.Voice.named(currentVoiceID)!) {
            let started = LocalTTS.shared.speak(
                text: remaining,
                voiceID: currentVoiceID,
                rate: rate,
                onFinished: { [weak self] in
                    guard let self = self, !self.usingSystemVoice else { return }
                    self.localPlaying = false
                    self.onChapterFinished?()
                }
            )
            if started {
                usingSystemVoice = false
                localPlaying = true
                onStateChanged?(true)
                return
            }
        }

        // 2) 回退：系统语音（音高按性别调整，至少有男女差异）
        usingSystemVoice = true
        localPlaying = false
        let utterance = AVSpeechUtterance(string: remaining)
        utterance.voice = TTSPlayer.systemVoice(for: currentVoiceID)
        utterance.rate = TTSPlayer.avRate(fromMultiplier: rate)
        utterance.pitchMultiplier = TTSPlayer.systemPitch(for: currentVoiceID)
        utterance.volume = 1.0
        utterance.postUtteranceDelay = 0.12
        synthesizer.speak(utterance)
        onStateChanged?(true)
    }

    /// 切换音色：如果正在朗读，用新音色从当前位置重读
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
        if usingSystemVoice {
            guard synthesizer.isSpeaking, !synthesizer.isPaused else { return }
            synthesizer.pauseSpeaking(at: .word)
        } else {
            LocalTTS.shared.pause()
            localPlaying = false
        }
        onStateChanged?(false)
    }

    func resume() {
        if usingSystemVoice {
            guard synthesizer.isPaused else { return }
            synthesizer.continueSpeaking()
        } else {
            LocalTTS.shared.resume()
            localPlaying = true
        }
        onStateChanged?(true)
    }

    func stop() {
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
        DispatchQueue.main.async { [weak self] in
            self?.onChapterFinished?()
        }
    }
}