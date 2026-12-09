import UIKit

/// 阅读器（初版：单章文本渲染；随后迭代为分页仿真翻页）
final class ReaderViewController: UIViewController {

    private let book: Book
    private var chapters: [Chapter] = []
    private var chapterIndex = 0
    private var theme: ReaderTheme
    private var settings: ReaderSettings
    private var readingTimer: Timer?
    private var lastProgressSave = Date()

    private let textView = UITextView()
    private let topBar = UIView()
    private let bottomBar = UIView()
    private let backButton = UIButton(type: .system)
    private let chapterTitleLabel = UILabel.make(font: Fonts.semibold(16), color: Theme.textPrimary, alignment: .center)
    private let progressLabel = UILabel.make(font: Fonts.regular(11), color: Theme.textSecondary)
    private let loadingView = UIActivityIndicatorView(style: .medium)
    private var barsHidden = false

    init(book: Book) {
        self.book = book
        self.theme = Theme.readerTheme(at: LibraryStore.shared.settings.themeIndex)
        self.settings = LibraryStore.shared.settings
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        readingTimer?.invalidate()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        theme.isDark ? .lightContent : .darkContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = theme.background
        setupBars()
        setupTextView()
        setupGestures()
        loadChapters()
        startReadingTimer()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        saveProgress()
    }

    private func setupBars() {
        topBar.backgroundColor = theme.barBackground.withAlphaComponent(0.96)
        bottomBar.backgroundColor = theme.barBackground.withAlphaComponent(0.96)
        view.addSubviews(topBar, bottomBar)

        backButton.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        backButton.tintColor = theme.text
        backButton.addTarget(self, action: #selector(goBack), for: .touchUpInside)

        chapterTitleLabel.textColor = theme.text
        progressLabel.textColor = theme.secondaryText
        progressLabel.textAlignment = .center

        topBar.addSubviews(backButton, chapterTitleLabel)
        bottomBar.addSubview(progressLabel)

        topBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        backButton.translatesAutoresizingMaskIntoConstraints = false
        chapterTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        progressLabel.translatesAutoresizingMaskIntoConstraints = false

        let safeTop = view.safeAreaLayoutGuide.topAnchor
        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.bottomAnchor.constraint(equalTo: safeTop, constant: 52),

            backButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            backButton.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -12),
            backButton.widthAnchor.constraint(equalToConstant: 32),
            backButton.heightAnchor.constraint(equalToConstant: 32),

            chapterTitleLabel.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 64),
            chapterTitleLabel.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -64),
            chapterTitleLabel.centerYAnchor.constraint(equalTo: backButton.centerYAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -48),

            progressLabel.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 24),
            progressLabel.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -24),
            progressLabel.centerYAnchor.constraint(equalTo: bottomBar.centerYAnchor)
        ])
    }

    private func setupTextView() {
        textView.isEditable = false
        textView.isSelectable = true
        textView.showsVerticalScrollIndicator = false
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 24, left: 22, bottom: 32, right: 22)
        textView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 64, right: 0)
        view.insertSubview(textView, at: 0)
        textView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            textView.topAnchor.constraint(equalTo: view.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        loadingView.color = theme.secondaryText
        view.addSubview(loadingView)
        loadingView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            loadingView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        loadingView.startAnimating()
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        textView.addGestureRecognizer(tap)
    }

    private func loadChapters() {
        let targetBook = book
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let loaded = BookTextLoader.shared.loadChapters(for: targetBook) ?? []
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.chapters = loaded
                self.chapterIndex = min(max(targetBook.progress.chapterIndex, 0), max(loaded.count - 1, 0))
                self.renderChapter()
            }
        }
    }

    private func renderChapter() {
        loadingView.stopAnimating()
        guard chapterIndex >= 0 && chapterIndex < chapters.count else {
            chapterTitleLabel.text = "加载失败"
            progressLabel.text = "无法读取本书内容"
            return
        }
        let chapter = chapters[chapterIndex]
        chapterTitleLabel.text = chapter.title

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = settings.lineSpacing
        paragraphStyle.paragraphSpacing = settings.paragraphSpacing
        paragraphStyle.firstLineHeadIndent = settings.fontSize * 2
        paragraphStyle.headIndent = 0
        let attributes: [NSAttributedString.Key: Any] = [
            .font: settings.font(),
            .foregroundColor: theme.text,
            .paragraphStyle: paragraphStyle
        ]
        textView.attributedText = NSAttributedString(string: chapter.text, attributes: attributes)
        textView.backgroundColor = theme.background

        let percent = chapters.count > 0 ? Double(chapterIndex + 1) / Double(chapters.count) : 0
        progressLabel.text = "\(chapter.title) · 第 \(chapterIndex + 1)/\(chapters.count) 章 · \(Int(percent * 100))%"
        view.backgroundColor = theme.background
    }

    @objc private func handleTap() {
        barsHidden.toggle()
        UIView.animate(withDuration: 0.18) {
            self.topBar.alpha = self.barsHidden ? 0 : 1
            self.bottomBar.alpha = self.barsHidden ? 0 : 1
        }
    }

    @objc private func goBack() {
        saveProgress()
        navigationController?.popViewController(animated: true)
    }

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
        guard !chapters.isEmpty else { return }
        lastProgressSave = Date()
        LibraryStore.shared.updateProgress(bookID: book.id,
                                           chapterIndex: chapterIndex,
                                           charOffset: 0)
    }
}

extension ReaderViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}