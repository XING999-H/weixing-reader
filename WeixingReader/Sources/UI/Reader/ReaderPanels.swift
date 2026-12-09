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

/// 字体 / 主题 / 翻页设置面板
final class ReaderFontPanel: UIView {

    var onClose: (() -> Void)?
    var onSettingsChanged: ((ReaderSettings) -> Void)?

    private var settings: ReaderSettings
    private var theme: ReaderTheme

    private let titleLabel = UILabel.make(text: "阅读设置", font: Fonts.semibold(17), color: Theme.textPrimary)
    private let closeButton = UIButton(type: .system)
    private let sizeLabel = UILabel.make(font: Fonts.medium(15), color: Theme.textPrimary, alignment: .center)
    private let sizeMinus = UIButton(type: .system)
    private let sizePlus = UIButton(type: .system)
    private var fontButtons: [UIButton] = []
    private var turnButtons: [UIButton] = []
    private var themeButtons: [UIButton] = []
    private let spacingSlider = UISlider()
    private let spacingTitle = UILabel.make(text: "行距", font: Fonts.regular(13), color: Theme.textSecondary)
    private let fontSizeTitle = UILabel.make(text: "字号", font: Fonts.regular(13), color: Theme.textSecondary)
    private let fontTitle = UILabel.make(text: "字体", font: Fonts.regular(13), color: Theme.textSecondary)
    private let turnTitle = UILabel.make(text: "翻页", font: Fonts.regular(13), color: Theme.textSecondary)
    private let themeTitle = UILabel.make(text: "背景", font: Fonts.regular(13), color: Theme.textSecondary)

    private let fontRow = UIStackView()
    private let turnRow = UIStackView()
    private let bgRow = UIStackView()

    init(settings: ReaderSettings, theme: ReaderTheme) {
        self.settings = settings
        self.theme = theme
        super.init(frame: .zero)
        layer.cornerRadius = 16
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        clipsToBounds = true

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)

