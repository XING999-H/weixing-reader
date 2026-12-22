import UIKit

// MARK: - 微信读书风格底部面板基类

/// 所有阅读设置面板的基类，提供：
/// - 顶部拖拽条
/// - 圆角上边
/// - 统一底部工具栏（目录/翻页/听书/自动/字体）
/// - 滑入滑出动画
class ReaderBottomPanel: UIView {

    /// 关闭
    var onClose: (() -> Void)?
    /// 底部工具栏点击：0=目录 1=翻页 2=听书 3=自动 4=字体
    var onToolTap: ((Int) -> Void)?

    /// 当前选中的工具索引（用于高亮）
    var activeToolIndex: Int = -1

    let dragIndicator = UIView()
    let contentContainer = UIView()
    let bottomBar = UIView()
    private var toolButtons: [ReaderToolButton] = []

    static let toolBarHeight: CGFloat = 52

    // MARK: - 下滑关闭

    private var dragStartY: CGFloat = 0

    @objc private func handleDragDown(_ g: UIPanGestureRecognizer) {
        let translation = g.translation(in: self).y
        switch g.state {
        case .began:
            dragStartY = transform.ty
        case .changed:
            let t = max(0, dragStartY + translation)
            transform = CGAffineTransform(translationX: 0, y: t)
            alpha = max(0.5, 1 - t / 400)
        case .ended, .cancelled:
            let shouldClose = translation > 60
            if shouldClose {
                onClose?()
            }
            UIView.animate(withDuration: 0.2) {
                self.transform = .identity
                self.alpha = 1
            }
        default:
            break
        }
    }

