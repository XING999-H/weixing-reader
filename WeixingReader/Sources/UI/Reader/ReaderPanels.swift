import UIKit

enum ReaderSelectionAction {
    case highlight
    case note
    case copyText
    case cancel
}

/// 长按选中文字后的浮动操作条
final class ReaderSelectionMenu: UIView {

    var onAction: ((ReaderSelectionAction) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(hex: 0x2B2B2E, alpha: 0.97)
        layer.cornerRadius = 8
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 4)

        let items: [(String, ReaderSelectionAction)] = [
            ("划线", .highlight),
            ("想法", .note),
            ("复制", .copyText)
        ]
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        for item in items {
            let button = UIButton(type: .system)
            button.setTitle(item.0, for: .normal)
            button.setTitleColor(.white, for: .normal)
            button.titleLabel?.font = Fonts.regular(14)
            button.tag = items.firstIndex(where: { $0.1 == item.1 }) ?? 0
            button.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap(_ sender: UIButton) {
        let actions: [ReaderSelectionAction] = [.highlight, .note, .copyText]
        let index = min(max(sender.tag, 0), actions.count - 1)
        onAction?(actions[index])
    }
}

/// 目录 / 书签 / 笔记 面板（从左侧滑出）
final class ReaderCatalogPanel: UIView {

    var onClose: (() -> Void)?
    var onSelectChapter: ((Int) -> Void)?
    var onSelectBookmark: ((Bookmark) -> Void)?
    var onSelectHighlight: ((Highlight) -> Void)?

    private let titleLabel = UILabel.make(text: "目录", font: Fonts.semibold(17), color: Theme.textPrimary)
    private let closeButton = UIButton(type: .system)
    private let segmentedControl = UISegmentedControl(items: ["目录", "书签", "笔记"])
    private let tableView = UITableView(frame: .zero, style: .plain)

    private var theme: ReaderTheme = Theme.readerThemes[0]
    private var chapterTitles: [String] = []
    private var currentChapter: Int = 0
    private var bookmarks: [Bookmark] = []
    private var highlights: [Highlight] = []
    private var mode: Int = 0

