import UIKit

/// 听书设置面板：语速 + 音色
///
/// 音色为微信读书风格的 4 个在线神经网络语音（AI女声/男生 2025A/B）。
/// 断网时自动回退到内置离线模型（小雅/超文）或系统语音。
final class TTSSettingsPanel: UIViewController {

    var onChanged: ((ReaderSettings) -> Void)?
    /// 当前听书控制器（用于读取音源状态）
    var tts: TTSPlayer?

    private var settings: ReaderSettings
    private let sheet = UIView()
    private let titleLabel = UILabel.make(text: "听书设置", font: Fonts.semibold(17), color: Theme.textPrimary)
    private let closeButton = UIButton(type: .system)

    private let engineLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textTertiary, alignment: .right)
    private let rateTitle = UILabel.make(text: "语速", font: Fonts.regular(14), color: Theme.textSecondary)
    private let rateValueLabel = UILabel.make(font: Fonts.medium(14), color: Theme.green, alignment: .right)
    private let rateSlider = UISlider()

    private let voiceTitle = UILabel.make(text: "音色", font: Fonts.regular(14), color: Theme.textSecondary)
    private let voiceStack = UIStackView()
    private var voiceButtons: [UIButton] = []
    private var voices: [(id: String, name: String)] = []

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

        sheet.addSubviews(titleLabel, closeButton, engineLabel, rateTitle, rateValueLabel, rateSlider, voiceTitle, voiceStack)
        updateRateLabel()
        refreshEngineLabel()
        // 引擎变化时实时更新
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshEngineLabel),
            name: NSNotification.Name("WeixingTTSEngineChanged"), object: nil
        )
    }

    // MARK: - 音色

    private func buildVoiceButtons() {
        // 微信读书风格 4 个在线音色
        voices = TTSPlayer.onlineVoices.map { (id: $0.id, name: $0.name) }

        for (index, voice) in voices.enumerated() {
            let button = UIButton(type: .system)
            button.setTitle(voice.name, for: .normal)
            button.titleLabel?.font = Fonts.regular(15)
            button.tag = index
            button.layer.cornerRadius = 10
            button.layer.borderWidth = 0.5
            button.contentHorizontalAlignment = .left
            button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 54)
            button.addTarget(self, action: #selector(handleVoiceTap(_:)), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 46).isActive = true

            // 右侧音源标记
            let badge = UILabel.make(font: Fonts.regular(11), color: Theme.textTertiary, alignment: .right)
            badge.text = "在线"
            badge.tag = 1000
            button.addSubview(badge)
            badge.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                badge.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -14),
                badge.centerYAnchor.constraint(equalTo: button.centerYAnchor)
            ])

            voiceStack.addArrangedSubview(button)
            voiceButtons.append(button)
        }
        refreshVoiceSelection()
    }

    private func refreshVoiceSelection() {
        for (index, button) in voiceButtons.enumerated() {
            guard index < voices.count else { continue }
            let selected = voices[index].id == settings.speechVoice
            button.layer.borderColor = (selected ? Theme.green : Theme.divider).cgColor
            button.layer.borderWidth = selected ? 1.5 : 0.5
            button.backgroundColor = selected ? Theme.lightGreen : UIColor(hex: 0xFAFAFA)
            button.setTitleColor(selected ? Theme.green : Theme.textPrimary, for: .normal)
            if let badge = button.viewWithTag(1000) as? UILabel {
                badge.textColor = selected ? Theme.green.withAlphaComponent(0.7) : Theme.textTertiary
            }
        }
    }

    // MARK: - 布局

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let safeBottom = view.safeAreaInsets.bottom
        let voiceAreaHeight = CGFloat(voiceButtons.count) * 56
        let sheetHeight = 158 + voiceAreaHeight + safeBottom + 20
        sheet.frame = CGRect(x: 0, y: view.bounds.height - sheetHeight, width: width, height: sheetHeight)

        titleLabel.frame = CGRect(x: 20, y: 18, width: width - 160, height: 24)
        engineLabel.frame = CGRect(x: width - 200, y: 20, width: 145, height: 20)
        closeButton.frame = CGRect(x: width - 48, y: 12, width: 36, height: 36)

        rateTitle.frame = CGRect(x: 20, y: 60, width: 60, height: 20)
        rateValueLabel.frame = CGRect(x: width - 100, y: 60, width: 80, height: 20)
        rateSlider.frame = CGRect(x: 20, y: 84, width: width - 40, height: 32)

        voiceTitle.frame = CGRect(x: 20, y: 130, width: 60, height: 20)
        voiceStack.frame = CGRect(x: 20, y: 158, width: width - 40, height: voiceAreaHeight)
    }

    // MARK: - 动作

    @objc private func refreshEngineLabel() {
        guard let tts = tts else {
            engineLabel.text = ""
            return
        }
        switch tts.currentEngine {
        case .remote:
            engineLabel.text = "在线语音"
            engineLabel.textColor = Theme.green
        case .local:
            engineLabel.text = "离线模型"
            engineLabel.textColor = UIColor(hex: 0xE6A23C)
        case .system:
            engineLabel.text = "⚠️ 系统语音"
            engineLabel.textColor = UIColor(hex: 0xF56C6C)
        }
    }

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
        guard sender.tag >= 0, sender.tag < voices.count else { return }
        settings.speechVoice = voices[sender.tag].id
        refreshVoiceSelection()
        onChanged?(settings)
    }
}