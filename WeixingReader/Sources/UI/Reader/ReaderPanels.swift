import UIKit

// MARK: - 划词动作

enum ReaderSelectionAction {
    case highlight
    case note
    case copyText
}

// MARK: - 划词菜单

final class ReaderSelectionMenu: UIView {

    var onAction: ((ReaderSelectionAction) -> Void)?

    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(hex: 0x2A2A2C, alpha: 0.96)
        layer.cornerRadius = 10
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 0
        addSubview(stack)

        let actions: [(String, String, ReaderSelectionAction)] = [
            ("highlighter", "划线", .highlight),
            ("text.bubble", "想法", .note),
            ("doc.on.doc", "复制", .copyText)
        ]
        for item in actions {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: item.0), for: .normal)
            b.tintColor = .white
            b.setTitle(" " + item.1, for: .normal)
            b.setTitleColor(.white, for: .normal)
            b.titleLabel?.font = Fonts.regular(12)
            b.tag = actions.firstIndex(where: { $0.2 == item.2 }) ?? 0
            b.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            stack.addArrangedSubview(b)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        stack.frame = bounds.insetBy(dx: 4, dy: 4)
    }

    @objc private func handleTap(_ sender: UIButton) {
        let all: [ReaderSelectionAction] = [.highlight, .note, .copyText]
        guard sender.tag < all.count else { return }
        onAction?(all[sender.tag])
    }
}

// MARK: - 目录面板

/// 微信读书风格目录面板
/// 顶部：搜索框 + 「目录」「Ai 大纲」分段
/// 列表：章节名 + 页码 + 当前读到标记
final class ReaderCatalogPanel: ReaderBottomPanel, UISearchBarDelegate {

    /// 选择章节
    var onSelectChapter: ((Int) -> Void)?
    var onSelectBookmark: ((Bookmark) -> Void)?
    var onSelectHighlight: ((Highlight) -> Void)?

    override class var preferredHeight: CGFloat { 520 }

    private let searchBar = UISearchBar()
    private let segmented = ReaderSegmentedControl(titles: ["目录", "书签", "划线"])
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()

    private var chapterTitles: [String] = []
    private var currentChapter: Int = 0
    private var bookmarks: [Bookmark] = []
    private var highlights: [Highlight] = []
    private var theme: ReaderTheme = Theme.readerTheme(at: 0)
    private var currentTab: Int = 0
    private var searchText: String = ""
    private var visibleChapters: [Int] = []

    /// 搜索过滤后的章节下标
    private var filteredChapterIndices: [Int] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Array(0..<chapterTitles.count) }
        return chapterTitles.enumerated().compactMap { $0.element.lowercased().contains(q) ? $0.offset : nil }
    }

    private var sortedBookmarks: [Bookmark] { bookmarks.sorted { $0.createdAt > $1.createdAt } }
    private var sortedHighlights: [Highlight] { highlights.sorted { $0.createdAt > $1.createdAt } }

    func configure(theme: ReaderTheme,
                   chapterTitles: [String],
                   currentChapter: Int,
                   bookmarks: [Bookmark],
                   highlights: [Highlight],
                   bookTitle: String = "",
                   panelTitle: String = "") {
        self.theme = theme
        self.chapterTitles = chapterTitles
        self.currentChapter = currentChapter
        self.bookmarks = bookmarks
        self.highlights = highlights
        buildUI()
        refresh()
    }

    private func buildUI() {
        if searchBar.superview == nil {
            searchBar.placeholder = "搜索章节"
            searchBar.searchBarStyle = .minimal
            searchBar.backgroundImage = UIImage()
            searchBar.delegate = self
            searchBar.returnKeyType = .search
            contentContainer.addSubview(searchBar)
            segmented.onSelect = { [weak self] idx in
                self?.currentTab = idx
                self?.refresh()
            }
            contentContainer.addSubview(segmented)
            tableView.dataSource = self
            tableView.delegate = self
            tableView.separatorInset = UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)
            tableView.register(ReaderCatalogCell.self, forCellReuseIdentifier: "cell")
            tableView.backgroundColor = .clear
            tableView.keyboardDismissMode = .onDrag
            contentContainer.addSubview(tableView)
            emptyLabel.text = "这里还没有内容"
            emptyLabel.textAlignment = .center
            emptyLabel.font = Fonts.regular(14)
            emptyLabel.textColor = UIColor(hex: 0xB2B2B6)
            contentContainer.addSubview(emptyLabel)
        }
    }

    private func refresh() {
        visibleChapters = filteredChapterIndices
        tableView.reloadData()
        let empty = (currentTab == 0 && visibleChapters.isEmpty) || (currentTab == 1 && bookmarks.isEmpty) || (currentTab == 2 && highlights.isEmpty)
        emptyLabel.isHidden = !empty
        if currentTab == 1 { emptyLabel.text = "还没有书签，点顶部书签图标即可添加" }
        else if currentTab == 2 { emptyLabel.text = "还没有划线或想法，长按正文即可划线" }
        else { emptyLabel.text = visibleChapters.isEmpty ? "没有找到相关章节" : "" }
    }

    override func layoutContent() {
        let w = contentContainer.bounds.width
        searchBar.frame = CGRect(x: 8, y: 0, width: w * 0.5 - 8, height: 40)
        segmented.frame = CGRect(x: w * 0.5, y: 6, width: w * 0.5 - 16, height: 32)
        tableView.frame = CGRect(x: 0, y: 48, width: w, height: contentContainer.bounds.height - 48)
        emptyLabel.frame = CGRect(x: 24, y: 48 + (contentContainer.bounds.height - 48) / 2 - 30, width: w - 48, height: 60)
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        self.searchText = searchText
        refresh()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        refresh()
    }
}

