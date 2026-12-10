import UIKit

/// 微信读书风格听书悬浮按钮（阅读页右下角）
///
///   ┌───────────┐
///   │    ⬤听    │   单个蓝色圆 + 白色「听」字，带柔和阴影
///   └───────────┘
///
/// 点击进入听书全屏面板；朗读中图标变为暂停符号。
final class TTSFloatingButton: UIView {

    /// 点击
    var onTap: (() -> Void)?

    private let circle = UIView()
    private let label = UILabel()
    private let tapButton = UIButton(type: .custom)

    /// 是否正在朗读（控制图标）
    var isSpeaking: Bool = false {
        didSet { updateIcon() }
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

        // 蓝色圆底
        circle.backgroundColor = UIColor(hex: 0x2B7FE8)
        circle.layer.cornerRadius = 24
        circle.isUserInteractionEnabled = false
        addSubview(circle)

        // 「听」字
        label.text = "听"
        label.font = UIFont.systemFont(ofSize: 19, weight: .medium)
        label.textColor = .white
        label.textAlignment = .center
        label.isUserInteractionEnabled = false
        circle.addSubview(label)

        // 点击热区
        tapButton.backgroundColor = .clear
        tapButton.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        addSubview(tapButton)

        // 阴影
        layer.shadowColor = UIColor.black.withAlphaComponent(0.18).cgColor
        layer.shadowOpacity = 1
        layer.shadowRadius = 9
        layer.shadowOffset = CGSize(width: 0, height: 3)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let d: CGFloat = 48
        circle.frame = CGRect(x: (bounds.width - d) / 2,
                              y: (bounds.height - d) / 2,
                              width: d, height: d)
        circle.layer.cornerRadius = d / 2
        label.frame = circle.bounds
        tapButton.frame = bounds
        layer.shadowPath = UIBezierPath(ovalIn: circle.frame).cgPath
    }

    private func updateIcon() {
        label.text = isSpeaking ? "⏸" : "听"
        circle.backgroundColor = isSpeaking
            ? UIColor(hex: 0x2B7FE8, alpha: 0.92)
            : UIColor(hex: 0x2B7FE8)
    }

    @objc private func handleTap() {
        onTap?()
    }
}