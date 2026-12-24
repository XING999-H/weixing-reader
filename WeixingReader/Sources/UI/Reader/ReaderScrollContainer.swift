import UIKit

/// 上下滚动阅读容器
///
/// 微信读书式「上下滚动」：
/// - 整本书连续滚动，但**只保留视口附近章节的视图**
/// - 滚动时动态加载新章节、卸载远离视口的章节
/// - 内存占用与章节数无关，只与视口大小有关
final class ReaderScrollContainer: UIView {

    /// 滚动位置变化（章节索引, 章内字符偏移）
    var onScroll: ((Int, Int) -> Void)?
    /// 点击
    var onTap: ((CGPoint) -> Void)?
    /// 长按
    var onLongPress: ((CGPoint, NSRange) -> Void)?
    /// 需要某章布局（返回 nil 表示暂无）
    var layoutProvider: ((Int) -> ReaderChapterLayout?)?
    /// 章节数量
    var chapterCountProvider: (() -> Int)?
    /// 获取某章纯文本长度（用于不建布局就估算高度）
    var chapterLengthProvider: ((Int) -> Int)?
    /// 校准开始/结束通知（用于临时放开布局缓存限制）
    var onCalibrationChange: ((Bool) -> Void)?
    /// 每行容纳的字符数（根据字号和宽度算）
    private var charsPerLine: CGFloat = 20

    let scrollView = UIScrollView()

    /// 每章内容高度（只缓存数字，不持有视图/布局）
    private var chapterHeights: [Int: CGFloat] = [:]
    /// 每章纵向偏移
    private var chapterOffsets: [Int: CGFloat] = [:]
    /// 当前挂载的章节视图（只保留邻近几章）
    private var mountedViews: [Int: ReaderPageView] = [:]

    private var totalChapterCount: Int = 0
    private var currentChapter: Int = 0

    private var theme: ReaderTheme = Theme.readerTheme(at: 0)
    private var settings: ReaderSettings = ReaderSettings()
    private var bookTitle: String = ""
    private var bookID: String = ""

    /// 视口上下各预加载多少屏
    private let prefetchScreens: CGFloat = 1.5
    /// 视口上下各保留多少屏（超出则卸载）
    private let retainedScreens: CGFloat = 3.0

