import UIKit

final class RankingViewController: UIViewController {

    private let segmentedControl = UISegmentedControl(items: ["飙升榜", "新书榜", "好评榜", "热读榜", "总榜"])
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var books: [Book] = []
    private let footerLabel = UILabel.make(text: "榜单为本地模拟数据，仅作界面演示",
                                          font: Fonts.regular(11),
                                          color: Theme.textTertiary,
                                          alignment: .center)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "榜单"
        view.backgroundColor = Theme.background
        setupSegmentedControl()
        setupTableView()
        loadData()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleLibraryChange),
                                               name: LibraryStore.didChangeNotification,
                                               object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupSegmentedControl() {
        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.backgroundColor = Theme.card
        segmentedControl.selectedSegmentTintColor = Theme.green
        segmentedControl.setTitleTextAttributes([
            .foregroundColor: Theme.textSecondary,
            .font: Fonts.medium(13)
        ], for: .normal)
        segmentedControl.setTitleTextAttributes([
            .foregroundColor: UIColor.white,
            .font: Fonts.medium(13)
        ], for: .selected)
        segmentedControl.addTarget(self, action: #selector(handleSegmentChange), for: .valueChanged)
        view.addSubview(segmentedControl)
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            segmentedControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            segmentedControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            segmentedControl.heightAnchor.constraint(equalToConstant: 34)
        ])
    }

    private func setupTableView() {
        tableView.backgroundColor = .clear
        tableView.separatorColor = Theme.divider
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 82, bottom: 0, right: 16)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(RankListCell.self, forCellReuseIdentifier: "RankListCell")
        tableView.tableFooterView = makeFooterView()
        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 10),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
    }

    private func makeFooterView() -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 60))
        footerLabel.frame = CGRect(x: 0, y: 18, width: view.bounds.width, height: 20)
        container.addSubview(footerLabel)
        return container
    }

    @objc private func handleSegmentChange() {
        loadData()
    }

    @objc private func handleLibraryChange() {
        loadData()
    }

    private func loadData() {
        let catalog = LibraryStore.shared.catalogBooks
        let index = segmentedControl.selectedSegmentIndex
        var list: [Book]
        switch index {
        case 0:
            list = catalog.sorted { lhs, rhs in
                if lhs.featured != rhs.featured { return lhs.featured }
                return lhs.charCount > rhs.charCount
            }
        case 1:
            list = catalog.sorted { $0.addedAt > $1.addedAt }
        case 2:
            list = catalog.sorted { $0.title.count != $1.title.count ? $0.title.count > $1.title.count : $0.charCount > $1.charCount }
        case 3:
            list = catalog.sorted { $0.progressPercent > $1.progressPercent }
        default:
            list = catalog.sorted { $0.charCount > $1.charCount }
        }
        if index == 0 || index == 4 {
            list = weightedShuffle(list)
        }
        books = list
        tableView.reloadData()
    }

    private func weightedShuffle(_ list: [Book]) -> [Book] {
        return list.enumerated().sorted { lhs, rhs in
            let leftScore = (lhs.element.featured ? 3 : 1) * (lhs.element.charCount % 97)
            let rightScore = (rhs.element.featured ? 3 : 1) * (rhs.element.charCount % 97)
            return leftScore > rightScore
        }.map { $0.element }
    }
}

extension RankingViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        books.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "RankListCell", for: indexPath) as! RankListCell
        cell.configure(rank: indexPath.row + 1, book: books[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        78
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let detail = BookDetailViewController(book: books[indexPath.row])
        navigationController?.pushViewController(detail, animated: true)
    }
}

private final class RankListCell: UITableViewCell {

    private let rankLabel = UILabel.make(font: Fonts.bold(17), color: Theme.textTertiary, alignment: .center)
    private let coverView = BookCoverView()
    private let titleLabel = UILabel.make(font: Fonts.medium(15), color: Theme.textPrimary)
    private let authorLabel = UILabel.make(font: Fonts.regular(11), color: Theme.textSecondary)
    private let hotLabel = UILabel.make(font: Fonts.regular(10), color: Theme.textTertiary, alignment: .right)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        contentView.addSubviews(rankLabel, coverView, titleLabel, authorLabel, hotLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = contentView.bounds.height
        rankLabel.frame = CGRect(x: 8, y: (height - 24) / 2, width: 26, height: 24)
        coverView.frame = CGRect(x: 42, y: (height - 58) / 2, width: 42, height: 58)
        let textX: CGFloat = 96
        titleLabel.frame = CGRect(x: textX, y: 18, width: contentView.bounds.width - textX - 110, height: 20)
        authorLabel.frame = CGRect(x: textX, y: 44, width: contentView.bounds.width - textX - 110, height: 16)
        hotLabel.frame = CGRect(x: contentView.bounds.width - 120, y: (height - 18) / 2, width: 104, height: 18)
    }

    func configure(rank: Int, book: Book) {
        rankLabel.text = "\(rank)"
        if rank == 1 {
            rankLabel.textColor = Theme.orange
        } else if rank == 2 {
            rankLabel.textColor = Theme.red
        } else if rank == 3 {
            rankLabel.textColor = UIColor(hex: 0xF6BD16)
        } else {
            rankLabel.textColor = Theme.textTertiary
        }
        coverView.book = book
        titleLabel.text = book.title
        authorLabel.text = book.author
        let hot = 12000 + abs(book.id.hashValue % 880000)
        hotLabel.text = String(format: "%.1f 万人在读", Double(hot) / 10000.0)
    }
}