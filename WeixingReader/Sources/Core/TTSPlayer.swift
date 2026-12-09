import AVFoundation

/// 中文语音包（对齐微信读书「听书」的音色选项）
struct ChineseVoice {
    let identifier: String
    let name: String
    let gender: String   // "female" / "male"
    let quality: String  // "premium" / "enhanced" / "standard"

    var isPremium: Bool { quality == "premium" || quality == "enhanced" }
}

/// 基于 AVSpeechSynthesizer 的听书控制器
final class TTSPlayer: NSObject, @unchecked Sendable {

    private let synthesizer = AVSpeechSynthesizer()
    private var baseOffset: Int = 0
    private var currentRate: Float = 1.0
    private var currentVoiceIdentifier: String?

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

    // MARK: - 音色列表

    /// 列出本机可用的中文语音（按女声/男声分组）
    static func availableChineseVoices() -> [ChineseVoice] {
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("zh") }
        var result: [ChineseVoice] = []
        var seen: Set<String> = []
        for voice in voices {
            // 优先普通话，排除粤语/台湾腔以外的方言可选保留
            guard voice.language == "zh-CN" || voice.language == "zh-TW" || voice.language == "zh-HK" else { continue }
            guard !seen.contains(voice.name) else { continue }
            seen.insert(voice.name)
            let genderName: String
            switch voice.gender {
            case .female: genderName = "female"
            case .male: genderName = "male"
            default: genderName = voice.name.contains("Ting") || voice.name.contains("Mei")
                || voice.name.contains("Sinji") || voice.name.contains("Lili") ? "female" : "male"
            }
            let qualityName: String
            if #available(iOS 16.0, *) {
                qualityName = voice.quality == .premium ? "premium" : (voice.quality == .enhanced ? "enhanced" : "standard")
            } else {
                qualityName = "standard"
            }
            result.append(ChineseVoice(identifier: voice.identifier,
                                       name: voice.name,
                                       gender: genderName,
                                       quality: qualityName))
        }
        return result.sorted { lhs, rhs in
            if lhs.isPremium != rhs.isPremium { return lhs.isPremium }
            return lhs.name < rhs.name
        }
    }

    /// 按用户偏好挑一个语音
    static func resolveVoice(preference: String) -> AVSpeechSynthesisVoice? {
        let voices = availableChineseVoices()
        if preference == "systemMale" || preference == "male" {
            if let male = voices.first(where: { $0.gender == "male" }),
               let v = AVSpeechSynthesisVoice(identifier: male.identifier) {
                return v
            }
        } else if let female = voices.first(where: { $0.gender == "female" }),
                  let v = AVSpeechSynthesisVoice(identifier: female.identifier) {
            return v
        }
        return AVSpeechSynthesisVoice(language: "zh-CN")
    }

    // MARK: - 播放控制

    /// 从章节文本的 startOffset 处开始朗读
    func speak(chapterText: String, from startOffset: Int, rate: Float = 1.0, voiceIdentifier: String? = nil) {
        stop()
        let nsText = chapterText as NSString
        guard nsText.length > 0 else { return }
        let offset = max(0, min(startOffset, nsText.length - 1))
        let remaining = nsText.substring(from: offset)
        baseOffset = offset
        currentRate = rate
        currentVoiceIdentifier = voiceIdentifier

        let utterance = AVSpeechUtterance(string: remaining)
        utterance.voice = voiceIdentifier.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
            ?? AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = Self.avRate(fromMultiplier: rate)
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        // 每段之间留一点停顿，更像真人朗读
        utterance.postUtteranceDelay = 0.15
        synthesizer.speak(utterance)
        onStateChanged?(true)
    }

    /// 倍速值 → AVSpeechUtterance.rate（0.5x 慢 ~ 3.0x 快）
    static func avRate(fromMultiplier multiplier: Float) -> Float {
        let clamped = min(max(multiplier, 0.5), 3.0)
        // 默认语速 0.5 对应 1.0x
        return min(0.5 + (clamped - 1.0) * 0.16, 0.92)
    }

    func pause() {
        guard synthesizer.isSpeaking, !synthesizer.isPaused else { return }
        synthesizer.pauseSpeaking(at: .word)
        onStateChanged?(false)
    }

    func resume() {
        guard synthesizer.isPaused else { return }
        synthesizer.continueSpeaking()
        onStateChanged?(true)
    }

    func stop() {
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