import UIKit
import AVFoundation
import MediaPlayer

final class ReaderViewController: UIViewController {

    private let book: Book
    private var chapters: [Chapter] = []
    private var layouts: [Int: ReaderChapterLayout] = [:]
    /// 校正期间不做缓存修剪（否则每章布局建完就丢，导致测量不准且极慢）
    private var isCalibrating = false
    private var currentLocation = ReaderPageLocation(chapterIndex: 0, pageIndex: 0)
    private var currentTheme: ReaderTheme
    private var settings: ReaderSettings
    private var pageMetrics: ReaderPageMetrics?
    private var pageViewController: UIPageViewController?
    /// 上下滚动容器（scroll 模式）
    private var scrollContainer: ReaderScrollContainer?
    private var barsVisible = false

    private let topBar = UIView()
    private let bottomBar = UIView()
    private let backButton = UIButton(type: .system)
    private let bookmarkButton = UIButton(type: .system)
    private let themeButton = UIButton(type: .system)
    private let titleLabel = UILabel.make(font: Fonts.medium(16), color: Theme.textPrimary, alignment: .center)
    private let loadingIndicator = UIActivityIndicatorView(style: .large)

    private var dimView: UIControl?
    private var catalogPanel: ReaderCatalogPanel?
    private var notesPanel: ReaderNotesPanel?
    /// 本次阅读开始时间（用于统计时长）
    private var sessionStart: Date = Date()
    private var fontPanel: ReaderFontPanel?
    private var progressPanel: ReaderProgressPanel?
    private var selectionMenu: ReaderSelectionMenu?
    private var selectionDismissControl: UIControl?
    private var ttsBar: UIView?
    /// 当前打开的听书面板
    private weak var activeTTSPanel: TTSSettingsPanel?
    /// 右下角听书悬浮按钮
    private var ttsFloatingButton: TTSFloatingButton?
    /// 亮度遮罩（不拦截触摸）
    private var brightnessOverlay: UIView?
    private var ttsBarLabel: UILabel?
    private var ttsToggleButton: UIButton?
    private var ttsSpeedButton: UIButton?

    private var pendingSelectionRange: NSRange?
    private var pendingSelectionChapter: Int = 0
    private var speakingRange: NSRange?

    private var readingTimer: Timer?
    private var lastProgressSave = Date()
    private let tts = TTSPlayer()

    /// 正在听书的阅读页实例：切回书架/阅读被打断后仍保留，音频继续，重新打开同一本时复用
    private static var retainedListeningReader: ReaderViewController?

    /// 统一打开阅读页：若这本书正在听书，复用原实例继续播放；打开别的书时先停止旧听书
    static func open(book: Book, from nav: UINavigationController?) {
        guard let nav = nav else { return }
        if let retained = retainedListeningReader {
            if retained.book.id == book.id {
                if nav.topViewController !== retained {
                    nav.pushViewController(retained, animated: true)
                }
                return
            }
            retained.finishListeningForBookSwitch()
        }
        let reader = ReaderViewController(book: book)
        nav.pushViewController(reader, animated: true)
    }

    /// 换书时彻底停止上一个阅读页的听书并释放引用
    private func finishListeningForBookSwitch() {
        if listeningActive {
            exitTTSListening()
        }
        if ReaderViewController.retainedListeningReader === self {
            ReaderViewController.retainedListeningReader = nil
        }
    }
    init(book: Book) {
        self.book = book
        self.currentTheme = Theme.readerTheme(at: LibraryStore.shared.settings.themeIndex)
        self.settings = LibraryStore.shared.settings
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        readingTimer?.invalidate()
        tts.stop()
    }

