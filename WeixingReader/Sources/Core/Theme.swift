import UIKit

/// 阅读器配色方案（微信读书风格：白 / 羊皮纸 / 护眼 / 夜间）
struct ReaderTheme {
    let name: String
    let background: UIColor
    let text: UIColor
    let secondaryText: UIColor
    let barBackground: UIColor
    let isDark: Bool
}

enum Theme {
    // 品牌色（微信读书主色）
    static let green = UIColor(hex: 0x1AAD19)
    static let darkGreen = UIColor(hex: 0x129611)
    static let lightGreen = UIColor(hex: 0xE9F7E8)

    // 基础色（微信读书浅色界面）
    static let background = UIColor(hex: 0xF7F7F7)
    static let card = UIColor.white
    static let textPrimary = UIColor(hex: 0x1F1F1F)
    static let textSecondary = UIColor(hex: 0x888888)
    static let textTertiary = UIColor(hex: 0xB2B2B2)
    static let divider = UIColor(hex: 0xEDEDED)
    static let orange = UIColor(hex: 0xFF8F1F)
    static let red = UIColor(hex: 0xFF6B6B)

    /// 微信读书阅读界面配色（RGB 直接从微信读书阅读设置截图取色）
    /// 颜色行：白 / 黄 / 绿 / 黑；正文页底色 #F8F8FA；正文纯黑
    static let readerThemes: [ReaderTheme] = [
        // 1. 白色（微信读书「颜色」第 1 个）
        ReaderTheme(name: "白色",
                    background: UIColor(hex: 0xFFFFFF),
                    text: UIColor(hex: 0x000000),
                    secondaryText: UIColor(hex: 0xB2B2B2),
                    barBackground: UIColor(hex: 0xF8F8FA),
                    isDark: false),
        // 2. 黄色（微信读书「颜色」第 2 个）
        ReaderTheme(name: "黄色",
                    background: UIColor(hex: 0xF7F0DE),
                    text: UIColor(hex: 0x000000),
                    secondaryText: UIColor(hex: 0xB5AC94),
                    barBackground: UIColor(hex: 0xEFE7D2),
                    isDark: false),
        // 3. 绿色（微信读书「颜色」第 3 个）
        ReaderTheme(name: "绿色",
                    background: UIColor(hex: 0xCDEFCE),
                    text: UIColor(hex: 0x000000),
                    secondaryText: UIColor(hex: 0x8FAE90),
                    barBackground: UIColor(hex: 0xBFE4C1),
                    isDark: false),
        // 4. 黑色（微信读书「颜色」第 4 个，夜间）
        ReaderTheme(name: "黑色",
                    background: UIColor(hex: 0x010101),
                    text: UIColor(hex: 0x8A8A8A),
                    secondaryText: UIColor(hex: 0x565656),
                    barBackground: UIColor(hex: 0x181818),
                    isDark: true)
    ]

    static func readerTheme(at index: Int) -> ReaderTheme {
        guard index >= 0 && index < readerThemes.count else { return readerThemes[0] }
        return readerThemes[index]
    }
}

enum Fonts {
    /// 界面字体：优先苹方，贴近微信读书的现代无衬线观感
    private static func pingFang(_ name: String, size: CGFloat) -> UIFont? {
        UIFont(name: name, size: size)
    }

    static func regular(_ size: CGFloat) -> UIFont {
        pingFang("PingFangSC-Regular", size: size) ?? UIFont.systemFont(ofSize: size, weight: .regular)
    }
    static func medium(_ size: CGFloat) -> UIFont {
        pingFang("PingFangSC-Medium", size: size) ?? UIFont.systemFont(ofSize: size, weight: .medium)
    }
    static func semibold(_ size: CGFloat) -> UIFont {
        pingFang("PingFangSC-Semibold", size: size) ?? UIFont.systemFont(ofSize: size, weight: .semibold)
    }
    static func bold(_ size: CGFloat) -> UIFont {
        pingFang("PingFangSC-Semibold", size: size) ?? UIFont.systemFont(ofSize: size, weight: .bold)
    }

    /// 阅读正文衬线字体：微信读书正文字体列表
    static func readerSerif(_ size: CGFloat) -> UIFont {
        pingFang("SongtiSC-Regular", size: size)
            ?? UIFont(name: "STSongti-SC-Regular", size: size)
            ?? UIFont(name: "STSong", size: size)
            ?? UIFont.systemFont(ofSize: size, weight: .regular)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let red = CGFloat((hex & 0xFF0000) >> 16) / 255.0
        let green = CGFloat((hex & 0x00FF00) >> 8) / 255.0
        let blue = CGFloat(hex & 0x0000FF) / 255.0
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }
}

extension UIView {
    func addSubviews(_ views: UIView...) {
        views.forEach { addSubview($0) }
    }

    func pinEdges(to view: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: view.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -insets.bottom)
        ])
    }
}

extension UILabel {
    static func make(text: String? = nil,
                     font: UIFont = Fonts.regular(14),
                     color: UIColor = Theme.textPrimary,
                     lines: Int = 1,
                     alignment: NSTextAlignment = .left) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.numberOfLines = lines
        label.textAlignment = alignment
        return label
    }
}

extension UIButton {
    static func make(title: String,
                     titleColor: UIColor = .white,
                     background: UIColor = Theme.green,
                     font: UIFont = Fonts.medium(15)) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(titleColor, for: .normal)
        button.titleLabel?.font = font
        button.backgroundColor = background
        button.layer.cornerRadius = 6
        button.contentEdgeInsets = UIEdgeInsets(top: 7, left: 16, bottom: 7, right: 16)
        return button
    }

    func setBackgroundColor(_ color: UIColor, for state: UIControl.State) {
        UIGraphicsBeginImageContext(CGSize(width: 1, height: 1))
        UIGraphicsGetCurrentContext()?.setFillColor(color.cgColor)
        UIGraphicsGetCurrentContext()?.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        let image = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        setBackgroundImage(image, for: state)
    }
}