    init() {
        super.init(frame: .zero)
        backgroundColor = Theme.card
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 12

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = Theme.textSecondary
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)

        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.addTarget(self, action: #selector(handleSegmentChanged), for: .valueChanged)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.separatorColor = Theme.divider
        tableView.register(ReaderCatalogCell.self, forCellReuseIdentifier: "ReaderCatalogCell")

        addSubviews(titleLabel, closeButton, segmentedControl, tableView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(theme: ReaderTheme,
                   chapterTitles: [String],
                   currentChapter: Int,
                   bookmarks: [Bookmark],
                   highlights: [Highlight]) {
        self.theme = theme
        self.chapterTitles = chapterTitles
        self.currentChapter = currentChapter
        self.bookmarks = bookmarks
        self.highlights = highlights
        applyTheme()
        tableView.reloadData()
    }

    func selectTab(_ index: Int) {
        guard index >= 0, index < segmentedControl.numberOfSegments else { return }
        segmentedControl.selectedSegmentIndex = index
        mode = index
        tableView.reloadData()
    }

    private func applyTheme() {
        backgroundColor = theme.isDark ? UIColor(hex: 0x202023) : theme.barBackground
        titleLabel.textColor = theme.text
        closeButton.tintColor = theme.secondaryText
        segmentedControl.backgroundColor = theme.isDark ? UIColor(hex: 0x2C2C30) : UIColor.white.withAlphaComponent(0.6)
        segmentedControl.selectedSegmentTintColor = Theme.green
        segmentedControl.setTitleTextAttributes([.foregroundColor: theme.secondaryText, .font: Fonts.regular(13)], for: .normal)
        segmentedControl.setTitleTextAttributes([.foregroundColor: UIColor.white, .font: Fonts.medium(13)], for: .selected)
        tableView.separatorColor = theme.isDark ? UIColor(hex: 0x333338) : Theme.divider
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        closeButton.frame = CGRect(x: width - 44, y: 8, width: 36, height: 36)
        titleLabel.frame = CGRect(x: 20, y: 12, width: width - 80, height: 24)
        segmentedControl.frame = CGRect(x: 16, y: 52, width: width - 32, height: 32)
        tableView.frame = CGRect(x: 0, y: 96, width: width, height: bounds.height - 96)
    }

    @objc private func handleClose() {
        onClose?()
    }

    @objc private func handleSegmentChanged() {
        mode = segmentedControl.selectedSegmentIndex
        tableView.reloadData()
        tableView.setContentOffset(.zero, animated: false)
    }
}

extension ReaderCatalogPanel: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int { 1 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch mode {
        case 0: return chapterTitles.count
        case 1: return bookmarks.count
        default: return highlights.count
        }
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        mode == 0 ? 50 : 70
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ReaderCatalogCell", for: indexPath) as! ReaderCatalogCell
        switch mode {
        case 0:
            cell.configure(title: chapterTitles[indexPath.row],
                           detail: nil,
                           highlight: indexPath.row == currentChapter,
                           theme: theme)
        case 1:
            let bookmark = bookmarks[indexPath.row]
            cell.configure(title: bookmark.chapterTitle,
                           detail: bookmark.excerpt,
                           highlight: bookmark.chapterIndex == currentChapter,
                           theme: theme)
        default:
            let highlight = highlights[indexPath.row]
            cell.configure(title: highlight.note?.isEmpty == false ? highlight.note! : highlight.text,
                           detail: highlight.text,
                           highlight: highlight.chapterIndex == currentChapter,
                           theme: theme)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        switch mode {
        case 0:
            onSelectChapter?(indexPath.row)
        case 1:
            onSelectBookmark?(bookmarks[indexPath.row])
        default:
            onSelectHighlight?(highlights[indexPath.row])
        }
    }
}

private final class ReaderCatalogCell: UITableViewCell {

    private let titleLabel = UILabel.make(font: Fonts.regular(15), color: Theme.textPrimary)
    private let detailLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textSecondary, lines: 2)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.addSubviews(titleLabel, detailLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width - 40
        titleLabel.frame = CGRect(x: 20, y: 8, width: width, height: 22)
        detailLabel.frame = CGRect(x: 20, y: 30, width: width, height: 34)
    }

    func configure(title: String, detail: String?, highlight: Bool, theme: ReaderTheme) {
        titleLabel.text = title
        titleLabel.textColor = highlight ? Theme.green : theme.text
        detailLabel.text = detail
        detailLabel.textColor = theme.secondaryText
        detailLabel.isHidden = detail == nil
    }
}

/// 阅读进度面板
final class ReaderProgressPanel: UIView {

    var onClose: (() -> Void)?
    var onJump: ((Double) -> Void)?

    private let titleLabel = UILabel.make(text: "阅读进度", font: Fonts.semibold(17), color: Theme.textPrimary)
    private let infoLabel = UILabel.make(font: Fonts.regular(13), color: Theme.textSecondary)
    private let percentLabel = UILabel.make(font: Fonts.bold(26), color: Theme.green)
    private let slider = UISlider()
    private let firstLabel = UILabel.make(text: "第一章", font: Fonts.regular(11), color: Theme.textTertiary)
    private let lastLabel = UILabel.make(text: "全书完", font: Fonts.regular(11), color: Theme.textTertiary, alignment: .right)
    private let jumpButton = UIButton.make(title: "跳转到此进度")
    private var theme: ReaderTheme = Theme.readerThemes[0]

