import UIKit
import CoreText

/// 阅读页位置：第几章第几页
struct ReaderPageLocation: Equatable {
    var chapterIndex: Int
    var pageIndex: Int
}

/// 一页在章节内的字符范围与行范围
struct ReaderPageRange {
    let firstLine: Int
    let lastLine: Int          // 不含
    let charStart: Int
    let charEnd: Int           // 不含
    let pageTop: CGFloat       // CoreText 坐标系（y 向上）中页面顶部位置
}

/// 阅读区排版参数
struct ReaderPageMetrics {
    let contentSize: CGSize
    let insets: UIEdgeInsets

    static func defaultMetrics(for size: CGSize) -> ReaderPageMetrics {
        let insets = UIEdgeInsets(top: 72, left: 22, bottom: 60, right: 22)
        let contentSize = CGSize(width: max(size.width - insets.left - insets.right, 40),
                                 height: max(size.height - insets.top - insets.bottom, 40))
        return ReaderPageMetrics(contentSize: contentSize, insets: insets)
    }
}

/// 单章排版结果：整章用 CoreText 一次性排版，再按行切页，保证跨页段落缩进与标点正确
final class ReaderChapterLayout {
    let chapterIndex: Int
    let chapterTitle: String
    let attributedText: NSAttributedString
    let pages: [ReaderPageRange]
    let metrics: ReaderPageMetrics
    /// 显示文本（段首含两个全角空格）到原文边界的映射
    let displayToOriginal: [Int]
    /// 原文边界到显示文本边界的映射
    let originalToDisplay: [Int]

    let lines: [CTLine]
    let origins: [CGPoint]
    let ascents: [CGFloat]
    let descents: [CGFloat]
    let leadings: [CGFloat]
    let lineTops: [CGFloat]

    var pageCount: Int { pages.count }

    init(chapterIndex: Int,
         chapterTitle: String,
         attributedText: NSAttributedString,
         pages: [ReaderPageRange],
         metrics: ReaderPageMetrics,
         lines: [CTLine],
         origins: [CGPoint],
         ascents: [CGFloat],
         descents: [CGFloat],
         leadings: [CGFloat],
         lineTops: [CGFloat],
         displayToOriginal: [Int],
         originalToDisplay: [Int]) {
        self.chapterIndex = chapterIndex
        self.chapterTitle = chapterTitle
        self.attributedText = attributedText
        self.pages = pages
        self.metrics = metrics
        self.lines = lines
        self.origins = origins
        self.ascents = ascents
        self.descents = descents
        self.leadings = leadings
        self.lineTops = lineTops
        self.displayToOriginal = displayToOriginal
        self.originalToDisplay = originalToDisplay
    }

    func originalOffset(forDisplay index: Int) -> Int {
        guard !displayToOriginal.isEmpty else { return max(0, index) }
        return displayToOriginal[max(0, min(index, displayToOriginal.count - 1))]
    }

    func displayOffset(forOriginal index: Int) -> Int {
        guard !originalToDisplay.isEmpty else { return max(0, index) }
        return originalToDisplay[max(0, min(index, originalToDisplay.count - 1))]
    }

    func displayRange(forOriginal range: NSRange) -> NSRange {
        let start = displayOffset(forOriginal: range.location)
        let end = displayOffset(forOriginal: range.location + range.length)
        return NSRange(location: start, length: max(0, end - start))
    }

    func pageIndex(containingCharOffset offset: Int) -> Int {
        guard !pages.isEmpty else { return 0 }
        for (index, page) in pages.enumerated() {
            if offset < page.charEnd {
                return max(0, index)
            }
        }
        return pages.count - 1
    }
}

enum ReaderLayoutBuilder {

