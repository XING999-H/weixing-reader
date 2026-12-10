import UIKit

/// 微信读书风格听书悬浮按钮（阅读页右下角）
///
///   ┌─────────────────┐
///   │  ⬤Ai    ⬤听    │   灰色「Ai」圆 + 蓝色「听」圆，带阴影
///   └─────────────────┘
///
/// 点击「听」进入听书全屏面板；点击「Ai」直接以默认音色开始朗读。
final class TTSFloatingButton: UIView {

    /// 点击「听」
    var onTapListen: (() -> Void)?
    /// 点击「Ai」
    var onTapAI: (() -> Void)?

    private let aiCircle = UIView()
    private let aiLabel = UILabel()
    private let listenCircle = UIView()
    private let listenButton = UIButton(type: .system)
    private let listenLabel = UILabel()

    /// 是否正在朗读（控制蓝圆显示暂停图标）
    var isSpeaking: Bool = false {
        didSet { updateListenIcon() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        backgroundColor = .clear

        // 「Ai」灰圆
        aiCircle.backgroundColor = UIColor(hex: 0x8A8A8E, alpha: 0.92)
        aiCircle.layer.cornerRadius = 21
        aiCircle.isUserInteractionEnabled = false
        aiLabel.text = "Ai"
        aiLabel.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        aiLabel.textColor = .white
        aiLabel.textAlignment = .center
        aiCircle.addSubview(aiLabel)
        addSubview(aiCircle)

        // 「听」蓝圆
        listenCircle.backgroundColor = UIColor(hex: 0x2B7FE8)
        listenCircle.layer.cornerRadius = 21
        listenCircle.isUserInteractionEnabled = false
        listenLabel.text = "听"
        listenLabel.font = UIFont.systemFont(ofSize: 17, weight: .medium)
        listenLabel.textColor = .white
        listenLabel.textAlignment = .center
        listenCircle.addSubview(listenLabel)
        addSubview(listenCircle)

        // 点击热区（覆盖整个组件）
        listenButton.backgroundColor = .clear
        listenButton.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        addSubview(listenButton)

        // 阴影
        layer.shadowColor = UIColor.black.withAlphaComponent(0.15).cgColor
        layer.shadowOpacity = 1
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let d: CGFloat = 42
        aiCircle.frame = CGRect(x: 0, y: (bounds.height - d) / 2, width: d, height: d)
        aiLabel.frame = aiCircle.bounds
        listenCircle.frame = CGRect(x: d + 4, y: (bounds.height - d) / 2, width: d, height: d)
        listenLabel.frame = listenCircle.bounds
        listenButton.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).cgPath
    }

    private func updateListenIcon() {
        listenLabel.text = isSpeaking ? "⏸" : "听"
    }

    /// 点击哪里：左半边点 Ai，右半边点 听
    @objc private func handleTap() {
        // 由外部决定行为；默认点任意位置都进入听书
        onTapListen?()
    }

    /// 精确区分点击位置
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        let mid = bounds.width / 2
        if point.x < mid {
            onTapAI?()
        } else {
            onTapListen?()
        }
    }
}