    init() {
        super.init(frame: .zero)
        layer.cornerRadius = 16
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        clipsToBounds = true

        percentLabel.textAlignment = .center
        slider.minimumTrackTintColor = Theme.green
        slider.addTarget(self, action: #selector(handleSliderChanged), for: .valueChanged)
        jumpButton.addTarget(self, action: #selector(handleJump), for: .touchUpInside)

        addSubviews(titleLabel, infoLabel, percentLabel, slider, firstLabel, lastLabel, jumpButton)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(theme: ReaderTheme, progress: Double, info: String) {
        self.theme = theme
        backgroundColor = theme.barBackground
        titleLabel.textColor = theme.text
        infoLabel.textColor = theme.secondaryText
        firstLabel.textColor = theme.secondaryText
        lastLabel.textColor = theme.secondaryText
        infoLabel.text = info
        slider.value = Float(max(0, min(1, progress)))
        updatePercentLabel()
    }

    private func updatePercentLabel() {
        percentLabel.text = "\(Int(slider.value * 100))%"
    }

    @objc private func handleSliderChanged() {
        updatePercentLabel()
    }

    @objc private func handleJump() {
        onJump?(Double(slider.value))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        titleLabel.frame = CGRect(x: 24, y: 20, width: 160, height: 24)
        infoLabel.frame = CGRect(x: width - 224, y: 22, width: 200, height: 20)
        percentLabel.frame = CGRect(x: 24, y: 50, width: width - 48, height: 34)
        slider.frame = CGRect(x: 24, y: 96, width: width - 48, height: 32)
        firstLabel.frame = CGRect(x: 24, y: 126, width: 80, height: 16)
        lastLabel.frame = CGRect(x: width - 104, y: 126, width: 80, height: 16)
        jumpButton.frame = CGRect(x: 24, y: 152, width: width - 48, height: 40)
        jumpButton.layer.cornerRadius = 8
    }
}

import UIKit

/// 微信读书风格的阅读设置面板：
/// 顶部亮度条 / 颜色（白、黄、绿、黑）/ 背景（纯色、纸张纹样）/ 底部工具行
final class ReaderFontPanel: UIView {

    var onClose: (() -> Void)?
    var onSettingsChanged: ((ReaderSettings) -> Void)?

    private var settings: ReaderSettings

    // 顶部
    private let brightnessSlider = UISlider()
    private let brightnessIcon = UIImageView(image: UIImage(systemName: "sun.max.fill"))

    // 颜色
    private let colorTitle = UILabel.make(text: "颜色", font: Fonts.regular(13), color: Theme.textSecondary)
    private var colorButtons: [UIButton] = []

    // 背景
    private let bgTitle = UILabel.make(text: "背景", font: Fonts.regular(13), color: Theme.textSecondary)
    private var bgButtons: [UIButton] = []

    // 字号
    private let fontTitle = UILabel.make(text: "字号", font: Fonts.regular(13), color: Theme.textSecondary)
    private let sizeMinus = UIButton(type: .system)
    private let sizePlus = UIButton(type: .system)
    private let sizeValue = UILabel.make(font: Fonts.medium(14), color: Theme.textPrimary, alignment: .center)

    // 字体
    private let faceTitle = UILabel.make(text: "字体", font: Fonts.regular(13), color: Theme.textSecondary)
    private let faceScroll = UIScrollView()
    private let faceStack = UIStackView()
    private var faceButtons: [UIButton] = []

    // 底部工具行
    private let bottomBar = UIView()
    private var toolButtons: [UIButton] = []

    /// 背景选项：直接映射到 Theme.readerThemes 的索引，点击后真正切换阅读背景
    /// （第一项对应当前"颜色"选中的主题，其余依次为黄/绿/黑）
    /// 生成背景纹理（0 纯白 / 1 细纹 / 2 纸纹 / 3 暖沙 / 4 天青）
    static func backgroundTexture(style: Int) -> UIImage {
        let size = CGSize(width: 120, height: 60)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            switch style {
            case 0:
                UIColor.white.setFill()
                cg.fill(CGRect(origin: .zero, size: size))
            case 1:
                UIColor(hex: 0xFBFBF9).setFill()
                cg.fill(CGRect(origin: .zero, size: size))
                UIColor(hex: 0xEDEDE9).setStroke()
                cg.setLineWidth(0.5)
                var x: CGFloat = 0
                while x < size.width {
                    cg.move(to: CGPoint(x: x, y: 0))
                    cg.addLine(to: CGPoint(x: x, y: size.height))
                    x += 4
                }
                cg.strokePath()
            case 2:
                UIColor(hex: 0xF7F3E8).setFill()
                cg.fill(CGRect(origin: .zero, size: size))
                UIColor(hex: 0xE8E0CC).setStroke()
                cg.setLineWidth(0.6)
                for i in 0..<14 {
                    let y = CGFloat(i) * 4.5
                    cg.move(to: CGPoint(x: 0, y: y))
                    cg.addLine(to: CGPoint(x: size.width, y: y + 1.5))
                }
                cg.strokePath()
            case 3:
                let top = UIColor(hex: 0xF6EADC).cgColor
                let bottom = UIColor(hex: 0xEFDCC6).cgColor
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [top, bottom] as CFArray, locations: [0, 1]) {
                    cg.drawLinearGradient(g, start: .zero,
                                          end: CGPoint(x: size.width, y: size.height), options: [])
                }
            default:
                let top = UIColor(hex: 0xDCE8F2).cgColor
                let bottom = UIColor(hex: 0xC9DCEA).cgColor
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [top, bottom] as CFArray, locations: [0, 1]) {
                    cg.drawLinearGradient(g, start: .zero,
                                          end: CGPoint(x: 0, y: size.height), options: [])
                }
            }
        }
    }

