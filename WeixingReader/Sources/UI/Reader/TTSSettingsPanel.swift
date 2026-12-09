import UIKit

/// 听书设置面板：语速 + 音色（对齐微信读书「听书」设置）
final class TTSSettingsPanel: UIViewController {

    var onChanged: ((ReaderSettings) -> Void)?

    private var settings: ReaderSettings
    private let sheet = UIView()
    private let titleLabel = UILabel.make(text: "听书设置", font: Fonts.semibold(17), color: Theme.textPrimary)
    private let closeButton = UIButton(type: .system)

    private let rateTitle = UILabel.make(text: "语速", font: Fonts.regular(14), color: Theme.textSecondary)
    private let rateValueLabel = UILabel.make(font: Fonts.medium(14), color: Theme.green, alignment: .right)
    private let rateSlider = UISlider()

    private let voiceTitle = UILabel.make(text: "音色", font: Fonts.regular(14), color: Theme.textSecondary)
    private let voiceStack = UIStackView()
    private var voiceButtons: [UIButton] = []
    /// 可选音色（本机中文语音）
    private var voices: [ChineseVoice] = []

    private static let rateSteps: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0]

    init(settings: ReaderSettings) {
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap(_:)))
        view.addGestureRecognizer(tap)

        sheet.backgroundColor = Theme.card
        sheet.layer.cornerRadius = 16
        sheet.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        view.addSubview(sheet)

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = Theme.textSecondary
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)

        rateSlider.minimumValue = 0
        rateSlider.maximumValue = Float(Self.rateSteps.count - 1)
        rateSlider.isContinuous = true
        rateSlider.minimumTrackTintColor = Theme.green
        if let idx = Self.rateSteps.firstIndex(where: { abs($0 - settings.speechRate) < 0.01 }) {
            rateSlider.value = Float(idx)
        } else {
            rateSlider.value = 2
        }
        rateSlider.addTarget(self, action: #selector(handleRateChanged), for: .valueChanged)

        voiceStack.axis = .vertical
        voiceStack.spacing = 10
        buildVoiceButtons()

        sheet.addSubviews(titleLabel, closeButton, rateTitle, rateValueLabel, rateSlider, voiceTitle, voiceStack)
        updateRateLabel()
    }

    private func buildVoiceButtons() {
        voices = TTSPlayer.availableChineseVoices()
        if voices.isEmpty {
            voices = [ChineseVoice(identifier: "", name: "系统中文语音", gender: "female", quality: "standard")]
        }
        var picks: [ChineseVoice] = []
        // 女声 / 男声各取前 2 个（优先高质量音色）
        let females = voices.filter { $0.gender == "female" }
        let males = voices.filter { $0.gender == "male" }
        picks.append(contentsOf: females.prefix(2))
        picks.append(contentsOf: males.prefix(2))
        if picks.isEmpty { picks = Array(voices.prefix(2)) }

        voiceButtons = picks.enumerated().map { index, voice in
            let button = UIButton(type: .system)
            let label = "\(voice.name)（\(voice.gender == "female" ? "女声" : "男声"))"
            button.setTitle(label, for: .normal)
            button.titleLabel?.font = Fonts.regular(14)
            button.tag = index
            button.layer.cornerRadius = 8
            button.layer.borderWidth = 0.5
            button.contentHorizontalAlignment = .left
            button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
            button.addTarget(self, action: #selector(handleVoiceTap(_:)), for: .touchUpInside)
            voiceStack.addArrangedSubview(button)
            button.heightAnchor.constraint(equalToConstant: 42).isActive = true
            return button
        }
        // 额外：默认开关（跟随偏好而不是具体音色）
        let autoButton = UIButton(type: .system)
        autoButton.setTitle("自动选择（推荐）", for: .normal)
        autoButton.titleLabel?.font = Fonts.regular(14)
        autoButton.tag = 999
        autoButton.layer.cornerRadius = 8
        autoButton.layer.borderWidth = 0.5
        autoButton.contentHorizontalAlignment = .left
        autoButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        autoButton.addTarget(self, action: #selector(handleVoiceTap(_:)), for: .touchUpInside)
        autoButton.heightAnchor.constraint(equalToConstant: 42).isActive = true
        voiceStack.insertArrangedSubview(autoButton, at: 0)
        voiceButtons.insert(autoButton, at: 0)
        refreshVoiceSelection()
    }

    private func refreshVoiceSelection() {
        for button in voiceButtons {
            button.layer.borderColor = Theme.divider.cgColor
            button.backgroundColor = .white
            button.setTitleColor(Theme.textPrimary, for: .normal)
        }
        let target = settings.speechVoice == "systemMale" ? "男声" : "女声"
        let isAuto = settings.speechVoice != "systemMale" && settings.speechVoice != "systemFemale"
        for button in voiceButtons {
            if isAuto && button.tag == 999 {
                button.layer.borderColor = Theme.green.cgColor
                button.backgroundColor = Theme.lightGreen
                button.setTitleColor(Theme.green, for: .normal)
            } else if !isAuto, button.tag != 999,
                      let title = button.title(for: .normal), title.contains(target) {
                button.layer.borderColor = Theme.green.cgColor
                button.backgroundColor = Theme.lightGreen
                button.setTitleColor(Theme.green, for: .normal)
                break
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let sheetHeight: CGFloat = 44 + 30 + 70 + 30 + CGFloat(voiceButtons.count) * 52 + 40
        sheet.frame = CGRect(x: 0, y: view.bounds.height - sheetHeight, width: width, height: sheetHeight)

        titleLabel.frame = CGRect(x: 20, y: 18, width: width - 80, height: 24)
        closeButton.frame = CGRect(x: width - 48, y: 12, width: 36, height: 36)

        rateTitle.frame = CGRect(x: 20, y: 60, width: 60, height: 20)
        rateValueLabel.frame = CGRect(x: width - 100, y: 60, width: 80, height: 20)
        rateSlider.frame = CGRect(x: 20, y: 84, width: width - 40, height: 32)

        voiceTitle.frame = CGRect(x: 20, y: 130, width: 60, height: 20)
        voiceStack.frame = CGRect(x: 20, y: 158, width: width - 40,
                                  height: CGFloat(voiceButtons.count) * 52)
    }

    private func updateRateLabel() {
        rateValueLabel.text = formatRate(settings.speechRate)
    }

    private func formatRate(_ rate: Float) -> String {
        if abs(rate - rate.rounded()) < 0.01 {
            return String(format: "%.1fx", rate)
        }
        return String(format: "%.2fx", rate).replacingOccurrences(of: "0x", with: "x")
    }

    private func handleBackgroundTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: view)
        if !sheet.frame.contains(point) {
            handleClose()
        }
    }

    @objc private func handleClose() {
        onChanged?(settings)
        dismiss(animated: true)
    }

    @objc private func handleRateChanged() {
        let idx = Int(rateSlider.value.rounded())
        let clamped = min(max(idx, 0), Self.rateSteps.count - 1)
        settings.speechRate = Self.rateSteps[clamped]
        updateRateLabel()
        onChanged?(settings)
    }

    @objc private func handleVoiceTap(_ sender: UIButton) {
        if sender.tag == 999 {
            settings.speechVoice = "auto"
        } else if let title = sender.title(for: .normal) {
            settings.speechVoice = title.contains("男声") ? "systemMale" : "systemFemale"
        }
        // 重新排布选中态
        for button in voiceButtons {
            button.layer.borderColor = Theme.divider.cgColor
            button.backgroundColor = .white
            button.setTitleColor(Theme.textPrimary, for: .normal)
        }
        sender.layer.borderColor = Theme.green.cgColor
        sender.backgroundColor = Theme.lightGreen
        sender.setTitleColor(Theme.green, for: .normal)
        onChanged?(settings)
    }
}