import UIKit

final class BookDetailViewController: UIViewController {

    private let book: Book
    private var currentBook: Book
    private let scrollView = UIScrollView()
    private let coverContainer = UIView()
    private let coverView = BookCoverView()
    private let titleLabel = UILabel.make(font: Fonts.bold(24), color: Theme.textPrimary, alignment: .center)
    private let authorLabel = UILabel.make(font: Fonts.regular(13), color: Theme.textSecondary, alignment: .center)
    private let metaLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textTertiary, alignment: .center)
    private let introTitleLabel = UILabel.make(text: "简介", font: Fonts.semibold(16), color: Theme.textPrimary)
    private let introLabel = UILabel.make(font: Fonts.regular(14), color: Theme.textSecondary, lines: 0)
    private let readButton = UIButton.make(title: "开始阅读")
    private let shelfButton = UIButton.make(title: "加入书架",
                                           titleColor: Theme.green,
                                           background: Theme.lightGreen)
    private let bottomBar = UIView()

    init(book: Book) {
        self.book = book
        self.currentBook = LibraryStore.shared.book(withID: book.id) ?? book
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = currentBook.title
        view.backgroundColor = Theme.card
        setupNavigationItems()
        setupContent()
        setupBottomBar()
        refreshButtonState()
    }

    private func setupNavigationItems() {
        navigationItem.largeTitleDisplayMode = .never
    }

    private func setupContent() {
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 100, right: 0)
        view.addSubview(scrollView)
        scrollView.pinEdges(to: view)

        coverView.book = currentBook
        coverContainer.addSubview(coverView)
        coverContainer.layer.shadowColor = UIColor.black.cgColor
        coverContainer.layer.shadowOpacity = 0.18
        coverContainer.layer.shadowRadius = 12
        coverContainer.layer.shadowOffset = CGSize(width: 0, height: 8)

        titleLabel.text = currentBook.title
        authorLabel.text = "\(currentBook.author) · \(currentBook.category)"
        let wan = max(currentBook.charCount / 10000, 1)
        metaLabel.text = "\(wan) 万字 · \(currentBook.chapterCount) 章 · \(currentBook.readingTimeText)"
        introTitleLabel.text = "简介"
        introLabel.text = currentBook.intro
        introLabel.lineBreakMode = .byWordWrapping

        scrollView.addSubviews(coverContainer, titleLabel, authorLabel, metaLabel, introTitleLabel, introLabel)
    }

    private func setupBottomBar() {
        bottomBar.backgroundColor = Theme.card
        bottomBar.layer.shadowColor = UIColor.black.cgColor
        bottomBar.layer.shadowOpacity = 0.08
        bottomBar.layer.shadowRadius = 8
        bottomBar.layer.shadowOffset = CGSize(width: 0, height: -3)
        readButton.layer.cornerRadius = 10
        shelfButton.layer.cornerRadius = 10
        shelfButton.layer.borderWidth = 1
        shelfButton.layer.borderColor = Theme.green.withAlphaComponent(0.4).cgColor
        readButton.addTarget(self, action: #selector(handleRead), for: .touchUpInside)
        shelfButton.addTarget(self, action: #selector(handleAddToShelf), for: .touchUpInside)
        bottomBar.addSubviews(readButton, shelfButton)
        view.addSubview(bottomBar)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let safeBottom = view.safeAreaInsets.bottom
        bottomBar.frame = CGRect(x: 0, y: view.bounds.height - safeBottom - 64, width: width, height: safeBottom + 64)
        let onShelf = LibraryStore.shared.isOnShelf(id: currentBook.id)
        shelfButton.isHidden = onShelf
        if onShelf {
            readButton.frame = CGRect(x: 20, y: 10, width: width - 40, height: 44)
        } else {
            readButton.frame = CGRect(x: 20, y: 10, width: width - 40 - 138 - 12, height: 44)
            shelfButton.frame = CGRect(x: width - 138 - 20, y: 10, width: 138, height: 44)
        }

        let top: CGFloat = 20
        let coverWidth: CGFloat = 128
        let coverHeight: CGFloat = coverWidth * 1.34
        coverContainer.frame = CGRect(x: (width - coverWidth) / 2, y: top, width: coverWidth, height: coverHeight)
        coverView.frame = CGRect(x: 0, y: 0, width: coverWidth, height: coverHeight)

        titleLabel.frame = CGRect(x: 24, y: coverContainer.frame.maxY + 20, width: width - 48, height: 30)
        authorLabel.frame = CGRect(x: 24, y: titleLabel.frame.maxY + 6, width: width - 48, height: 18)
        metaLabel.frame = CGRect(x: 24, y: authorLabel.frame.maxY + 8, width: width - 48, height: 18)

        introTitleLabel.frame = CGRect(x: 24, y: metaLabel.frame.maxY + 26, width: width - 48, height: 22)
        let introWidth = width - 48
        let introHeight = (currentBook.intro as NSString).boundingRect(with: CGSize(width: introWidth, height: 1000),
                                                                      options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                                      attributes: [.font: Fonts.regular(14)],
                                                                      context: nil).height
        introLabel.frame = CGRect(x: 24, y: introTitleLabel.frame.maxY + 10, width: introWidth, height: max(introHeight, 20))
        scrollView.contentSize = CGSize(width: width, height: introLabel.frame.maxY + 40)
    }

    private func refreshButtonState() {
        let onShelf = LibraryStore.shared.isOnShelf(id: currentBook.id)
        shelfButton.isHidden = onShelf
        let progressTitle = currentBook.hasProgress ? "继续阅读" : "开始阅读"
        readButton.setTitle(progressTitle, for: .normal)
        let readWidth = view.bounds.width - 20 - 138 - 12
        readButton.frame.size.width = onShelf ? view.bounds.width - 40 : readWidth
    }

    @objc private func handleRead() {
        LibraryStore.shared.addToShelf(bookID: currentBook.id)
        if let latest = LibraryStore.shared.book(withID: currentBook.id) {
            currentBook = latest
        }
        let reader = ReaderViewController(book: currentBook)
        navigationController?.pushViewController(reader, animated: true)
    }

    @objc private func handleAddToShelf() {
        LibraryStore.shared.addToShelf(bookID: currentBook.id)
        if let latest = LibraryStore.shared.book(withID: currentBook.id) {
            currentBook = latest
        }
        refreshButtonState()
        showToast("已加入书架")
    }
}