    /// 每个正文段落前插入两个全角空格做首行缩进（从文字层面缩进，避免 justified 对齐吃缩进）。
    /// 返回显示富文本 + “显示→原文”和“原文→显示”的边界映射，高亮/朗读/书签仍用原文偏移。
    static func makeDisplayText(chapter: Chapter,
                                theme: ReaderTheme,
                                settings: ReaderSettings) -> (attributed: NSAttributedString, displayToOriginal: [Int], originalToDisplay: [Int]) {
        let raw = chapter.text
        let nsRaw = raw as NSString
        let rawLen = nsRaw.length
        let indentOn = settings.firstLineIndent >= 0.5
        let fullTitle = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let bareTitle = fullTitle.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).replacingOccurrences(of: " ", with: "　")
        let lines = raw.components(separatedBy: .newlines)
        // 开头要隐藏的章节题名/空行（原文区间）
        var hiddenRanges: [NSRange] = []
        var scan = 0
        for line in lines {
            let length = (line as NSString).length
            if length == 0 { break }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let clean = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            let isHeading = trimmed.hasPrefix("#") || clean == bareTitle || clean.replacingOccurrences(of: "　", with: " ") == fullTitle
            if trimmed.isEmpty || isHeading {
                hiddenRanges.append(NSRange(location: scan, length: min(length + 1, rawLen - scan)))
                scan += length + 1
                if isHeading { break }
            } else { break }
        }
        // 构建显示文本与映射（UTF-16 边界）
        let display = NSMutableString()
        var displayToOriginal: [Int] = []
        var originalToDisplay: [Int] = Array(repeating: 0, count: rawLen + 1)
        var r = 0
        while r < rawLen {
            let ch = nsRaw.character(at: r)
            let atLineStart: Bool = r == 0 ? true : { let prev = nsRaw.character(at: r - 1); return prev == 10 || prev == 13 }()
            let inHidden = hiddenRanges.contains { r >= $0.location && r < $0.location + $0.length }
            if atLineStart && indentOn && !inHidden && ch != 10 && ch != 13 {
                var k = r
                var nonBlank = false
                while k < rawLen {
                    let c = nsRaw.character(at: k)
                    if c == 10 || c == 13 { break }
                    if c != 32 && c != 9 && c != 0x3000 { nonBlank = true; break }
                    k += 1
                }
                if nonBlank {
                    for _ in 0..<2 {
                        originalToDisplay[r] = display.length
                        displayToOriginal.append(r)
                        display.append("　")
                    }
                }
            }
            originalToDisplay[r] = display.length
            display.append(nsRaw.substring(with: NSRange(location: r, length: 1)))
            displayToOriginal.append(r)
            r += 1
        }
        originalToDisplay[rawLen] = display.length
        displayToOriginal.append(rawLen)

