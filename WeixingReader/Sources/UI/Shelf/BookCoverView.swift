import UIKit

/// 用代码绘制的书封（渐变 + 竖排书名 + 作者），避免依赖版权封面图
final class BookCoverView: UIView {

    var book: Book? {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.cornerRadius = 5
        layer.masksToBounds = true
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let book = book, rect.width > 8, rect.height > 8 else {
            return
        }
        let width = rect.width
        let height = rect.height
        let hue = CGFloat(book.coverHue) / 360.0
        let topColor = UIColor(hue: hue, saturation: 0.38, brightness: 0.78, alpha: 1)
        let bottomColor = UIColor(hue: hue, saturation: 0.58, brightness: 0.40, alpha: 1)
        let colors = [topColor.cgColor, bottomColor.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: colors,
                                     locations: [0, 1]) {
            context.drawLinearGradient(gradient,
                                       start: CGPoint(x: width * 0.1, y: 0),
                                       end: CGPoint(x: width * 0.55, y: height),
                                       options: [])
        }

        // 装饰圆
        context.setFillColor(UIColor.white.withAlphaComponent(0.10).cgColor)
        context.fillEllipse(in: CGRect(x: width * 0.52, y: -width * 0.30,
                                       width: width * 0.95, height: width * 0.95))
        context.setFillColor(UIColor.white.withAlphaComponent(0.06).cgColor)
        context.fillEllipse(in: CGRect(x: -width * 0.55, y: height * 0.62,
                                       width: width * 1.1, height: width * 1.1))

        // 左侧书脊
        context.setFillColor(UIColor.black.withAlphaComponent(0.14).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: max(width * 0.05, 2), height: height))

        // 竖排书名：根据书名长度自适应字号，保证长书名也能完整显示
        let characterCount = max(book.title.count, 1)
        let maxTitleHeight = height * 0.64
        let fontByHeight = maxTitleHeight / (CGFloat(characterCount) * 1.24)
        let fontSize = max(min(width * 0.17, fontByHeight), 8)
        let titleFont = UIFont(name: "PingFangSC-Semibold", size: fontSize)
            ?? UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: UIColor.white.withAlphaComponent(0.96)
        ]
        let characters = Array(book.title)
        let lineHeight = titleFont.lineHeight + max(1.0, fontSize * 0.06)
        let titleTotalHeight = lineHeight * CGFloat(characters.count)
        let titleAreaTop = height * 0.10
        var cursorY = titleAreaTop + max((maxTitleHeight - titleTotalHeight) / 2, 0)
        for character in characters {
            let string = String(character) as NSString
            let size = string.size(withAttributes: attributes)
            let drawPoint = CGPoint(x: (width - size.width) / 2 + width * 0.03, y: cursorY)
            string.draw(at: drawPoint, withAttributes: attributes)
            cursorY += lineHeight
        }

        // 底部作者
        let authorFontSize = max(width * 0.085, 8)
        let authorAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: authorFontSize),
            .foregroundColor: UIColor.white.withAlphaComponent(0.72)
        ]
        let author = book.author as NSString
        let authorSize = author.size(withAttributes: authorAttributes)
        author.draw(at: CGPoint(x: (width - authorSize.width) / 2, y: height - authorSize.height - height * 0.06),
                    withAttributes: authorAttributes)

        // 细边框
        context.setStrokeColor(UIColor.black.withAlphaComponent(0.07).cgColor)
        context.setLineWidth(0.5)
        context.stroke(rect.insetBy(dx: 0.25, dy: 0.25))
    }
}