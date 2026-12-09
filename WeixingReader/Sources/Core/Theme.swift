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
    // 品牌色
    static let green = UIColor(hex: 0x07C160)
    static let darkGreen = UIColor(hex: 0x05A050)
    static let lightGreen = UIColor(hex: 0xE8F9EF)

    // 基础色
    static let background = UIColor(hex: 0xF5F6F8)
    static let card = UIColor.white
    static let textPrimary = UIColor(hex: 0x1B1B1F)
    static let textSecondary = UIColor(hex: 0x8B909A)
    static let textTertiary = UIColor(hex: 0xB4B9C2)
    static let divider = UIColor(hex: 0xEBEDF0)
    static let orange = UIColor(hex: 0xFF8A3D)
    static let red = UIColor(hex: 0xFF5A5A)

    static let readerThemes: [ReaderTheme] = [
        ReaderTheme(name: "白色",
                    background: UIColor(hex: 0xFFFFFF),
                    text: UIColor(hex: 0x333333),
                    secondaryText: UIColor(hex: 0x9A9A9A),
                    barBackground: UIColor(hex: 0xF7F7F7),
                    isDark: false),
        ReaderTheme(name: "羊皮纸",
                    background: UIColor(hex: 0xF3E9D2),
                    text: UIColor(hex: 0x4A3F32),
                    secondaryText: UIColor(hex: 0x9C8F7A),
                    barBackground: UIColor(hex: 0xEBE0C8),
                    isDark: false),
        ReaderTheme(name: "护眼",
                    background: UIColor(hex: 0xCCE8CF),
                    text: UIColor(hex: 0x2F3B31),
                    secondaryText: UIColor(hex: 0x74857A),
                    barBackground: UIColor(hex: 0xC0DFC5),
                    isDark: false),
        ReaderTheme(name: "夜间",
                    background: UIColor(hex: 0x1A1A1C),
                    text: UIColor(hex: 0xA9ABB3),
                    secondaryText: UIColor(hex: 0x6C6F78),
                    barBackground: UIColor(hex: 0x101012),
                    isDark: true)
    ]

    static func readerTheme(at index: Int) -> ReaderTheme {
        guard index >= 0 && index < readerThemes.count else { return readerThemes[0] }
        return readerThemes[index]
    }
}

enum Fonts {
    static func regular(_ size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .regular) }
    static func medium(_ size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .medium) }
    static func semibold(_ size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .semibold) }
    static func bold(_ size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .bold) }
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