    override var prefersStatusBarHidden: Bool { !barsVisible }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = currentTheme.background
        applyDebugLaunchOverrides()
        setupLoadingIndicator()
        setupBrightnessOverlay()
        setupBars()
        setupTTS()
        setupFloatingTTS()
        loadChapters()
        sessionStart = Date()
        startReadingTimer()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAppWillResignActive),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAppWillResignActive),
                                               name: UIApplication.willTerminateNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAudioSessionInterruption(_:)),
                                               name: AVAudioSession.interruptionNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAudioSessionInterruption(_:)),
                                               name: AVAudioSession.mediaServicesWereResetNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAppDidEnterBackground),
                                               name: UIApplication.didEnterBackgroundNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAppWillEnterForeground),
                                               name: UIApplication.willEnterForegroundNotification,
                                               object: nil)
    }

    @objc private func handleAppWillResignActive() {
        saveProgress()
    }

    /// CI/本地调试用：-uiReaderSlide 强制平移动画，便于排查仿真翻页相关问题
    private func applyDebugLaunchOverrides() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiReaderSlide") {
            settings.pageTurnMode = .slide
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        updateBarsContent()
        updateFloatingButton()
        updateNowPlaying()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        saveProgress()
        // 听书时离开阅读页（返回书架等）不中断播放：实例由 retainedListeningReader 持有，
        // 再次打开同一本书会复用。只有点击「听」退出/读完全书/切换其他书时才真正停止。
        if !listeningActive, isMovingFromParent || isBeingDismissed {
            stopTTSWatch()
            tts.stop()
            speakingRange = nil
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        brightnessOverlay?.frame = view.bounds
        if let overlay = brightnessOverlay {
            view.bringSubviewToFront(overlay)
            view.bringSubviewToFront(topBar)
            view.bringSubviewToFront(bottomBar)
            if let btn = ttsFloatingButton { view.bringSubviewToFront(btn) }
        }
        layoutBars()
    }

    // MARK: - 加载

    private func setupLoadingIndicator() {
        loadingIndicator.color = currentTheme.secondaryText
        view.addSubview(loadingIndicator)
        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        loadingIndicator.startAnimating()
    }

    private func loadChapters() {
        let targetBook = book
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let loaded = BookTextLoader.shared.loadChapters(for: targetBook) ?? []
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.chapters = loaded
                self.loadingIndicator.stopAnimating()
                guard !loaded.isEmpty else {
                    self.showToast("本书内容加载失败")
                    return
                }
                self.setupInitialLayout()
            }
        }
    }

    private func setupInitialLayout() {
        pageMetrics = ReaderPageMetrics.defaultMetrics(for: view.bounds.size)
        let savedChapter = min(max(book.progress.chapterIndex, 0), chapters.count - 1)
        guard let layout = layout(for: savedChapter) else { return }
        currentLocation = ReaderPageLocation(chapterIndex: savedChapter,
                                             pageIndex: layout.pageIndex(containingCharOffset: book.progress.charOffset))
        buildPageViewController(resetTo: currentLocation)
        updateBarsContent()
        saveProgress()
        showToast("点击屏幕中间呼出阅读菜单")
        handleLaunchArgumentsForScreenshots()
    }

    /// 供 CI 截图：自动打开字体面板 / 目录面板 / 工具栏
    private func handleLaunchArgumentsForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiReaderBars") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.setBarsVisible(true)
            }
        }
        if arguments.contains("-uiOpenCatalog") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.handleCatalogTap()
            }
        } else if arguments.contains("-uiOpenFontPanel") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.handleFontTap()
            }
        }
    }

    // MARK: - 排版

    private func layout(for chapterIndex: Int) -> ReaderChapterLayout? {
        guard chapterIndex >= 0, chapterIndex < chapters.count, let metrics = pageMetrics else { return nil }
        if let cached = layouts[chapterIndex] { return cached }
        let layout = ReaderLayoutBuilder.build(chapter: chapters[chapterIndex],
                                               chapterIndex: chapterIndex,
                                               theme: currentTheme,
                                               settings: settings,
                                               metrics: metrics,
                                               bookTitle: book.title,
                                               bookProgress: 0)
        if let layout = layout {
            layouts[chapterIndex] = layout
            trimLayoutCache(keeping: chapterIndex)
        }
        return layout
    }

    private func trimLayoutCache(keeping chapterIndex: Int) {
        // 校正期间保留全部布局，避免反复重建
        if isCalibrating { return }
        let keep: Set<Int> = [chapterIndex - 1, chapterIndex, chapterIndex + 1]
        let keysToRemove = layouts.keys.filter { !keep.contains($0) }
        for key in keysToRemove {
            layouts.removeValue(forKey: key)
        }
    }

    private func highlights(forChapter chapterIndex: Int) -> [Highlight] {
        LibraryStore.shared.highlights(for: book.id).filter { $0.chapterIndex == chapterIndex }
    }

    private func bookProgress(at location: ReaderPageLocation) -> Double {
        guard !chapters.isEmpty, let layout = layouts[location.chapterIndex] else { return 0 }
        let pageFraction = layout.pageCount > 0 ? Double(location.pageIndex) / Double(layout.pageCount) : 0
        return min(1.0, max(0.0, (Double(location.chapterIndex) + pageFraction) / Double(chapters.count)))
    }

    // MARK: - 翻页容器

    /// 构建上下滚动容器
    private func buildScrollContainer(resetTo location: ReaderPageLocation) {
        pageViewController?.willMove(toParent: nil)
        pageViewController?.view.removeFromSuperview()
        pageViewController?.removeFromParent()
        pageViewController = nil
        scrollContainer?.removeFromSuperview()

        let container = ReaderScrollContainer(frame: view.bounds)
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // 提供布局数据（懒加载整本书的章节布局）
        container.layoutProvider = { [weak self] ch in
            self?.layout(for: ch)
        }
        // 章节字符数（用于估算高度，不建布局）
        container.chapterLengthProvider = { [weak self] ch in
            guard let self = self, ch >= 0, ch < self.chapters.count else { return 0 }
            return self.chapters[ch].text.count
        }
        container.configure(chapterCount: chapters.count,
                            startChapter: location.chapterIndex,
                            startPage: location.pageIndex,
                            theme: currentTheme,
                            settings: settings,
                            bookTitle: book.title,
                            bookID: book.id)
        container.onCalibrationChange = { [weak self] active in
            self?.isCalibrating = active
        }
        container.onTap = { [weak self] point in
            self?.handlePageTap(point)
        }
        container.onScroll = { [weak self] chapter, page in
            guard let self = self else { return }
            let oldChapter = self.currentLocation.chapterIndex
            self.currentLocation = ReaderPageLocation(chapterIndex: chapter, pageIndex: page)
            if oldChapter != chapter {
                self.updateBarsContent()
            }
        }
        container.onLongPress = { [weak self] point, range in
            guard let self = self else { return }
            self.pendingSelectionChapter = self.currentLocation.chapterIndex
            self.handleLongPress(at: point, range: range)
        }
        view.insertSubview(container, at: 0)
        if let overlay = brightnessOverlay { view.bringSubviewToFront(overlay) }
        scrollContainer = container
        currentLocation = location

        view.bringSubviewToFront(topBar)
        view.bringSubviewToFront(bottomBar)
        if let btn = ttsFloatingButton { view.bringSubviewToFront(btn) }
    }

    private func buildPageViewController(resetTo location: ReaderPageLocation) {
        if let existing = pageViewController {
            existing.willMove(toParent: nil)
            existing.view.removeFromSuperview()
            existing.removeFromParent()
            pageViewController = nil
        }
        // 上下滚动模式：用 UIScrollView 容器
        if settings.pageTurnMode == .scroll {
            buildScrollContainer(resetTo: location)
            return
        }
        // 清理滚动容器
        scrollContainer?.removeFromSuperview()
        scrollContainer = nil

        let style: UIPageViewController.TransitionStyle = settings.pageTurnMode == .curl ? .pageCurl : .scroll
        var options: [UIPageViewController.OptionsKey: Any]?
        if style == .pageCurl {
            options = [UIPageViewController.OptionsKey.spineLocation: UIPageViewController.SpineLocation.min.rawValue]
        }
        let pvc = UIPageViewController(transitionStyle: style,
                                       navigationOrientation: .horizontal,
                                       options: options)
        pvc.dataSource = self
        pvc.delegate = self
        pvc.view.backgroundColor = currentTheme.background
        pvc.view.frame = view.bounds
        pvc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        currentLocation = location
        // 必须先设置初始页，再把 view 加入视图层级：
        // UIPageViewController 在 viewWillAppear 时会校验页面数组，
        // 若此时还是空的会抛出 "number of provided view controllers (0)" 崩溃。
        guard let initial = makePageViewController(for: location) else { return }
        pvc.setViewControllers([initial], direction: .forward, animated: false)

        addChild(pvc)
        view.insertSubview(pvc.view, at: 0)
        pvc.didMove(toParent: self)
        pageViewController = pvc

        if let overlay = brightnessOverlay { view.bringSubviewToFront(overlay) }
        view.bringSubviewToFront(topBar)
        view.bringSubviewToFront(bottomBar)
        if let btn = ttsFloatingButton { view.bringSubviewToFront(btn) }
        prefetchNeighbors()
    }

    private func makePageViewController(for location: ReaderPageLocation) -> ReaderPageViewController? {
        guard let layout = layout(for: location.chapterIndex),
              location.pageIndex >= 0,
              location.pageIndex < layout.pageCount else {
            return nil
        }
        let pageVC = ReaderPageViewController(location: location)
        pageVC.pageView.layout = layout
        pageVC.pageView.pageIndex = location.pageIndex
        pageVC.pageView.theme = currentTheme
        pageVC.pageView.settings = settings
        pageVC.pageView.bookTitle = book.title
        pageVC.pageView.chapterHighlights = highlights(forChapter: location.chapterIndex)
        pageVC.pageView.speakingRange = speakingRange
        pageVC.pageView.bookProgress = bookProgress(at: location)
        pageVC.pageView.onTap = { [weak self] point in
            self?.handlePageTap(point)
        }
        pageVC.pageView.onLongPress = { [weak self] point, range in
            self?.handleLongPress(at: point, range: range)
        }
        return pageVC
    }

    private func pageBefore(_ location: ReaderPageLocation) -> ReaderPageViewController? {
        if location.pageIndex > 0 {
            return makePageViewController(for: ReaderPageLocation(chapterIndex: location.chapterIndex,
                                                                  pageIndex: location.pageIndex - 1))
        }
        var chapterIndex = location.chapterIndex - 1
        while chapterIndex >= 0 {
            if let layout = layout(for: chapterIndex), layout.pageCount > 0 {
                return makePageViewController(for: ReaderPageLocation(chapterIndex: chapterIndex,
                                                                      pageIndex: layout.pageCount - 1))
            }
            chapterIndex -= 1
        }
        return nil
    }

    private func pageAfter(_ location: ReaderPageLocation) -> ReaderPageViewController? {
        guard let currentLayout = layouts[location.chapterIndex] else { return nil }
        if location.pageIndex + 1 < currentLayout.pageCount {
            return makePageViewController(for: ReaderPageLocation(chapterIndex: location.chapterIndex,
                                                                  pageIndex: location.pageIndex + 1))
        }
        var chapterIndex = location.chapterIndex + 1
        while chapterIndex < chapters.count {
            if let nextLayout = layout(for: chapterIndex), nextLayout.pageCount > 0 {
                return makePageViewController(for: ReaderPageLocation(chapterIndex: chapterIndex, pageIndex: 0))
            }
            chapterIndex += 1
        }
        return nil
    }

    private func turnPage(forward: Bool) {
        // 翻页触感反馈（轻微）
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard let pvc = pageViewController,
              let current = pvc.viewControllers?.first as? ReaderPageViewController else { return }
        let target = forward ? pageAfter(current.location) : pageBefore(current.location)
        guard let targetVC = target else {
            showToast(forward ? "已经是最后一页了" : "已经是第一页了")
            return
        }
        pvc.setViewControllers([targetVC], direction: forward ? .forward : .reverse, animated: true) { [weak self] finished in
            guard finished, let self = self else { return }
            self.currentLocation = targetVC.location
            self.updateBarsContent()
            self.saveProgress()
            self.refreshVisiblePages()
            self.prefetchNeighbors()
        }
    }

    private func jumpToChapter(_ chapterIndex: Int, pageIndex: Int, continueTTS: Bool, autoContinue: Bool = false, from startOffset: Int = 0) {
        guard chapterIndex >= 0, chapterIndex < chapters.count,
              let layout = layout(for: chapterIndex) else {
            AppLog.tts("[Jump] ABORT ch=\(chapterIndex) count=\(chapters.count) metrics=\(pageMetrics != nil)")
            return
        }
        let wasForward = chapterIndex > currentLocation.chapterIndex
        let target = ReaderPageLocation(chapterIndex: chapterIndex,
                                        pageIndex: min(max(pageIndex, 0), layout.pageCount - 1))
        currentLocation = target

        // 滚动模式：直接滚动到目标章节
        if let sc = scrollContainer {
            sc.jumpToChapter(chapterIndex, page: target.pageIndex)
            updateBarsContent()
            saveProgress()
            refreshVisiblePages()
            if continueTTS, autoContinue || tts.isSpeaking || tts.isPaused {
                let wasPaused = tts.isPaused
                startSpeaking(chapterIndex: chapterIndex, from: startOffset)
                if wasPaused && !autoContinue { tts.pause() }
            }
            return
        }

        // 翻页模式
        if let pageVC = makePageViewController(for: target), let pvc = pageViewController {
            pvc.setViewControllers([pageVC], direction: wasForward ? .forward : .reverse, animated: false)
        }
        updateBarsContent()
        saveProgress()
        refreshVisiblePages()
        prefetchNeighbors()
        if continueTTS, autoContinue || tts.isSpeaking || tts.isPaused {
            let wasPaused = tts.isPaused
            startSpeaking(chapterIndex: chapterIndex, from: startOffset)
            if wasPaused && !autoContinue { tts.pause() }
        }
    }

    private func prefetchNeighbors() {
        let chapterIndex = currentLocation.chapterIndex
        _ = layout(for: chapterIndex - 1)
        _ = layout(for: chapterIndex + 1)
    }

    // MARK: - 顶栏 / 底栏

    private func setupBars() {
        topBar.backgroundColor = currentTheme.barBackground
        bottomBar.backgroundColor = currentTheme.barBackground
        topBar.alpha = 0
        bottomBar.alpha = 0
        view.addSubviews(topBar, bottomBar)

        backButton.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        backButton.tintColor = currentTheme.text
        backButton.addTarget(self, action: #selector(handleBack), for: .touchUpInside)

        bookmarkButton.setImage(UIImage(systemName: "bookmark"), for: .normal)
        bookmarkButton.tintColor = currentTheme.text
        themeButton.tintColor = currentTheme.text
        bookmarkButton.addTarget(self, action: #selector(handleBookmark), for: .touchUpInside)
        themeButton.setImage(UIImage(systemName: "paintpalette.fill"), for: .normal)
        themeButton.tintColor = currentTheme.text
        themeButton.addTarget(self, action: #selector(handleThemeTap), for: .touchUpInside)
        themeButton.accessibilityLabel = "背景与主题"

        titleLabel.text = book.title
        titleLabel.textColor = currentTheme.text
        topBar.addSubviews(backButton, titleLabel, themeButton, bookmarkButton)

        let tools: [(String, String, Selector)] = [
            ("list.bullet", "目录", #selector(handleCatalogTap)),
            ("circle.lefthalf.fill", "翻页", #selector(handleTurnModeTap)),
            ("headphones", "听书", #selector(handleTTSTap)),
            ("play.circle", "自动", #selector(handleAutoReadTap)),
            ("textformat.size", "字体", #selector(handleFontTap))
        ]
        for tool in tools {
            let button = ReaderToolButton(icon: tool.0, title: tool.1)
            button.tintColor = currentTheme.secondaryText
            button.addTarget(self, action: tool.2, for: .touchUpInside)
            bottomBar.addSubview(button)
        }
    }

    private func layoutBars() {
        let width = view.bounds.width
        let height = view.bounds.height
        let safeTop = view.safeAreaInsets.top
        let safeBottom = view.safeAreaInsets.bottom
        // 底部栏顶部位置（底部栏高 = safeBottom + 56）
        let bottomBarTop = height - safeBottom - 56

        // 听书悬浮按钮：可拖拽，位置记住（相对屏幕比例）
        if let btn = ttsFloatingButton {
            let bw: CGFloat = 48
            let bh: CGFloat = 48
            let defaultX = width - bw - 16
            let defaultY = bottomBarTop - 16 - bh
            let saved = UserDefaults.standard.dictionary(forKey: "weixing.tts.floating.pos")
            var centerX = saved?["x"] as? CGFloat ?? (defaultX + bw / 2)
            var centerY = saved?["y"] as? CGFloat ?? (defaultY + bh / 2)
            centerX = min(max(centerX, bw / 2 + 8), width - bw / 2 - 8)
            centerY = min(max(centerY, safeTop + bw / 2 + 4), height - safeBottom - bw / 2 - 8)
            btn.frame = CGRect(x: centerX - bw / 2, y: centerY - bh / 2, width: bw, height: bh)
            view.bringSubviewToFront(btn)
        }
        topBar.frame = CGRect(x: 0, y: 0, width: width, height: safeTop + 52)
        backButton.frame = CGRect(x: 12, y: safeTop + 10, width: 32, height: 32)
        titleLabel.frame = CGRect(x: 56, y: safeTop + 12, width: width - 152, height: 24)
        themeButton.frame = CGRect(x: width - 78, y: safeTop + 10, width: 32, height: 32)
        bookmarkButton.frame = CGRect(x: width - 44, y: safeTop + 10, width: 32, height: 32)
        bottomBar.frame = CGRect(x: 0, y: height - safeBottom - 56, width: width, height: safeBottom + 56)
        let toolCount = CGFloat(max(bottomBar.subviews.count, 1))
        let toolWidth = width / toolCount
        for (index, subview) in bottomBar.subviews.enumerated() {
            subview.frame = CGRect(x: CGFloat(index) * toolWidth, y: (56 - 44) / 2, width: toolWidth, height: 44)
        }
        if let bar = ttsBar {
            bar.frame = CGRect(x: (width - 320) / 2, y: bottomBarTop - 46 - 12, width: 320, height: 46)
        }
    }

    private func setBarsVisible(_ visible: Bool) {
        barsVisible = visible
        // 关键：隐藏时同时禁用交互，避免透明工具栏拦截触摸
        topBar.isUserInteractionEnabled = visible
        bottomBar.isUserInteractionEnabled = visible
        UIView.animate(withDuration: 0.2) {
            self.topBar.alpha = visible ? 1 : 0
            self.bottomBar.alpha = visible ? 1 : 0
            // 悬浮按钮始终可见
            self.ttsFloatingButton?.alpha = 1.0
        }
        setNeedsStatusBarAppearanceUpdate()
    }

    private func updateBarsContent() {
        titleLabel.text = book.title
        titleLabel.textColor = currentTheme.text
        backButton.tintColor = currentTheme.text
        bookmarkButton.tintColor = currentTheme.text
        themeButton.tintColor = currentTheme.text
        topBar.backgroundColor = currentTheme.barBackground
        bottomBar.backgroundColor = currentTheme.barBackground
        for subview in bottomBar.subviews {
            (subview as? ReaderToolButton)?.apply(theme: currentTheme)
        }
        let bookmarked = isCurrentPageBookmarked()
        bookmarkButton.setImage(UIImage(systemName: bookmarked ? "bookmark.fill" : "bookmark"), for: .normal)
    }

    private func isCurrentPageBookmarked() -> Bool {
        guard let layout = layouts[currentLocation.chapterIndex],
              currentLocation.pageIndex < layout.pages.count else { return false }
        let pageStart = layout.pages[currentLocation.pageIndex].charStart
        return LibraryStore.shared.bookmarks(for: book.id).contains {
            $0.chapterIndex == currentLocation.chapterIndex && abs($0.charOffset - pageStart) < 120
        }
    }

    private func isOverlayVisible() -> Bool {
        dimView != nil || catalogPanel != nil || fontPanel != nil || progressPanel != nil
    }

    private func handlePageTap(_ point: CGPoint) {
        // 滚动模式：点击只呼出/隐藏菜单，不翻页（自由滚动）
        if scrollContainer != nil {
            if selectionMenu != nil || isOverlayVisible() {
                dismissOverlays()
            } else {
                setBarsVisible(!barsVisible)
            }
            return
        }
        if selectionMenu != nil {
            dismissOverlays()
            return
        }
        if isOverlayVisible() {
            dismissOverlays()
            return
        }
        let width = view.bounds.width
        if barsVisible {
            setBarsVisible(false)
            return
        }
        if point.x < width * 0.28 {
            turnPage(forward: false)
        } else if point.x > width * 0.72 {
            turnPage(forward: true)
        } else {
            setBarsVisible(true)
        }
    }

    @objc private func handleBack() {
        saveProgress()
        navigationController?.popViewController(animated: true)
    }

    @objc private func handleBookmark() {
        guard let layout = layouts[currentLocation.chapterIndex],
              currentLocation.pageIndex < layout.pages.count else { return }
        let page = layout.pages[currentLocation.pageIndex]
        let existing = LibraryStore.shared.bookmarks(for: book.id).first {
            $0.chapterIndex == currentLocation.chapterIndex && abs($0.charOffset - page.charStart) < 120
        }
        if let existing = existing {
            LibraryStore.shared.removeBookmark(id: existing.id)
            showToast("已取消书签")
        } else {
            let nsText = chapters[currentLocation.chapterIndex].text as NSString
            let excerptLength = min(40, max(0, nsText.length - page.charStart))
            let excerpt = nsText.substring(with: NSRange(location: page.charStart, length: excerptLength))
            let bookmark = Bookmark(bookID: book.id,
                                    chapterIndex: currentLocation.chapterIndex,
                                    charOffset: page.charStart,
                                    chapterTitle: layout.chapterTitle,
                                    excerpt: excerpt)
            LibraryStore.shared.addBookmark(bookmark)
            showToast("已添加书签")
        }
        updateBarsContent()
    }

    // MARK: - 背景 / 主题（白天 / 米黄 / 护眼 / 夜间）

    @objc private func handleThemeTap() {
        let sheet = UIAlertController(title: "阅读背景", message: nil, preferredStyle: .actionSheet)
        let themes = Theme.readerThemes
        for (idx, th) in themes.enumerated() {
            let action = UIAlertAction(title: th.name, style: .default) { [weak self] _ in
                guard let self = self else { return }
                var newSettings = self.settings
                newSettings.themeIndex = idx
                self.apply(settings: newSettings)
                self.updateBarsContent()
                self.updateFloatingButton()
                self.showToast("已切换为\(th.name)")
            }
            if idx == settings.themeIndex { action.setValue(true, forKey: "checked") }
            sheet.addAction(action)
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = themeButton
            pop.sourceRect = themeButton.bounds
        }
        present(sheet, animated: true)
    }
    // MARK: - 长按划线

    private func handleLongPress(at point: CGPoint, range: NSRange) {
        guard let currentVC = pageViewController?.viewControllers?.first as? ReaderPageViewController else { return }
        setBarsVisible(false)
        pendingSelectionChapter = currentVC.location.chapterIndex
        pendingSelectionRange = range
        currentVC.pageView.showSelection(range)
        showSelectionMenu(at: point)
    }

    private func showSelectionMenu(at point: CGPoint) {
        dismissSelectionMenu()
        let menuWidth: CGFloat = 240
        let menuHeight: CGFloat = 44
        var originY = point.y - menuHeight - 14
        if originY < view.safeAreaInsets.top + 10 {
            originY = point.y + 18
        }
        let originX = min(max(point.x - menuWidth / 2, 12), view.bounds.width - menuWidth - 12)
        let menu = ReaderSelectionMenu(frame: CGRect(x: originX, y: originY, width: menuWidth, height: menuHeight))
        menu.onAction = { [weak self] action in
            self?.handleSelectionAction(action)
        }
        let dismissControl = UIControl(frame: view.bounds)
        dismissControl.backgroundColor = .clear
        dismissControl.addTarget(self, action: #selector(dismissSelectionMenuAction), for: .touchUpInside)
        view.addSubview(dismissControl)
        view.addSubview(menu)
        selectionDismissControl = dismissControl
        selectionMenu = menu
    }

    @objc private func dismissSelectionMenuAction() {
        dismissSelectionMenu()
        refreshVisiblePages(clearSelection: true)
    }

    private func dismissSelectionMenu() {
        selectionMenu?.removeFromSuperview()
        selectionDismissControl?.removeFromSuperview()
        selectionMenu = nil
        selectionDismissControl = nil
    }

    private func handleSelectionAction(_ action: ReaderSelectionAction) {
        defer {
            dismissSelectionMenu()
        }
        guard let range = pendingSelectionRange,
              pendingSelectionChapter >= 0,
              pendingSelectionChapter < chapters.count else { return }
        let text = selectedText(inChapter: pendingSelectionChapter, range: range)
        switch action {
        case .highlight:
            let highlight = Highlight(bookID: book.id,
                                      chapterIndex: pendingSelectionChapter,
                                      start: range.location,
                                      end: range.location + range.length,
                                      colorIndex: 1,
                                      note: nil,
                                      text: text)
            LibraryStore.shared.addHighlight(highlight)
            refreshVisiblePages(clearSelection: true)
            showToast("已划线")
        case .note:
            presentNoteEditor(range: range, text: text)
        case .copyText:
            UIPasteboard.general.string = text
            refreshVisiblePages(clearSelection: true)
            showToast("已复制")
        }
    }

    private func selectedText(inChapter chapterIndex: Int, range: NSRange) -> String {
        guard chapterIndex >= 0, chapterIndex < chapters.count else { return "" }
        let nsText = chapters[chapterIndex].text as NSString
        guard range.location >= 0, range.location + range.length <= nsText.length else { return "" }
        return nsText.substring(with: range)
    }

    private func presentNoteEditor(range: NSRange, text: String) {
        let alert = UIAlertController(title: "写想法", message: text, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "写下你的想法…"
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let note = alert.textFields?.first?.text ?? ""
            let highlight = Highlight(bookID: self.book.id,
                                      chapterIndex: self.pendingSelectionChapter,
                                      start: range.location,
                                      end: range.location + range.length,
                                      colorIndex: 1,
                                      note: note,
                                      text: text)
            LibraryStore.shared.addHighlight(highlight)
            self.refreshVisiblePages(clearSelection: true)
            self.showToast("已保存想法")
        })
        present(alert, animated: true)
    }

    private func refreshVisiblePages(clearSelection: Bool = false) {
        // 滚动模式：更新主题、高亮、朗读范围
        if let sc = scrollContainer {
            sc.updateTheme(currentTheme, settings: settings)
            // 更新各章高亮
            for ch in 0..<chapters.count {
                let hs = highlights(forChapter: ch)
                if !hs.isEmpty {
                    sc.setHighlights(hs, for: ch)
                }
            }
            sc.updateSpeakingRange(speakingRange, chapter: currentLocation.chapterIndex)
            return
        }
        guard let pvc = pageViewController else { return }
        for case let pageVC as ReaderPageViewController in pvc.viewControllers ?? [] {
            pageVC.pageView.chapterHighlights = highlights(forChapter: pageVC.location.chapterIndex)
            pageVC.pageView.speakingRange = speakingRange
            if clearSelection {
                pageVC.pageView.clearSelection()
            }
            pageVC.pageView.setNeedsDisplay()
        }
    }

    // MARK: - 面板

    private func dimBackground() {
        let dim = UIControl(frame: view.bounds)
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.alpha = 0
        dim.addTarget(self, action: #selector(handleDimTap), for: .touchUpInside)
        view.addSubview(dim)
        UIView.animate(withDuration: 0.2) { dim.alpha = 1 }
        dimView = dim
    }

    @objc private func handleDimTap() {
        dismissOverlays()
    }

    private func dismissOverlays() {
        let panels: [UIView?] = [dimView, catalogPanel, fontPanel, progressPanel, notesPanel, selectionMenu, selectionDismissControl]
        let existing = panels.compactMap { $0 }
        guard !existing.isEmpty else { return }
        UIView.animate(withDuration: 0.2, animations: {
            self.dimView?.alpha = 0
            self.catalogPanel?.frame.origin.y = self.view.bounds.height
            self.fontPanel?.frame.origin.y = self.view.bounds.height
            self.progressPanel?.frame.origin.y = self.view.bounds.height
            self.notesPanel?.frame.origin.y = self.view.bounds.height
        }, completion: { _ in
            existing.forEach { $0.removeFromSuperview() }
        })
        dimView = nil
        catalogPanel = nil
        fontPanel = nil
        progressPanel = nil
        notesPanel = nil
        selectionMenu = nil
        selectionDismissControl = nil
    }

    // MARK: - 面板统一入口

    /// 弹出底部面板
    private func presentBottomPanel(_ panel: ReaderBottomPanel, activeToolIndex: Int) {
        setBarsVisible(false)
        dismissOverlays()
        panel.activeToolIndex = activeToolIndex
        let h = min(panelHeight(for: type(of: panel)), view.bounds.height * 0.78)
        panel.frame = CGRect(x: 0, y: view.bounds.height, width: view.bounds.width, height: h)
        panel.onClose = { [weak self] in self?.dismissOverlays() }
        // 底部工具栏统一跳转
        panel.onToolTap = { [weak self] index in
            guard let self = self else { return }
            self.dismissOverlays()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.openTool(index)
            }
        }
        dimBackground()
        view.addSubview(panel)
        UIView.animate(withDuration: 0.26, delay: 0, options: .curveEaseOut) {
            panel.frame.origin.y = self.view.bounds.height - h
        }
    }

    private func panelHeight(for type: ReaderBottomPanel.Type) -> CGFloat {
        return type.preferredHeight + view.safeAreaInsets.bottom
    }

    /// 底部工具跳转：0=目录 1=翻页 2=听书 3=自动 4=字体
    private func openTool(_ index: Int) {
        switch index {
        case 0: handleCatalogTap()
        case 1: handleTurnModeTap()
        case 2: handleTTSOptionsTap()
        case 3: handleAutoReadTap()
        default: handleFontTap()
        }
    }

    // MARK: - 目录

    @objc private func handleCatalogTap() {
        let panel = ReaderCatalogPanel()
        panel.configure(theme: currentTheme,
                        chapterTitles: chapters.map { $0.title },
                        currentChapter: currentLocation.chapterIndex,
                        bookmarks: LibraryStore.shared.bookmarks(for: book.id),
                        highlights: LibraryStore.shared.highlights(for: book.id),
                        bookTitle: book.title)
        panel.onSelectChapter = { [weak self] index in
            guard let self = self else { return }
            let keepTTS = self.tts.isSpeaking || self.tts.isPaused
            self.dismissOverlays()
            self.jumpToChapter(index, pageIndex: 0, continueTTS: keepTTS)
        }
        panel.onSelectBookmark = { [weak self] bookmark in
            guard let self = self else { return }
            let keepTTS = self.tts.isSpeaking || self.tts.isPaused
            self.dismissOverlays()
            self.jump(toChapter: bookmark.chapterIndex, charOffset: bookmark.charOffset, continueTTS: keepTTS)
        }
        panel.onSelectHighlight = { [weak self] highlight in
            guard let self = self else { return }
            let keepTTS = self.tts.isSpeaking || self.tts.isPaused
            self.dismissOverlays()
            self.jump(toChapter: highlight.chapterIndex, charOffset: highlight.start, continueTTS: keepTTS)
        }
        presentBottomPanel(panel, activeToolIndex: 0)
        catalogPanel = panel
    }

    private func jump(toChapter chapterIndex: Int, charOffset: Int, continueTTS: Bool) {
        guard chapterIndex >= 0, chapterIndex < chapters.count, let layout = layout(for: chapterIndex) else { return }
        let pageIndex = layout.pageIndex(containingCharOffset: charOffset)
        jumpToChapter(chapterIndex, pageIndex: pageIndex, continueTTS: continueTTS, from: max(0, charOffset))
    }

    // MARK: - 进度

    @objc private func handleProgressTap() {
        let panel = ReaderProgressPanel()
        let progress = bookProgress(at: currentLocation)
        let minutes = max(1, Int(Date().timeIntervalSince(sessionStart) / 60))
        panel.configure(progress: progress,
                        readingMinutes: minutes,
                        noteCount: LibraryStore.shared.highlights(for: book.id).count,
                        isAutoReading: autoReadTimer != nil)
        panel.onJump = { [weak self] delta in
            self?.seekByFraction(delta)
        }
        panel.onToggleAutoRead = { [weak self] in
            self?.handleAutoReadTap()
        }
        panel.onOpenDetail = { [weak self] in
            self?.showToast("阅读明细")
        }
        presentBottomPanel(panel, activeToolIndex: 1)
        progressPanel = panel
    }

    /// 按比例跳转（进度条左右箭头）
    private func seekByFraction(_ delta: Double) {
        guard !chapters.isEmpty else { return }
        let total = Double(chapters.count)
        let current = Double(currentLocation.chapterIndex)
        let target = min(max(current + delta * total, 0), total - 1)
        let idx = Int(target)
        let keepTTS = tts.isSpeaking || tts.isPaused
        jumpToChapter(idx, pageIndex: 0, continueTTS: keepTTS)
    }

    // MARK: - 笔记

    @objc private func handleNotesTap() {
        let panel = ReaderNotesPanel()
        let progress = bookProgress(at: currentLocation)
        let minutes = max(1, Int(Date().timeIntervalSince(sessionStart) / 60))
        panel.configure(bookTitle: book.title, progress: progress, minutes: minutes)
        panel.onOpenAllNotes = { [weak self] in
            self?.dismissOverlays()
            self?.showToast("查看全部笔记")
        }
        presentBottomPanel(panel, activeToolIndex: 2)
        notesPanel = panel
    }


    @objc private func handleMoreTap() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "书籍详情", style: .default) { [weak self] _ in
            self?.dismissOverlays()
            self?.showToast("书籍详情")
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        }
        present(sheet, animated: true)
    }


    // MARK: - 翻页方式
    // MARK: - 字体/排版

    @objc private func handleFontTap() {
        let panel = ReaderFontPanel()
        panel.configure(settings: settings)
        panel.onSettingsChanged = { [weak self] newSettings in
            self?.apply(settings: newSettings)
        }
        panel.onBrightnessChanged = { [weak self] brightness in
            guard let self = self else { return }
            self.settings.brightness = brightness
            self.applyBrightness()
            LibraryStore.shared.updateSettings { $0.brightness = brightness }
        }
        presentBottomPanel(panel, activeToolIndex: 4)
        fontPanel = panel
    }


    /// 切换翻页方式（仿真翻页 / 左右平移）
    @objc private func handleTurnModeTap() {
        // 三态循环：slide → curl → scroll → slide
        switch settings.pageTurnMode {
        case .slide: settings.pageTurnMode = .curl
        case .curl:  settings.pageTurnMode = .scroll
        case .scroll: settings.pageTurnMode = .slide
        }
        LibraryStore.shared.updateSettings { $0.pageTurnMode = self.settings.pageTurnMode }
        buildPageViewController(resetTo: currentLocation)
        // 自动阅读进行中：按新翻页方式重启定时器（否则间隔会不匹配，导致狂翻页）
        restartAutoReadForCurrentMode()
        let name: String
        switch settings.pageTurnMode {
        case .slide: name = "左右平移"
        case .curl:  name = "仿真翻页"
        case .scroll: name = "上下滚动"
        }
        showToast(name)
    }

    // MARK: - 自动阅读

    private var autoReadTimer: Timer?
    private var autoReadInterval: TimeInterval = 8

    @objc private func handleAutoReadTap() {
        if autoReadTimer != nil {
            stopAutoRead()
            showToast("已停止自动阅读")
            return
        }
        let sheet = UIAlertController(title: "自动阅读", message: "选择每页停留时间", preferredStyle: .actionSheet)
        let options: [(String, TimeInterval)] = [("5 秒", 5), ("8 秒", 8), ("12 秒", 12), ("20 秒", 20)]
        for (title, interval) in options {
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.startAutoRead(interval: interval)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        }
        present(sheet, animated: true)
    }

    /// 自动阅读进行中且翻页方式变了：用正确的间隔重启定时器
    private func restartAutoReadForCurrentMode() {
        guard autoReadTimer != nil else { return }
        _ = stopAutoReadAndReturnWasRunning()
        if settings.pageTurnMode == .scroll {
            autoReadTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
                self?.autoReadTick()
            }
        } else {
            autoReadTimer = Timer.scheduledTimer(withTimeInterval: autoReadInterval, repeats: true) { [weak self] _ in
                self?.autoReadTick()
            }
        }
    }

    /// 停止自动阅读并返回之前是否在运行
    private func stopAutoReadAndReturnWasRunning() -> Bool {
        let wasRunning = autoReadTimer != nil
        autoReadTimer?.invalidate()
        autoReadTimer = nil
        return wasRunning
    }

    private func startAutoRead(interval: TimeInterval) {
        stopAutoRead()
        autoReadInterval = interval
        setBarsVisible(false)
        if settings.pageTurnMode == .scroll {
            // 滚动模式：高频小幅推进，视觉上平滑
            autoReadTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
                self?.autoReadTick()
            }
            showToast("自动阅读中 · 滚动")
        } else {
            autoReadTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.autoReadTick()
            }
            showToast("自动阅读中 · 每 \(Int(interval)) 秒翻页")
        }
    }
    private func stopAutoRead() {
        autoReadTimer?.invalidate()
        autoReadTimer = nil
    }

    private func autoReadTick() {
        // 滚动模式：整本书连续滚动，一路滚到底
        if settings.pageTurnMode == .scroll, let sc = scrollContainer {
            let step: CGFloat = 3   // 配合 0.03 秒定时器约 100 pt/s
            let reachedBottom = sc.scrollBy(step)
            // 同步当前章节
            let ch = sc.currentChapterIndex
            if ch != currentLocation.chapterIndex {
                currentLocation = ReaderPageLocation(chapterIndex: ch, pageIndex: sc.currentPageInChapter)
                updateBarsContent()
            }
            if reachedBottom {
                stopAutoRead()
                showToast("本书已读完")
            }
            return
        }

        // 翻页模式：整页翻动
        guard let layout = layouts[currentLocation.chapterIndex] else { return }
        let nextPage = currentLocation.pageIndex + 1
        if nextPage < layout.pages.count {
            let target = ReaderPageLocation(chapterIndex: currentLocation.chapterIndex, pageIndex: nextPage)
            currentLocation = target
            if let pageVC = makePageViewController(for: target), let pvc = pageViewController {
                pvc.setViewControllers([pageVC], direction: .forward, animated: true)
            }
            updateBarsContent()
            saveProgress()
        } else {
            let nextChapter = currentLocation.chapterIndex + 1
            if nextChapter < chapters.count {
                jumpToChapter(nextChapter, pageIndex: 0, continueTTS: false)
            } else {
                stopAutoRead()
                showToast("本书已读完")
            }
        }
    }

    private func apply(settings newSettings: ReaderSettings) {
        let preservedOffset = currentCharOffset()
        let themeChanged = newSettings.themeIndex != settings.themeIndex
        let layoutChanged = newSettings.fontSize != settings.fontSize
            || newSettings.fontFamily != settings.fontFamily
            || newSettings.lineSpacing != settings.lineSpacing
            || newSettings.paragraphSpacing != settings.paragraphSpacing
            || newSettings.brightness != settings.brightness
            || newSettings.firstLineIndent != settings.firstLineIndent
        let modeChanged = newSettings.pageTurnMode != settings.pageTurnMode

        settings = newSettings
        LibraryStore.shared.updateSettings { current in
            current.fontSize = newSettings.fontSize
            current.fontFamily = newSettings.fontFamily
            current.lineSpacing = newSettings.lineSpacing
            current.paragraphSpacing = newSettings.paragraphSpacing
            current.firstLineIndent = newSettings.firstLineIndent
            current.themeIndex = newSettings.themeIndex
            current.pageTurnMode = newSettings.pageTurnMode
            current.brightness = newSettings.brightness
        }

        if themeChanged {
            currentTheme = Theme.readerTheme(at: settings.themeIndex)
            view.backgroundColor = currentTheme.background
            pageViewController?.view.backgroundColor = currentTheme.background
            updateBarsContent()
            // 主题变化必须重建排版：文字颜色写在 attributedText 里，
            // 仅改背景色不会让正文变色，也会导致下一页用回旧配色。
            layouts.removeAll()
            if let offset = preservedOffset, let rebuilt = layout(for: currentLocation.chapterIndex) {
                currentLocation.pageIndex = rebuilt.pageIndex(containingCharOffset: offset)
            }
            let location = currentLocation
            buildPageViewController(resetTo: location)
            updateBarsContent()
        }

        if layoutChanged {
            layouts.removeAll()
            if let offset = preservedOffset, let layout = layout(for: currentLocation.chapterIndex) {
                currentLocation.pageIndex = layout.pageIndex(containingCharOffset: offset)
            }
        }

        applyBrightness()
        if layoutChanged || modeChanged {
            let location = currentLocation
            buildPageViewController(resetTo: location)
            updateBarsContent()
        }

        fontPanel?.configure(settings: settings)
    }

    private func currentCharOffset() -> Int? {
        guard let layout = layouts[currentLocation.chapterIndex],
              currentLocation.pageIndex >= 0,
              currentLocation.pageIndex < layout.pages.count else { return nil }
        return layout.pages[currentLocation.pageIndex].charStart
    }

    // MARK: - 听书

    /// 「听」悬浮按钮：开始听书 / 再次点击完全退出听书
    private func toggleFloatingTTS() {
        if listeningActive && !userStoppedTTS {
            exitTTSListening()
            return
        }
        let idx = currentLocation.chapterIndex
        guard idx >= 0, idx < chapters.count else { return }
        let offset = currentCharOffset() ?? 0
        startSpeaking(chapterIndex: idx, from: offset)
        updateFloatingButton()
    }

    /// 完全退出听书：停音频，清理高亮/锁屏信息/自动续章
    private func exitTTSListening() {
        userStoppedTTS = true
        listeningActive = false
        if ReaderViewController.retainedListeningReader === self {
            ReaderViewController.retainedListeningReader = nil
        }
        wasPlayingBeforeInterruption = false
        endAudioBackgroundTask()
        tts.stop()
        stopTTSWatch()
        stopTTSProgressTimer()
        speakingRange = nil
        idleTickCount = 0
        lastTTSPlaying = false
        activeTTSPanel?.dismiss(animated: false)
        activeTTSPanel = nil
        if let sc = scrollContainer {
            sc.updateSpeakingRange(nil, chapter: currentLocation.chapterIndex)
        }
        refreshVisiblePages()
        hideTTSBar()
        // 清掉锁屏媒体卡片和远程控制
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        let remote = MPRemoteCommandCenter.shared()
        remote.nextTrackCommand.isEnabled = false
        remote.previousTrackCommand.isEnabled = false
        remote.playCommand.isEnabled = false
        remote.pauseCommand.isEnabled = false
        remote.togglePlayPauseCommand.isEnabled = false
        UIApplication.shared.isIdleTimerDisabled = false
        saveProgress()
        updateFloatingButton()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// 右下角听书悬浮按钮（微信读书风格双圆）
    /// 右下角听书悬浮按钮：仅听书播放/暂停时显示，退出听书即隐藏
    private func setupFloatingTTS() {
        let btn = TTSFloatingButton()
        btn.isHidden = true
        btn.onTap = { [weak self] in
            self?.toggleFloatingTTS()
        }
        btn.onDragEnd = { [weak self] center in
            self?.snapFloatingButton(to: center)
        }
        view.addSubview(btn)
        ttsFloatingButton = btn
    }

    /// 悬浮「听」拖拽松手：吸附到最近的左右边缘，记住位置（上下保留但钳制在屏幕内）
    private func snapFloatingButton(to center: CGPoint) {
        guard let btn = ttsFloatingButton else { return }
        let width = view.bounds.width
        let height = view.bounds.height
        let safeTop = view.safeAreaInsets.top
        let safeBottom = view.safeAreaInsets.bottom
        let bw: CGFloat = 48
        let bh: CGFloat = 48
        let snapX = (center.x < width / 2) ? (bw / 2 + 8) : (width - bw / 2 - 8)
        let clampedY = min(max(center.y, safeTop + bh / 2 + 4), height - safeBottom - bh / 2 - 8)
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut]) {
            btn.center = CGPoint(x: snapX, y: clampedY)
        }
        btn.alpha = 1
        UserDefaults.standard.set(["x": snapX, "y": clampedY], forKey: "weixing.tts.floating.pos")
    }
    /// 用 TTS 状态更新悬浮按钮：不在听书状态时不显示「听」
    private func updateFloatingButton() {
        guard let btn = ttsFloatingButton else { return }
        let active = listeningActive && !userStoppedTTS
        btn.isHidden = !active
        btn.isSpeaking = tts.isSpeaking && !tts.isPaused
    }
    // MARK: - 阅读亮度

    private func setupBrightnessOverlay() {
        let overlay = UIView()
        overlay.backgroundColor = .black
        overlay.isUserInteractionEnabled = false
        overlay.alpha = 0
        view.insertSubview(overlay, at: 0)
        brightnessOverlay = overlay
        applyBrightness()
    }

    /// 亮度 0.35...1.0：黑色遮罩压暗页面（不改系统亮度、不拦截点击）
    private func applyBrightness() {
        guard let overlay = brightnessOverlay else { return }
        overlay.frame = view.bounds
        let b = min(1.0, max(0.35, settings.brightness))
        overlay.alpha = 1 - b
    }

    private func setupTTS() {
        tts.onRange = { [weak self] range in
            self?.handleTTSRange(range)
        }
        tts.onChapterFinished = { [weak self] in
            self?.handleTTSChapterFinished()
        }
        tts.onStateChanged = { [weak self] playing in
            self?.updateTTSBar(playing: playing)
            self?.updateFloatingButton()
            self?.updateNowPlaying()
        }
    }

    // MARK: - 锁屏控制（远程命令）

    /// 启用锁屏界面控制：播放/暂停/上一章/下一章
    private var remoteCommandsReady = false

    private func setupRemoteCommands() {
        guard !remoteCommandsReady else { return }
        remoteCommandsReady = true
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.removeTarget(nil)
        rc.pauseCommand.removeTarget(nil)
        rc.togglePlayPauseCommand.removeTarget(nil)
        rc.nextTrackCommand.removeTarget(nil)
        rc.previousTrackCommand.removeTarget(nil)
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            guard let self = self, !self.userStoppedTTS, self.tts.isPaused else { return .commandFailed }
            self.tts.resume()
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            guard let self = self, self.tts.isSpeaking, !self.tts.isPaused else { return .commandFailed }
            self.tts.pause()
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self, !self.userStoppedTTS, self.tts.isSpeaking || self.tts.isPaused else { return .commandFailed }
            if self.tts.isPaused {
                self.tts.resume()
            } else {
                self.tts.pause()
            }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard self.tts.isSpeaking || self.tts.isPaused else { return }
                let next = self.currentLocation.chapterIndex + 1
                if next < self.chapters.count {
                    self.jumpToChapter(next, pageIndex: 0, continueTTS: true, autoContinue: true)
                }
            }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard self.tts.isSpeaking || self.tts.isPaused else { return }
                let prev = self.currentLocation.chapterIndex - 1
                if prev >= 0 {
                    self.jumpToChapter(prev, pageIndex: 0, continueTTS: true, autoContinue: true)
                }
            }
            return .success
        }
    }

    /// 更新锁屏显示信息
    private func updateNowPlaying() {
        let chapterIndex = currentLocation.chapterIndex
        guard chapterIndex >= 0, chapterIndex < chapters.count else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: book.title,
            MPMediaItemPropertyArtist: chapters[chapterIndex].title,
            MPNowPlayingInfoPropertyPlaybackRate: (tts.isSpeaking && !tts.isPaused) ? 1.0 : 0.0,
            MPMediaItemPropertyAlbumTitle: "微星阅读 · 有声书",
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        // 锁屏显示封面
        if let cover = coverImage() {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cover.size) { _ in cover }
        }
        if let r = speakingRange, let ch = currentChapterLengthSafe, ch > 0 {
            let frac = min(1, max(0, Double(r.location) / (Double(ch) * 0.22)))
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = frac * Double(ch) * 0.22
            info[MPMediaItemPropertyPlaybackDuration] = Double(ch) * 0.22
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        // 关键：允许蓝牙耳机（A2DP 立体声 + HFP），否则连耳机时声音会外放
        // duckOthers 在音调朗读时压低其他音频，不打断系统音
        try? session.setCategory(.playback,
                                 mode: .spokenAudio,
                                 options: [.duckOthers, .allowBluetooth, .allowBluetoothA2DP, .allowAirPlay])
        try? session.setActive(true)
        // 监听路由变化：耳机断开时恢复扬声器，重新连上时切回耳机
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAudioRouteChange),
                                               name: AVAudioSession.routeChangeNotification,
                                               object: nil)
    }

    /// 系统级音频中断（通话、其他 App 占用音频、媒体服务重置）
    /// 锁屏进入后台不视为用户停止：保留朗读会话，并在中断结束时从原断点继续。
    @objc private func handleAudioSessionInterruption(_ note: Notification) {
        guard tts.isSpeaking || tts.isPaused, !userStoppedTTS else { return }
        if note.name == AVAudioSession.mediaServicesWereResetNotification {
            activateAudioSession()
            let idx = currentLocation.chapterIndex
            let offset = currentOffsetForResume()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self, !self.userStoppedTTS else { return }
                self.startSpeaking(chapterIndex: idx, from: offset)
            }
            return
        }
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            wasPlayingBeforeInterruption = (tts.isSpeaking && !tts.isPaused)
            tts.pause()
            activeTTSPanel?.isPlaying = false
            activeTTSPanel?.updatePlayIcon()
        } else if type == .ended {
            let optsRaw = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt) ?? 0
            let opts = AVAudioSession.InterruptionOptions(rawValue: optsRaw)
            if opts.contains(.shouldResume) || wasPlayingBeforeInterruption, !userStoppedTTS {
                activateAudioSession()
                tts.resume()
                activeTTSPanel?.isPlaying = true
                activeTTSPanel?.updatePlayIcon()
                // 若中断期间播放器已终止，从当前朗读位置重新接上
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    guard let self = self, !self.userStoppedTTS else { return }
                    if !self.tts.isSpeaking && !self.tts.isPaused {
                        let idx = self.currentLocation.chapterIndex
                        self.startSpeaking(chapterIndex: idx, from: self.currentOffsetForResume())
                    }
                }
            }
        }
    }

    /// 锁屏/后台：保持音频会话有效，并申请临时后台时间继续预取。
    @objc private func handleAppDidEnterBackground() {
        guard tts.isSpeaking || tts.isPaused, !userStoppedTTS else { return }
        activateAudioSession()
        beginAudioBackgroundTaskIfNeeded()
        RemoteTTS.shared.ensureBackgroundPrefetch()
    }

    @objc private func handleAppWillEnterForeground() {
        endAudioBackgroundTask()
    }

    private var audioBackgroundTask: UIBackgroundTaskIdentifier = .invalid

    private func beginAudioBackgroundTaskIfNeeded() {
        guard audioBackgroundTask == .invalid else { return }
        audioBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "WeixingReaderTTS") { [weak self] in
            self?.endAudioBackgroundTask()
        }
    }

    private func endAudioBackgroundTask() {
        guard audioBackgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(audioBackgroundTask)
        audioBackgroundTask = .invalid
    }

    /// 当前句的原始正文字符偏移（不含章节名前缀）
    private func currentOffsetForResume() -> Int {
        guard let r = speakingRange else {
            return currentCharOffset() ?? 0
        }
        return max(0, r.location)
    }
    @objc private func handleAudioRouteChange(_ note: Notification) {
        // routeChangeReason 来自通知的 userInfo，不是 AVAudioSession 属性
        guard let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
        // 耳机拔掉或新设备接入时，重新激活会话让系统重新路由
        if reason == .oldDeviceUnavailable || reason == .newDeviceAvailable {
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(false)
            try? session.setActive(true)
        }
    }

    @objc private func handleTTSTap() {
        // 底部栏/悬浮「听书」按钮：直接打开听书面板（不再弹横条）
        handleTTSOptionsTap()
    }

    /// 统一的听书启动入口：朗读当前章节 + 应用语速与音色
    private func startSpeaking(chapterIndex: Int, from offset: Int) {
        guard chapterIndex >= 0, chapterIndex < chapters.count else { return }
        userStoppedTTS = false
        listeningActive = true
        ReaderViewController.retainedListeningReader = self
        wasPlayingBeforeInterruption = false
        speakingRange = nil
        // 听书时保持屏幕常亮
        UIApplication.shared.isIdleTimerDisabled = true
        activateAudioSession()
        setupRemoteCommands()
        tts.speak(chapterText: chapters[chapterIndex].text,
                  from: offset,
                  rate: settings.speechRate,
                  voiceID: settings.speechVoice,
                  style: settings.speechStyle,
                  chapterTitle: chapters[chapterIndex].title,
                  nextChapterText: (chapterIndex + 1 < chapters.count) ? chapters[chapterIndex + 1].text : nil)
        // 轻触感 + 提示
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        // 刷新锁屏信息（章节切换后更新）
        updateNowPlaying()
        // 启动兜底监测（防止 onChapterFinished 回调失效）
        startTTSWatch()
        updateFloatingButton()
    }

    /// 听书面板：语速 / 音色
    @objc private func handleTTSOptionsTap() {
        // 打开听书面板：朗读继续，不清空播放
        let wasPlaying = tts.isSpeaking && !tts.isPaused

        let chapterIdx = currentLocation.chapterIndex
        let chapter = chapterIdx >= 0 && chapterIdx < chapters.count ? chapters[chapterIdx] : nil
        let panel = TTSSettingsPanel(
            settings: settings,
            bookTitle: book.title,
            coverImage: coverImage(),
            chapterTitle: chapter?.title ?? "",
            chapterIndex: chapterIdx,
            chapterCount: chapters.count
        )
        activeTTSPanel = panel
        panel.isPlaying = wasPlaying
        panel.totalTime = max(60, Double(chapter?.text.count ?? 300) * 0.22)
        let initial = Double(speakingRange?.location ?? currentCharOffset() ?? 0)
        panel.currentTime = min(panel.totalTime, initial / max(1, Double(chapter?.text.count ?? 300)) * panel.totalTime)

        panel.onChanged = { [weak self] newSettings in
            guard let self = self else { return }
            self.settings = newSettings
            LibraryStore.shared.updateSettings { current in
                current.speechRate = newSettings.speechRate
                current.speechVoice = newSettings.speechVoice
                current.speechStyle = newSettings.speechStyle
            }
            self.refreshTTSBarRate()
        }
        // 定时关闭：到点仅暂停（若本已暂停则保持暂停），不误触发恢复
        panel.onTimerStop = { [weak self, weak panel] in
            guard let self = self else { return }
            if self.tts.isSpeaking && !self.tts.isPaused {
                self.tts.pause()
            }
            panel?.isPlaying = false
            panel?.updatePlayIcon()
            self.showToast("定时已到，已暂停朗读")
        }
        // 收起听书面板：只关面板，不打断朗读，也不停止自动续章监测
        panel.onClose = { [weak self] in
            guard let self = self else { return }
            self.activeTTSPanel = nil
            self.stopTTSProgressTimer()
            // 不设置 userStoppedTTS、不 stopTTSWatch —— 否则章末不会自动续章
        }
        // 面板内停止听书与「听」按钮共用完全退出逻辑
        panel.onStopListening = { [weak self] in self?.exitTTSListening() }
        // 切换音色：从当前朗读位置用新音色继续；暂停中不偷跑
        panel.onVoiceChanged = { [weak self, weak panel] voiceID in
            guard let self = self else { return }
            self.settings.speechVoice = voiceID
            LibraryStore.shared.updateSettings { $0.speechVoice = voiceID }
            if !self.tts.isSpeaking && !self.tts.isPaused { return }
            self.restartSpeakingAtCurrentPosition()
            panel?.isPlaying = self.tts.isSpeaking && !self.tts.isPaused
            panel?.updatePlayIcon()
        }
        // 切换语速：同上；当前句正在播时立即以新语速重读当前句
        panel.onRateChanged = { [weak self, weak panel] rate in
            guard let self = self else { return }
            self.settings.speechRate = rate
            LibraryStore.shared.updateSettings { $0.speechRate = rate }
            if !self.tts.isSpeaking && !self.tts.isPaused { return }
            self.restartSpeakingAtCurrentPosition()
            panel?.isPlaying = self.tts.isSpeaking && !self.tts.isPaused
            panel?.updatePlayIcon()
        }
        panel.onTogglePlay = { [weak self, weak panel] in
            guard let self = self, let panel = panel else { return }
            if self.tts.isSpeaking && !self.tts.isPaused {
                self.tts.pause()
                panel.isPlaying = false
            } else if self.tts.isPaused {
                self.tts.resume()
                panel.isPlaying = true
            } else {
                let idx = max(0, self.currentLocation.chapterIndex)
                if let layout = self.layouts[idx], self.currentLocation.pageIndex < layout.pages.count {
                    self.startSpeaking(chapterIndex: idx, from: layout.pages[self.currentLocation.pageIndex].charStart)
                } else {
                    self.startSpeaking(chapterIndex: idx, from: 0)
                }
                panel.isPlaying = true
            }
            panel.updatePlayIcon()
        }
        panel.onPrevious = { [weak self, weak panel] in
            guard let self = self, let panel = panel else { return }
            let idx = self.currentLocation.chapterIndex - 1
            if idx >= 0 {
                let wasPaused = self.tts.isPaused
                self.jumpToChapter(idx, pageIndex: 0, continueTTS: true)
                if wasPaused { self.tts.pause() }
                panel.isPlaying = !wasPaused
                panel.refreshAll()
            }
        }
        panel.onNext = { [weak self, weak panel] in
            guard let self = self, let panel = panel else { return }
            let idx = self.currentLocation.chapterIndex + 1
            if idx < self.chapters.count {
                let wasPaused = self.tts.isPaused
                self.jumpToChapter(idx, pageIndex: 0, continueTTS: true)
                if wasPaused { self.tts.pause() }
                panel.isPlaying = !wasPaused
                panel.refreshAll()
            }
        }
        panel.onSeek = { [weak self] delta in
            guard let self = self else { return }
            self.seekTTS(bySeconds: delta)
        }
        panel.onOpenChapters = { [weak self] in
            self?.handleTTSChapterList()
        }
        present(panel, animated: true) { [weak self] in
            self?.startTTSProgressTimer()
        }
    }

    /// 书封面图（按 coverHue 生成渐变色块 + 书名首字，与书架样式一致）
    private func coverImage() -> UIImage? {
        let size = CGSize(width: 240, height: 340)
        let renderer = UIGraphicsImageRenderer(size: size)
        let hue = CGFloat(book.coverHue)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let top = UIColor(hue: hue, saturation: 0.45, brightness: 0.52, alpha: 1).cgColor
            let bottom = UIColor(hue: hue, saturation: 0.55, brightness: 0.34, alpha: 1).cgColor
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [top, bottom] as CFArray,
                                     locations: [0, 1]) {
                cg.drawLinearGradient(grad,
                                      start: .zero,
                                      end: CGPoint(x: 0, y: size.height),
                                      options: [])
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 76, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.92)
            ]
            let ch = String(book.title.prefix(1))
            let sz = ch.size(withAttributes: attrs)
            ch.draw(at: CGPoint(x: (size.width - sz.width) / 2,
                                y: (size.height - sz.height) / 2 - 20),
                    withAttributes: attrs)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18, weight: .regular),
                .foregroundColor: UIColor.white.withAlphaComponent(0.75)
            ]
            let t = book.title as NSString
            let tsz = t.size(withAttributes: titleAttrs)
            t.draw(at: CGPoint(x: (size.width - min(tsz.width, size.width - 20)) / 2,
                               y: size.height - 56),
                   withAttributes: titleAttrs)
        }
    }

    /// 当前所在真实朗读位置（标题朗读前奏期间返回 0）
    private func currentSpokenOffset() -> Int {
        if let r = speakingRange { return max(0, r.location) }
        return max(0, currentCharOffset() ?? 0)
    }

    /// 音色/语速变化时按当前朗读位置重读；若此前处于暂停则重读后保持暂停，不自动开播
    private func restartSpeakingAtCurrentPosition() {
        let paused = tts.isPaused
        let idx = max(0, self.currentLocation.chapterIndex)
        let offset = currentSpokenOffset()
        startSpeaking(chapterIndex: idx, from: offset)
        // 章节标题只在从 offset=0 起点时播报；用同一偏移决定是否重读标题，避免中途退回章首
        if paused {
            tts.pause()
        }
    }
    /// 快进/快退若干秒（按已朗读字数估算）
    private func seekTTS(bySeconds delta: Int) {
        guard chapters.indices.contains(currentLocation.chapterIndex) else { return }
        let text = chapters[currentLocation.chapterIndex].text as NSString
        guard text.length > 0 else { return }
        // 估算：中文约 4.5 字/秒
        let chars = Int(Double(abs(delta)) * 4.5)
        let layout = layouts[currentLocation.chapterIndex]
        var base = 0
        if let layout = layout, currentLocation.pageIndex < layout.pages.count {
            base = layout.pages[currentLocation.pageIndex].charStart
        }
        let target = max(0, min(text.length - 1, base + (delta >= 0 ? chars : -chars)))
        let paused = tts.isPaused
        startSpeaking(chapterIndex: currentLocation.chapterIndex, from: target)
        if paused { tts.pause() }
        activeTTSPanel?.isPlaying = !paused
        activeTTSPanel?.updatePlayIcon()
    }

    /// 章节列表（听书用）
    private func handleTTSChapterList() {
        handleCatalogTap()
    }
    /// 面板进度刷新定时器
    private var ttsProgressTimer: Timer?
    /// 听书完成监测定时器（兜底：回调失效时也能自动续章）
    private var ttsWatchTimer: Timer?
    /// 上一次检测到的朗读状态
    private var lastTTSPlaying = false
    /// 连续空闲计数（避免句子间隙误判）
    private var idleTickCount = 0
    /// 听书会话是否进行中（从开始朗读到完全退出/读完；句间短暂停顿仍算听书）
    private var listeningActive = false
    /// 用户是否主动停止了朗读（主动停止不续读）
    private var userStoppedTTS = false
    /// 中断前是否在播放（用于中断结束恢复；用户主动暂停不自动恢复）
    private var wasPlayingBeforeInterruption = false

    private func startTTSProgressTimer() {
        ttsProgressTimer?.invalidate()
        ttsProgressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, let panel = self.activeTTSPanel else { return }
            // 按实际朗读的字符位置计算进度（更准确）
            if let r = self.speakingRange, let ch = self.currentChapterLengthSafe, ch > 0 {
                let frac = min(1, max(0, Double(r.location) / (Double(ch) * 0.22)))
                panel.currentTime = min(panel.totalTime, frac * panel.totalTime)
            } else if self.tts.isSpeaking && !self.tts.isPaused {
                panel.currentTime = min(panel.totalTime, panel.currentTime + 0.5 * Double(self.settings.speechRate))
            }
            panel.updateProgress()
        }
    }

    /// 当前章节的字符数（安全读取）
    private var currentChapterLengthSafe: Int? {
        let i = currentLocation.chapterIndex
        guard i >= 0, i < chapters.count else { return nil }
        return chapters[i].text.count
    }

    // MARK: - 听书完成监测（兜底续章）

    private func startTTSWatch() {
        ttsWatchTimer?.invalidate()
        lastTTSPlaying = tts.isSpeaking
        idleTickCount = 0
        ttsWatchTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            guard !self.userStoppedTTS else { return }

            // 兜底 1：delegate 丢失导致 isPlaying 卡在 true
            // 直接查 AVAudioPlayer，若已停但状态还是播放中，强制收尾
            if TTSPlayer.isRemoteEngine {
                RemoteTTS.shared.forceFinishIfNeeded()
            }

            // 暂停中：不计时空闲，不触发续章（等 resume 后继续）
            if self.tts.isPaused {
                self.idleTickCount = 0
                self.lastTTSPlaying = false
                return
            }
            let nowPlaying = self.tts.isSpeaking
            if nowPlaying {
                self.idleTickCount = 0
                self.lastTTSPlaying = true
                return
            }

            // 兜底 2：仅在确认已读到本章最后一句时才允许触发续章（避免网络重试间隙误跳章）
            guard self.tts.isAtLastSentenceSafe else {
                self.idleTickCount = 0
                return
            }
            self.idleTickCount += 1
            let threshold = 4
            if self.lastTTSPlaying && self.idleTickCount >= threshold {
                AppLog.tts("[Watch] idle \(self.idleTickCount) >= \(threshold) -> autoContinue (cur=\(self.currentLocation.chapterIndex))")
                self.idleTickCount = 0
                self.lastTTSPlaying = false
                self.autoContinueToNextChapter()
            }
        }
    }

    private func stopTTSWatch() {
        ttsWatchTimer?.invalidate()
        ttsWatchTimer = nil
        lastTTSPlaying = false
        idleTickCount = 0
    }


    /// 兜底续章：直接用章节文本启动朗读，不依赖布局是否已构建
    private func autoContinueToNextChapter() {
        guard !userStoppedTTS, !tts.isPaused else { return }
        let cur = currentLocation.chapterIndex
        let next = cur + 1
        AppLog.tts("[Watch] autoContinue cur=\(cur) next=\(next) total=\(chapters.count)")
        guard next < chapters.count else {
            AppLog.tts("[Watch] end of book")
            endAudioBackgroundTask()
            exitTTSListening()
            showToast("本书已朗读完")
            return
        }

        // 1. 更新位置（只做轻量同步，不强依赖 layout）
        currentLocation = ReaderPageLocation(chapterIndex: next, pageIndex: 0)

        // 2. 立刻开始朗读下一章（关键：不等待跳转/布局）
        startSpeaking(chapterIndex: next, from: 0)
        AppLog.tts("[Watch] startSpeaking next=\(next) speaking=\(tts.isSpeaking)")

        // 3. 页面跳转放在朗读之后，避免任何 UI 异常打断朗读
        DispatchQueue.main.async { [weak self] in
                guard let self = self, !self.userStoppedTTS, self.listeningActive else { return }
            if let sc = self.scrollContainer {
                sc.jumpToChapter(next, page: 0)
            } else if let layout = self.layout(for: next) {
                let target = ReaderPageLocation(chapterIndex: next, pageIndex: 0)
                if let pageVC = self.makePageViewController(for: target), let pvc = self.pageViewController {
                    pvc.setViewControllers([pageVC], direction: .forward, animated: true)
                }
                _ = layout
            }
            self.updateBarsContent()
            self.saveProgress()
        }
    }

    private func stopTTSProgressTimer() {
        ttsProgressTimer?.invalidate()
        ttsProgressTimer = nil
    }

    private func handleTTSRange(_ range: NSRange) {
        // 只在真正播放中才高亮/翻页；暂停后不再跟随
        guard tts.isSpeaking && !tts.isPaused else { return }
        speakingRange = range
        // 每句刷新锁屏信息（进度/章节）
        updateNowPlaying()

        // 滚动模式：高亮 + 自动滚到朗读位置
        if let sc = scrollContainer {
            sc.updateSpeakingRange(range, chapter: currentLocation.chapterIndex)
            return
        }

        if let layout = layouts[currentLocation.chapterIndex] {
            let targetPage = layout.pageIndex(containingCharOffset: range.location)
            if targetPage != currentLocation.pageIndex {
                let target = ReaderPageLocation(chapterIndex: currentLocation.chapterIndex, pageIndex: targetPage)
                currentLocation = target
                if let pageVC = makePageViewController(for: target), let pvc = pageViewController {
                    pvc.setViewControllers([pageVC], direction: .forward, animated: false)
                }
                updateBarsContent()
            }
        }
        refreshVisiblePages()
    }

    private func handleTTSChapterFinished() {
        guard !userStoppedTTS else { return }
        let cur = currentLocation.chapterIndex
        AppLog.tts("[Chapter] finished, cur=\(cur) total=\(chapters.count)")
        let nextChapter = cur + 1
        if nextChapter < chapters.count {
            AppLog.tts("[Chapter] -> jump to \(nextChapter)")
            jumpToChapter(nextChapter, pageIndex: 0, continueTTS: true, autoContinue: true)
            AppLog.tts("[Chapter] after jump: loc=\(currentLocation.chapterIndex) speaking=\(tts.isSpeaking) engine=\(tts.currentEngine)")
        } else {
            AppLog.tts("[Chapter] end of book")
            endAudioBackgroundTask()
            exitTTSListening()
            showToast("本书已朗读完")
        }
    }

    private func showTTSBar() { }

    private func updateTTSBar(playing: Bool) { }

    private func hideTTSBar() { }

    private func refreshTTSBarRate() { }

    @objc private func handleTTSPlayPause() {
        tts.togglePause()
        updateTTSBar(playing: !tts.isPaused && tts.isSpeaking)
    }

    @objc private func handleTTSStop() {
        exitTTSListening()
    }
    // MARK: - 阅读时长与进度

    private func startReadingTimer() {
        readingTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            LibraryStore.shared.addReadingTime(5)
            self?.saveProgressIfNeeded()
        }
    }

    private func saveProgressIfNeeded() {
        guard Date().timeIntervalSince(lastProgressSave) > 15 else { return }
        saveProgress()
    }

    private func saveProgress() {
        guard !chapters.isEmpty,
              let layout = layouts[currentLocation.chapterIndex],
              currentLocation.pageIndex >= 0,
              currentLocation.pageIndex < layout.pages.count else { return }
        lastProgressSave = Date()
        let page = layout.pages[currentLocation.pageIndex]
        // 听书时记录到当前朗读字符，重新打开可继续接近原位置；纯阅读记录页首
        let offsetToSave = listeningActive ? currentSpokenOffset() : page.charStart
        LibraryStore.shared.updateProgress(bookID: book.id,
                                           chapterIndex: currentLocation.chapterIndex,
                                           charOffset: offsetToSave)
    }
}