        sizeMinus.setTitle("A-", for: .normal)
        sizeMinus.titleLabel?.font = Fonts.medium(15)
        sizeMinus.addTarget(self, action: #selector(handleSizeMinus), for: .touchUpInside)

        sizePlus.setTitle("A+", for: .normal)
        sizePlus.titleLabel?.font = Fonts.medium(17)
        sizePlus.addTarget(self, action: #selector(handleSizePlus), for: .touchUpInside)

        sizeLabel.text = "\(Int(settings.fontSize))"

        for family in ReaderFontFamily.allCases {
            let button = UIButton(type: .system)
            button.setTitle(family.displayName, for: .normal)
            button.titleLabel?.font = Fonts.regular(13)
            button.layer.cornerRadius = 6
            button.addTarget(self, action: #selector(handleFontFamily(_:)), for: .touchUpInside)
            fontButtons.append(button)
            fontRow.addArrangedSubview(button)
        }
        fontRow.axis = .horizontal
        fontRow.spacing = 8
        fontRow.distribution = .fillEqually

        for mode in [PageTurnMode.curl, PageTurnMode.slide] {
            let button = UIButton(type: .system)
            button.setTitle(mode.displayName, for: .normal)
            button.titleLabel?.font = Fonts.regular(13)
            button.layer.cornerRadius = 6
            button.tag = mode == .curl ? 0 : 1
            button.addTarget(self, action: #selector(handleTurnMode(_:)), for: .touchUpInside)
            turnButtons.append(button)
            turnRow.addArrangedSubview(button)
        }
        turnRow.axis = .horizontal
        turnRow.spacing = 8
        turnRow.distribution = .fillEqually

        for index in 0..<Theme.readerThemes.count {
            let themeOption = Theme.readerThemes[index]
            let button = UIButton(type: .system)
            button.setTitle("\(index + 1)", for: .normal)
            button.titleLabel?.font = Fonts.medium(12)
            button.tag = index
            button.backgroundColor = themeOption.background
            button.layer.cornerRadius = 16
            button.layer.borderWidth = 2
            button.setTitleColor(themeOption.text, for: .normal)
            button.addTarget(self, action: #selector(handleTheme(_:)), for: .touchUpInside)
            themeButtons.append(button)
            bgRow.addArrangedSubview(button)
        }
        bgRow.axis = .horizontal
        bgRow.spacing = 14
        bgRow.distribution = .fillEqually

        spacingSlider.minimumValue = 0
        spacingSlider.maximumValue = 14
        spacingSlider.value = Float(settings.lineSpacing)
        spacingSlider.minimumTrackTintColor = Theme.green
        spacingSlider.addTarget(self, action: #selector(handleSpacing), for: .valueChanged)

        addSubviews(titleLabel, closeButton, fontSizeTitle, sizeMinus, sizeLabel, sizePlus,
                    fontTitle, fontRow, turnTitle, turnRow, themeTitle, bgRow,
                    spacingTitle, spacingSlider)
        refreshSelection()
        applyTheme(theme)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(settings: ReaderSettings, theme: ReaderTheme) {
        self.settings = settings
        self.theme = theme
        sizeLabel.text = "\(Int(settings.fontSize))"
        spacingSlider.value = Float(settings.lineSpacing)
        refreshSelection()
        applyTheme(theme)
    }

    private func applyTheme(_ theme: ReaderTheme) {
        backgroundColor = theme.barBackground
        titleLabel.textColor = theme.text
        closeButton.tintColor = theme.secondaryText
        [fontSizeTitle, fontTitle, turnTitle, themeTitle, spacingTitle].forEach { $0.textColor = theme.secondaryText }
        sizeLabel.textColor = theme.text
        sizeMinus.tintColor = theme.text
        sizePlus.tintColor = theme.text
        spacingSlider.minimumTrackTintColor = Theme.green
        for button in fontButtons {
            button.setTitleColor(theme.text, for: .normal)
        }
        for button in turnButtons {
            button.setTitleColor(theme.text, for: .normal)
        }
        for (index, button) in themeButtons.enumerated() {
            let option = Theme.readerThemes[index]
            button.backgroundColor = option.background
            button.setTitleColor(option.text, for: .normal)
            button.layer.borderColor = (index == settings.themeIndex ? Theme.green : theme.secondaryText.withAlphaComponent(0.25)).cgColor
        }
        for button in fontButtons {
            button.backgroundColor = theme.isDark ? UIColor(hex: 0x2C2C30) : UIColor.white.withAlphaComponent(0.7)
        }
        for button in turnButtons {
            button.backgroundColor = theme.isDark ? UIColor(hex: 0x2C2C30) : UIColor.white.withAlphaComponent(0.7)
        }
    }

    private func refreshSelection() {
        for (index, button) in fontButtons.enumerated() {
            let family = ReaderFontFamily.allCases[index]
            let selected = family == settings.fontFamily
            button.backgroundColor = selected ? Theme.green.withAlphaComponent(0.16) : button.backgroundColor
            button.layer.borderWidth = selected ? 1 : 0
            button.layer.borderColor = Theme.green.cgColor
            button.setTitleColor(selected ? Theme.green : theme.text, for: .normal)
            button.titleLabel?.font = family.displayFont(size: 13)
        }
        for (index, button) in turnButtons.enumerated() {
            let selected = (index == 0 && settings.pageTurnMode == .curl) || (index == 1 && settings.pageTurnMode == .slide)
            button.backgroundColor = selected ? Theme.green.withAlphaComponent(0.16) : button.backgroundColor
            button.layer.borderWidth = selected ? 1 : 0
            button.layer.borderColor = Theme.green.cgColor
            button.setTitleColor(selected ? Theme.green : theme.text, for: .normal)
        }
    }

    private func notifyChange() {
        onSettingsChanged?(settings)
    }

    @objc private func handleClose() {
        onClose?()
    }

    @objc private func handleSizeMinus() {
        settings.fontSize = max(14, settings.fontSize - 1)
        sizeLabel.text = "\(Int(settings.fontSize))"
        notifyChange()
    }

    @objc private func handleSizePlus() {
        settings.fontSize = min(30, settings.fontSize + 1)
        sizeLabel.text = "\(Int(settings.fontSize))"
        notifyChange()
    }

    @objc private func handleFontFamily(_ sender: UIButton) {
        guard let index = fontButtons.firstIndex(of: sender) else { return }
        settings.fontFamily = ReaderFontFamily.allCases[index]
        refreshSelection()
        notifyChange()
    }

    @objc private func handleTurnMode(_ sender: UIButton) {
        settings.pageTurnMode = sender.tag == 0 ? .curl : .slide
        refreshSelection()
        notifyChange()
    }

    @objc private func handleTheme(_ sender: UIButton) {
        settings.themeIndex = sender.tag
        notifyChange()
    }

    @objc private func handleSpacing() {
        settings.lineSpacing = CGFloat(spacingSlider.value)
        notifyChange()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        titleLabel.frame = CGRect(x: 24, y: 18, width: 160, height: 24)
        closeButton.frame = CGRect(x: width - 48, y: 12, width: 36, height: 36)

        fontSizeTitle.frame = CGRect(x: 24, y: 56, width: 50, height: 20)
        sizeMinus.frame = CGRect(x: 88, y: 50, width: 44, height: 32)
        sizeLabel.frame = CGRect(x: 136, y: 54, width: 44, height: 24)
        sizePlus.frame = CGRect(x: 184, y: 50, width: 44, height: 32)

        fontTitle.frame = CGRect(x: 24, y: 94, width: 40, height: 20)
        fontRow.frame = CGRect(x: 80, y: 88, width: width - 104, height: 32)

        turnTitle.frame = CGRect(x: 24, y: 132, width: 40, height: 20)
        turnRow.frame = CGRect(x: 80, y: 126, width: width - 104, height: 32)

        themeTitle.frame = CGRect(x: 24, y: 170, width: 40, height: 20)
        bgRow.frame = CGRect(x: 80, y: 160, width: min(width - 104, 220), height: 36)

        spacingTitle.frame = CGRect(x: 24, y: 208, width: 40, height: 20)
        spacingSlider.frame = CGRect(x: 80, y: 202, width: width - 104, height: 32)
    }
}