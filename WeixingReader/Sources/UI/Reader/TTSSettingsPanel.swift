import UIKit

/// 微信读书风格听书全屏面板
///
/// 布局自上而下：
///   顶部栏：收起箭头 / 「AI 阅读」胶囊 / 分享 / 更多
///   大封面
///   稿件标题（原文）
///   功能行：定时关闭 / 音色 / 语速 / 已加入
///   进度条：±15 秒 + 当前时间 / 总时长
///   播放控制：原文 / 上一章 / 播放暂停 / 下一章 / 章节列表
final class TTSSettingsPanel: UIViewController {

    /// 设置变更回调
    var onChanged: ((ReaderSettings) -> Void)?
    /// 关闭回调
    var onClose: (() -> Void)?
    /// 播放/暂停
    var onTogglePlay: (() -> Void)?
    /// 上一章 / 下一章
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    /// 快退 / 快进 15 秒
    var onSeek: ((Int) -> Void)?
    /// 打开章节目录
    var onOpenChapters: (() -> Void)?

    private var settings: ReaderSettings
    private let bookTitle: String
    private let coverImage: UIImage?
    private let chapterTitle: String
    private let chapterIndex: Int
    private let chapterCount: Int

    // 顶部
    private let topBar = UIView()
    private let closeButton = UIButton(type: .system)
    private let aiReadPill = UIView()
    private let moreButton = UIButton(type: .system)

    // 封面
    private let coverView = UIImageView()
    private let coverPlaceholder = UILabel()