    private static let backgroundOptions: [(String, Int)] = [
        ("白色", 0),
        ("黄色", 1),
        ("绿色", 2),
        ("暖沙", 1),
        ("天青", 0)
    ]
    init(settings: ReaderSettings) {
        self.settings = settings
        super.init(frame: .zero)
        layer.cornerRadius = 16
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        clipsToBounds = true
        backgroundColor = Theme.card
        buildSubviews()
        refreshSelection()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildSubviews() {
        // 顶部亮度条
        brightnessSlider.minimumValue = 0
        brightnessSlider.maximumValue = 1
        brightnessSlider.value = 0.62
        brightnessSlider.minimumTrackTintColor = UIColor(hex: 0xDDDDDD)
        brightnessSlider.maximumTrackTintColor = UIColor(hex: 0xDDDDDD)
        brightnessSlider.thumbTintColor = .white
        brightnessIcon.tintColor = Theme.textSecondary
        brightnessIcon.contentMode = .scaleAspectFit

        // 颜色按钮（白、黄、绿、黑）
        for (index, themeOption) in Theme.readerThemes.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.backgroundColor = themeOption.background
            button.layer.cornerRadius = 10
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor.clear.cgColor
            if themeOption.isDark {
                button.setTitle("☾", for: .normal)
                button.setTitleColor(UIColor(hex: 0xFFFFFF), for: .normal)
                button.titleLabel?.font = UIFont.systemFont(ofSize: 22)
            }
            button.addTarget(self, action: #selector(handleColorTap(_:)), for: .touchUpInside)
            colorButtons.append(button)
        }

        // 背景按钮（微信读书风格纹理卡片）
        for (index, option) in Self.backgroundOptions.enumerated() {
            let button = UIButton(type: .system)
            button.tag = option.1
            button.backgroundColor = .clear
            button.layer.cornerRadius = 20
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor(hex: 0xE6E6E8).cgColor
            button.clipsToBounds = true
            // 纹理层
            let layerView = UIImageView(image: Self.backgroundTexture(style: index))
            layerView.contentMode = .scaleAspectFill
            layerView.isUserInteractionEnabled = false
            layerView.tag = 900
            button.addSubview(layerView)
            button.addTarget(self, action: #selector(handleBackgroundTap(_:)), for: .touchUpInside)
            bgButtons.append(button)
        }

        // 字号
        sizeMinus.setTitle("A-", for: .normal)
        sizeMinus.titleLabel?.font = Fonts.medium(15)
        sizeMinus.tintColor = Theme.textPrimary
        sizeMinus.addTarget(self, action: #selector(handleSizeMinus), for: .touchUpInside)
        sizePlus.setTitle("A+", for: .normal)
        sizePlus.titleLabel?.font = Fonts.medium(17)
        sizePlus.tintColor = Theme.textPrimary
        sizePlus.addTarget(self, action: #selector(handleSizePlus), for: .touchUpInside)

        // 字体横向滚动
        faceStack.axis = .horizontal
        faceStack.spacing = 10
        for (index, family) in ReaderFontFamily.allCases.enumerated() {
            let button = UIButton(type: .system)
            button.setTitle(family.displayName, for: .normal)
            button.titleLabel?.font = family.displayFont(size: 15)
            button.tag = index
            button.layer.cornerRadius = 8
            button.layer.borderWidth = 1
            button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
            button.addTarget(self, action: #selector(handleFaceTap(_:)), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 34).isActive = true
            faceStack.addArrangedSubview(button)
            faceButtons.append(button)
        }
        faceScroll.showsHorizontalScrollIndicator = false
        faceScroll.addSubview(faceStack)

        // 底部工具行：目录 / 主题 / 字体 / 听书 / 更多
        bottomBar.backgroundColor = UIColor(hex: 0xF8F8FA)
        let tools: [(String, String, Selector)] = [
            ("list.bullet", "目录", #selector(handleToolCatalog)),
            ("circle.lefthalf.fill", "翻页", #selector(handleToolTurn)),
            ("textformat.size", "字体", #selector(handleToolFont)),
            ("headphones", "听书", #selector(handleToolTTS)),
            ("ellipsis", "更多", #selector(handleToolMore))
        ]
        for tool in tools {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: tool.0), for: .normal)
            button.setTitle(" " + tool.1, for: .normal)
            button.tintColor = Theme.textSecondary
            button.setTitleColor(Theme.textSecondary, for: .normal)
            button.titleLabel?.font = Fonts.regular(11)
            button.tag = toolButtons.count
            button.addTarget(self, action: tool.2, for: .touchUpInside)
            bottomBar.addSubview(button)
            toolButtons.append(button)
        }

        addSubviews(brightnessIcon, brightnessSlider, colorTitle, bgTitle,
                    sizeMinus, sizeValue, sizePlus, faceTitle, faceScroll, bottomBar)
        colorButtons.forEach { addSubview($0) }
        bgButtons.forEach { addSubview($0) }
        addSubview(fontTitle)
    }

    // MARK: - 状态刷新

    func update(settings: ReaderSettings, theme: ReaderTheme) {
        self.settings = settings
        sizeValue.text = "\(Int(settings.fontSize))"
        refreshSelection()
    }

    private func refreshSelection() {
        for (index, button) in colorButtons.enumerated() {
            let selected = index == settings.themeIndex
            let themeOption = Theme.readerThemes[index]
            button.layer.borderColor = (selected ? Theme.green : UIColor(hex: 0xE6E6E8)).cgColor
            button.layer.borderWidth = selected ? 2 : 1
            button.backgroundColor = themeOption.background
        }
        for button in bgButtons {
            let selected = button.tag == settings.themeIndex
            button.layer.borderColor = (selected ? Theme.green : UIColor(hex: 0xE6E6E8)).cgColor
            button.layer.borderWidth = selected ? 2 : 1
        }
        for (index, button) in faceButtons.enumerated() {
            guard index < ReaderFontFamily.allCases.count else { continue }
            let family = ReaderFontFamily.allCases[index]
            let selected = family == settings.fontFamily
            button.backgroundColor = selected ? Theme.lightGreen : UIColor(hex: 0xF5F5F5)
            button.layer.borderColor = (selected ? Theme.green : UIColor.clear).cgColor
            button.setTitleColor(selected ? Theme.green : Theme.textPrimary, for: .normal)
        }
        sizeValue.text = "\(Int(settings.fontSize))"
    }

    // MARK: - 布局

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let safeBottom = safeAreaInsets.bottom
        let toolBarHeight: CGFloat = 46 + safeBottom

        // 顶部亮度条
        brightnessIcon.frame = CGRect(x: 20, y: 18, width: 16, height: 16)
        brightnessSlider.frame = CGRect(x: 44, y: 10, width: width - 64, height: 32)

        // 颜色
        colorTitle.frame = CGRect(x: 20, y: 54, width: 60, height: 18)
        let colorTop: CGFloat = 78
        let colorHeight: CGFloat = 44
        let gap: CGFloat = 12
        let colorWidth = (width - 40 - gap * 3) / 4
        for (index, button) in colorButtons.enumerated() {
            button.frame = CGRect(x: 20 + CGFloat(index) * (colorWidth + gap),
                                  y: colorTop,
                                  width: colorWidth,
                                  height: colorHeight)
        }

        // 背景（微信读书风格：圆角矩形纹理卡片）
        bgTitle.frame = CGRect(x: 20, y: colorTop + colorHeight + 14, width: 60, height: 18)
        let bgTop = bgTitle.frame.maxY + 8
        let bgCount = max(1, bgButtons.count)
        let totalW = bounds.width - 40
        let bgGap: CGFloat = 10
        let cardW = (totalW - bgGap * CGFloat(bgCount - 1)) / CGFloat(bgCount)
        let cardH: CGFloat = 38
        for (index, button) in bgButtons.enumerated() {
            button.frame = CGRect(x: 20 + CGFloat(index) * (cardW + bgGap),
                                  y: bgTop, width: cardW, height: cardH)
            button.layer.cornerRadius = 10
            button.viewWithTag(900)?.frame = button.bounds
        }

        // 字号
        let sizeTop = bgTop + cardH + 10
        fontTitle.frame = CGRect(x: 20, y: sizeTop + 6, width: 41, height: 18)
        sizeMinus.frame = CGRect(x: 70, y: sizeTop, width: 44, height: 32)
        sizeValue.frame = CGRect(x: 118, y: sizeTop + 6, width: 44, height: 20)
        sizePlus.frame = CGRect(x: 166, y: sizeTop, width: 44, height: 32)

        // 字体（紧接字号，确保不与底部工具栏重叠）
        let faceTop = sizeTop + 38
        faceTitle.frame = CGRect(x: 20, y: faceTop + 8, width: 41, height: 18)
        faceScroll.frame = CGRect(x: 70, y: faceTop, width: width - 90, height: 34)
        faceStack.frame = CGRect(x: 0, y: 0, width: faceStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width, height: 34)
        faceScroll.contentSize = faceStack.bounds.size

        // 底部工具行
        bottomBar.frame = CGRect(x: 0, y: bounds.height - toolBarHeight, width: width, height: toolBarHeight)
        let toolWidth = width / CGFloat(max(toolButtons.count, 1))
        for (index, button) in toolButtons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * toolWidth, y: 4, width: toolWidth, height: 42)
            button.centerVertically(padding: 2)
        }
    }

    // MARK: - 动作

    private func notifyChange() {
        refreshSelection()
        onSettingsChanged?(settings)
    }

    @objc private func handleColorTap(_ sender: UIButton) {
        settings.themeIndex = sender.tag
        notifyChange()
    }

    @objc private func handleBackgroundTap(_ sender: UIButton) {
        // 直接切换主题（tag 即主题索引）
        settings.themeIndex = sender.tag
        notifyChange()
    }

    @objc private func handleSizeMinus() {
        settings.fontSize = max(14, settings.fontSize - 1)
        notifyChange()
    }

    @objc private func handleSizePlus() {
        settings.fontSize = min(30, settings.fontSize + 1)
        notifyChange()
    }

    @objc private func handleFaceTap(_ sender: UIButton) {
        let families = ReaderFontFamily.allCases
        guard sender.tag >= 0, sender.tag < families.count else { return }
        settings.fontFamily = families[sender.tag]
        notifyChange()
    }

    @objc private func handleToolCatalog() { onClose?() }
    @objc private func handleToolTurn() { onClose?() }
    @objc private func handleToolFont() { onClose?() }
    @objc private func handleToolTTS() { onClose?() }
    @objc private func handleToolMore() { onClose?() }
}

extension UIButton {
    /// 图标在上、文字在下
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
    }
}