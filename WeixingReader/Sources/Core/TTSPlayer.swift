import AVFoundation

/// 基于 AVSpeechSynthesizer 的听书控制器
final class TTSPlayer: NSObject {

    private let synthesizer = AVSpeechSynthesizer()
    private var baseOffset: Int = 0
    private var finishedHandler: (() -> Void)?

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

    /// 从章节文本的 startOffset 处开始朗读
    func speak(chapterText: String, from startOffset: Int) {
        stop()
        let nsText = chapterText as NSString
        guard nsText.length > 0 else { return }
        let offset = max(0, min(startOffset, nsText.length - 1))
        let remaining = nsText.substring(from: offset)
        baseOffset = offset
        finishedHandler = nil

        let utterance = AVSpeechUtterance(string: remaining)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.48
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        synthesizer.speak(utterance)
        onStateChanged?(true)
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