import UIKit

/// 上下滚动阅读容器
///
/// 微信读书「上下滚动」模式：
/// - **整本书连续渲染**，章节之间无缝衔接，可一路滚到底
/// - 每章一个 pageView，纵向堆叠
/// - 支持跳转到任意章节
final class ReaderScrollContainer: UIView {

    /// 滚动位置变化（章节索引, 章内字符偏移）
    var onScroll: ((Int, Int) -> Void)?
    /// 点击
    var onTap: ((CGPoint) -> Void)?
    /// 长按
    var onLongPress: ((CGPoint, NSRange) -> Void)?
    /// 需要为某章构建布局（懒加载）
    var layoutProvider: ((Int) -> ReaderChapterLayout?)?

    let scrollView = UIScrollView()

    /// 每章一个 pageView
    private var chapterViews: [Int: ReaderPageView] = [:]
    /// 每章的纵向起始偏移
    private var chapterOffsets: [Int: CGFloat] = [:]
    /// 每章高度
    private var chapterHeights: [Int: CGFloat] = [:]

    private var chapterCount: Int = 0
    private var currentChapter: Int = 0

    private var theme: ReaderTheme = Theme.readerTheme(at: 0)
    private var settings: ReaderSettings = ReaderSettings()
    private var bookTitle: String = ""
    private var bookID: String = ""
    private var speakingRange: NSRange?
    /// 每章高亮
    private var chapterHighlights: [Int: [Highlight]] = [:]

    private var lastBuiltSize: CGSize = .zero
    private var isBuilding = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        backgroundColor = .clear
        isUserInteractionEnabled = true
        scrollView.backgroundColor = .clear
        scrollView.showsVerticalScrollIndicator = true
        scrollView.alwaysBounceVertical = true
        scrollView.delegate = self
        addSubview(scrollView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.5
        longPress.delegate = self
        addGestureRecognizer(longPress)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        rebuildIfNeeded()
    }

    // MARK: - 配置

    func configure(chapterCount: Int,
                   startChapter: Int,
                   startPage: Int,
                   theme: ReaderTheme,
                   settings: ReaderSettings,
                   bookTitle: String,
                   bookID: String) {
        self.chapterCount = chapterCount
        self.currentChapter = startChapter
        self.theme = theme
        self.settings = settings
        self.bookTitle = bookTitle
        self.bookID = bookID
        self.startChapter = startChapter
        self.startPage = startPage
        lastBuiltSize = .zero
        setNeedsLayout()
    }

    private var startChapter: Int = 0
    private var startPage: Int = 0

    /// 更新单章高亮
    func setHighlights(_ highlights: [Highlight], for chapter: Int) {
        chapterHighlights[chapter] = highlights
        chapterViews[chapter]?.chapterHighlights = highlights
    }

    // MARK: - 内容构建

    private func rebuildIfNeeded() {
        guard bounds.width > 0, chapterCount > 0, !isBuilding else { return }
        if lastBuiltSize == bounds.size && !chapterViews.isEmpty { return }
        lastBuiltSize = bounds.size
        isBuilding = true
        defer { isBuilding = false }

        chapterViews.values.forEach { $0.removeFromSuperview() }
        chapterViews.removeAll()
        chapterOffsets.removeAll()
        chapterHeights.removeAll()

        var offset: CGFloat = 0
        for ch in 0..<chapterCount {
            guard let layout = layoutProvider?(ch), !layout.lineTops.isEmpty else { continue }

            let insets = layout.metrics.insets
            let firstTop = layout.lineTops[0]
            let lastIndex = layout.lineTops.count - 1
            let lastTop = layout.lineTops[lastIndex]
            let lastLineH = layout.ascents[lastIndex] + layout.descents[lastIndex] + layout.leadings[lastIndex]
            let textHeight = max(1, firstTop - lastTop) + lastLineH
            // 章节标题占位 + 正文 + 底部间距
            let headerH: CGFloat = 46
            let totalH = headerH + insets.top + textHeight + insets.bottom

            let pv = ReaderPageView(frame: CGRect(x: 0, y: offset, width: bounds.width, height: totalH))
            pv.layout = layout
            pv.pageIndex = 0
            pv.theme = theme
            pv.settings = settings
            pv.bookTitle = bookTitle
            pv.chapterHighlights = chapterHighlights[ch] ?? []
            pv.speakingRange = (ch == currentChapter) ? speakingRange : nil
            pv.hideHeader = false      // 每章顶部显示章节名
            pv.hideFooter = false
            pv.wholeChapterMode = true
            pv.showChapterTitle = true  // 显示章节名
            scrollView.addSubview(pv)

            chapterViews[ch] = pv
            chapterOffsets[ch] = offset
            chapterHeights[ch] = totalH
            offset += totalH
        }
        scrollView.contentSize = CGSize(width: bounds.width, height: max(offset, bounds.height))

        // 滚动到起始位置
        DispatchQueue.main.async { [weak self] in
            self?.scrollToChapter(self?.startChapter ?? 0, page: self?.startPage ?? 0, animated: false)
        }
    }

