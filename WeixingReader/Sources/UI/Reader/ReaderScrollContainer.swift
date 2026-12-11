import UIKit

/// 上下滚动阅读容器
///
/// 微信读书「上下滚动」模式：
/// - 整个章节内容连续排布，纵向滚动
/// - 也用于自动阅读的滚屏模式
final class ReaderScrollContainer: UIView {

    /// 滚动位置变化（当前字符偏移，用于保存进度）
    var onScroll: ((Int) -> Void)?
    /// 点击
    var onTap: ((CGPoint) -> Void)?
    /// 长按
    var onLongPress: ((CGPoint, NSRange) -> Void)?

    let scrollView = UIScrollView()
    private let contentView = UIView()

    private var chapterLayout: ReaderChapterLayout?
    private var pageViews: [Int: ReaderPageView] = [:]
    private var currentChapter: Int = 0

    private var theme: ReaderTheme = Theme.readerTheme(at: 0)
    private var settings: ReaderSettings = ReaderSettings()
    private var bookTitle: String = ""
    private var highlights: [Highlight] = []
    private var speakingRange: NSRange?
    private var bookProgress: Double = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        isUserInteractionEnabled = true
        backgroundColor = .clear
        scrollView.backgroundColor = .clear
        scrollView.showsVerticalScrollIndicator = true
        scrollView.alwaysBounceVertical = true
        scrollView.delegate = self
        addSubview(scrollView)
        scrollView.addSubview(contentView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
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
        self.settingsValue = settings
        self.bookTitle = bookTitle
        self.highlights = highlights
        self.speakingRangeValue = speakingRange
        self.bookProgressValue = bookProgress
        pageViews.removeAll()
        contentView.subviews.forEach { $0.removeFromSuperview() }
        setNeedsLayout()

        // 滚动到指定页
        DispatchQueue.main.async { [weak self] in
            self?.scrollToPage(initialPage, animated: false)
        }
    }

    private var settingsValue: ReaderSettings = ReaderSettings()
    private var speakingRangeValue: NSRange?
    private var bookProgressValue: Double = 0

    // MARK: - 内容构建

    private var lastBuiltSize: CGSize = .zero
    private var pageHeight: CGFloat = 0

    private func rebuildContentIfNeeded() {
        guard let layout = chapterLayout, bounds.width > 0 else { return }
        if lastBuiltSize == bounds.size && !pageViews.isEmpty { return }
        lastBuiltSize = bounds.size

        pageViews.values.forEach { $0.removeFromSuperview() }
        pageViews.removeAll()

        // 每页占满容器高度（和翻页模式一致的分页）
        let h = bounds.height
        pageHeight = h
        contentView.frame = CGRect(x: 0, y: 0,
                                   width: bounds.width,
                                   height: h * CGFloat(max(1, layout.pageCount)))
        scrollView.contentSize = contentView.bounds.size

        for i in 0..<layout.pageCount {
            let pv = ReaderPageView(frame: CGRect(x: 0, y: h * CGFloat(i), width: bounds.width, height: h))
            pv.layout = layout
            pv.pageIndex = i
            pv.theme = theme
            pv.settings = settingsValue
            pv.bookTitle = bookTitle
            pv.chapterHighlights = highlights
            pv.speakingRange = speakingRangeValue
            pv.bookProgress = bookProgressValue
            // 滚动模式：页眉只在第一页、页脚只在最后一页显示
            pv.hideHeader = (i != 0)
            pv.hideFooter = (i != layout.pageCount - 1)
            contentView.addSubview(pv)
            pageViews[i] = pv
        }
    }

    // MARK: - 滚动控制

    /// 当前页索引
    var currentPageIndex: Int {
        guard pageHeight > 0 else { return 0 }
        return Int(round(scrollView.contentOffset.y / pageHeight))
    }

    func scrollToPage(_ page: Int, animated: Bool) {
        guard pageHeight > 0 else { return }
        let maxPage = max(0, (chapterLayout?.pageCount ?? 1) - 1)
        let target = min(max(0, page), maxPage)
        scrollView.setContentOffset(CGPoint(x: 0, y: pageHeight * CGFloat(target)), animated: animated)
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
        self.settingsValue = settings
        for (_, pv) in pageViews {
            pv.theme = theme
            pv.settings = settings
        }
    }

    func updateSpeakingRange(_ range: NSRange?) {
        speakingRangeValue = range
        for (_, pv) in pageViews {
            pv.speakingRange = range
        }
    }

    // MARK: - 手势

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        onTap?(g.location(in: self))
    }
}

extension ReaderScrollContainer: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let layout = chapterLayout, pageHeight > 0 else { return }
        let page = min(max(0, Int(round(scrollView.contentOffset.y / pageHeight))), max(0, layout.pageCount - 1))
        if page < layout.pages.count {
            onScroll?(layout.pages[page].firstLine)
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
