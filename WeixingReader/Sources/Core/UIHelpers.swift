import UIKit

/// 带点击回调的容器视图，避免每个卡片都写手势代码
final class TapView: UIView {
    var onTap: (() -> Void)? {
        didSet { isUserInteractionEnabled = true }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        onTap?()
    }
}

extension UIViewController {
    func showMessage(_ message: String, title: String = "提示") {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }

    func showToast(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = Fonts.regular(14)
        label.textColor = .white
        label.textAlignment = .center
        label.numberOfLines = 0
        label.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        label.layer.cornerRadius = 8
        label.layer.masksToBounds = true
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -80)
        ])
        label.layoutIfNeeded()
        UIView.animate(withDuration: 0.2) {
            label.alpha = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            UIView.animate(withDuration: 0.25, animations: {
                label.alpha = 0
            }, completion: { _ in
                label.removeFromSuperview()
            })
        }
    }
}

/// 通用的分组标题：左侧标题 + 右侧细节文字
final class SectionTitleView: UIView {
    private let titleLabel = UILabel.make(font: Fonts.semibold(18), color: Theme.textPrimary)
    private let detailLabel = UILabel.make(font: Fonts.regular(12), color: Theme.textTertiary, alignment: .right)

    init(title: String, detail: String? = nil) {
        super.init(frame: .zero)
        addSubviews(titleLabel, detailLabel)
        titleLabel.text = title
        detailLabel.text = detail
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.frame = CGRect(x: 0, y: (bounds.height - 24) / 2, width: bounds.width * 0.65, height: 24)
        detailLabel.frame = CGRect(x: bounds.width * 0.55, y: (bounds.height - 18) / 2,
                                   width: bounds.width * 0.45, height: 18)
    }
}