        let style = NSMutableParagraphStyle()
        style.lineSpacing = settings.lineSpacing + settings.fontSize * 0.12
        style.paragraphSpacing = settings.paragraphSpacing
        style.firstLineHeadIndent = 0
        style.headIndent = 0
        style.alignment = .justified
        style.lineBreakMode = .byWordWrapping
        let base = settings.font()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: base,
            .foregroundColor: theme.text,
            .paragraphStyle: style,
            .kern: settings.fontSize * 0.01
        ]
        let result = NSMutableAttributedString(string: display as String, attributes: attributes)
        let hiddenStyle = NSMutableParagraphStyle()
        hiddenStyle.minimumLineHeight = 1
        hiddenStyle.maximumLineHeight = 1
        hiddenStyle.lineSpacing = 0
        hiddenStyle.paragraphSpacing = 0
        hiddenStyle.paragraphSpacingBefore = 0
        let hiddenAttrs: [NSAttributedString.Key: Any] = [
            .font: base.withSize(1),
            .foregroundColor: UIColor.clear,
            .paragraphStyle: hiddenStyle,
            .kern: 0
        ]
        for hr in hiddenRanges {
            let dstart = originalToDisplay[hr.location]
            let dend = originalToDisplay[hr.location + hr.length]
            let dr = NSRange(location: dstart, length: max(0, dend - dstart))
            if dr.location + dr.length <= result.length { result.setAttributes(hiddenAttrs, range: dr) }
        }
        return (result, displayToOriginal, originalToDisplay)
    }

    static func makeAttributedText(chapter: Chapter,
                                   theme: ReaderTheme,
                                   settings: ReaderSettings) -> NSAttributedString {
        return makeDisplayText(chapter: chapter, theme: theme, settings: settings).attributed
    }

    static func build(chapter: Chapter,
                      chapterIndex: Int,
                      theme: ReaderTheme,
                      settings: ReaderSettings,
                      metrics: ReaderPageMetrics,
                      bookTitle: String,
                      bookProgress: Double) -> ReaderChapterLayout? {
        let contentSize = metrics.contentSize
        guard contentSize.width > 20, contentSize.height > 20 else { return nil }
        let display = makeDisplayText(chapter: chapter, theme: theme, settings: settings)
        let attributed = display.attributed
        guard attributed.length > 0 else { return nil }

        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let hugeHeight: CGFloat = 2_000_000
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: contentSize.width, height: hugeHeight), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)

        let linesCF = CTFrameGetLines(frame)
        let lineCount = CFArrayGetCount(linesCF)
        var lines: [CTLine] = []
        lines.reserveCapacity(lineCount)
        for index in 0..<lineCount {
            guard let pointer = CFArrayGetValueAtIndex(linesCF, index) else { continue }
            let line = Unmanaged<CTLine>.fromOpaque(pointer).takeUnretainedValue()
            lines.append(line)
        }
        guard !lines.isEmpty else { return nil }

        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)

        var ascents = [CGFloat](repeating: 0, count: lines.count)
        var descents = [CGFloat](repeating: 0, count: lines.count)
        var leadings = [CGFloat](repeating: 0, count: lines.count)
        var lineTops = [CGFloat](repeating: 0, count: lines.count)
        for (index, line) in lines.enumerated() {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            ascents[index] = ascent
            descents[index] = descent
            leadings[index] = leading
            lineTops[index] = origins[index].y + ascent + leading
        }

        // 章节首页的大标题区额外占用高度；首页正文只排与普通页相同的行数。
        let contentHeight = contentSize.height
        let firstPageContentHeight = max(80, contentHeight - ReaderPageView.chapterTitleHeight)
        var pages: [ReaderPageRange] = []
        var pageFirstLine = 0
        var pageTop = lineTops[0]

        func makePage(first: Int, last: Int) -> ReaderPageRange {
            let firstRange = CTLineGetStringRange(lines[first])
            let lastRange = CTLineGetStringRange(lines[last - 1])
            let start = display.displayToOriginal[max(0, min(firstRange.location, display.displayToOriginal.count - 1))]
            let end = display.displayToOriginal[max(0, min(lastRange.location + lastRange.length, display.displayToOriginal.count - 1))]
            return ReaderPageRange(firstLine: first,
                                   lastLine: last,
                                   charStart: start,
                                   charEnd: max(start, end),
                                   pageTop: lineTops[first])
        }

        for index in 1..<lines.count {
            let lineBottom = origins[index].y - descents[index]
            let used = pageTop - lineBottom
            let limit = pageFirstLine == 0 ? firstPageContentHeight : contentHeight
            if used > limit {
                pages.append(makePage(first: pageFirstLine, last: index))
                pageFirstLine = index
                pageTop = lineTops[index]
            }
        }
        if pageFirstLine < lines.count {
            pages.append(makePage(first: pageFirstLine, last: lines.count))
        }
        guard !pages.isEmpty else { return nil }

        return ReaderChapterLayout(chapterIndex: chapterIndex,
                                   chapterTitle: chapter.title,
                                   attributedText: attributed,
                                   pages: pages,
                                   metrics: metrics,
                                   lines: lines,
                                   origins: origins,
                                   ascents: ascents,
                                   descents: descents,
                                   leadings: leadings,
                                   lineTops: lineTops,
                                   displayToOriginal: display.displayToOriginal,
                                   originalToDisplay: display.originalToDisplay)
    }
}

/// 单页视图：CoreText 绘制正文，负责点击分区与长按取词
final class ReaderPageView: UIView {
    /// 章节标题区域高度（绘制与测量必须用同一值，否则偏移错位）
    static let chapterTitleHeight: CGFloat = 148

