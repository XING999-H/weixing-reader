import UIKit

/// 微信读书风格听书全屏面板
///
/// 布局自上而下：
///   顶部栏：收起箭头 / 「AI 阅读」胶囊 / 更多
///   大封面
///   稿件标题（原文）+ 章节进度
///   功能行：定时关闭 / 音色 / 语速 / 已加入
///   进度条：±15 秒 + 当前时间 / 总时长
///   播放控制：原文 / 上一章 / 播放暂停 / 下一章 / 章节列表
final class TTSSettingsPanel: UIViewController {

    // MARK: - 回调

    var onChanged: ((ReaderSettings) -> Void)?
    var onClose: (() -> Void)?
    /// 显式关闭听书（停止朗读）
    var onStopListening: (() -> Void)?
    var onTogglePlay: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    var onSeek: ((Int) -> Void)?
    var onOpenChapters: (() -> Void)?
    /// 切换音色（需要重新朗读）
    var onVoiceChanged: ((String) -> Void)?
    /// 切换语速
    var onRateChanged: ((Float) -> Void)?

    // MARK: - 数据

    private var settings: ReaderSettings
    private let bookTitle: String
    private let coverImage: UIImage?
    private let chapterTitle: String
    private let chapterIndex: Int
    private let chapterCount: Int

    /// 当前播放进度（秒）
    var currentTime: TimeInterval = 0
    /// 总时长（秒）
    var totalTime: TimeInterval = 0
    /// 是否正在播放
    var isPlaying: Bool = true

    // MARK: - 视图

    private let topBar = UIView()
    private let closeButton = UIButton(type: .system)
    private let aiReadPill = UIView()
    private let moreButton = UIButton(type: .system)

    private let coverView = UIImageView()

