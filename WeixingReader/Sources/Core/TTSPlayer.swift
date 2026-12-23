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

    /// 用户主动退出后，旧健康探测/重试不能偷偷重新开始播放
    private(set) var isStopped = true

    var isSpeaking: Bool {
        guard !isStopped else { return false }
        switch currentEngine {
        case .remote: return RemoteTTS.shared.playing
        case .local: return localPlaying
        case .system: return synthesizer.isSpeaking
        }
    }

    var isPaused: Bool {
        guard !isStopped else { return false }
        switch currentEngine {
        case .remote: return RemoteTTS.shared.isPaused
        case .local: return LocalTTS.shared.isPaused
        case .system: return synthesizer.isPaused
        }
    }

    /// 当前使用的音源
    enum Engine { case remote, local, system }
    private(set) var currentEngine: Engine = .system

    /// 兼容旧属性名
    var usingSystemVoice: Bool { currentEngine == .system }

    /// 当前是否在用在线引擎
    static var isRemoteEngine: Bool {
        active?.currentEngine == .remote
    }

    /// 是否已读到当前章节最后一句（用于续章判断）
    var isAtLastSentenceSafe: Bool {
        guard currentEngine == .remote else { return false }
        return RemoteTTS.shared.isAtLastSentence
    }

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

    /// 当前活跃的播放器（同一时间只应有一个在朗读）
    /// 换书会新建 TTSPlayer，旧的必须让位，否则会抢 RemoteTTS 的回调
    private static weak var active: TTSPlayer?

    private var isActive: Bool { TTSPlayer.active === self }

    /// 接管播放权：停止旧实例，成为活跃播放器
    func becomeActive() {
        if let old = TTSPlayer.active, old !== self {
            old.stop()
            old.onRange = nil
            old.onChapterFinished = nil
            old.onStateChanged = nil
            old.onEngineChanged = nil
            AppLog.tts("[TTS] active player handover")
        }
        TTSPlayer.active = self
    }

    override init() {
        super.init()
        synthesizer.delegate = self

        // 全局参数只设置一次
        RemoteTTS.shared.prefetchDepth = 5
        RemoteTTS.shared.requestTimeout = 25
        RemoteTTS.shared.maxRetries = 3

        // 回退回调：只有活跃实例才响应，避免换书后旧实例抢事件
        RemoteTTS.shared.onFallback = { [weak self] in
            DispatchQueue.main.async {
                guard let self = self, self.isActive, self.currentEngine == .remote else { return }
                self.fallbackToLocalOrSystem()
            }
        }

        // 在线语音：把正在朗读的字符范围回传给 UI（原文实时高亮）
        RemoteTTS.shared.onCharRange = { [weak self] range in
            DispatchQueue.main.async {
                guard let self = self, self.isActive, self.currentEngine == .remote else { return }
                let absolute = NSRange(location: self.baseOffset + range.location,
                                       length: range.length)
                // 章节标题仅是前奏，不应把负的假坐标交给正文高亮
                if absolute.location < 0 { return }
                // 关键：实时记录朗读进度，降级/重读时从这里继续，而不是从章节开头
                self.currentOffset = max(self.currentOffset, absolute.location)
                self.onRange?(absolute)
            }
        }
    }

    deinit {
        if TTSPlayer.active === self {
            TTSPlayer.active = nil
        }
        AppLog.tts("[TTS] player deinit")
    }

    // MARK: - 音色列表

    /// 微信读书 4 个主推音色（已做情感调优）
    static let primaryVoices: [(id: String, name: String)] = [
        ("ai_female_2025a", "AI女声 2025A"),
        ("ai_female_2025b", "AI女声 2025B"),
        ("ai_male_2025a", "AI男生 2025A"),
        ("ai_male_2025b", "AI男生 2025B")
    ]

    /// 音色分组（与服务端 v6 一致）
    static let voiceGroups: [(title: String, voices: [(id: String, name: String)])] = [
        ("普通话·女声", [
            ("xiaoxiao", "晓晓·温暖"),
            ("xiaoyi", "晓伊·活泼"),
            ("xiaoxuan", "晓萱·清甜")
        ]),
        ("普通话·男声", [
            ("yunxi", "云希·阳光"),
            ("yunyang", "云扬·播音"),
            ("yunxia", "云夏·少年"),
            ("yunjian", "云健·浑厚")
        ]),
        ("方言", [
            ("xiaobei", "晓北·东北话"),
            ("xiaoni", "晓妮·陕西话")
        ]),
        ("粤语", [
            ("hiugaai", "曉佳·粤语女"),
            ("hiumaan", "曉曼·粤语女"),
            ("wanlung", "雲龍·粤语男")
        ]),
        ("台湾腔", [
            ("hsiaochen", "曉臻·台湾女"),
            ("hsiaoyu", "曉雨·台湾女"),
            ("yunjhe", "雲哲·台湾男")
        ])
    ]

    /// 更多热门音色（扁平列表，兼容旧调用）
    static var extraVoices: [(id: String, name: String)] {
        voiceGroups.flatMap { $0.voices }
    }

    /// 全部音色
    static var allVoices: [(id: String, name: String)] {
        primaryVoices + extraVoices
    }

    /// 音色 id → 显示名
    static func voiceDisplayName(for id: String) -> String? {
        allVoices.first(where: { $0.id == id })?.name
    }

    /// 兼容旧名
    static var onlineVoices: [(id: String, name: String)] { primaryVoices }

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
               voiceID: String? = nil,
               style: SpeechStyle = .natural,
               chapterTitle: String? = nil,
               isResuming: Bool = false,
               nextChapterText: String? = nil) {
        stop()
        retryGeneration += 1
        isStopped = false
        let nsText = chapterText as NSString
        guard nsText.length > 0 else { return }
        let rawOffset = max(0, min(startOffset, nsText.length - 1))
        // 每次从章节开头朗读时先播报「章节号 + 章节名」；正文坐标仍按原文偏移。
        let readableTitle = (chapterTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let titlePrefix: String = (rawOffset == 0 && !readableTitle.isEmpty && !isResuming) ? (readableTitle + "。") : ""
        let offset = rawOffset
        let remaining = titlePrefix + nsText.substring(from: offset)

        becomeActive()
        baseOffset = offset - (titlePrefix as NSString).length
        currentText = chapterText
        currentOffset = offset
        currentVoiceID = voiceID ?? TTSPlayer.defaultVoiceID
        currentRate = min(3.0, max(0.5, rate * style.rateFactor))
        // 应用朗读风格
        RemoteTTS.shared.stylePitchFactor = style.pitchFactor
        RemoteTTS.shared.styleBasePitch = style.basePitch
        let effectiveRate = min(3.0, max(0.5, rate * style.rateFactor))
        AppLog.tts("[TTS] speak voice=\(currentVoiceID) rate=\(effectiveRate) style=\(style.displayName)")
        // 预取下一章音频（跨章无缝）
        RemoteTTS.shared.prepareNextChapter(nextChapterText, voiceID: currentVoiceID, speed: currentRate)

        // 1) 在线神经网络语音（先探测，不可达直接跳过）
        RemoteTTS.shared.isAvailable { [weak self] reachable in
            guard let self = self, !self.isStopped else { return }
            if reachable, self.startRemote(remaining) {
                return
            }
            // 只用在线 TTS：失败就延迟重试（不再降级本地小雅/系统语音）
            self.retryRemoteAfterDelay(remaining)
        }
    }

    /// 在线语音
    private func startRemote(_ text: String) -> Bool {
        guard !isStopped else { return false }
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
    /// 系统语音（已停用 —— 按要求彻底去掉机械音兜底）
    private func startSystem(_ text: String) {
        // 不再使用 AVSpeechSynthesizer 机械音
        // 如果到这里说明在线和本地 TTS 都不可用，由 retryRemoteAfterDelay 持续重试
        AppLog.tts("[TTS] system voice disabled (no mechanical fallback)")
    }

    /// 在线失败时降级
    private func fallbackToLocalOrSystem() {
        AppLog.tts("[TTS] online failed, falling back")
        RemoteTTS.shared.stop()
        let nsText = currentText as NSString
        guard nsText.length > currentOffset else { return }
        let remaining = nsText.substring(from: currentOffset)
        // 离线小雅已关闭，直接在线重试
        // 本地也失败：在线重试，不用系统机械音
        retryRemoteAfterDelay(remaining)
    }

    /// 在线 TTS 失败时的重试（不降级到系统机械音）
    /// 先等 1 秒，重新探测服务器，可用则用在线/本地重读剩余内容
    /// 每次停止/重新开始递增，作废停止前遗留的探测/重试
    private var retryGeneration = 0

    private func retryRemoteAfterDelay(_ remaining: String) {
        let generation = retryGeneration
        AppLog.tts("[TTS] remote failed, retry after 1s (no system fallback)")
        // 记录当前朗读进度，重试时从断点继续
        let offset = currentOffset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self, self.isActive, self.retryGeneration == generation else { return }
            RemoteTTS.shared.isAvailable { [weak self] reachable in
                guard let self = self, self.isActive, self.retryGeneration == generation else { return }
                if reachable {
                    let ns = self.currentText as NSString
                    let safe = min(max(0, offset), max(0, ns.length - 1))
                    let rest = ns.length > safe ? ns.substring(from: safe) : ""
                    if !rest.isEmpty, self.startRemote(rest) { return }
                }
                // 服务器仍不可达：试本地小雅
                let ns = self.currentText as NSString
                let safe = min(max(0, offset), max(0, ns.length - 1))
                let rest = ns.length > safe ? ns.substring(from: safe) : ""
                // 离线小雅已关闭
                // 都不行：再延迟重试（最多循环，直到恢复）
                AppLog.tts("[TTS] still unavailable, will retry again")
                self.retryRemoteAfterDelay(rest.isEmpty ? remaining : rest)
            }
        }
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
        retryGeneration += 1
        RemoteTTS.shared.stop()
        LocalTTS.shared.stop()
        localPlaying = false
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        onStateChanged?(false)
        isStopped = true
        currentEngine = .system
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
