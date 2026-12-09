import UIKit

final class DiscoverViewController: UIViewController {

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "发现"
        view.backgroundColor = Theme.background
        setupScrollView()
        buildContent()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleLibraryChange),
                                               name: LibraryStore.didChangeNotification,
                                               object: nil)
    }

    @objc private func handleLibraryChange() {
        buildContent()
    }

    private func setupScrollView() {
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        view.addSubview(scrollView)
        scrollView.pinEdges(to: view)

        contentStack.axis = .vertical
        contentStack.spacing = 20
        contentStack.isLayoutMarginsRelativeArrangement = true
        contentStack.layoutMargins = UIEdgeInsets(top: 10, left: 0, bottom: 30, right: 0)
        scrollView.addSubview(contentStack)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor)
        ])
    }

    private func buildContent() {
        for arrangedView in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(arrangedView)
            arrangedView.removeFromSuperview()
        }

        let catalog = LibraryStore.shared.catalogBooks
        guard !catalog.isEmpty else {
            contentStack.addArrangedSubview(makeEmptyView())
            return
        }

        let featured = catalog.filter { $0.featured }
        let recommend = featured.isEmpty ? Array(catalog.prefix(6)) : featured

        contentStack.addArrangedSubview(makeSearchBar())
        contentStack.addArrangedSubview(makeBannerRow())

        contentStack.addArrangedSubview(makeSectionHeader("为你推荐", detail: "编辑精选"))
        let recommendCards = recommend.prefix(6).enumerated().map { index, book in
            makeRecommendCard(book: book,
                              reason: index % 2 == 0 ? "编辑推荐 · 高分好书" : "读过的人都说好")
        }
        contentStack.addArrangedSubview(makeHorizontalRow(Array(recommendCards), height: 104))

        contentStack.addArrangedSubview(makeSectionHeader("书籍分类", detail: nil))
        contentStack.addArrangedSubview(makeCategoryGrid())

        contentStack.addArrangedSubview(makeSectionHeader("热门榜单", detail: "实时更新"))
        contentStack.addArrangedSubview(makeRankingCard(books: Array(recommend.prefix(4))))

        contentStack.addArrangedSubview(makeSectionHeader("新书上架", detail: nil))
        let notFeatured = catalog.filter { !$0.featured }
        let newBookSource = notFeatured.isEmpty ? Array(catalog.prefix(6)) : Array(notFeatured.prefix(6))
        let newBookCards = newBookSource.map { makeSmallBookCard(book: $0) }
        contentStack.addArrangedSubview(makeHorizontalRow(newBookCards, height: 178))

        contentStack.addArrangedSubview(UILabel.make(text: "— 更多内容持续更新中 —",
                                                     font: Fonts.regular(11),
                                                     color: Theme.textTertiary,
                                                     alignment: .center))
    }

    private func makeEmptyView() -> UIView {
        let label = UILabel.make(text: "书城正在整理中，请稍后再来",
                                 font: Fonts.regular(14),
                                 color: Theme.textTertiary,
                                 lines: 0,
                                 alignment: .center)
        label.heightAnchor.constraint(equalToConstant: 200).isActive = true
        return label
    }

    private func makeSearchBar() -> UIView {
        let container = UIView()
        container.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let button = UIButton(type: .system)
        button.backgroundColor = Theme.card
        button.layer.cornerRadius = 10
        button.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
        button.setTitle("  搜索书名、作者", for: .normal)
        button.tintColor = Theme.textTertiary
        button.setTitleColor(Theme.textTertiary, for: .normal)
        button.titleLabel?.font = Fonts.regular(14)
        button.contentHorizontalAlignment = .leading
        button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        button.addTarget(self, action: #selector(showSearch), for: .touchUpInside)
        container.addSubview(button)
        button.pinEdges(to: container, insets: UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16))
        return container
    }

    private func makeBannerRow() -> UIView {
        let width = max(view.bounds.width - 64, 280)
        let banners: [(String, String)] = [
            ("每日一读", "每天 30 分钟，一年读完 20 本"),
            ("限时免费", "本周精选公版好书"),
            ("新书首发", "微星阅读独家排版")
        ]
        let views = banners.enumerated().map { index, item -> UIView in
            makeBannerCard(title: item.0,
                           subtitle: item.1,
                           hue: CGFloat(index) * 0.09 + 0.34,
                           width: width,
                           height: 128)
        }
        return makeHorizontalRow(views, height: 128)
    }

    private func makeBannerCard(title: String, subtitle: String, hue: CGFloat, width: CGFloat, height: CGFloat) -> UIView {
        let banner = TapView()
        banner.layer.cornerRadius = 12
        banner.clipsToBounds = true
        banner.widthAnchor.constraint(equalToConstant: width).isActive = true
        banner.heightAnchor.constraint(equalToConstant: height).isActive = true

        let gradientView = GradientView()
        gradientView.colors = [
            UIColor(hue: hue, saturation: 0.42, brightness: 0.86, alpha: 1),
            UIColor(hue: hue, saturation: 0.62, brightness: 0.46, alpha: 1)
        ]
        banner.addSubview(gradientView)
        gradientView.pinEdges(to: banner)

        let titleLabel = UILabel.make(text: title, font: Fonts.bold(22), color: .white)
        let subtitleLabel = UILabel.make(text: subtitle,
                                         font: Fonts.regular(12),
                                         color: UIColor.white.withAlphaComponent(0.82))
        banner.addSubviews(titleLabel, subtitleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 20),
            titleLabel.topAnchor.constraint(equalTo: banner.topAnchor, constant: 26),
            subtitleLabel.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 20),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8)
        ])

        banner.onTap = { [weak self] in
            guard let self = self else { return }
            if let first = LibraryStore.shared.featuredBooks.first {
                self.openBook(first)
            } else {
                self.showMessage("活动页面正在准备中。")
            }
        }
        return banner
    }

    private func makeRecommendCard(book: Book, reason: String) -> UIView {
        let card = TapView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 10
        card.widthAnchor.constraint(equalToConstant: 258).isActive = true
        card.heightAnchor.constraint(equalToConstant: 104).isActive = true

        let cover = BookCoverView()
        cover.book = book
        cover.frame = CGRect(x: 12, y: 10, width: 64, height: 84)
        let titleLabel = UILabel.make(text: book.title, font: Fonts.medium(15), color: Theme.textPrimary)
        titleLabel.frame = CGRect(x: 88, y: 22, width: 158, height: 20)
        let authorLabel = UILabel.make(text: book.author, font: Fonts.regular(11), color: Theme.textSecondary)
        authorLabel.frame = CGRect(x: 88, y: 46, width: 158, height: 16)
        let reasonLabel = UILabel.make(text: reason, font: Fonts.regular(11), color: Theme.green)
        reasonLabel.frame = CGRect(x: 88, y: 68, width: 158, height: 16)
        card.addSubviews(cover, titleLabel, authorLabel, reasonLabel)

        card.onTap = { [weak self] in
            self?.openBook(book)
        }
        return card
    }

    private func makeCategoryGrid() -> UIView {
        let categories: [(String, UInt32)] = [
            ("文学", 0x5B8FF9), ("小说", 0xF6BD16), ("历史", 0x2E9B5B), ("哲学", 0x7262FD),
            ("诗词", 0xE8684A), ("传记", 0x9270CA), ("心理", 0xFF9D4B), ("科技", 0x269A99)
        ]
        var rows: [UIStackView] = []
        var index = 0
        while index < categories.count {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = 10
            for offset in 0..<4 {
                let itemIndex = index + offset
                if itemIndex < categories.count {
                    row.addArrangedSubview(makeCategoryItem(title: categories[itemIndex].0,
                                                            color: UIColor(hex: categories[itemIndex].1)))
                } else {
                    row.addArrangedSubview(UIView())
                }
            }
            rows.append(row)
            index += 4
        }
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = 10

        let container = UIView()
        container.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    private func makeCategoryItem(title: String, color: UIColor) -> UIView {
        let item = TapView()
        item.backgroundColor = Theme.card
        item.layer.cornerRadius = 8
        item.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let iconContainer = UIView()
        iconContainer.backgroundColor = color.withAlphaComponent(0.14)
        iconContainer.layer.cornerRadius = 10
        iconContainer.translatesAutoresizingMaskIntoConstraints = false

        let iconView = UIImageView(image: UIImage(systemName: "book.fill"))
        iconView.tintColor = color
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel.make(text: title, font: Fonts.regular(13), color: Theme.textPrimary)
        label.translatesAutoresizingMaskIntoConstraints = false

        item.addSubviews(iconContainer, label)
        iconContainer.addSubview(iconView)
        NSLayoutConstraint.activate([
            iconContainer.leadingAnchor.constraint(equalTo: item.leadingAnchor, constant: 8),
            iconContainer.centerYAnchor.constraint(equalTo: item.centerYAnchor),
            iconContainer.widthAnchor.constraint(equalToConstant: 20),
            iconContainer.heightAnchor.constraint(equalToConstant: 20),
            iconView.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 12),
            iconView.heightAnchor.constraint(equalToConstant: 12),
            label.leadingAnchor.constraint(equalTo: iconContainer.trailingAnchor, constant: 5),
            label.trailingAnchor.constraint(lessThanOrEqualTo: item.trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: item.centerYAnchor)
        ])

        item.onTap = { [weak self] in
            self?.showCategory(title)
        }
        return item
    }

    private func makeRankingCard(books: [Book]) -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 10

        let stack = UIStackView()
        stack.axis = .vertical
        for (index, book) in books.enumerated() {
            stack.addArrangedSubview(makeRankRow(rank: index + 1, book: book))
            if index < books.count - 1 {
                let separator = UIView()
                separator.backgroundColor = Theme.divider
                separator.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                stack.addArrangedSubview(separator)
            }
        }
        card.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -4)
        ])

        let wrapper = UIView()
        wrapper.addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -16),
            card.topAnchor.constraint(equalTo: wrapper.topAnchor),
            card.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor)
        ])
        return wrapper
    }

    private func makeRankRow(rank: Int, book: Book) -> UIView {
        let row = TapView()
        row.heightAnchor.constraint(equalToConstant: 70).isActive = true

        let rankLabel = UILabel.make(text: "\(rank)",
                                     font: Fonts.bold(16),
                                     color: rank <= 3 ? Theme.orange : Theme.textTertiary,
                                     alignment: .center)
        let cover = BookCoverView()
        cover.book = book
        let titleLabel = UILabel.make(text: book.title, font: Fonts.medium(15), color: Theme.textPrimary)
        let authorLabel = UILabel.make(text: book.author, font: Fonts.regular(11), color: Theme.textSecondary)
        let hot = 12000 + abs(book.id.hashValue % 880000)
        let hotLabel = UILabel.make(text: String(format: "%.1f 万人在读", Double(hot) / 10000.0),
                                    font: Fonts.regular(10),
                                    color: Theme.textTertiary,
                                    alignment: .right)

        row.addSubviews(rankLabel, cover, titleLabel, authorLabel, hotLabel)
        [rankLabel, cover, titleLabel, authorLabel, hotLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            rankLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            rankLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            rankLabel.widthAnchor.constraint(equalToConstant: 22),
            cover.leadingAnchor.constraint(equalTo: rankLabel.trailingAnchor, constant: 6),
            cover.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            cover.widthAnchor.constraint(equalToConstant: 40),
            cover.heightAnchor.constraint(equalToConstant: 54),
            titleLabel.leadingAnchor.constraint(equalTo: cover.trailingAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: cover.topAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: hotLabel.leadingAnchor, constant: -8),
            authorLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            authorLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
            authorLabel.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -8),
            hotLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            hotLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        row.onTap = { [weak self] in
            self?.openBook(book)
        }
        return row
    }

    private func makeSmallBookCard(book: Book) -> UIView {
        let card = TapView()
        card.widthAnchor.constraint(equalToConstant: 96).isActive = true
        card.heightAnchor.constraint(equalToConstant: 178).isActive = true

        let cover = BookCoverView()
        cover.book = book
        cover.frame = CGRect(x: 0, y: 0, width: 96, height: 128)
        let titleLabel = UILabel.make(text: book.title, font: Fonts.medium(12), color: Theme.textPrimary)
        titleLabel.frame = CGRect(x: 0, y: 136, width: 96, height: 17)
        let authorLabel = UILabel.make(text: book.author, font: Fonts.regular(10), color: Theme.textSecondary)
        authorLabel.frame = CGRect(x: 0, y: 154, width: 96, height: 14)
        card.addSubviews(cover, titleLabel, authorLabel)

        card.onTap = { [weak self] in
            self?.openBook(book)
        }
        return card
    }

    private func makeSectionHeader(_ title: String, detail: String?) -> UIView {
        let container = UIView()
        container.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let titleLabel = UILabel.make(text: title, font: Fonts.semibold(18), color: Theme.textPrimary)
        container.addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        if let detail = detail {
            let detailLabel = UILabel.make(text: detail, font: Fonts.regular(12), color: Theme.textTertiary, alignment: .right)
            container.addSubview(detailLabel)
            detailLabel.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                detailLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
                detailLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor)
            ])
        }
        return container
    }

    private func makeHorizontalRow(_ views: [UIView], height: CGFloat) -> UIView {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .horizontal
        stack.spacing = 12
        stack.alignment = .top
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.heightAnchor),
            scroll.heightAnchor.constraint(equalToConstant: height)
        ])
        return scroll
    }

    private func openBook(_ book: Book) {
        let reader = ReaderViewController(book: book)
        navigationController?.pushViewController(reader, animated: true)
    }

    @objc private func showSearch() {
        showMessage("搜索功能将在后续版本开放。", title: "搜索")
    }

    private func showCategory(_ category: String) {
        let count = LibraryStore.shared.books(inCategory: category).count
        if count > 0 {
            showMessage("「\(category)」分类下共有 \(count) 本书，分类页正在制作中。", title: category)
        } else {
            showMessage("「\(category)」分类正在整理中。", title: category)
        }
    }
}

private final class GradientView: UIView {
    private let gradientLayer = CAGradientLayer()

    var colors: [UIColor] = [] {
        didSet {
            gradientLayer.colors = colors.map { $0.cgColor }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        gradientLayer.startPoint = CGPoint(x: 0, y: 0)
        gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(gradientLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
    }
}