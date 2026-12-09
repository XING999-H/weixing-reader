import AVFoundation

/// 微信读书听书音色（AI 男声/女声，2025A/B 两档音高变体）
struct WeReadVoice {
    let id: String
    let displayName: String
    /// 系统语音优先级：越靠前越优先尝试
    let systemVoiceHints: [String]
    let pitch: Float
    let rateFactor: Float

    static let all: [WeReadVoice] = [
        WeReadVoice(id: "ai_female_2025a",
                    displayName: "AI女声 2025A",
                    systemVoiceHints: ["Ting-Ting", "Tingting", "Li-mu", "Yu-shu", "Mei-Jia", "Sin-Ji"],
                    pitch: 1.08,
                    rateFactor: 1.00),
        WeReadVoice(id: "ai_female_2025b",
                    displayName: "AI女声 2025B",
                    systemVoiceHints: ["Ting-Ting", "Tingting", "Yu-shu", "Mei-Jia", "Sin-Ji"],
                    pitch: 0.98,
                    rateFactor: 0.95),
        WeReadVoice(id: "ai_male_2025a",
                    displayName: "AI男生 2025A",
                    systemVoiceHints: ["Li-mu", "Yu-shu", "Ting-Ting", "Sin-Ji"],
                    pitch: 0.92,
                    rateFactor: 1.00),
        WeReadVoice(id: "ai_male_2025b",
                    displayName: "AI男生 2025B",
                    systemVoiceHints: ["Li-mu", "Yu-shu", "Ting-Ting", "Mei-Jia"],
                    pitch: 0.84,
                    rateFactor: 0.95)
    ]

    static func named(_ id: String) -> WeReadVoice? {
        all.first { $0.id == id }
    }
}

/// 基于 AVSpeechSynthesizer 的听书控制器
final class TTSPlayer: NSObject, @unchecked Sendable {

    private let synthesizer = AVSpeechSynthesizer()
    private var baseOffset: Int = 0

    /// 当前朗读到的章节内字符范围
    var onRange: ((NSRange) -> Void)?
    /// 本章朗读结束
    var onChapterFinished: (() -> Void)?
    /// 朗读状态变化
    var onStateChanged: ((Bool) -> Void)?

    var isSpeaking: Bool { synthesizer.isSpeaking }
    var isPaused: Bool { synthesizer.isPaused }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    // MARK: - 音色解析

    /// 所有中文语音（按名称索引）
    static func allChineseVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("zh") }
    }

    /// 为指定音色挑选一个最合适的系统语音
    static func resolveVoice(for voice: WeReadVoice) -> AVSpeechSynthesisVoice? {
        let candidates = allChineseVoices()
        // 1. 按名称精确匹配
        for hint in voice.systemVoiceHints {
            if let matched = candidates.first(where: {
                $0.name.localizedCaseInsensitiveContains(hint)
            }) {
                return matched
            }
        }
        // 2. 男声偏好：找系统里明确标为 male 的
        if voice.id.contains("male"),
           #available(iOS 13.0, *),
           let male = candidates.first(where: { $0.gender == .male }) {
            return male
        }
        // 3. 女声偏好
        if #available(iOS 13.0, *),
           let female = candidates.first(where: { $0.gender == .female }) {
            return female
        }
        // 4. 兜底：普通话
        return AVSpeechSynthesisVoice(language: "zh-CN") ?? candidates.first
    }

    // MARK: - 播放控制

    /// 从章节文本的 startOffset 处开始朗读
    ///
    /// 优先使用离线神经网络语音（LocalTTS / sherpa-onnx）；
    /// 若框架或模型不可用，自动回退到系统 AVSpeechSynthesizer。
    func speak(chapterText: String, from startOffset: Int, rate: Float = 1.0, voiceID: String = "ai_female_2025a") {
        stop()
        let nsText = chapterText as NSString
        guard nsText.length > 0 else { return }
        let offset = max(0, min(startOffset, nsText.length - 1))
        let remaining = nsText.substring(from: offset)
        baseOffset = offset
        currentVoiceID = voiceID
        currentRate = rate

        // 1) 尝试离线神经网络语音
        if LocalTTS.shared.isAvailable, LocalTTS.Voice.named(voiceID) != nil {
            let started = LocalTTS.shared.speak(
                text: remaining,
                voiceID: voiceID,
                rate: rate,
                onFinished: { [weak self] in
                    guard let self = self, !self.usingSystemVoice else { return }
                    self.onChapterFinished?()
                }
            )
            if started {
                usingSystemVoice = false
                onStateChanged?(true)
                return
            }
        }

        // 2) 回退：系统语音
        usingSystemVoice = true
        let voiceSetting = WeReadVoice.named(voiceID) ?? WeReadVoice.all[0]
        let utterance = AVSpeechUtterance(string: remaining)
        utterance.voice = Self.resolveVoice(for: voiceSetting)
        utterance.rate = Self.avRate(fromMultiplier: rate * voiceSetting.rateFactor)
        utterance.pitchMultiplier = voiceSetting.pitch
        utterance.volume = 1.0
        utterance.postUtteranceDelay = 0.12
        synthesizer.speak(utterance)
        onStateChanged?(true)
    }

    /// 当前是否在使用系统语音（而非离线模型）
    private(set) var usingSystemVoice = true
    private var currentVoiceID: String = ""
    private var currentRate: Float = 1.0

    /// 倍速值 → AVSpeechUtterance.rate（0.5x 慢 ~ 3.0x 快）
    static func avRate(fromMultiplier multiplier: Float) -> Float {
        let clamped = min(max(multiplier, 0.5), 3.0)
        return min(0.5 + (clamped - 1.0) * 0.16, 0.92)
    }

    func pause() {
        if !usingSystemVoice {
            LocalTTS.shared.pause()
            onStateChanged?(false)
            return
        }
        guard synthesizer.isSpeaking, !synthesizer.isPaused else { return }
        synthesizer.pauseSpeaking(at: .word)
        onStateChanged?(false)
    }

    func resume() {
        if !usingSystemVoice {
            LocalTTS.shared.resume()
            onStateChanged?(true)
            return
        }
        guard synthesizer.isPaused else { return }
        synthesizer.continueSpeaking()
        onStateChanged?(true)
    }

    func stop() {
        LocalTTS.shared.stop()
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