    private var lastBuiltSize: CGSize = .zero
    private var isLayingOut = false
    /// 是否已完成首次定位（之后的 relayout 不再重置位置）
    private var hasJumpedOnce = false
    /// 跳转中：阻断 scrollViewDidScroll 的回写，避免被旧偏移覆盖
    private var isJumping = false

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
        // 关闭自动 contentSize 调整，我们自己控制
        scrollView.contentInsetAdjustmentBehavior = .never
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
        if scrollView.bounds.size != lastBuiltSize {
            relayoutAll()
        }
    }

    // MARK: - 配置

    func configure(chapterCount: Int,
                   startChapter: Int,
                   startPage: Int,
                   theme: ReaderTheme,
                   settings: ReaderSettings,
                   bookTitle: String,
                   bookID: String) {
        self.totalChapterCount = chapterCount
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

    func setHighlights(_ highlights: [Highlight], for chapter: Int) {
        mountedViews[chapter]?.chapterHighlights = highlights
    }

    // MARK: - 布局测量（只算高度，不建视图）

    /// 测量单章高度：优先取布局，取不到就按字符数估算
    private func measureChapter(_ ch: Int) -> CGFloat {
        if let h = chapterHeights[ch] { return h }
        // 优先用字符数估算（不构建 CoreText 布局，极快）
        if let len = chapterLengthProvider?(ch), len > 0 {
            let h = estimateHeight(charCount: len)
            chapterHeights[ch] = h
            return h
        }
        // 退回按一屏估
        chapterHeights[ch] = bounds.height
        return bounds.height
    }

    /// 按字符数估算章节高度
    private func estimateHeight(charCount: Int) -> CGFloat {
        let insets = ReaderPageMetrics.defaultMetrics(for: bounds.size).insets
        let lineH = settings.fontSize * 1.6
        let perLine = max(1, CGFloat(charsPerLine))
        let lines = CGFloat(charCount) / perLine
        let paragraphGap = max(0, CGFloat(charCount) / 112.0) * settings.paragraphSpacing
        return chapterTitleHeight + insets.top + lines * lineH + paragraphGap + insets.bottom
    }

    private func heightForLayout(_ layout: ReaderChapterLayout) -> CGFloat {
        guard !layout.lineTops.isEmpty else { return bounds.height }
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops[0]
        let lastIndex = layout.lineTops.count - 1
        let lastTop = layout.lineTops[lastIndex]
        let lastLineH = layout.ascents[lastIndex] + layout.descents[lastIndex] + layout.leadings[lastIndex]
        let textHeight = max(1, firstTop - lastTop) + lastLineH
        return chapterTitleHeight + insets.top + textHeight + insets.bottom
    }

    private var chapterTitleHeight: CGFloat { ReaderPageView.chapterTitleHeight }

    /// 重建全部偏移表（只测高度，非常轻量）
    private func relayoutAll() {
        guard bounds.width > 0, totalChapterCount > 0, !isLayingOut else { return }
        isLayingOut = true
        defer { isLayingOut = false }
        lastBuiltSize = scrollView.bounds.size
        // 按字号和宽度算每行字符数（中文等宽）
        let usableW = max(1, bounds.width - 22 - 22)
        charsPerLine = max(8, floor(usableW / max(1, settings.fontSize)))

        // 卸载所有视图，避免旧布局残留
        unmountAll()

        chapterOffsets.removeAll()
        var offset: CGFloat = 0
        for ch in 0..<totalChapterCount {
            chapterOffsets[ch] = offset
            offset += measureChapter(ch)
        }
        chapterContentHeight = max(offset, bounds.height)
        scrollView.contentSize = CGSize(width: bounds.width, height: chapterContentHeight)

        // 首次建立时跳回起始位置；之后重排不改变当前阅读位置
        if !hasJumpedOnce {
            hasJumpedOnce = true
            currentChapter = min(max(0, startChapter), max(0, totalChapterCount - 1))
            let startY = max(0, min((chapterOffsets[currentChapter] ?? 0) + offsetForPage(startPage, chapter: currentChapter),
                                 chapterContentHeight - bounds.height))
            scrollView.contentOffset = CGPoint(x: 0, y: startY)
        } else {
            // 保持当前滚动位置
            let curY = scrollView.contentOffset.y
            let maxY = max(0, chapterContentHeight - bounds.height)
            scrollView.contentOffset = CGPoint(x: 0, y: min(curY, maxY))
        }
        updateMountedViews()
    }

    private(set) var chapterContentHeight: CGFloat = 0

    /// 章内页偏移
    private func offsetForPage(_ page: Int, chapter ch: Int) -> CGFloat {
        guard page > 0, let layout = layoutProvider?(ch),
              page < layout.pages.count, !layout.lineTops.isEmpty else { return 0 }
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops[0]
        let pageTop = layout.lineTops[layout.pages[page].firstLine]
        // 加上章节标题高度，与绘制时的 titleOffset 保持一致
        return chapterTitleHeight + insets.top + (firstTop - pageTop)
    }

    // MARK: - 视口与挂载管理

    /// 当前可见的章节范围
    private func visibleChapterRange() -> ClosedRange<Int> {
        guard !chapterOffsets.isEmpty else { return 0...0 }
        let top = scrollView.contentOffset.y
        let bottom = top + bounds.height
        var first = 0
        var last = totalChapterCount - 1
        for ch in 0..<totalChapterCount {
            let chTop = chapterOffsets[ch] ?? 0
            let chBottom = chTop + (chapterHeights[ch] ?? 0)
            if chBottom > top { first = ch; break }
        }
        for ch in stride(from: totalChapterCount - 1, through: 0, by: -1) {
            let chTop = chapterOffsets[ch] ?? 0
            if chTop < bottom { last = ch; break }
        }
        return first...max(first, last)
    }

    /// 按需挂载 / 卸载
    private func updateMountedViews() {
        guard bounds.height > 0 else { return }
        let range = visibleChapterRange()
        let preload = Int(ceil(prefetchScreens))
        let retain = Int(ceil(retainedScreens))
        let keepRange = max(0, range.lowerBound - retain)...min(totalChapterCount - 1, range.upperBound + retain)
        let loadRange = max(0, range.lowerBound - preload)...min(totalChapterCount - 1, range.upperBound + preload)

        // 卸载超出保留范围的
        for (ch, pv) in mountedViews where !keepRange.contains(ch) {
            pv.removeFromSuperview()
            mountedViews.removeValue(forKey: ch)
        }
        // 挂载需要的
        for ch in loadRange where mountedViews[ch] == nil {
            mountChapter(ch)
        }
    }

    private func mountChapter(_ ch: Int) {
        guard ch >= 0, ch < totalChapterCount,
              let layout = layoutProvider?(ch), !layout.lineTops.isEmpty else { return }

        // 用真实布局高度校正（估算值可能有偏差）
        let realH = heightForLayout(layout)
        let oldH = chapterHeights[ch] ?? realH
        if abs(oldH - realH) > 0.5 {
            chapterHeights[ch] = realH
            // 高度变化 → 重排本章及后续所有章节的偏移
            reflowFrom(ch)
        }

        let top = chapterOffsets[ch] ?? 0
        let pv = ReaderPageView(frame: CGRect(x: 0, y: top, width: bounds.width, height: realH))
        pv.layout = layout
        pv.pageIndex = 0
        pv.theme = theme
        pv.settings = settings
        pv.bookTitle = bookTitle
        pv.speakingRange = nil
        pv.hideHeader = false
        pv.hideFooter = false
        pv.wholeChapterMode = true
        pv.showChapterTitle = true
        scrollView.addSubview(pv)
        mountedViews[ch] = pv
    }

    /// 从某章开始重排偏移（保持当前阅读位置不变）
    private func reflowFrom(_ startCh: Int) {
        guard startCh >= 0, startCh < totalChapterCount else { return }
        // 记录重排前的当前章节和相对偏移
        let curCh = currentChapterIndex
        let curTop = chapterOffsets[curCh] ?? 0
        let curRelative = scrollView.contentOffset.y - curTop

        var offset = chapterOffsets[startCh] ?? 0
        for ch in startCh..<totalChapterCount {
            chapterOffsets[ch] = offset
            offset += chapterHeights[ch] ?? bounds.height
            mountedViews[ch]?.frame.origin.y = chapterOffsets[ch] ?? 0
        }
        chapterContentHeight = max(offset, bounds.height)
        scrollView.contentSize = CGSize(width: bounds.width, height: chapterContentHeight)

        // 跳转中不调整位置（否则会覆盖 jumpToChapter 刚设置的目标位置）
        if isJumping { return }
        // 若当前章节在重排范围内，保持阅读位置
        if startCh <= curCh {
            let newTop = chapterOffsets[curCh] ?? 0
            let maxY = max(0, chapterContentHeight - bounds.height)
            let newY = min(max(0, newTop + curRelative), maxY)
            if abs(newY - scrollView.contentOffset.y) > 0.5 {
                scrollView.setContentOffset(CGPoint(x: 0, y: newY), animated: false)
            }
        }
    }

    private func unmountAll() {
        for (_, pv) in mountedViews { pv.removeFromSuperview() }
        mountedViews.removeAll()
    }

    // MARK: - 滚动控制

    var currentChapterIndex: Int {
        guard !chapterOffsets.isEmpty else { return 0 }
        let y = scrollView.contentOffset.y + 80
        var result = 0
        for ch in 0..<totalChapterCount {
            if let off = chapterOffsets[ch], off <= y { result = ch }
        }
        return result
    }

    var currentPageInChapter: Int {
        let ch = currentChapterIndex
        guard let layout = layoutProvider?(ch), let base = chapterOffsets[ch], !layout.lineTops.isEmpty else { return 0 }
        let relativeY = scrollView.contentOffset.y + 80 - base
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops[0]
        var page = 0
        for (idx, p) in layout.pages.enumerated() {
            guard p.firstLine < layout.lineTops.count else { break }
            let pageTop = layout.lineTops[p.firstLine]
            if chapterTitleHeight + insets.top + (firstTop - pageTop) <= relativeY { page = idx }
        }
        return min(max(0, page), max(0, layout.pageCount - 1))
    }

    func jumpToChapter(_ chapter: Int, page: Int) {
        let ch = min(max(0, chapter), max(0, totalChapterCount - 1))
        guard bounds.width > 0, totalChapterCount > 0 else {
            AppLog.info("[Scroll] jump ignored bounds=\(bounds.width)x\(bounds.height) count=\(totalChapterCount)")
            return
        }

        if chapterOffsets.isEmpty { relayoutAll() }
        hasJumpedOnce = true

        // 全量校准真实高度（估算值与实际绘制不一致会让跳转错位）
        calibrateAll()

        isJumping = true
        defer { isJumping = false }
        currentChapter = ch

        guard let base = chapterOffsets[ch] else {
            AppLog.info("[Scroll] jump ch=\(ch) no offset")
            return
        }
        let extra = offsetForPage(max(0, page), chapter: ch)
        let maxY = max(0, chapterContentHeight - bounds.height)
        let y = min(max(0, base + extra), maxY)
        scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        updateMountedViews()
        // 挂载可能触发 reflow，最后再校正一次，确保精确落在目标位置
        let finalMaxY = max(0, chapterContentHeight - bounds.height)
        scrollView.setContentOffset(CGPoint(x: 0, y: min(max(0, y), finalMaxY)), animated: false)
        AppLog.info("[Scroll] jump ch=\(ch) page=\(page) base=\(Int(base)) extra=\(Int(extra)) y=\(Int(y)) maxY=\(Int(maxY)) total=\(Int(chapterContentHeight))")
    }

    private func calibrateAll() {
        guard bounds.width > 0, totalChapterCount > 0 else { return }
        onCalibrationChange?(true)
        defer { onCalibrationChange?(false) }
        for ch in 0..<totalChapterCount {
            guard let layout = layoutProvider?(ch), !layout.lineTops.isEmpty else { continue }
            chapterHeights[ch] = heightForLayout(layout)
        }
        // 重排全部偏移
        var offset: CGFloat = 0
        for ch in 0..<totalChapterCount {
            chapterOffsets[ch] = offset
            offset += chapterHeights[ch] ?? bounds.height
            mountedViews[ch]?.frame.origin.y = chapterOffsets[ch] ?? 0
        }
        chapterContentHeight = max(offset, bounds.height)
        scrollView.contentSize = CGSize(width: bounds.width, height: chapterContentHeight)
    }

    func scrollToChapter(_ chapter: Int, page: Int, animated: Bool) {
        let ch = min(max(0, chapter), max(0, totalChapterCount - 1))
        guard let base = chapterOffsets[ch] else { return }
        let extra = offsetForPage(page, chapter: ch)
        let maxY = max(0, chapterContentHeight - bounds.height)
        let y = min(max(0, base + extra), maxY)
        scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: animated)
    }

    /// 平滑滚动（自动阅读用），返回是否到底
    func scrollBy(_ pixels: CGFloat) -> Bool {
        let maxY = max(0, chapterContentHeight - bounds.height)
        let newY = min(maxY, scrollView.contentOffset.y + pixels)
        scrollView.setContentOffset(CGPoint(x: 0, y: newY), animated: false)
        updateMountedViews()
        return newY >= maxY - 1
    }

    var isAtBottom: Bool {
        let maxY = max(0, chapterContentHeight - bounds.height)
        return scrollView.contentOffset.y >= maxY - 1
    }

    func updateTheme(_ theme: ReaderTheme, settings: ReaderSettings) {
        self.theme = theme
        self.settings = settings
        // 主题/字号变化：高度全变，需要重新测量
        chapterHeights.removeAll()
        lastBuiltSize = .zero
        relayoutAll()
    }

    func updateSpeakingRange(_ range: NSRange?, chapter: Int) {
        // 只更新挂载中的视图，避免持有全书高亮
        for (ch, pv) in mountedViews {
            pv.speakingRange = (ch == chapter) ? range : nil
        }
        guard let r = range, let layout = layoutProvider?(chapter), let base = chapterOffsets[chapter],
              !layout.lineTops.isEmpty else { return }
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops[0]
        let page = layout.pageIndex(containingCharOffset: r.location)
        guard page < layout.pages.count else { return }
        let pageTop = layout.lineTops[layout.pages[page].firstLine]
        let targetY = base + chapterTitleHeight + insets.top + (firstTop - pageTop)
        let visibleTop = scrollView.contentOffset.y
        let visibleBottom = visibleTop + bounds.height
        if targetY < visibleTop || targetY > visibleBottom - 140 {
            scrollView.setContentOffset(CGPoint(x: 0, y: max(0, targetY - 60)), animated: true)
        }
    }

    // MARK: - 手势

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        onTap?(g.location(in: self))
    }

    @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        let point = g.location(in: scrollView)
        let ch = currentChapterIndex
        guard let layout = layoutProvider?(ch), let base = chapterOffsets[ch], !layout.lineTops.isEmpty else { return }
        let insets = layout.metrics.insets
        let firstTop = layout.lineTops[0]
        let localY = point.y - base

        var hitLine: Int?
        for i in 0..<layout.lineTops.count {
            let lineY = chapterTitleHeight + insets.top + (firstTop - layout.lineTops[i])
            let lineH = layout.ascents[i] + layout.descents[i] + layout.leadings[i]
            if localY >= lineY && localY <= lineY + lineH {
                hitLine = i
                break
            }
        }
        guard let lineIndex = hitLine, lineIndex < layout.lines.count else { return }
        let lineRange = CTLineGetStringRange(layout.lines[lineIndex])
        // CTLine 返回显示文本下标（段首含全角空格），转回原文偏移
        let rawStart = layout.originalOffset(forDisplay: lineRange.location)
        let rawEnd = layout.originalOffset(forDisplay: lineRange.location + lineRange.length)
        let range = NSRange(location: rawStart, length: max(0, rawEnd - rawStart))
        onLongPress?(point, range)
    }
}

extension ReaderScrollContainer: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isJumping else { return }
        updateMountedViews()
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