    // MARK: - 滚动控制

    /// 当前章节
    var currentChapterIndex: Int {
        let y = scrollView.contentOffset.y + 80
        var result = 0
        for ch in 0..<chapterCount {
            if let off = chapterOffsets[ch], off <= y {
                result = ch
            }
        }
        return result
    }

    /// 当前章内页索引
    var currentPageInChapter: Int {
        let ch = currentChapterIndex
        guard let off = chapterOffsets[ch], let layout = chapterViews[ch]?.layout else { return 0 }
        let relativeY = scrollView.contentOffset.y + 80 - off
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops.first ?? 0
        var page = 0
        for p in layout.pages {
            guard p.firstLine < layout.lineTops.count else { break }
            let pageTop = layout.lineTops[p.firstLine]
            let pageOffset = 46 + insets.top + (firstTop - pageTop)
            if pageOffset <= relativeY { page = layout.pages.firstIndex(where: { $0.firstLine == p.firstLine }) ?? 0 }
        }
        return min(max(0, page), max(0, layout.pageCount - 1))
    }

    func scrollToChapter(_ chapter: Int, page: Int, animated: Bool) {
        let ch = min(max(0, chapter), max(0, chapterCount - 1))
        guard let base = chapterOffsets[ch] else { return }
        var extra: CGFloat = 0
        if let layout = chapterViews[ch]?.layout, page < layout.pages.count, page > 0, page < layout.lineTops.count {
            let insets = layout.metrics.insets
            let firstTop = layout.lineTops.first ?? 0
            let pageTop = layout.lineTops[layout.pages[page].firstLine]
            extra = insets.top + (firstTop - pageTop)
        }
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let y = min(base + extra, maxY)
        scrollView.setContentOffset(CGPoint(x: 0, y: max(0, y)), animated: animated)
    }

    /// 平滑滚动（自动阅读用）
    func scrollBy(_ pixels: CGFloat) -> Bool {
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let newY = min(maxY, scrollView.contentOffset.y + pixels)
        scrollView.setContentOffset(CGPoint(x: 0, y: newY), animated: false)
        return newY >= maxY - 1
    }

    var isAtBottom: Bool {
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        return scrollView.contentOffset.y >= maxY - 1
    }

    func updateTheme(_ theme: ReaderTheme, settings: ReaderSettings) {
        self.theme = theme
        self.settings = settings
        for (_, pv) in chapterViews {
            pv.theme = theme
            pv.settings = settings
        }
        lastBuiltSize = .zero
        setNeedsLayout()
    }

    func updateSpeakingRange(_ range: NSRange?, chapter: Int) {
        speakingRange = range
        currentChapter = chapter
        for (ch, pv) in chapterViews {
            pv.speakingRange = (ch == chapter) ? range : nil
        }
        // 自动滚动到朗读位置
        guard let r = range, let layout = chapterViews[chapter]?.layout, let base = chapterOffsets[chapter] else { return }
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops.first ?? 0
        let page = layout.pageIndex(containingCharOffset: r.location)
        guard page < layout.pages.count else { return }
        let pageTop = layout.lineTops[layout.pages[page].firstLine]
        let targetY = base + 46 + insets.top + (firstTop - pageTop)
        let visibleTop = scrollView.contentOffset.y
        let visibleBottom = visibleTop + scrollView.bounds.height
        if targetY < visibleTop || targetY > visibleBottom - 140 {
            scrollView.setContentOffset(CGPoint(x: 0, y: max(0, targetY - 60)), animated: true)
        }
    }

    /// 跳到指定章节
    func jumpToChapter(_ chapter: Int, page: Int) {
        currentChapter = chapter
        scrollToChapter(chapter, page: page, animated: false)
    }

    // MARK: - 手势

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        onTap?(g.location(in: self))
    }

    @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        let point = g.location(in: scrollView)
        let ch = currentChapterIndex
        guard let pv = chapterViews[ch], let layout = pv.layout, let base = chapterOffsets[ch] else { return }
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops.first ?? 0
        let localY = point.y - base

        var hitLine: Int?
        for i in 0..<layout.lineTops.count {
            let lineY = 46 + insets.top + (firstTop - layout.lineTops[i])
            let lineH = layout.ascents[i] + layout.descents[i] + layout.leadings[i]
            if localY >= lineY && localY <= lineY + lineH {
                hitLine = i
                break
            }
        }
        guard let lineIndex = hitLine, lineIndex < layout.lines.count else { return }
        let lineRange = CTLineGetStringRange(layout.lines[lineIndex])
        let range = NSRange(location: lineRange.location, length: lineRange.length)
        onLongPress?(point, range)
    }
}

extension ReaderScrollContainer: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let ch = currentChapterIndex
        currentChapter = ch
        onScroll?(ch, currentPageInChapter)
    }
}

extension ReaderScrollContainer: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
}