import UIKit

final class CategoryViewController: UIViewController {

    private let category: String
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var books: [Book] = []

    init(category: String) {
        self.category = category
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = category
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        books = LibraryStore.shared.books(inCategory: category)
        tableView.backgroundColor = .clear
        tableView.separatorColor = Theme.divider
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(SearchBookCell.self, forCellReuseIdentifier: "SearchBookCell")
        tableView.tableFooterView = UIView()
        view.addSubview(tableView)
        tableView.pinEdges(to: view)
    }

    private func openBook(_ book: Book) {
        let detail = BookDetailViewController(book: book)
        navigationController?.pushViewController(detail, animated: true)
    }
}

extension CategoryViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        books.count
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        76
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SearchBookCell", for: indexPath) as! SearchBookCell
        cell.configure(with: books[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        openBook(books[indexPath.row])
    }
}