    // 标题
    private let sectionLabel = UILabel.make(text: "原文", font: Fonts.regular(13), color: Theme.textTertiary, alignment: .center)
    private let chapterLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textTertiary, alignment: .center)

    // 功能行
    private let timerButton = UIButton(type: .system)
    private let voiceButton = UIButton(type: .system)
    private let rateButton = UIButton(type: .system)
    private let collectButton = UIButton(type: .system)

    // 进度
    private let rewindButton = UIButton(type: .system)
    private let forwardButton = UIButton(type: .system)
    private let progressSlider = UISlider()
    private let progressLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textSecondary)

    // 播放控制
    private let sourceButton = UIButton(type: .system)
    private let prevButton = UIButton(type: .system)
    private let playButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let chaptersButton = UIButton(type: .system)

    private var playButtonBackground: UIView?

    /// 当前播放进度（秒）
    var currentTime: TimeInterval = 0
    /// 总时长（秒）
    var totalTime: TimeInterval = 0
    /// 是否正在播放
    var isPlaying: Bool = true

    private static let rateSteps: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0]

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

    // MARK: - UI 构建

    private func buildUI() {
        // 顶部
        view.addSubview(topBar)
        closeButton.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        closeButton.tintColor = Theme.textPrimary
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        topBar.addSubview(closeButton)

        aiReadPill.backgroundColor = .white
        aiReadPill.layer.cornerRadius = 18
        aiReadPill.layer.shadowColor = UIColor.black.withAlphaComponent(0.06).cgColor
        aiReadPill.layer.shadowOpacity = 1
        aiReadPill.layer.shadowRadius = 6
        aiReadPill.layer.shadowOffset = CGSize(width: 0, height: 2)
        let aiLabel = UILabel.make(text: "AI 阅读", font: Fonts.medium(15), color: Theme.textPrimary, alignment: .center)
        aiReadPill.addSubview(aiLabel)
        aiLabel.frame = CGRect(x: 0, y: 0, width: 92, height: 36)
        topBar.addSubview(aiReadPill)

        moreButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        moreButton.tintColor = Theme.textPrimary
        topBar.addSubview(moreButton)

        // 封面
        view.addSubview(coverView)
        coverView.contentMode = .scaleAspectFit
        coverView.layer.cornerRadius = 3
        coverView.layer.shadowColor = UIColor.black.withAlphaComponent(0.18).cgColor
        coverView.layer.shadowOpacity = 1
        coverView.layer.shadowRadius = 14
        coverView.layer.shadowOffset = CGSize(width: 0, height: 6)
        coverView.image = coverImage

        // 标题
        view.addSubview(sectionLabel)
        view.addSubview(chapterLabel)

        // 功能行
        configureFeatureButton(timerButton, icon: "timer", title: "定时关闭", action: #selector(handleTimer))
        configureFeatureButton(voiceButton, icon: "waveform", title: voiceLabel(), action: #selector(handleVoiceTap))
        configureFeatureButton(rateButton, icon: "speedometer", title: rateText(), action: #selector(handleRateTap))
        configureFeatureButton(collectButton, icon: "bookmark", title: "已加入", action: #selector(handleCollect))
        [timerButton, voiceButton, rateButton, collectButton].forEach { view.addSubview($0) }

        // 进度
        rewindButton.setImage(UIImage(systemName: "gobackward.15"), for: .normal)
        rewindButton.tintColor = Theme.textSecondary
        rewindButton.addTarget(self, action: #selector(handleRewind), for: .touchUpInside)
        forwardButton.setImage(UIImage(systemName: "goforward.15"), for: .normal)
        forwardButton.tintColor = Theme.textSecondary
        forwardButton.addTarget(self, action: #selector(handleForward), for: .touchUpInside)
        progressSlider.minimumTrackTintColor = UIColor(hex: 0x2B7FE8)
        progressSlider.maximumTrackTintColor = UIColor(hex: 0xD8D8DC)
        progressSlider.setThumbImage(UIImage(), for: .normal)
        view.addSubview(rewindButton)
        view.addSubview(forwardButton)
        view.addSubview(progressSlider)
        view.addSubview(progressLabel)

        // 播放控制
        configureControlButton(sourceButton, icon: "book", title: "原文", action: #selector(handleSource))
        configureControlButton(prevButton, icon: "backward.end.fill", title: "", action: #selector(handlePrev))
        configureControlButton(nextButton, icon: "forward.end.fill", title: "", action: #selector(handleNext))
        configureControlButton(chaptersButton, icon: "list.bullet", title: "\(chapterCount) 集", action: #selector(handleChapters))
        [sourceButton, prevButton, nextButton, chaptersButton].forEach { view.addSubview($0) }

        // 播放按钮（大圆形）
        let circle = UIView()
        circle.backgroundColor = UIColor(hex: 0x2B7FE8)
        circle.layer.cornerRadius = 34
        playButton.addTarget(self, action: #selector(handleTogglePlay), for: .touchUpInside)
        playButton.tintColor = .white
        view.addSubview(circle)
        view.addSubview(playButton)
        playButtonBackground = circle
    }

    private func configureFeatureButton(_ button: UIButton, icon: String, title: String, action: Selector) {
        button.setImage(UIImage(systemName: icon), for: .normal)
        button.tintColor = Theme.textPrimary
        button.setTitle("\n" + title, for: .normal)
        button.setTitleColor(Theme.textPrimary, for: .normal)
        button.titleLabel?.font = Fonts.regular(12)
        button.titleLabel?.textAlignment = .center
        button.titleLabel?.numberOfLines = 2
        button.centerVertically(padding: 6)
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func configureControlButton(_ button: UIButton, icon: String, title: String, action: Selector) {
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
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    // MARK: - 布局

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width
        let safeTop = view.safeAreaInsets.top
        let safeBottom = view.safeAreaInsets.bottom

        topBar.frame = CGRect(x: 0, y: safeTop, width: w, height: 56)
        closeButton.frame = CGRect(x: 12, y: 10, width: 40, height: 40)
        aiReadPill.frame = CGRect(x: (w - 92) / 2, y: 10, width: 92, height: 36)
        moreButton.frame = CGRect(x: w - 52, y: 10, width: 40, height: 40)

        let coverTop = topBar.frame.maxY + 8
        let coverH = min(w * 0.62, 290)
        let coverW = coverH * 0.68
        coverView.frame = CGRect(x: (w - coverW) / 2, y: coverTop, width: coverW, height: coverH)

        sectionLabel.frame = CGRect(x: 20, y: coverView.frame.maxY + 18, width: w - 40, height: 20)
        chapterLabel.frame = CGRect(x: 20, y: sectionLabel.frame.maxY + 4, width: w - 40, height: 18)

        // 功能行
        let featureY = chapterLabel.frame.maxY + 18
        let featureW = w / 4
        let featureH: CGFloat = 54
        timerButton.frame = CGRect(x: 0, y: featureY, width: featureW, height: featureH)
        voiceButton.frame = CGRect(x: featureW, y: featureY, width: featureW, height: featureH)
        rateButton.frame = CGRect(x: featureW * 2, y: featureY, width: featureW, height: featureH)
        collectButton.frame = CGRect(x: featureW * 3, y: featureY, width: featureW, height: featureH)

        // 进度
        let progressY = featureY + featureH + 26
        rewindButton.frame = CGRect(x: 16, y: progressY - 12, width: 40, height: 40)
        forwardButton.frame = CGRect(x: w - 56, y: progressY - 12, width: 40, height: 40)
        progressSlider.frame = CGRect(x: 64, y: progressY, width: w - 128, height: 24)
        progressLabel.frame = CGRect(x: 20, y: progressSlider.frame.maxY + 6, width: w - 40, height: 18)

        // 播放控制
        let controlY = progressLabel.frame.maxY + 22
        let bigSide: CGFloat = 34
        let centerX = w / 2
        playButtonBackground?.frame = CGRect(x: centerX - bigSide, y: controlY - 6, width: bigSide * 2, height: bigSide * 2)
        playButton?.frame = CGRect(x: centerX - 24, y: controlY + 4, width: 48, height: 48)
        let gap = max(58, w / 6.2)
        prevButton.frame = CGRect(x: centerX - gap - 30, y: controlY + 12, width: 60, height: 44)
        nextButton.frame = CGRect(x: centerX + gap - 30, y: controlY + 12, width: 60, height: 44)
        sourceButton.frame = CGRect(x: 12, y: controlY + 14, width: 54, height: 44)
        chaptersButton.frame = CGRect(x: w - 66, y: controlY + 14, width: 54, height: 44)
    }

    // MARK: - 刷新

    func refreshAll() {
        chapterLabel.text = chapterCount > 0 ? "\(chapterIndex + 1)/\(chapterCount) · \(chapterTitle)" : chapterTitle
        voiceButton.setTitle("\n" + voiceLabel(), for: .normal)
        rateButton.setTitle("\n" + rateText(), for: .normal)
        chaptersButton.setTitle("\n\(chapterCount) 集", for: .normal)
        updatePlayIcon()
        updateProgress()
    }

    func updateProgress() {
        if totalTime > 0 {
            progressSlider.value = Float(min(1, currentTime / totalTime))
        }
        progressLabel.text = "\(Self.formatTime(currentTime)) / \(Self.formatTime(totalTime))"
        progressLabel.textAlignment = .center
    }

    func updatePlayIcon() {
        let name = isPlaying ? "pause.fill" : "play.fill"
        playButton.setImage(UIImage(systemName: name), for: .normal)
    }

    private func voiceLabel() -> String {
        if let name = TTSPlayer.voiceDisplayName(for: settings.speechVoice) {
            return name
        }
        return "音色"
    }

    private func rateText() -> String {
        if abs(settings.speechRate - settings.speechRate.rounded()) < 0.01 {
            return String(format: "语速 %.1fx", settings.speechRate)
        }
        return String(format: "语速 %.2fx", settings.speechRate)
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let m = total / 60
        let s = total % 60
        if m >= 60 {
            return String(format: "%d:%02d:%02d", m / 60, m % 60, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: - 动作

    @objc private func handleClose() {
        onChanged?(settings)
        onClose?()
        dismiss(animated: true)
    }

    @objc private func handleTimer() {
        let sheet = UIAlertController(title: "定时关闭", message: nil, preferredStyle: .actionSheet)
        for minutes in [15, 30, 60, 90] {
            sheet.addAction(UIAlertAction(title: "\(minutes) 分钟", style: .default))
        }
        sheet.addAction(UIAlertAction(title: "不开启", style: .cancel))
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
            self.settings.speechVoice = voiceID
            self.voiceButton.setTitle("\n" + self.voiceLabel(), for: .normal)
            self.onChanged?(self.settings)
        }
        picker.modalPresentationStyle = .pageSheet
        present(picker, animated: true)
    }

    @objc private func handleRateTap() {
        let sheet = UIAlertController(title: "语速", message: nil, preferredStyle: .actionSheet)
        for idx in Self.rateSteps.indices {
            let rate = Self.rateSteps[idx]
            let title = abs(rate - rate.rounded()) < 0.01
                ? String(format: "%.1fx", rate)
                : String(format: "%.2fx", rate)
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                guard let self = self else { return }
                self.settings.speechRate = rate
                self.rateButton.setTitle("\n" + self.rateText(), for: .normal)
                self.onChanged?(self.settings)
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
        onChanged?(settings)
    }

    @objc private func handleRewind() { onSeek?(-15) }
    @objc private func handleForward() { onSeek?(15) }
    @objc private func handleTogglePlay() { onTogglePlay?() }
    @objc private func handlePrev() { onPrevious?() }
    @objc private func handleNext() { onNext?() }
    @objc private func handleSource() { }
    @objc private func handleChapters() {
        dismiss(animated: true) { [weak self] in
            self?.onOpenChapters?()
        }
    }
}