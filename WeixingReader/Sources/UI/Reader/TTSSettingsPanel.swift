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
    /// 按钮 tag → 音色偏好值（auto / systemFemale / systemMale）
    private var buttonPreferences: [Int: String] = [:]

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
        if let index = Self.rateSteps.firstIndex(where: { abs($0 - settings.speechRate) < 0.01 }) {
            rateSlider.value = Float(index)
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

    // MARK: - 音色

    private func buildVoiceButtons() {
        let voices = TTSPlayer.availableChineseVoices()
        var picks: [ChineseVoice] = []
        if voices.isEmpty {
            picks = [ChineseVoice(identifier: "", name: "系统中文语音", gender: "female", quality: "standard")]
        } else {
            // 女声 / 男声各取前 2 个（优先高质量音色）
            picks.append(contentsOf: voices.filter { $0.gender == "female" }.prefix(2))
            picks.append(contentsOf: voices.filter { $0.gender == "male" }.prefix(2))
            if picks.isEmpty { picks = Array(voices.prefix(2)) }
        }

        buttonPreferences.removeAll()
        voiceButtons.removeAll()

        for (index, voice) in picks.enumerated() {
            let button = makeVoiceButton(title: "\(voice.name)（\(voice.gender == "female" ? "女声" : "男声")）",
                                         tag: index)
            buttonPreferences[index] = voice.gender == "female" ? "systemFemale" : "systemMale"
            voiceStack.addArrangedSubview(button)
            voiceButtons.append(button)
        }

        let autoButton = makeVoiceButton(title: "自动选择（推荐）", tag: 999)
        buttonPreferences[999] = "auto"
        voiceStack.insertArrangedSubview(autoButton, at: 0)
        voiceButtons.insert(autoButton, at: 0)

        refreshVoiceSelection()
    }

    private func makeVoiceButton(title: String, tag: Int) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = Fonts.regular(14)
        button.tag = tag
        button.layer.cornerRadius = 8
        button.layer.borderWidth = 0.5
        button.contentHorizontalAlignment = .left
        button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        button.addTarget(self, action: #selector(handleVoiceTap(_:)), for: .touchUpInside)
        button.heightAnchor.constraint(equalToConstant: 42).isActive = true
        return button
    }

    private func refreshVoiceSelection() {
        let current = settings.speechVoice
        var highlighted = false
        for button in voiceButtons {
            let preference = buttonPreferences[button.tag] ?? "auto"
            var selected = (preference == current)
            if selected && preference != "auto" && highlighted {
                selected = false
            }
            if selected && preference != "auto" {
                highlighted = true
            }
            button.layer.borderColor = (selected ? Theme.green : Theme.divider).cgColor
            button.backgroundColor = selected ? Theme.lightGreen : .white
            button.setTitleColor(selected ? Theme.green : Theme.textPrimary, for: .normal)
        }
        // 偏好值没有对应按钮时（例如旧数据），默认高亮「自动选择」
        if !highlighted, let auto = voiceButtons.first(where: { $0.tag == 999 }) {
            auto.layer.borderColor = Theme.green.cgColor
            auto.backgroundColor = Theme.lightGreen
            auto.setTitleColor(Theme.green, for: .normal)
        }
    }

    // MARK: - 布局

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let safeBottom = view.safeAreaInsets.bottom
        let voiceAreaHeight = CGFloat(voiceButtons.count) * 52
        let sheetHeight = 158 + voiceAreaHeight + safeBottom + 20
        sheet.frame = CGRect(x: 0, y: view.bounds.height - sheetHeight, width: width, height: sheetHeight)

        titleLabel.frame = CGRect(x: 20, y: 18, width: width - 80, height: 24)
        closeButton.frame = CGRect(x: width - 48, y: 12, width: 36, height: 36)

        rateTitle.frame = CGRect(x: 20, y: 60, width: 60, height: 20)
        rateValueLabel.frame = CGRect(x: width - 100, y: 60, width: 80, height: 20)
        rateSlider.frame = CGRect(x: 20, y: 84, width: width - 40, height: 32)

        voiceTitle.frame = CGRect(x: 20, y: 130, width: 60, height: 20)
        voiceStack.frame = CGRect(x: 20, y: 158, width: width - 40, height: voiceAreaHeight)
    }

    // MARK: - 动作

    private func updateRateLabel() {
        rateValueLabel.text = Self.formatRate(settings.speechRate)
    }

    static func formatRate(_ rate: Float) -> String {
        if abs(rate - rate.rounded()) < 0.01 {
            return String(format: "%.1fx", rate)
        }
        return String(format: "%.2fx", rate)
    }

    @objc private func handleBackgroundTap(_ gesture: UITapGestureRecognizer) {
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
        let index = Int(rateSlider.value.rounded())
        let clamped = min(max(index, 0), Self.rateSteps.count - 1)
        settings.speechRate = Self.rateSteps[clamped]
        updateRateLabel()
        onChanged?(settings)
    }

    @objc private func handleVoiceTap(_ sender: UIButton) {
        settings.speechVoice = buttonPreferences[sender.tag] ?? "auto"
        refreshVoiceSelection()
        onChanged?(settings)
    }
}