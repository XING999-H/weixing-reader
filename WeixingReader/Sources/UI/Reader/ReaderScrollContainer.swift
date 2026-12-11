import UIKit

/// 上下滚动阅读容器
///
/// 微信读书「上下滚动」模式：
/// - **整章内容连续渲染**，没有页的概念，因此没有页间空白
/// - 纵向自由滚动
/// - 也用于自动阅读的滚屏模式
final class ReaderScrollContainer: UIView {

    /// 滚动位置变化（用于保存进度）
    var onScroll: ((Int) -> Void)?
    /// 点击
    var onTap: ((CGPoint) -> Void)?
    /// 长按
    var onLongPress: ((CGPoint, NSRange) -> Void)?

    let scrollView = UIScrollView()
    /// 整章内容视图（一个 pageView 覆盖全章）
    private var contentPageView: ReaderPageView?

    private var chapterLayout: ReaderChapterLayout?
    private var currentChapter: Int = 0

    private var theme: ReaderTheme = Theme.readerTheme(at: 0)
    private var settings: ReaderSettings = ReaderSettings()
    private var bookTitle: String = ""
    private var highlights: [Highlight] = []
    private var speakingRange: NSRange?
    private var bookProgress: Double = 0

    /// 整章内容的真实高度
    private(set) var chapterContentHeight: CGFloat = 0
    /// 每页起始偏移（仅用于页码定位）
    private var pageOffsets: [CGFloat] = []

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
        rebuildContentIfNeeded()
    }

    // MARK: - 配置

    func configure(layout: ReaderChapterLayout,
                   chapterIndex: Int,
                   theme: ReaderTheme,
                   settings: ReaderSettings,
                   bookTitle: String,
                   highlights: [Highlight],
                   speakingRange: NSRange?,
                   bookProgress: Double,
                   initialPage: Int) {
        self.chapterLayout = layout
        self.currentChapter = chapterIndex
        self.theme = theme
        self.settings = settings
        self.bookTitle = bookTitle
        self.highlights = highlights
        self.speakingRange = speakingRange
        self.bookProgress = bookProgress

        contentPageView?.removeFromSuperview()
        contentPageView = nil
        lastBuiltSize = .zero
        setNeedsLayout()

        DispatchQueue.main.async { [weak self] in
            self?.scrollToPage(initialPage, animated: false)
        }
    }

    // MARK: - 内容构建

    private var lastBuiltSize: CGSize = .zero

    private func rebuildContentIfNeeded() {
        guard let layout = chapterLayout, bounds.width > 0 else { return }
        if lastBuiltSize == bounds.size && contentPageView != nil { return }
        lastBuiltSize = bounds.size

        contentPageView?.removeFromSuperview()

        let insets = layout.metrics.insets
        guard !layout.lineTops.isEmpty else { return }

        // 整章内容高度：从第一行顶部到最后一行底部
        let firstTop = layout.lineTops[0]
        let lastIndex = layout.lineTops.count - 1
        let lastTop = layout.lineTops[lastIndex]
        let lastLineH = layout.ascents[lastIndex] + layout.descents[lastIndex] + layout.leadings[lastIndex]
        // lineTops 在 CoreText 坐标中向下递减
        let textHeight = max(1, firstTop - lastTop) + lastLineH
        let totalH = insets.top + textHeight + insets.bottom
        chapterContentHeight = totalH

        // 用一个覆盖整章的 pageView
        let pv = ReaderPageView(frame: CGRect(x: 0, y: 0, width: bounds.width, height: totalH))
        pv.layout = layout
        pv.pageIndex = 0
        pv.theme = theme
        pv.settings = settings
        pv.bookTitle = bookTitle
        pv.chapterHighlights = highlights
        pv.speakingRange = speakingRange
        pv.bookProgress = bookProgress
        // 滚动模式：页眉只在顶部显示，页脚只在底部显示
        pv.hideHeader = false
        pv.hideFooter = false
        pv.wholeChapterMode = true   // 新增：绘制整章而非单页
        scrollView.addSubview(pv)
        scrollView.contentSize = CGSize(width: bounds.width, height: totalH)
        contentPageView = pv

        // 计算每页起始偏移（用于页码和跳转）
        pageOffsets.removeAll()
        for page in layout.pages {
            guard page.firstLine < layout.lineTops.count else {
                pageOffsets.append(0)
                continue
            }
            let pageTop = layout.lineTops[page.firstLine]
            let offset = insets.top + (firstTop - pageTop)
            pageOffsets.append(max(0, offset))
        }
    }

    // MARK: - 滚动控制

    /// 当前页索引（用于进度显示）
    var currentPageIndex: Int {
        guard !pageOffsets.isEmpty else { return 0 }
        let y = scrollView.contentOffset.y + bounds.height * 0.35
        var result = 0
        for i in 0..<pageOffsets.count where pageOffsets[i] <= y {
            result = i
        }
        return result
    }

    func scrollToPage(_ page: Int, animated: Bool) {
        guard !pageOffsets.isEmpty else { return }
        let target = min(max(0, page), pageOffsets.count - 1)
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let y = min(pageOffsets[target], maxY)
        scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: animated)
    }

    /// 平滑滚动（自动阅读用）：按像素推进
    func scrollBy(_ pixels: CGFloat) {
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let newY = min(maxY, scrollView.contentOffset.y + pixels)
        scrollView.setContentOffset(CGPoint(x: 0, y: newY), animated: false)
    }

    /// 是否已滚动到内容底部
    var isAtBottom: Bool {
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        return scrollView.contentOffset.y >= maxY - 1
    }

    func updateTheme(_ theme: ReaderTheme, settings: ReaderSettings) {
        self.theme = theme
        self.settings = settings
        contentPageView?.theme = theme
        contentPageView?.settings = settings
        lastBuiltSize = .zero
        setNeedsLayout()
    }

    func updateSpeakingRange(_ range: NSRange?) {
        speakingRange = range
        contentPageView?.speakingRange = range
        // 朗读时自动滚动到高亮位置
        guard let layout = chapterLayout, let r = range, !layout.lineTops.isEmpty else { return }
        let page = layout.pageIndex(containingCharOffset: r.location)
        if page < layout.pages.count, page < pageOffsets.count {
            let targetY = pageOffsets[page]
            let visibleTop = scrollView.contentOffset.y
            let visibleBottom = visibleTop + scrollView.bounds.height
            // 只在目标不可见时才滚动
            if targetY < visibleTop || targetY > visibleBottom - 120 {
                scrollView.setContentOffset(CGPoint(x: 0, y: max(0, targetY - 60)), animated: true)
            }
        }
    }

    // MARK: - 手势

    @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let layout = chapterLayout else { return }
        let point = g.location(in: self)
        // 计算点击位置对应的行和字符范围
        let y = point.y
        var hitLine: Int?
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops.first ?? 0
        for i in 0..<layout.lineTops.count {
            let lineY = insets.top + (firstTop - layout.lineTops[i])
            let lineH = layout.ascents[i] + layout.descents[i] + layout.leadings[i]
            if y >= lineY && y <= lineY + lineH {
                hitLine = i
                break
            }
        }
        guard let lineIndex = hitLine, lineIndex < layout.lines.count else { return }
        let line = layout.lines[lineIndex]
        let lineRange = CTLineGetStringRange(line)
        let range = NSRange(location: lineRange.location, length: lineRange.length)
        onLongPress?(point, range)
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        let point = g.location(in: self)
        onTap?(point)
    }
}

extension ReaderScrollContainer: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let layout = chapterLayout else { return }
        let page = currentPageIndex
        if page < layout.pages.count {
            onScroll?(layout.pages[page].charStart)
        }
    }
}

extension ReaderScrollContainer: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // 允许点击与滚动同时识别
        return true
    }
}