    private let sectionLabel = UILabel.make(text: "原文", font: Fonts.regular(13), color: Theme.textTertiary, alignment: .center)
    private let chapterLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textTertiary, alignment: .center)

    private let timerButton = UIButton(type: .system)
    private let voiceButton = UIButton(type: .system)
    private let rateButton = UIButton(type: .system)
    private let collectButton = UIButton(type: .system)

    private let rewindButton = UIButton(type: .system)
    private let forwardButton = UIButton(type: .system)
    private let progressSlider = UISlider()
    private let progressLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textSecondary, alignment: .center)

    private let sourceButton = UIButton(type: .system)
    private let prevButton = UIButton(type: .system)
    private let playButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let chaptersButton = UIButton(type: .system)
    private let playCircle = UIView()

    init(settings: ReaderSettings,
         bookTitle: String,
         coverImage: UIImage?,
         chapterTitle: String,
         chapterIndex: Int,
         chapterCount: Int) {
        self.settings = settings
        self.bookTitle = bookTitle
        self.coverImage = coverImage
        self.chapterTitle = chapterTitle
        self.chapterIndex = chapterIndex
        self.chapterCount = chapterCount
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .coverVertical
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: 0xF5F5F7)
        buildUI()
        refreshAll()
    }

    // MARK: - 构建

    private func buildUI() {
        // ---- 顶部 ----
        view.addSubview(topBar)
        closeButton.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        closeButton.tintColor = Theme.textPrimary
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        topBar.addSubview(closeButton)

        aiReadPill.backgroundColor = .white
        aiReadPill.layer.cornerRadius = 18
        aiReadPill.isUserInteractionEnabled = false
        let aiLabel = UILabel.make(text: "AI 阅读", font: Fonts.medium(15), color: Theme.textPrimary, alignment: .center)
        aiLabel.frame = CGRect(x: 0, y: 0, width: 92, height: 36)
        aiReadPill.addSubview(aiLabel)
        topBar.addSubview(aiReadPill)

        moreButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        moreButton.tintColor = Theme.textPrimary
        moreButton.addTarget(self, action: #selector(handleMore), for: .touchUpInside)
        topBar.addSubview(moreButton)

        // ---- 封面 ----
        view.addSubview(coverView)
        coverView.contentMode = .scaleAspectFill
        coverView.clipsToBounds = true
        coverView.layer.cornerRadius = 4
        coverView.image = coverImage

        // ---- 标题 ----
        view.addSubview(sectionLabel)
        view.addSubview(chapterLabel)

        // ---- 功能行 ----
        setupFeatureButton(timerButton, icon: "clock", title: "定时关闭", sel: #selector(handleTimer))
        setupFeatureButton(voiceButton, icon: "waveform", title: voiceLabel(), sel: #selector(handleVoiceTap))
        setupFeatureButton(rateButton, icon: "speedometer", title: rateText(), sel: #selector(handleRateTap))
        setupFeatureButton(collectButton, icon: "text.bubble", title: styleText(), sel: #selector(handleStyleTap))
        [timerButton, voiceButton, rateButton, collectButton].forEach { view.addSubview($0) }

        // ---- 进度 ----
        rewindButton.setImage(UIImage(systemName: "gobackward.15"), for: .normal)
        rewindButton.tintColor = Theme.textSecondary
        rewindButton.addTarget(self, action: #selector(handleRewind), for: .touchUpInside)
        forwardButton.setImage(UIImage(systemName: "goforward.15"), for: .normal)
        forwardButton.tintColor = Theme.textSecondary
        forwardButton.addTarget(self, action: #selector(handleForward), for: .touchUpInside)
        progressSlider.minimumTrackTintColor = UIColor(hex: 0x2B7FE8)
        progressSlider.maximumTrackTintColor = UIColor(hex: 0xD8D8DC)
        progressSlider.isUserInteractionEnabled = false
        view.addSubview(rewindButton)
        view.addSubview(forwardButton)
        view.addSubview(progressSlider)
        view.addSubview(progressLabel)

        // ---- 播放控制 ----
        setupControlButton(sourceButton, icon: "book", title: "原文", sel: #selector(handleSource))
        setupControlButton(prevButton, icon: "backward.end.fill", title: "", sel: #selector(handlePrev))
        setupControlButton(nextButton, icon: "forward.end.fill", title: "", sel: #selector(handleNext))
        setupControlButton(chaptersButton, icon: "list.bullet", title: "\(chapterCount) 集", sel: #selector(handleChapters))
        [sourceButton, prevButton, nextButton, chaptersButton].forEach { view.addSubview($0) }

        playCircle.backgroundColor = UIColor(hex: 0x2B7FE8)
        playCircle.layer.cornerRadius = 34
        playCircle.isUserInteractionEnabled = false
        view.addSubview(playCircle)

        playButton.tintColor = .white
        playButton.addTarget(self, action: #selector(handleTogglePlay), for: .touchUpInside)
        view.addSubview(playButton)
    }

    private func setupFeatureButton(_ button: UIButton, icon: String, title: String, sel: Selector) {
        button.setImage(UIImage(systemName: icon), for: .normal)
        button.tintColor = Theme.textPrimary
        button.setTitle("\n" + title, for: .normal)
        button.setTitleColor(Theme.textPrimary, for: .normal)
        button.titleLabel?.font = Fonts.regular(12)
        button.titleLabel?.textAlignment = .center
        button.titleLabel?.numberOfLines = 2
        button.centerVertically(padding: 6)
        button.addTarget(self, action: sel, for: .touchUpInside)
    }

    private func setupControlButton(_ button: UIButton, icon: String, title: String, sel: Selector) {
        button.setImage(UIImage(systemName: icon), for: .normal)
        button.tintColor = Theme.textPrimary
        if !title.isEmpty {
            button.setTitle("\n" + title, for: .normal)
            button.setTitleColor(Theme.textPrimary, for: .normal)
            button.titleLabel?.font = Fonts.regular(12)
            button.titleLabel?.textAlignment = .center
            button.titleLabel?.numberOfLines = 2
            button.centerVertically(padding: 6)
        }
        button.addTarget(self, action: sel, for: .touchUpInside)
    }

    // MARK: - 布局

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width
        let safeTop = view.safeAreaInsets.top
        let safeBottom = view.safeAreaInsets.bottom

        topBar.frame = CGRect(x: 0, y: safeTop, width: w, height: 56)
        closeButton.frame = CGRect(x: 12, y: 8, width: 44, height: 44)
        aiReadPill.frame = CGRect(x: (w - 92) / 2, y: 10, width: 92, height: 36)
        moreButton.frame = CGRect(x: w - 56, y: 8, width: 44, height: 44)

        // 封面：留足上下空间
        let coverTop = topBar.frame.maxY + 6
        let maxCoverH = view.bounds.height * 0.30
        let coverH = min(w * 0.60, maxCoverH)
        let coverW = coverH * 0.68
        coverView.frame = CGRect(x: (w - coverW) / 2, y: coverTop, width: coverW, height: coverH)
        coverView.layer.shadowColor = UIColor.black.withAlphaComponent(0.16).cgColor
        coverView.layer.shadowOpacity = 1
        coverView.layer.shadowRadius = 12
        coverView.layer.shadowOffset = CGSize(width: 0, height: 5)

        sectionLabel.frame = CGRect(x: 20, y: coverView.frame.maxY + 16, width: w - 40, height: 20)
        chapterLabel.frame = CGRect(x: 20, y: sectionLabel.frame.maxY + 4, width: w - 40, height: 18)

        // 功能行
        let featureY = chapterLabel.frame.maxY + 16
        let featureW = w / 4
        let featureH: CGFloat = 52
        timerButton.frame = CGRect(x: 0, y: featureY, width: featureW, height: featureH)
        voiceButton.frame = CGRect(x: featureW, y: featureY, width: featureW, height: featureH)
        rateButton.frame = CGRect(x: featureW * 2, y: featureY, width: featureW, height: featureH)
        collectButton.frame = CGRect(x: featureW * 3, y: featureY, width: featureW, height: featureH)

        // 进度
        let progressY = featureY + featureH + 24
        rewindButton.frame = CGRect(x: 16, y: progressY - 10, width: 44, height: 44)
        forwardButton.frame = CGRect(x: w - 60, y: progressY - 10, width: 44, height: 44)
        progressSlider.frame = CGRect(x: 68, y: progressY, width: w - 136, height: 24)
        progressLabel.frame = CGRect(x: 20, y: progressSlider.frame.maxY + 4, width: w - 40, height: 18)

        // 播放控制
        let controlY = progressLabel.frame.maxY + 18
        let circleD: CGFloat = 68
        playCircle.frame = CGRect(x: (w - circleD) / 2, y: controlY, width: circleD, height: circleD)
        playButton.frame = CGRect(x: (w - 52) / 2, y: controlY + 8, width: 52, height: 52)

        let sideY = controlY + 12
        let centerX = w / 2
        let sideOffset: CGFloat = max(72, w / 5.4)
        prevButton.frame = CGRect(x: centerX - sideOffset - 26, y: sideY, width: 52, height: 44)
        nextButton.frame = CGRect(x: centerX + sideOffset - 26, y: sideY, width: 52, height: 44)
        sourceButton.frame = CGRect(x: 14, y: sideY, width: 56, height: 44)
        chaptersButton.frame = CGRect(x: w - 70, y: sideY, width: 56, height: 44)

        // 底部留白（安全区）
        _ = safeBottom
    }

    // MARK: - 刷新

    func refreshAll() {
        if chapterCount > 0 {
            chapterLabel.text = "\(chapterIndex + 1)/\(chapterCount) · \(chapterTitle)"
        } else {
            chapterLabel.text = chapterTitle
        }
        voiceButton.setTitle("\n" + voiceLabel(), for: .normal)
        rateButton.setTitle("\n" + rateText(), for: .normal)
        collectButton.setTitle("\n" + styleText(), for: .normal)
        chaptersButton.setTitle("\n\(chapterCount) 集", for: .normal)
        updatePlayIcon()
        updateProgress()
    }

    func updateProgress() {
        if totalTime > 0 {
            progressSlider.value = Float(min(1, max(0, currentTime / totalTime)))
        }
        progressLabel.text = "\(Self.formatTime(currentTime)) / \(Self.formatTime(totalTime))"
    }

    func updatePlayIcon() {
        let name = isPlaying ? "pause.fill" : "play.fill"
        playButton.setImage(UIImage(systemName: name), for: .normal)
    }

    private func voiceLabel() -> String {
        TTSPlayer.voiceDisplayName(for: settings.speechVoice) ?? "音色"
    }

    private func styleText() -> String {
        "风格·" + settings.speechStyle.displayName
    }

    @objc private func handleStyleTap() {
        let sheet = UIAlertController(title: "朗读风格", message: "影响音调起伏", preferredStyle: .actionSheet)
        for style in SpeechStyle.allCases {
            let action = UIAlertAction(title: style.displayName, style: .default) { [weak self] _ in
                guard let self = self else { return }
                self.settings.speechStyle = style
                self.collectButton.setTitle("\n" + self.styleText(), for: .normal)
                self.onChanged?(self.settings)
            }
            if settings.speechStyle == style {
                action.setValue(true, forKey: "checked")
            }
            sheet.addAction(action)
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = collectButton
            pop.sourceRect = collectButton.bounds
        }
        window?.rootViewController?.present(sheet, animated: true)
    }

    private func rateText() -> String {
        if abs(settings.speechRate - settings.speechRate.rounded()) < 0.01 {
            return String(format: "语速 %.1fx", settings.speechRate)
        }
        return String(format: "语速 %.2fx", settings.speechRate)
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "00:00" }
        let t = Int(seconds)
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: - 动作

    @objc private func handleClose() {
        onChanged?(settings)
        dismiss(animated: true) { [weak self] in
            self?.onClose?()
        }
    }

    @objc private func handleMore() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "关闭听书", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.dismiss(animated: true) {
                self.onStopListening?()
            }
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = moreButton
            pop.sourceRect = moreButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func handleTimer() {
        let sheet = UIAlertController(title: "定时关闭", message: nil, preferredStyle: .actionSheet)
        for m in [15, 30, 60, 90] {
            sheet.addAction(UIAlertAction(title: "\(m) 分钟", style: .default) { _ in
                TTSTimer.shared.start(minutes: m) { [weak self] in
                    self?.onTogglePlay?()
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "不开启", style: .cancel) { _ in
            TTSTimer.shared.cancel()
        })
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = timerButton
            pop.sourceRect = timerButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func handleVoiceTap() {
        let picker = TTSVoicePickerPanel(selected: settings.speechVoice)
        picker.onSelect = { [weak self] voiceID in
            guard let self = self else { return }
            guard voiceID != self.settings.speechVoice else { return }
            self.settings.speechVoice = voiceID
            self.voiceButton.setTitle("\n" + self.voiceLabel(), for: .normal)
            // 触发重新朗读（关键：切换音色后必须重启播放）
            self.onVoiceChanged?(voiceID)
            self.isPlaying = true
            self.updatePlayIcon()
        }
        picker.modalPresentationStyle = .pageSheet
        present(picker, animated: true)
    }

    @objc private func handleRateTap() {
        let sheet = UIAlertController(title: "语速", message: nil, preferredStyle: .actionSheet)
        for rate in [Float(0.5), 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0] {
            let title = abs(rate - rate.rounded()) < 0.01
                ? String(format: "%.1fx", rate)
                : String(format: "%.2fx", rate)
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                guard let self = self else { return }
                self.settings.speechRate = rate
                self.rateButton.setTitle("\n" + self.rateText(), for: .normal)
                self.onRateChanged?(rate)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = rateButton
            pop.sourceRect = rateButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func handleCollect() {
        let sheet = UIAlertController(title: "已加入书架", message: nil, preferredStyle: .alert)
        sheet.addAction(UIAlertAction(title: "好", style: .default))
        present(sheet, animated: true)
    }

    @objc private func handleRewind() { onSeek?(-15) }
    @objc private func handleForward() { onSeek?(15) }

    @objc private func handleTogglePlay() {
        onTogglePlay?()
    }

    @objc private func handlePrev() { onPrevious?() }
    @objc private func handleNext() { onNext?() }

    @objc private func handleSource() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "回到原文（继续朗读）", style: .default) { [weak self] _ in
            guard let self = self else { return }
            // 只收起面板，朗读继续
            self.dismiss(animated: true) {
                self.onClose?()
            }
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sourceButton
            pop.sourceRect = sourceButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func handleChapters() {
        dismiss(animated: true) { [weak self] in
            self?.onOpenChapters?()
        }
    }
}

/// 定时关闭器
final class TTSTimer {
    static let shared = TTSTimer()
    private var timer: Timer?
    private var fire: (() -> Void)?

    func start(minutes: Int, fire: @escaping () -> Void) {
        cancel()
        self.fire = fire
        timer = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: false) { [weak self] _ in
            DispatchQueue.main.async { self?.fire?() }
        }
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        fire = nil
    }
}