// MARK: - UIPageViewControllerDataSource / Delegate

extension ReaderViewController: UIPageViewControllerDataSource, UIPageViewControllerDelegate {

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let pageVC = viewController as? ReaderPageViewController else { return nil }
        return pageBefore(pageVC.location)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let pageVC = viewController as? ReaderPageViewController else { return nil }
        return pageAfter(pageVC.location)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController],
                            transitionCompleted completed: Bool) {
        guard completed,
              let visible = pageViewController.viewControllers?.first as? ReaderPageViewController else { return }
        currentLocation = visible.location
        updateBarsContent()
        saveProgress()
        refreshVisiblePages()
        prefetchNeighbors()
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            spineLocationFor orientation: UIInterfaceOrientation) -> UIPageViewController.SpineLocation {
        return .min
    }
}

/// 底部工具栏按钮
final class ReaderToolButton: UIControl {

    private let iconView = UIImageView()
    private let label = UILabel.make(font: Fonts.regular(10), color: Theme.textSecondary, alignment: .center)

    init(icon: String, title: String) {
        super.init(frame: .zero)
        iconView.image = UIImage(systemName: icon)
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = Theme.textSecondary
        label.text = title
        // 关键：关闭子视图的交互，否则触摸被图标/文字吃掉，UIControl 收不到 touchUpInside
        iconView.isUserInteractionEnabled = false
        label.isUserInteractionEnabled = false
        addSubviews(iconView, label)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 是否为当前激活的工具（高亮显示）
    var isActive: Bool = false {
        didSet { updateTint() }
    }

    private var normalTint: UIColor = Theme.textSecondary

    private func updateTint() {
        let color = isActive ? UIColor(hex: 0x1AAD19) : normalTint
        iconView.tintColor = color
        label.textColor = color
    }

    func apply(theme: ReaderTheme) {
        normalTint = theme.secondaryText
        updateTint()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        iconView.frame = CGRect(x: width / 2 - 11, y: 5, width: 22, height: 22)
        label.frame = CGRect(x: 0, y: 29, width: width, height: 14)
    }
}
