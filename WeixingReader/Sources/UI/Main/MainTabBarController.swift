import UIKit

final class MainTabBarController: UITabBarController {

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        configureTabBar()
        configureViewControllers()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        handleLaunchArgumentsIfNeeded()
    }

    private var didHandleLaunchArguments = false

    /// 供 CI 模拟器截图使用：-uiTab 0..3 切换页面，-uiOpenReader 直接打开阅读器
    private func handleLaunchArgumentsIfNeeded() {
        guard !didHandleLaunchArguments else { return }
        didHandleLaunchArguments = true
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-uiTab"), index + 1 < arguments.count,
           let tab = Int(arguments[index + 1]) {
            selectedIndex = min(max(tab, 0), max((viewControllers?.count ?? 1) - 1, 0))
        }
        if arguments.contains("-uiOpenReader") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self = self,
                      let book = LibraryStore.shared.shelfBooks.first else { return }
                let reader = ReaderViewController(book: book)
                (self.selectedViewController as? UINavigationController)?.pushViewController(reader, animated: false)
            }
        }
        if arguments.contains("-uiOpenDetail") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self = self,
                      let book = LibraryStore.shared.shelfBooks.first else { return }
                let detail = BookDetailViewController(book: book)
                (self.selectedViewController as? UINavigationController)?.pushViewController(detail, animated: false)
            }
        }
        if arguments.contains("-uiOpenSearch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self = self else { return }
                let search = SearchViewController()
                (self.selectedViewController as? UINavigationController)?.pushViewController(search, animated: false)
            }
        }
        if let index = arguments.firstIndex(of: "-uiOpenCategory"), index + 1 < arguments.count {
            let category = arguments[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self = self else { return }
                let categoryVC = CategoryViewController(category: category)
                (self.selectedViewController as? UINavigationController)?.pushViewController(categoryVC, animated: false)
            }
        }
    }

    private func configureTabBar() {
        tabBar.tintColor = Theme.green
        tabBar.unselectedItemTintColor = Theme.textTertiary
        tabBar.isTranslucent = false

        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Theme.card
        appearance.shadowColor = Theme.divider
        tabBar.standardAppearance = appearance
    }

    private func configureViewControllers() {
        let shelf = makeNavigationController(root: ShelfViewController())
        shelf.tabBarItem = UITabBarItem(title: "书架",
                                        image: UIImage(systemName: "book.fill"),
                                        selectedImage: UIImage(systemName: "book.fill"))

        let discover = makeNavigationController(root: DiscoverViewController())
        discover.tabBarItem = UITabBarItem(title: "发现",
                                           image: UIImage(systemName: "safari.fill"),
                                           selectedImage: UIImage(systemName: "safari.fill"))

        let ranking = makeNavigationController(root: RankingViewController())
        ranking.tabBarItem = UITabBarItem(title: "榜单",
                                          image: UIImage(systemName: "chart.bar.fill"),
                                          selectedImage: UIImage(systemName: "chart.bar.fill"))

        let profile = makeNavigationController(root: ProfileViewController())
        profile.tabBarItem = UITabBarItem(title: "我的",
                                          image: UIImage(systemName: "person.fill"),
                                          selectedImage: UIImage(systemName: "person.fill"))

        setViewControllers([shelf, discover, ranking, profile], animated: false)
    }

    private func makeNavigationController(root: UIViewController) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.prefersLargeTitles = true
        navigation.navigationBar.tintColor = Theme.textPrimary

        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Theme.card
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [
            .foregroundColor: Theme.textPrimary,
            .font: Fonts.semibold(17)
        ]
        appearance.largeTitleTextAttributes = [
            .foregroundColor: Theme.textPrimary,
            .font: Fonts.bold(28)
        ]
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        return navigation
    }
}