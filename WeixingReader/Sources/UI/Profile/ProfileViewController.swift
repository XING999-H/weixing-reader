import UIKit
import UniformTypeIdentifiers

final class ProfileViewController: UIViewController {

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "我的"
        view.backgroundColor = Theme.background
        setupScrollView()
        rebuild()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(rebuild),
                                               name: LibraryStore.didChangeNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(rebuild),
                                               name: LibraryStore.didUpdateStatsNotification,
                                               object: nil)
    }

    private func setupScrollView() {
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        view.addSubview(scrollView)
        scrollView.pinEdges(to: view)

        contentStack.axis = .vertical
        contentStack.spacing = 16
        contentStack.isLayoutMarginsRelativeArrangement = true
        contentStack.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 30, right: 16)
        scrollView.addSubview(contentStack)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor)
        ])
    }

    @objc private func rebuild() {
        for arrangedView in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(arrangedView)
            arrangedView.removeFromSuperview()
        }
        contentStack.addArrangedSubview(makeProfileHeader())
        contentStack.addArrangedSubview(makeStatsCard())
        contentStack.addArrangedSubview(makeMenuSection())
        contentStack.addArrangedSubview(makeFooter())
    }

    private func makeProfileHeader() -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 12
        card.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let avatar = UILabel()
        avatar.text = "书"
        avatar.font = Fonts.bold(24)
        avatar.textColor = .white
        avatar.textAlignment = .center
        avatar.backgroundColor = Theme.green
        avatar.layer.cornerRadius = 28
        avatar.layer.masksToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = UILabel.make(text: "书友微星", font: Fonts.semibold(19), color: Theme.textPrimary)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        let subtitleLabel = UILabel.make(text: "让阅读成为一种习惯", font: Fonts.regular(12), color: Theme.textSecondary)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        let badge = UILabel.make(text: "Lv.\(max(1, LibraryStore.shared.stats.dayCount))",
                                 font: Fonts.medium(10),
                                 color: Theme.green,
                                 alignment: .center)
        badge.backgroundColor = Theme.lightGreen
        badge.layer.cornerRadius = 8
        badge.layer.masksToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false

        card.addSubviews(avatar, nameLabel, subtitleLabel, badge)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            avatar.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 56),
            avatar.heightAnchor.constraint(equalToConstant: 56),

            nameLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 14),
            nameLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 26),

            badge.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 8),
            badge.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 42),
            badge.heightAnchor.constraint(equalToConstant: 16),

            subtitleLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16)
        ])
        return card
    }

    private func makeStatsCard() -> UIView {
        let stats = LibraryStore.shared.stats
        let items: [(String, String)] = [
            (stats.totalTimeText, "累计阅读"),
            ("\(stats.dayCount)", "阅读天数"),
            ("\(LibraryStore.shared.finishedBookCount)", "读完书籍")
        ]
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 12
        card.heightAnchor.constraint(equalToConstant: 84).isActive = true

        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        for item in items {
            let column = UIView()
            let valueLabel = UILabel.make(text: item.0, font: Fonts.bold(20), color: Theme.textPrimary, alignment: .center)
            let titleLabel = UILabel.make(text: item.1, font: Fonts.regular(11), color: Theme.textSecondary, alignment: .center)
            valueLabel.frame = CGRect(x: 0, y: 8, width: 100, height: 26)
            titleLabel.frame = CGRect(x: 0, y: 36, width: 100, height: 16)
            valueLabel.translatesAutoresizingMaskIntoConstraints = false
            titleLabel.translatesAutoresizingMaskIntoConstraints = false
            column.addSubviews(valueLabel, titleLabel)
            NSLayoutConstraint.activate([
                valueLabel.centerXAnchor.constraint(equalTo: column.centerXAnchor),
                valueLabel.topAnchor.constraint(equalTo: column.topAnchor, constant: 6),
                titleLabel.centerXAnchor.constraint(equalTo: column.centerXAnchor),
                titleLabel.topAnchor.constraint(equalTo: valueLabel.bottomAnchor, constant: 2),
                titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: column.leadingAnchor, constant: 2)
            ])
            row.addArrangedSubview(column)
        }
        card.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)
        ])
        return card
    }

    private func makeMenuSection() -> UIView {
        let menuItems: [(String, String, UInt32, () -> Void)] = [
            ("note.text", "我的笔记", 0x5B8FF9, { [weak self] in self?.showMyNotes() }),
            ("bookmark.fill", "我的书签", 0xE8684A, { [weak self] in self?.showMyBookmarks() }),
            ("clock.fill", "阅读记录", 0x2E9B5B, { [weak self] in self?.showReadingHistory() }),
            ("tray.and.arrow.down.fill", "导入书籍", 0x7262FD, { [weak self] in self?.presentImportPicker() }),
            ("textformat.size", "阅读设置", 0xFF9D4B, { [weak self] in self?.showReaderSettings() }),
            ("info.circle.fill", "关于微星阅读", 0x8B909A, { [weak self] in self?.showAbout() })
        ]

        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 12

        let stack = UIStackView()
        stack.axis = .vertical
        for (index, item) in menuItems.enumerated() {
            stack.addArrangedSubview(makeMenuRow(icon: item.0, color: UIColor(hex: item.2), title: item.1, action: item.3))
            if index < menuItems.count - 1 {
                let separator = UIView()
                separator.backgroundColor = Theme.divider
                separator.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                stack.addArrangedSubview(separator)
            }
        }
        card.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -4)
        ])
        return card
    }

    private func makeMenuRow(icon: String, color: UIColor, title: String, action: @escaping () -> Void) -> UIView {
        let row = TapView()
        row.heightAnchor.constraint(equalToConstant: 52).isActive = true

        let iconContainer = UIView()
        iconContainer.backgroundColor = color.withAlphaComponent(0.13)
        iconContainer.layer.cornerRadius = 8
        iconContainer.translatesAutoresizingMaskIntoConstraints = false

        let iconView = UIImageView(image: UIImage(systemName: icon))
        iconView.tintColor = color
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel.make(text: title, font: Fonts.regular(15), color: Theme.textPrimary)
        label.translatesAutoresizingMaskIntoConstraints = false

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = Theme.textTertiary
        chevron.contentMode = .scaleAspectFit
        chevron.translatesAutoresizingMaskIntoConstraints = false

        row.addSubviews(iconContainer, label, chevron)
        iconContainer.addSubview(iconView)
        NSLayoutConstraint.activate([
            iconContainer.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            iconContainer.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconContainer.widthAnchor.constraint(equalToConstant: 28),
            iconContainer.heightAnchor.constraint(equalToConstant: 28),
            iconView.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: iconContainer.trailingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            chevron.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 14),
            chevron.heightAnchor.constraint(equalToConstant: 14)
        ])
        row.onTap = action
        return row
    }

    private func makeFooter() -> UIView {
        let container = UIView()
        container.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let label = UILabel.make(text: "微星阅读 v1.0.0 · 仅供个人学习交流",
                                 font: Fonts.regular(11),
                                 color: Theme.textTertiary,
                                 alignment: .center)
        container.addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
    }

    private func showMyNotes() {
        let count = LibraryStore.shared.highlights.count
        showMessage("共 \(count) 条笔记，笔记列表页将在下一个版本接入。", title: "我的笔记")
    }

    private func showMyBookmarks() {
        let count = LibraryStore.shared.bookmarks.count
        showMessage("共 \(count) 个书签，书签列表页将在下一个版本接入。", title: "我的书签")
    }

    private func showReadingHistory() {
        let minutes = LibraryStore.shared.stats.totalMinutes
        showMessage("累计阅读 \(minutes) 分钟，共 \(LibraryStore.shared.stats.dayCount) 天。", title: "阅读记录")
    }

    private func showReaderSettings() {
        showMessage("阅读设置可在阅读器内点击屏幕中间 → 底部「字体」中调整，全局设置页将在后续版本提供。", title: "阅读设置")
    }

    private func showAbout() {
        showMessage("微星阅读 1.0.0\n\n微信读书风格的本地阅读器，支持书架、阅读器、划线笔记、书签、听书与书籍导入。\n\n本项目仅供个人学习交流，不使用微信读书的商标与美术资源。",
                    title: "关于微星阅读")
    }

    private func presentImportPicker() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.plainText, .text], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }
}

extension ProfileViewController: UIDocumentPickerDelegate {

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let needsSecurityScope = url.startAccessingSecurityScopedResource()
        defer {
            if needsSecurityScope {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else {
            showMessage("无法读取该文件，请确认是 UTF-8 编码的 TXT 文本。", title: "导入失败")
            return
        }
        let title = url.deletingPathExtension().lastPathComponent
        if let book = LibraryStore.shared.importBook(title: title, author: "", text: text) {
            showMessage("《\(book.title)》已加入书架，共 \(book.chapterCount) 章。", title: "导入成功")
        } else {
            showMessage("文件内容为空或格式不支持。", title: "导入失败")
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        // 用户取消，无需处理
    }
}