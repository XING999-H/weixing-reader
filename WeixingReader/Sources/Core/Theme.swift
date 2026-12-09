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

    /// 微信读书阅读器配色：白 / 米黄 / 护眼绿 / 夜间
    static let readerThemes: [ReaderTheme] = [
        // 1. 白色：微带暖调，避免纯白刺眼
        ReaderTheme(name: "白色",
                    background: UIColor(hex: 0xFCFCFC),
                    text: UIColor(hex: 0x1A1A1A),
                    secondaryText: UIColor(hex: 0x999999),
                    barBackground: UIColor(hex: 0xF7F7F7),
                    isDark: false),
        // 2. 米黄（微信读书默认阅读底色）
        ReaderTheme(name: "米黄",
                    background: UIColor(hex: 0xF7F1E3),
                    text: UIColor(hex: 0x2B2B2B),
                    secondaryText: UIColor(hex: 0x9C9587),
                    barBackground: UIColor(hex: 0xEFE8D8),
                    isDark: false),
        // 3. 护眼绿
        ReaderTheme(name: "护眼",
                    background: UIColor(hex: 0xCCE8CF),
                    text: UIColor(hex: 0x22301F),
                    secondaryText: UIColor(hex: 0x70806C),
                    barBackground: UIColor(hex: 0xC0DEC3),
                    isDark: false),
        // 4. 夜间
        ReaderTheme(name: "夜间",
                    background: UIColor(hex: 0x1C1C1E),
                    text: UIColor(hex: 0xA8A8A8),
                    secondaryText: UIColor(hex: 0x6B6B6B),
                    barBackground: UIColor(hex: 0x121214),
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