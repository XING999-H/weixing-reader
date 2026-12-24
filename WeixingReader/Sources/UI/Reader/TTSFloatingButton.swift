import UIKit

/// 微信读书风格听书悬浮按钮（阅读页右下角）
///
///   ┌───────────┐
///   │    ⬤听    │   单个蓝色圆 + 白色「听」字，带柔和阴影
///   └───────────┘
///
/// 点击「听」直接播放；听书中再点一次退出听书。暂停与切换音色在听书面板操作。
final class TTSFloatingButton: UIView {

    /// 点击
    var onTap: (() -> Void)?
    /// 拖拽结束（松手）回调，坐标为相对父视图中心
    var onDragEnd: ((CGPoint) -> Void)?
    /// 拖拽中回调（坐标相对父视图中心）
    var onDrag: ((CGPoint) -> Void)?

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
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        tapButton.addGestureRecognizer(pan)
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
        label.text = "听"
        circle.backgroundColor = isSpeaking
            ? UIColor(hex: 0x215FCF)
            : UIColor(hex: 0x2B7FE8)
    }

    override var accessibilityLabel: String? {
        get { isSpeaking ? "退出听书" : "开始听书" }
        set { }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { .button }
        set { }
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        let t = g.translation(in: parent)
        switch g.state {
        case .began:
            // 轻触反馈，表示已拿起
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .changed:
            // 跟随手指移动：直接改 center，并用透明度提示拖拽中
            center = CGPoint(x: center.x + t.x, y: center.y + t.y)
            g.setTranslation(.zero, in: parent)
            alpha = 0.92
            onDrag?(center)
        case .ended, .cancelled:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onDragEnd?(center)
        default:
            break
        }
    }
    @objc private func handleTap() {
        onTap?()
    }
}