    @objc private func handleDragDownTap() {
        onClose?()
    }
    static let dragHeight: CGFloat = 22

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupBase()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupBase() {
        backgroundColor = UIColor(hex: 0xF2F2F5)
        layer.cornerRadius = 16
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

        // 拖拽条
        dragIndicator.backgroundColor = UIColor(hex: 0xD0D0D5)
        dragIndicator.layer.cornerRadius = 2.5
        addSubview(dragIndicator)

        // 内容区
        contentContainer.backgroundColor = .clear
        addSubview(contentContainer)

        // 底部工具栏
        bottomBar.backgroundColor = .clear
        addSubview(bottomBar)

        // 下滑关闭手势（拖拽条区域）
        let dragPan = UIPanGestureRecognizer(target: self, action: #selector(handleDragDown(_:)))
        dragIndicator.isUserInteractionEnabled = true
        dragIndicator.addGestureRecognizer(dragPan)
        let dragTap = UITapGestureRecognizer(target: self, action: #selector(handleDragDownTap))
        dragIndicator.addGestureRecognizer(dragTap)

        let tools: [(String, String, Selector)] = [
            ("list.bullet", "目录", #selector(handleToolCatalog)),
            ("circle.lefthalf.fill", "翻页", #selector(handleToolTurn)),
            ("headphones", "听书", #selector(handleToolTTS)),
            ("play.circle", "自动", #selector(handleToolAuto)),
            ("textformat.size", "字体", #selector(handleToolFont))
        ]
        for tool in tools {
            let button = ReaderToolButton(icon: tool.0, title: tool.1)
            button.tintColor = UIColor(hex: 0x8A8A8E)
            button.addTarget(self, action: tool.2, for: .touchUpInside)
            bottomBar.addSubview(button)
            toolButtons.append(button)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let safeBottom = safeAreaInsets.bottom

        dragIndicator.frame = CGRect(x: (width - 36) / 2, y: 8, width: 36, height: 5)

        let barH = Self.toolBarHeight + safeBottom
        bottomBar.frame = CGRect(x: 0, y: bounds.height - barH, width: width, height: barH)
        contentContainer.frame = CGRect(x: 0, y: Self.dragHeight,
                                        width: width,
                                        height: bounds.height - barH - Self.dragHeight)

        let toolWidth = width / CGFloat(max(toolButtons.count, 1))
        for (index, button) in toolButtons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * toolWidth, y: 2,
                                  width: toolWidth, height: Self.toolBarHeight - 4)
            button.isActive = (index == activeToolIndex)
        }
        layoutContent()
    }

    /// 子类重写：布局内容区
    func layoutContent() {}

    /// 面板总高度（子类可覆盖）
    class var preferredHeight: CGFloat { 320 }

    // MARK: - 工具动作

    @objc private func handleToolCatalog() { onToolTap?(0) }
    @objc private func handleToolTurn() { onToolTap?(1) }
    @objc private func handleToolTTS() { onToolTap?(2) }
    @objc private func handleToolAuto() { onToolTap?(3) }
    @objc private func handleToolFont() { onToolTap?(4) }
}

// MARK: - 通用组件

/// 分段控件（微信读书风格：灰底胶囊内滑动白块）
final class ReaderSegmentedControl: UIView {

    var onSelect: ((Int) -> Void)?
    private(set) var selectedIndex: Int = 0

    private let background = UIView()
    private let indicator = UIView()
    private var buttons: [UIButton] = []
    private let titles: [String]

    init(titles: [String]) {
        self.titles = titles
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        background.backgroundColor = UIColor(hex: 0xE8E8ED)
        background.layer.cornerRadius = 9
        addSubview(background)

        indicator.backgroundColor = .white
        indicator.layer.cornerRadius = 8
        indicator.layer.shadowColor = UIColor.black.withAlphaComponent(0.08).cgColor
        indicator.layer.shadowOpacity = 1
        indicator.layer.shadowRadius = 3
        indicator.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(indicator)

        for (i, title) in titles.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = Fonts.regular(14)
            b.tag = i
            b.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            addSubview(b)
            buttons.append(b)
        }
        updateColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        background.frame = bounds
        let w = bounds.width / CGFloat(max(titles.count, 1))
        for (i, b) in buttons.enumerated() {
            b.frame = CGRect(x: CGFloat(i) * w, y: 0, width: w, height: bounds.height)
        }
        let pad: CGFloat = 2
        indicator.frame = CGRect(x: CGFloat(selectedIndex) * w + pad,
                                 y: pad,
                                 width: w - pad * 2,
                                 height: bounds.height - pad * 2)
    }

    func setSelected(_ index: Int, animated: Bool = true) {
        guard index >= 0, index < titles.count else { return }
        selectedIndex = index
        updateColors()
        if animated {
            UIView.animate(withDuration: 0.2) { self.layoutIfNeeded() }
        }
    }

    private func updateColors() {
        for (i, b) in buttons.enumerated() {
            b.setTitleColor(i == selectedIndex ? UIColor(hex: 0x000000) : UIColor(hex: 0x8A8A8E), for: .normal)
            b.titleLabel?.font = i == selectedIndex ? Fonts.medium(14) : Fonts.regular(14)
        }
    }

    @objc private func handleTap(_ sender: UIButton) {
        setSelected(sender.tag)
        onSelect?(sender.tag)
    }
}

/// 阅读面板的通用胶囊按钮（如「仓耳今楷 04 >」）
final class ReaderChipButton: UIButton {

    init(title: String) {
        super.init(frame: .zero)
        setTitle(title, for: .normal)
        setTitleColor(UIColor(hex: 0x3A3A3C), for: .normal)
        titleLabel?.font = Fonts.regular(13)
        backgroundColor = UIColor(hex: 0xE8E8ED)
        layer.cornerRadius = 15
        contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// 微调滑块（细长条 + 白色圆点，微信读书样式）
final class ReaderThinSlider: UIView {

    var onValueChanged: ((Double) -> Void)?   // 0...1

    private(set) var value: Double = 0.5
    private let track = UIView()
    private let filled = UIView()
    private let thumb = UIView()
    private var panGesture: UIPanGestureRecognizer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        track.backgroundColor = UIColor(hex: 0xDCDCE0)
        track.layer.cornerRadius = 2
        addSubview(track)

        filled.backgroundColor = UIColor(hex: 0xDCDCE0)
        filled.layer.cornerRadius = 2
        addSubview(filled)

        thumb.backgroundColor = .white
        thumb.layer.cornerRadius = 13
        thumb.layer.shadowColor = UIColor.black.withAlphaComponent(0.15).cgColor
        thumb.layer.shadowOpacity = 1
        thumb.layer.shadowRadius = 4
        thumb.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(thumb)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        addGestureRecognizer(pan)
        panGesture = pan
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let trackH: CGFloat = 4
        let trackY = (bounds.height - trackH) / 2
        track.frame = CGRect(x: 0, y: trackY, width: bounds.width, height: trackH)
        let thumbSize: CGFloat = 26
        let x = CGFloat(value) * (bounds.width - thumbSize)
        thumb.frame = CGRect(x: x, y: (bounds.height - thumbSize) / 2, width: thumbSize, height: thumbSize)
        thumb.layer.cornerRadius = thumbSize / 2
        filled.frame = CGRect(x: 0, y: trackY, width: x + thumbSize / 2, height: trackH)
    }

    func setValue(_ v: Double, notify: Bool = false) {
        value = max(0, min(1, v))
        setNeedsLayout()
        if notify { onValueChanged?(value) }
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        let thumbSize: CGFloat = 26
        let usable = max(1, bounds.width - thumbSize)
        let v = Double((p.x - thumbSize / 2) / usable)
        setValue(v)
        if g.state == .ended { onValueChanged?(value) }
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        let thumbSize: CGFloat = 26
        let usable = max(1, bounds.width - thumbSize)
        setValue(Double((p.x - thumbSize / 2) / usable))
        onValueChanged?(value)
    }
}
// MARK: - UIButton 扩展

extension UIButton {
    /// 图标在上、文字在下（用于工具栏按钮）
    func centerVertically(padding: CGFloat) {
        guard let imageView = imageView, let titleLabel = titleLabel else { return }
        let imageSize = imageView.frame.size
        let titleSize = titleLabel.bounds.size
        let totalHeight = imageSize.height + titleSize.height + padding
        imageEdgeInsets = UIEdgeInsets(top: -(totalHeight - imageSize.height),
                                       left: 0,
                                       bottom: 0,
                                       right: -titleSize.width)
        titleEdgeInsets = UIEdgeInsets(top: 0,
                                       left: -imageSize.width,
                                       bottom: -(totalHeight - titleSize.height),
                                       right: 0)
        contentEdgeInsets = UIEdgeInsets(top: 0, left: 0, bottom: padding, right: 0)
    }
}
