import UIKit

final class MainTabBarController: UITabBarController {

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        configureTabBar()
        configureViewControllers()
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