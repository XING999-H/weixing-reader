import UIKit

final class SearchViewController: UIViewController {

    private let searchController = UISearchController(searchResultsController: nil)
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel.make(text: "搜索书名、作者或分类",
                                        font: Fonts.regular(14),
                                        color: Theme.textTertiary,
                                        lines: 0,
                                        alignment: .center)
    private var results: [Book] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "搜索"
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never

        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "搜索书名、作者"
        searchController.searchBar.tintColor = Theme.green
        searchController.searchBar.searchBarStyle = .minimal
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        tableView.backgroundColor = .clear
        tableView.separatorColor = Theme.divider
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(SearchBookCell.self, forCellReuseIdentifier: "SearchBookCell")
        tableView.tableFooterView = UIView()
        view.addSubview(tableView)
        tableView.pinEdges(to: view)

        view.addSubview(emptyLabel)
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -60)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        searchController.searchBar.becomeFirstResponder()
    }

    private func updateResults() {
        let keyword = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            results = []
            tableView.reloadData()
            emptyLabel.text = "搜索书名、作者或分类"
            emptyLabel.isHidden = false
            return
        }
        results = LibraryStore.shared.catalogBooks.filter { book in
            book.title.contains(keyword)
                || book.author.contains(keyword)
                || book.category.contains(keyword)
                || book.intro.contains(keyword)
        }
        tableView.reloadData()
        emptyLabel.text = "没有找到「\(keyword)」相关的书"
        emptyLabel.isHidden = !results.isEmpty
    }

    private func openBook(_ book: Book) {
        let detail = BookDetailViewController(book: book)
        navigationController?.pushViewController(detail, animated: true)
    }
}

extension SearchViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        updateResults()
    }
}

extension SearchViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        results.count
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        76
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SearchBookCell", for: indexPath) as! SearchBookCell
        cell.configure(with: results[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        searchController.searchBar.resignFirstResponder()
        openBook(results[indexPath.row])
    }
}

final class SearchBookCell: UITableViewCell {

    private let coverView = BookCoverView()
    private let titleLabel = UILabel.make(font: Fonts.medium(16), color: Theme.textPrimary)
    private let authorLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textSecondary)
    private let categoryLabel = UILabel.make(font: Fonts.regular(10), color: Theme.green)
    private let card = UIView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 10
        contentView.addSubview(card)
        card.addSubviews(coverView, titleLabel, authorLabel, categoryLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        card.frame = CGRect(x: 16, y: 4, width: contentView.bounds.width - 32, height: contentView.bounds.height - 8)
        let cardHeight = card.bounds.height
        coverView.frame = CGRect(x: 10, y: (cardHeight - 54) / 2, width: 40, height: 54)
        titleLabel.frame = CGRect(x: 62, y: cardHeight / 2 - 20, width: max(card.bounds.width - 74, 100), height: 20)
        authorLabel.frame = CGRect(x: 62, y: cardHeight / 2 + 2, width: 160, height: 16)
        categoryLabel.frame = CGRect(x: card.bounds.width - 90, y: cardHeight / 2 - 8, width: 80, height: 16)
        categoryLabel.textAlignment = .right
    }

    func configure(with book: Book) {
        coverView.book = book
        titleLabel.text = book.title
        authorLabel.text = book.author
        categoryLabel.text = book.category
    }
}