    var layout: ReaderChapterLayout? {
        didSet {
            selectedRange = nil
            setNeedsDisplay()
        }
    }
    var pageIndex: Int = 0 {
        didSet { setNeedsDisplay() }
    }
    var theme: ReaderTheme = Theme.readerThemes[0] {
        didSet { setNeedsDisplay() }
    }
    var settings: ReaderSettings = ReaderSettings() {
        didSet { setNeedsDisplay() }
    }
    var bookTitle: String = ""
    var chapterHighlights: [Highlight] = [] {
        didSet { setNeedsDisplay() }
    }
    var speakingRange: NSRange? {
        didSet { setNeedsDisplay() }
    }
    /// 滚屏模式的垂直滚动偏移（像素），正数表示内容向上移动
    var scrollOffset: CGFloat = 0 {
        didSet { setNeedsDisplay() }
    }
    /// 是否隐藏页眉（滚动模式下只在第一页显示）
    var hideHeader: Bool = false {
        didSet { setNeedsDisplay() }
    }
    /// 是否隐藏页脚（滚动模式下只在最后一页显示）
    var hideFooter: Bool = false {
        didSet { setNeedsDisplay() }
    }
    /// 滚动模式：绘制整章而非单页
    var wholeChapterMode: Bool = false {
        didSet { setNeedsDisplay() }
    }
    /// 是否在顶部显示章节名（滚动模式）
    var showChapterTitle: Bool = false {
        didSet { setNeedsDisplay() }
    }
    var bookProgress: Double = 0 {
        didSet { setNeedsDisplay() }
    }
    var onTap: ((CGPoint) -> Void)?
    var onLongPress: ((CGPoint, NSRange) -> Void)?

    private var selectedRange: NSRange?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isMultipleTouchEnabled = false
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        addGestureRecognizer(longPress)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showSelection(_ range: NSRange) {
        selectedRange = range
        setNeedsDisplay()
    }

    func clearSelection() {
        selectedRange = nil
        setNeedsDisplay()
    }

    private var contentRect: CGRect {
        guard let layout = layout else { return bounds }
        let insets = layout.metrics.insets
        return CGRect(x: insets.left,
                      y: insets.top,
                      width: bounds.width - insets.left - insets.right,
                      height: bounds.height - insets.top - insets.bottom)
    }

    // MARK: - 点击 / 长按

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        onTap?(gesture.location(in: self))
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let layout = layout else { return }
        let point = gesture.location(in: self)
        guard contentRect.contains(point), pageIndex < layout.pages.count else { return }
        let page = layout.pages[pageIndex]

        var hitLine: Int?
        for lineIndex in page.firstLine..<page.lastLine {
            let baseline = baselineY(forLine: lineIndex, page: page)
            let top = baseline - layout.ascents[lineIndex] - layout.leadings[lineIndex]
            let bottom = baseline + layout.descents[lineIndex]
            if point.y >= top && point.y <= bottom {
                hitLine = lineIndex
                break
            }
        }
        guard let lineIndex = hitLine else { return }
        let line = layout.lines[lineIndex]
        let linePoint = CGPoint(x: max(0, point.x - contentRect.minX), y: 0)
        var stringIndex = CTLineGetStringIndexForPosition(line, linePoint)
        if stringIndex == kCFNotFound {
            stringIndex = CTLineGetStringRange(line).location
        }
        stringIndex = max(0, min(stringIndex, layout.attributedText.length - 1))
        // 显示文本（段首两枚全角空格）→ 原文偏移
        stringIndex = layout.originalOffset(forDisplay: stringIndex)

