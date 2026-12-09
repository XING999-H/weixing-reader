import UIKit

final class ShelfViewController: UIViewController {

    private let collectionView: UICollectionView
    private var shelfBooks: [Book] = []
    private var continueBook: Book?
    private let emptyLabel = UILabel.make(text: "书架空空如也\n去「发现」挑一本好书吧",
                                        font: Fonts.regular(14),
                                        color: Theme.textTertiary,
                                        lines: 0,
                                        alignment: .center)

    private var hasContinueSection: Bool {
        continueBook != nil
    }

    init() {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 12
        layout.minimumLineSpacing = 20
        layout.sectionInset = UIEdgeInsets(top: 8, left: 16, bottom: 28, right: 16)
        self.collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "书架"
        view.backgroundColor = Theme.background
        setupNavigationItems()
        setupCollectionView()
        reloadData()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleLibraryChange),
                                               name: LibraryStore.didChangeNotification,
                                               object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadData()
    }

    private func setupNavigationItems() {
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(image: UIImage(systemName: "ellipsis"),
                            style: .plain,
                            target: self,
                            action: #selector(showMoreMenu)),
            UIBarButtonItem(image: UIImage(systemName: "magnifyingglass"),
                            style: .plain,
                            target: self,
                            action: #selector(showSearch))
        ]
    }

    private func setupCollectionView() {
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(ContinueReadingCell.self,
                                forCellWithReuseIdentifier: "ContinueReadingCell")
        collectionView.register(BookGridCell.self,
                                forCellWithReuseIdentifier: "BookGridCell")
        collectionView.register(SectionHeaderView.self,
                                forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                withReuseIdentifier: "SectionHeaderView")
        view.addSubview(collectionView)
        collectionView.pinEdges(to: view)

        emptyLabel.isHidden = true
        view.addSubview(emptyLabel)
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -60)
        ])
    }

    @objc private func handleLibraryChange() {
        reloadData()
    }

    private func reloadData() {
        shelfBooks = LibraryStore.shared.shelfBooks
        continueBook = LibraryStore.shared.lastReadBook
        emptyLabel.isHidden = !shelfBooks.isEmpty
        collectionView.reloadData()
    }

    @objc private func showMoreMenu() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "导入本地书籍", style: .default) { [weak self] _ in
            self?.presentImportPicker()
        })
        sheet.addAction(UIAlertAction(title: "管理书架分组", style: .default) { [weak self] _ in
            self?.showMessage("书架分组将在后续版本支持，当前按最近阅读排序。", title: "书架分组")
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func presentImportPicker() {
        showMessage("请到「我的 → 导入书籍」选择 UTF-8 编码的 TXT 文件导入。", title: "导入书籍")
    }

    private func openBook(_ book: Book) {
        let detail = BookDetailViewController(book: book)
        navigationController?.pushViewController(detail, animated: true)
    }

    private func openReader(_ book: Book) {
        let reader = ReaderViewController(book: book)
        navigationController?.pushViewController(reader, animated: true)
    }

    @objc private func showSearch() {
        let search = SearchViewController()
        navigationController?.pushViewController(search, animated: true)
    }
}

// MARK: - UICollectionViewDataSource / Delegate

extension ShelfViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        hasContinueSection ? 2 : 1
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        if hasContinueSection && section == 0 {
            return 1
        }
        return shelfBooks.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if hasContinueSection && indexPath.section == 0 {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "ContinueReadingCell", for: indexPath) as! ContinueReadingCell
            if let book = continueBook {
                cell.configure(with: book)
                cell.onContinue = { [weak self] in
                    self?.openReader(book)
                }
            }
            return cell
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "BookGridCell", for: indexPath) as! BookGridCell
        if indexPath.item < shelfBooks.count {
            cell.configure(with: shelfBooks[indexPath.item])
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind,
                                                                     withReuseIdentifier: "SectionHeaderView",
                                                                     for: indexPath) as! SectionHeaderView
        if hasContinueSection && indexPath.section == 0 {
            header.configure(title: "继续阅读", detail: nil)
        } else {
            header.configure(title: "我的书架", detail: "共 \(shelfBooks.count) 本")
        }
        return header
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        if hasContinueSection && indexPath.section == 0 {
            return CGSize(width: collectionView.bounds.width - 32, height: 132)
        }
        let itemWidth = floor((collectionView.bounds.width - 32 - 24) / 3)
        return CGSize(width: itemWidth, height: itemWidth * 1.34 + 44)
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: 44)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        if hasContinueSection && indexPath.section == 0 {
            if let book = continueBook { openReader(book) }
            return
        }
        if indexPath.item < shelfBooks.count {
            openBook(shelfBooks[indexPath.item])
        }
    }

    func collectionView(_ collectionView: UICollectionView,
                        contextMenuConfigurationForItemAt indexPath: IndexPath,
                        point: CGPoint) -> UIContextMenuConfiguration? {
        let book: Book?
        if hasContinueSection && indexPath.section == 0 {
            book = continueBook
        } else {
            book = indexPath.item < shelfBooks.count ? shelfBooks[indexPath.item] : nil
        }
        guard let target = book else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            let remove = UIAction(title: "从书架移除",
                                  image: UIImage(systemName: "trash"),
                                  attributes: .destructive) { _ in
                LibraryStore.shared.removeFromShelf(bookID: target.id)
            }
            return UIMenu(title: target.title, children: [remove])
        }
    }
}