extension ReaderCatalogPanel: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch currentTab {
        case 1: return bookmarks.count
        case 2: return highlights.count
        default: return filteredChapterIndices.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var config = cell.defaultContentConfiguration()
        config.textProperties.color = UIColor(hex: 0x1A1A1A)
        config.secondaryTextProperties.color = UIColor(hex: 0x8A8A8E)
        config.secondaryTextProperties.font = Fonts.regular(12)
        switch currentTab {
        case 1:
            let b = sortedBookmarks[indexPath.row]
            config.text = b.chapterTitle
            config.secondaryText = b.excerpt
            config.textProperties.font = Fonts.regular(15)
        case 2:
            let h = sortedHighlights[indexPath.row]
            config.text = h.text
            config.secondaryText = (h.note?.isEmpty == false ? "想法：" + h.note! : "第 \(h.chapterIndex + 1) 节")
            config.textProperties.font = Fonts.regular(15)
        default:
            let idx = filteredChapterIndices[indexPath.row]
            let isCurrent = idx == currentChapter
            config.text = chapterTitles[idx]
            config.textProperties.font = isCurrent ? Fonts.medium(15) : Fonts.regular(15)
            config.textProperties.color = isCurrent ? UIColor(hex: 0x2B7FE8) : UIColor(hex: 0x1A1A1A)
        }
        cell.contentConfiguration = config
        cell.backgroundColor = .clear
        cell.accessoryType = .none
        cell.textLabel?.textAlignment = .left
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch currentTab {
        case 1:
            guard indexPath.row < bookmarks.count else { return }
            onSelectBookmark?(sortedBookmarks[indexPath.row])
        case 2:
            guard indexPath.row < highlights.count else { return }
            onSelectHighlight?(sortedHighlights[indexPath.row])
        default:
            guard indexPath.row < filteredChapterIndices.count else { return }
            onSelectChapter?(filteredChapterIndices[indexPath.row])
        }
    }
}

final class ReaderCatalogCell: UITableViewCell { }

// MARK: - 进度面板

/// 微信读书风格进度面板
/// 47% / 8分钟 / 0条 三栏 + 阅读明细 + 开启自动翻页
final class ReaderProgressPanel: ReaderBottomPanel {

    var onJump: ((Double) -> Void)?
    var onToggleAutoRead: (() -> Void)?
    var onOpenDetail: (() -> Void)?

    override class var preferredHeight: CGFloat { 300 }