        let nsText = layout.attributedText.string as NSString
        var paragraphStart = stringIndex
        while paragraphStart > 0 {
            let ch = nsText.character(at: paragraphStart - 1)
            if ch == 10 { break }   // \n
            paragraphStart -= 1
        }
        var paragraphEnd = stringIndex
        while paragraphEnd < nsText.length {
            let ch = nsText.character(at: paragraphEnd)
            paragraphEnd += 1
            if ch == 10 { break }
        }
        if paragraphEnd <= paragraphStart { return }
        let rawStart = layout.originalOffset(forDisplay: paragraphStart)
        let rawEnd = layout.originalOffset(forDisplay: paragraphEnd)
        let range = NSRange(location: rawStart, length: max(0, rawEnd - rawStart))
        onLongPress?(point, range)
    }

    // MARK: - 绘制

    private func baselineY(forLine lineIndex: Int, page: ReaderPageRange) -> CGFloat {
        guard let layout = layout else { return 0 }
        let lineTop = layout.lineTops[lineIndex]
        // 整章模式下滚动由 UIScrollView 负责，不需要额外偏移
        let extraOffset: CGFloat = wholeChapterMode ? 0 : scrollOffset
        // 章节标题占用的额外高度（让正文整体下移，与标题不重叠）
        // 带大标题的根页面（单页首页/滚动章节顶部）都为标题区留足高度
        let hasChapterTitle = showChapterTitle || (!wholeChapterMode && pageIndex == 0)
        let titleOffset: CGFloat = hasChapterTitle ? ReaderPageView.chapterTitleHeight : 0
        return titleOffset + layout.metrics.insets.top + (page.pageTop - lineTop) + layout.ascents[lineIndex] - extraOffset
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(),
              let layout = layout,
               wholeChapterMode || (pageIndex >= 0 && pageIndex < layout.pages.count) else {
            return
        }
        // 滚动模式：用伪 page 覆盖整章
        let page: ReaderPageRange = wholeChapterMode
            ? ReaderPageRange(firstLine: 0,
                                lastLine: layout.lines.count,
                                charStart: 0,
                                charEnd: layout.attributedText.length,
                                pageTop: layout.lineTops.first ?? 0)
            : layout.pages[pageIndex]
        let insets = layout.metrics.insets
        let content = contentRect

        theme.background.setFill()
        context.fill(bounds)

        // 章节起始页的独立标题区：小号章节号 + 较大章名，与正文留开一块呼吸空间。
        // 后续页只保留轻量页眉；滚动模式在章节顶部同样用同一套尺寸。
        let showPageChapterTitle = !wholeChapterMode && pageIndex == 0
        if showChapterTitle || showPageChapterTitle {
            let fullTitle = layout.chapterTitle
            let headFont = Fonts.medium(16)
            let nameFont = settings.fontFamily.displayFont(size: settings.fontSize + 10)
            let ink = theme.isDark ? theme.text : UIColor(hex: 0x1E1E1E)
            let titleWidth = bounds.width - insets.left - insets.right
            var remaining = fullTitle
            let dots = fullTitle.range(of: " ")
            if let dots = dots {
                let head = String(fullTitle[..<dots.lowerBound])
                if head.hasPrefix("第") { remaining = String(fullTitle[dots.upperBound...]) }
                let headRect = CGRect(x: insets.left, y: insets.top - 2, width: titleWidth, height: 23)
                (head as NSString).draw(in: headRect, withAttributes: [.font: headFont, .foregroundColor: theme.secondaryText])
            }
            let titleRect = CGRect(x: insets.left, y: insets.top + 30, width: titleWidth, height: 36)
            (remaining as NSString).draw(in: titleRect, withAttributes: [.font: nameFont, .foregroundColor: ink])
        }
        if !wholeChapterMode && pageIndex > 0 && !hideHeader {
            let shortTitle = layout.chapterTitle.replacingOccurrences(of: " ", with: "  ")
            (shortTitle as NSString).draw(at: CGPoint(x: insets.left, y: insets.top - 38), withAttributes: [.font: Fonts.regular(11), .foregroundColor: theme.secondaryText])
        }
        // 页脚保留轻量页码，标题区与正文留有独立呼吸空间。
        if !hideFooter && !wholeChapterMode {
            let foot = Fonts.regular(11)
            let ink = theme.secondaryText
            if !wholeChapterMode {
                let progress = "\(max(1, min(100, Int((bookProgress * 100).rounded()))))%"
                let size = (progress as NSString).size(withAttributes: [.font: foot, .foregroundColor: ink])
                (progress as NSString).draw(at: CGPoint(x: insets.right + content.width - size.width, y: bounds.height - insets.bottom + 18), withAttributes: [.font: foot, .foregroundColor: ink])
            }
        }
        // 正文层：翻转坐标系后用 CTLine 绘制
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        let flippedHeight = bounds.height
        // 整章模式裁剪到整个视图高度，普通模式裁剪到单页内容区
        let clipH = wholeChapterMode ? (flippedHeight - insets.top) : content.height
        let clipRect = CGRect(x: insets.left,
                              y: insets.bottom,
                              width: content.width,
                              height: clipH)

        drawRanges(in: layout, page: page, context: context)

        for lineIndex in page.firstLine..<page.lastLine {
            let baseline = baselineY(forLine: lineIndex, page: page)
            let flippedBaseline = flippedHeight - baseline
            context.textPosition = CGPoint(x: insets.left, y: flippedBaseline)
            CTLineDraw(layout.lines[lineIndex], context)
        }
        context.restoreGState()
    }

    private func drawRanges(in layout: ReaderChapterLayout, page: ReaderPageRange, context: CGContext) {
        var ranges: [(NSRange, UIColor)] = []
        func addRaw(_ raw: NSRange, _ c: UIColor) { ranges.append((layout.displayRange(forOriginal: raw), c)) }
        for highlight in chapterHighlights where highlight.chapterIndex == layout.chapterIndex {
            addRaw(NSRange(location: highlight.start, length: max(0, highlight.end - highlight.start)), ReaderPageView.highlightColors[min(highlight.colorIndex, ReaderPageView.highlightColors.count - 1)])
        }
        if let selected = selectedRange {
            addRaw(selected, UIColor(hex: 0x5B8FF9, alpha: 0.28))
        }
        if let speaking = speakingRange {
            addRaw(speaking, UIColor(hex: 0x07C160, alpha: 0.22))
        }
        guard !ranges.isEmpty else { return }

        let textLength = layout.attributedText.length
        for lineIndex in page.firstLine..<page.lastLine {
            let line = layout.lines[lineIndex]
            let lineRange = CTLineGetStringRange(line)
            guard lineRange.length > 0 else { continue }
            let lineStart = max(0, lineRange.location)
            let lineEnd = min(textLength, lineRange.location + lineRange.length)
            guard lineEnd > lineStart else { continue }
            let baseline = baselineY(forLine: lineIndex, page: page)
            let ascent = layout.ascents[lineIndex]
            let descent = layout.descents[lineIndex]
            let leading = layout.leadings[lineIndex]

            for (range, color) in ranges {
                let start = max(range.location, lineStart)
                let end = min(range.location + range.length, lineEnd)
                guard end > start else { continue }
                let startX = CTLineGetOffsetForStringIndex(line, start, nil)
                let endX = CTLineGetOffsetForStringIndex(line, end, nil)
                guard endX > startX else { continue }
                // 注意：drawRanges 的 context 已被 draw() 翻转（y 轴向上，原点左下角）
                // 因此这里直接使用 CoreText 坐标，不能再做 flippedHeight - 翻转
                // CoreText 坐标系里：
                //   基线 y = baseline
                //   行框顶部 = baseline - ascent
                //   行框底部 = baseline + descent
                let rect = CGRect(x: layout.metrics.insets.left + startX,
                                  y: bounds.height - (baseline + descent + leading / 2),
                                  width: endX - startX,
                                  height: ascent + descent + leading)
                context.setFillColor(color.cgColor)
                context.fill(rect)
            }
        }
    }

    static let highlightColors: [UIColor] = [
        UIColor(hex: 0xFFD666, alpha: 0.55),
        UIColor(hex: 0x7ED321, alpha: 0.42),
        UIColor(hex: 0x5B8FF9, alpha: 0.38),
        UIColor(hex: 0xFF7A9A, alpha: 0.40)
    ]

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

/// 承载单页的 VC，供 UIPageViewController 使用
final class ReaderPageViewController: UIViewController {

    let location: ReaderPageLocation
    let pageView = ReaderPageView()

    init(location: ReaderPageLocation) {
        self.location = location
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.addSubview(pageView)
        pageView.pinEdges(to: view)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        pageView.setNeedsDisplay()
    }
}