// MARK: - Cells

final class SectionHeaderView: UICollectionReusableView {
    private let titleLabel = UILabel.make(font: Fonts.semibold(18), color: Theme.textPrimary)
    private let detailLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textTertiary, alignment: .right)

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubviews(titleLabel, detailLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.frame = CGRect(x: 16, y: (bounds.height - 24) / 2, width: bounds.width * 0.55, height: 24)
        detailLabel.frame = CGRect(x: bounds.width * 0.55, y: (bounds.height - 18) / 2 + 1,
                                   width: bounds.width * 0.45 - 16, height: 18)
    }

    func configure(title: String, detail: String?) {
        titleLabel.text = title
        detailLabel.text = detail
    }
}

private final class BookGridCell: UICollectionViewCell {
    private let coverView = BookCoverView()
    private let titleLabel = UILabel.make(font: Fonts.medium(13), color: Theme.textPrimary)
    private let subtitleLabel = UILabel.make(font: Fonts.regular(11), color: Theme.textSecondary)

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addSubviews(coverView, titleLabel, subtitleLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        let coverHeight = contentView.bounds.height - 40
        coverView.frame = CGRect(x: 0, y: 0, width: width, height: coverHeight)
        titleLabel.frame = CGRect(x: 0, y: coverHeight + 7, width: width, height: 17)
        subtitleLabel.frame = CGRect(x: 0, y: coverHeight + 24, width: width, height: 15)
    }

    func configure(with book: Book) {
        coverView.book = book
        titleLabel.text = book.title
        if book.finished {
            subtitleLabel.text = "已读完"
            subtitleLabel.textColor = Theme.green
        } else if book.hasProgress {
            subtitleLabel.text = "已读 \(Int(book.progressPercent * 100))%"
            subtitleLabel.textColor = Theme.green
        } else {
            subtitleLabel.text = book.author
            subtitleLabel.textColor = Theme.textSecondary
        }
    }
}

private final class ContinueReadingCell: UICollectionViewCell {
    var onContinue: (() -> Void)?

    private let cardView = UIView()
    private let coverView = BookCoverView()
    private let titleLabel = UILabel.make(font: Fonts.semibold(17), color: Theme.textPrimary)
    private let detailLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textSecondary)
    private let progressLabel = UILabel.make(font: Fonts.regular(12), color: Theme.green)
    private let continueButton = UIButton.make(title: "继续阅读", font: Fonts.medium(14))

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addSubview(cardView)
        cardView.backgroundColor = Theme.card
        cardView.layer.cornerRadius = 10
        cardView.addSubviews(coverView, titleLabel, detailLabel, progressLabel, continueButton)
        continueButton.addTarget(self, action: #selector(handleContinue), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cardView.frame = contentView.bounds
        let height = contentView.bounds.height
        coverView.frame = CGRect(x: 16, y: 14, width: 62, height: 84)
        let textX: CGFloat = 94
        let buttonWidth: CGFloat = 98
        titleLabel.frame = CGRect(x: textX, y: 20, width: contentView.bounds.width - textX - 24, height: 22)
        detailLabel.frame = CGRect(x: textX, y: 46, width: contentView.bounds.width - textX - 24, height: 16)
        progressLabel.frame = CGRect(x: textX, y: 68, width: contentView.bounds.width - textX - 24, height: 16)
        continueButton.frame = CGRect(x: contentView.bounds.width - buttonWidth - 16,
                                      y: height - 16 - 32,
                                      width: buttonWidth,
                                      height: 32)
    }

    func configure(with book: Book) {
        coverView.book = book
        titleLabel.text = book.title
        detailLabel.text = "\(book.author) · \(book.category)"
        if book.finished {
            progressLabel.text = "已读完 · 继续阅读"
        } else if book.lastReadAt != nil {
            progressLabel.text = "已读 \(max(1, min(99, Int(book.progressPercent * 100))))% · 继续阅读"
        } else {
            progressLabel.text = "尚未开始阅读"
        }
    }

    @objc private func handleContinue() {
        onContinue?()
    }
}