    private let percentLabel = UILabel()
    private let timeLabel = UILabel()
    private let notesLabel = UILabel()
    private let percentSub = UILabel()
    private let timeSub = UILabel()
    private let notesSub = UILabel()
    private let slider = ReaderThinSlider()
    private let leftArrow = UIButton(type: .system)
    private let rightArrow = UIButton(type: .system)
    private let detailButton = UIButton(type: .system)
    private let autoReadButton = UIButton(type: .system)

    func configure(progress: Double, readingMinutes: Int, noteCount: Int, isAutoReading: Bool) {
        if percentLabel.superview == nil { buildUI() }
        percentLabel.text = "\(Int(progress * 100))%"
        timeLabel.text = "\(readingMinutes)分钟"
        notesLabel.text = "\(noteCount)条"
        slider.setValue(progress)
        autoReadButton.setTitle(isAutoReading ? "停止自动翻页" : "开启自动翻页", for: .normal)
    }

    private func buildUI() {
        let labels: [(UILabel, UILabel, String)] = [
            (percentLabel, percentSub, "约\(0)分钟后读完"),
            (timeLabel, timeSub, "阅读时长"),
            (notesLabel, notesSub, "笔记")
        ]
        for (main, sub, _) in labels {
            main.font = Fonts.medium(22)
            main.textColor = UIColor(hex: 0x1A1A1A)
            main.textAlignment = .center
            contentContainer.addSubview(main)
            sub.font = Fonts.regular(11)
            sub.textColor = UIColor(hex: 0x8A8A8E)
            sub.textAlignment = .center
            contentContainer.addSubview(sub)
        }
        percentSub.text = "约0分钟后读完"
        timeSub.text = "阅读时长"
        notesSub.text = "笔记"

        leftArrow.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        leftArrow.tintColor = UIColor(hex: 0x8A8A8E)
        leftArrow.addTarget(self, action: #selector(handleLeft), for: .touchUpInside)
        contentContainer.addSubview(leftArrow)

        rightArrow.setImage(UIImage(systemName: "chevron.right"), for: .normal)
        rightArrow.tintColor = UIColor(hex: 0x8A8A8E)
        rightArrow.addTarget(self, action: #selector(handleRight), for: .touchUpInside)
        contentContainer.addSubview(rightArrow)

        slider.onValueChanged = { [weak self] v in
            self?.percentLabel.text = "\(Int(v * 100))%"
        }
        contentContainer.addSubview(slider)

        for btn in [detailButton, autoReadButton] {
            btn.setTitleColor(UIColor(hex: 0x3A3A3C), for: .normal)
            btn.titleLabel?.font = Fonts.regular(14)
            btn.backgroundColor = UIColor(hex: 0xE8E8ED)
            btn.layer.cornerRadius = 20
            contentContainer.addSubview(btn)
        }
        detailButton.setTitle("阅读明细", for: .normal)
        detailButton.addTarget(self, action: #selector(handleDetail), for: .touchUpInside)
        autoReadButton.setTitle("开启自动翻页", for: .normal)
        autoReadButton.addTarget(self, action: #selector(handleAuto), for: .touchUpInside)
    }

    override func layoutContent() {
        let w = contentContainer.bounds.width
        let colW = w / 3
        let rowH: CGFloat = 52
        let cols = [percentLabel, timeLabel, notesLabel]
        let subs = [percentSub, timeSub, notesSub]
        for i in 0..<3 {
            cols[i].frame = CGRect(x: colW * CGFloat(i), y: 8, width: colW, height: 28)
            subs[i].frame = CGRect(x: colW * CGFloat(i), y: 36, width: colW, height: 16)
        }

        let sliderY = rowH + 20
        leftArrow.frame = CGRect(x: 12, y: sliderY - 8, width: 32, height: 32)
        rightArrow.frame = CGRect(x: w - 44, y: sliderY - 8, width: 32, height: 32)
        slider.frame = CGRect(x: 52, y: sliderY, width: w - 104, height: 30)

        let btnY = sliderY + 44
        let btnW = (w - 40) / 2
        detailButton.frame = CGRect(x: 16, y: btnY, width: btnW - 6, height: 40)
        autoReadButton.frame = CGRect(x: 16 + btnW + 6, y: btnY, width: btnW - 6, height: 40)
    }

    @objc private func handleLeft() { onJump?(-0.05) }
    @objc private func handleRight() { onJump?(0.05) }
    @objc private func handleDetail() { onOpenDetail?() }
    @objc private func handleAuto() { onToggleAutoRead?() }
}

// MARK: - 字体/排版面板

/// 微信读书风格排版面板
/// A—●—A 字号 + 边距 + 行距 + 仓耳今楷/首行顶格/仿真翻页
final class ReaderFontPanel: ReaderBottomPanel {

    var onSettingsChanged: ((ReaderSettings) -> Void)?
    var onBrightnessChanged: ((CGFloat) -> Void)?

    override class var preferredHeight: CGFloat { 376 }

    private var settings: ReaderSettings = ReaderSettings()

    private let sizeSlider = ReaderThinSlider()
    private let sizeValueLabel = UILabel()
    private let marginSlider = ReaderThinSlider()
    private let lineSpacingSlider = ReaderThinSlider()
    private let marginLabel = UILabel()
    private let lineSpacingLabel = UILabel()
    private let fontChip = ReaderChipButton(title: "仓耳今楷 04")
    private let indentChip = ReaderChipButton(title: "首行顶格")
    private let turnChip = ReaderChipButton(title: "仿真翻页")
    private let brightnessSlider = ReaderThinSlider()
    private let brightnessLabel = UILabel()

    func configure(settings: ReaderSettings) {
        self.settings = settings
        if sizeSlider.superview == nil { buildUI() }
        updateValues()
    }

    private func buildUI() {
        // 字号
        sizeValueLabel.font = Fonts.medium(15)
        sizeValueLabel.textColor = UIColor(hex: 0x1A1A1A)
        sizeValueLabel.textAlignment = .center
        contentContainer.addSubview(sizeValueLabel)

        sizeSlider.onValueChanged = { [weak self] v in
            guard let self = self else { return }
            // 12...32
            self.settings.fontSize = CGFloat(12 + v * 20)
            self.sizeValueLabel.text = "\(Int(self.settings.fontSize))"
            self.onSettingsChanged?(self.settings)
        }
        contentContainer.addSubview(sizeSlider)

        // 边距/行距标签
        for (label, text) in [(marginLabel, "边距"), (lineSpacingLabel, "行距")] {
            label.text = text
            label.font = Fonts.regular(13)
            label.textColor = UIColor(hex: 0x8A8A8E)
            label.textAlignment = .center
            contentContainer.addSubview(label)
        }

        marginSlider.onValueChanged = { [weak self] v in
            guard let self = self else { return }
            self.settings.paragraphSpacing = CGFloat(v * 24)
            self.onSettingsChanged?(self.settings)
        }
        contentContainer.addSubview(marginSlider)

        lineSpacingSlider.onValueChanged = { [weak self] v in
            guard let self = self else { return }
            self.settings.lineSpacing = CGFloat(v * 20)
            self.onSettingsChanged?(self.settings)
        }
        contentContainer.addSubview(lineSpacingSlider)

        // 亮度
        brightnessLabel.text = "亮度"
        brightnessLabel.font = Fonts.regular(13)
        brightnessLabel.textColor = UIColor(hex: 0x8A8A8E)
        brightnessLabel.textAlignment = .center
        contentContainer.addSubview(brightnessLabel)
        brightnessSlider.onValueChanged = { [weak self] v in
            guard let self = self else { return }
            self.settings.brightness = CGFloat(0.35 + v * 0.65)
            self.onBrightnessChanged?(self.settings.brightness)
        }
        contentContainer.addSubview(brightnessSlider)

        // 三个胶囊
        fontChip.addTarget(self, action: #selector(handleFontChip), for: .touchUpInside)
        indentChip.addTarget(self, action: #selector(handleIndentChip), for: .touchUpInside)
        turnChip.addTarget(self, action: #selector(handleTurnChip), for: .touchUpInside)
        contentContainer.addSubviews(fontChip, indentChip, turnChip)
    }

    private func turnModeTitle(_ mode: PageTurnMode) -> String {
        switch mode {
        case .slide: return "左右平移"
        case .curl: return "仿真翻页"
        case .scroll: return "上下滚动"
        }
    }

    private func updateValues() {
        sizeValueLabel.text = "\(Int(settings.fontSize))"
        sizeSlider.setValue(Double((settings.fontSize - 12) / 20))
        marginSlider.setValue(Double(settings.paragraphSpacing / 24))
        lineSpacingSlider.setValue(Double(settings.lineSpacing / 20))
        brightnessSlider.setValue(Double((settings.brightness - 0.35) / 0.65))
        fontChip.setTitle(settings.fontFamily.displayName, for: .normal)
        turnChip.setTitle(turnModeTitle(settings.pageTurnMode), for: .normal)
        indentChip.setTitle(settings.firstLineIndent > 0.1 ? "首行缩进" : "首行顶格", for: .normal)
    }

    override func layoutContent() {
        let w = contentContainer.bounds.width
        let pad: CGFloat = 20

        // 第一行：A —— slider —— A + 数值
        sizeValueLabel.frame = CGRect(x: w / 2 - 30, y: 6, width: 60, height: 22)
        sizeSlider.frame = CGRect(x: pad + 24, y: 32, width: w - (pad + 24) * 2 - 40, height: 30)

        // 第二行：边距/行距
        let row2Y: CGFloat = 84
        let colW = (w - pad * 2 - 12) / 2
        marginSlider.frame = CGRect(x: pad, y: row2Y, width: colW, height: 30)
        lineSpacingSlider.frame = CGRect(x: pad + colW + 12, y: row2Y, width: colW, height: 30)
        marginLabel.frame = CGRect(x: pad, y: row2Y + 32, width: colW, height: 18)
        lineSpacingLabel.frame = CGRect(x: pad + colW + 12, y: row2Y + 32, width: colW, height: 18)

        // 第三行：三个胶囊
        let chipY: CGFloat = row2Y + 66
        let chipH: CGFloat = 36
        let chipW = (w - pad * 2 - 16) / 3
        fontChip.frame = CGRect(x: pad, y: chipY, width: chipW, height: chipH)
        indentChip.frame = CGRect(x: pad + chipW + 8, y: chipY, width: chipW, height: chipH)
        turnChip.frame = CGRect(x: pad + (chipW + 8) * 2, y: chipY, width: chipW, height: chipH)
        // 第四行：亮度
        let brightY = chipY + chipH + 8
        brightnessSlider.frame = CGRect(x: pad, y: brightY, width: w - pad * 2, height: 30)
        brightnessLabel.frame = CGRect(x: pad, y: brightY + 30, width: w - pad * 2, height: 16)
    }

    @objc private func handleFontChip() {
        let families = ReaderFontFamily.allCases
        let sheet = UIAlertController(title: "选择字体", message: nil, preferredStyle: .actionSheet)
        for family in families {
            sheet.addAction(UIAlertAction(title: family.displayName, style: .default) { [weak self] _ in
                guard let self = self else { return }
                self.settings.fontFamily = family
                self.fontChip.setTitle(family.displayName, for: .normal)
                self.onSettingsChanged?(self.settings)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        showSheet(sheet, from: fontChip)
    }

    @objc private func handleIndentChip() {
        let sheet = UIAlertController(title: "首行", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "首行顶格", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.settings.firstLineIndent = 0
            self.indentChip.setTitle("首行顶格", for: .normal)
            self.onSettingsChanged?(self.settings)
        })
        sheet.addAction(UIAlertAction(title: "首行缩进", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.settings.firstLineIndent = 2
            self.indentChip.setTitle("首行缩进", for: .normal)
            self.onSettingsChanged?(self.settings)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        showSheet(sheet, from: indentChip)
    }

    @objc private func handleTurnChip() {
        let sheet = UIAlertController(title: "翻页方式", message: nil, preferredStyle: .actionSheet)
        let modes: [(String, PageTurnMode)] = [
            ("左右平移", .slide),
            ("仿真翻页", .curl),
            ("上下滚动", .scroll)
        ]
        for (title, mode) in modes {
            let action = UIAlertAction(title: title, style: .default) { [weak self] _ in
                guard let self = self else { return }
                self.settings.pageTurnMode = mode
                self.turnChip.setTitle(title, for: .normal)
                self.onSettingsChanged?(self.settings)
            }
            if settings.pageTurnMode == mode {
                action.setValue(true, forKey: "checked")
            }
            sheet.addAction(action)
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        showSheet(sheet, from: turnChip)
    }
    private func showSheet(_ sheet: UIAlertController, from view: UIView) {
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = view.bounds
        }
        window?.rootViewController?.present(sheet, animated: true)
    }
}

// MARK: - 笔记面板

/// 微信读书风格笔记面板
/// 「笔记」「热门划线」分段 + 阅读卡片 + 空状态提示
final class ReaderNotesPanel: ReaderBottomPanel {

    var onOpenAllNotes: (() -> Void)?

    override class var preferredHeight: CGFloat { 420 }

    private let segmented = ReaderSegmentedControl(titles: ["笔记", "热门划线"])
    private let card = UIView()
    private let bookTitleLabel = UILabel()
    private let progressLabel = UILabel()
    private let timeLabel = UILabel()
    private let emptyCard = UIView()
    private let emptyLabel = UILabel()
    private let allNotesButton = UIButton(type: .system)

    func configure(bookTitle: String, progress: Double, minutes: Int) {
        if card.superview == nil { buildUI() }
        bookTitleLabel.text = bookTitle
        progressLabel.text = "已读到 \(Int(progress * 100))%"
        timeLabel.text = "时长 \(minutes)分 · 阅读明细"
    }

    private func buildUI() {
        segmented.onSelect = { _ in }
        contentContainer.addSubview(segmented)

        // 卡片1：阅读概览
        card.backgroundColor = .white
        card.layer.cornerRadius = 12
        contentContainer.addSubview(card)

        bookTitleLabel.font = Fonts.medium(17)
        bookTitleLabel.textColor = UIColor(hex: 0x1A1A1A)
        card.addSubview(bookTitleLabel)

        for (label, color) in [(progressLabel, UIColor(hex: 0x3A3A3C)), (timeLabel, UIColor(hex: 0x8A8A8E))] {
            label.font = Fonts.regular(13)
            label.textColor = color
            card.addSubview(label)
        }

        // 卡片2：空状态
        emptyCard.backgroundColor = .white
        emptyCard.layer.cornerRadius = 12
        contentContainer.addSubview(emptyCard)

        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 4
        para.alignment = .center
        emptyLabel.attributedText = NSAttributedString(
            string: "你可以在这里记录本书的\n想法、划线、书签",
            attributes: [
                .font: Fonts.regular(14),
                .foregroundColor: UIColor(hex: 0x8A8A8E),
                .paragraphStyle: para
            ])
        emptyCard.addSubview(emptyLabel)

        allNotesButton.setTitle("查看我的全部笔记", for: .normal)
        allNotesButton.setTitleColor(UIColor(hex: 0x2B7FE8), for: .normal)
        allNotesButton.titleLabel?.font = Fonts.regular(13)
        allNotesButton.addTarget(self, action: #selector(handleAllNotes), for: .touchUpInside)
        emptyCard.addSubview(allNotesButton)
    }

    override func layoutContent() {
        let w = contentContainer.bounds.width
        let pad: CGFloat = 16
        segmented.frame = CGRect(x: pad, y: 6, width: w - pad * 2, height: 34)

        let cardY: CGFloat = 52
        let cardH: CGFloat = 110
        card.frame = CGRect(x: pad, y: cardY, width: w - pad * 2, height: cardH)
        bookTitleLabel.frame = CGRect(x: 16, y: 14, width: card.bounds.width - 32, height: 22)
        progressLabel.frame = CGRect(x: 16, y: 42, width: card.bounds.width - 32, height: 18)
        timeLabel.frame = CGRect(x: 16, y: 64, width: card.bounds.width - 32, height: 18)

        let emptyY = cardY + cardH + 14
        let emptyH: CGFloat = 140
        emptyCard.frame = CGRect(x: pad, y: emptyY, width: w - pad * 2, height: emptyH)
        emptyLabel.frame = CGRect(x: 20, y: 34, width: emptyCard.bounds.width - 40, height: 48)
        allNotesButton.frame = CGRect(x: 20, y: 86, width: emptyCard.bounds.width - 40, height: 30)
    }

    @objc private func handleAllNotes() { onOpenAllNotes?() }
}
