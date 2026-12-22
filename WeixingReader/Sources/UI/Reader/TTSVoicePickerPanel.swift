import UIKit

/// 音色选择面板（微信读书风格：分组列表 + 试听）
final class TTSVoicePickerPanel: UIViewController {

    var onSelect: ((String) -> Void)?

    private var selectedID: String
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let titleLabel = UILabel.make(text: "选择音色", font: Fonts.semibold(17), color: Theme.textPrimary, alignment: .center)
    private let closeButton = UIButton(type: .system)

    /// 分组数据：[(分组标题, [(id, 名称)])]
    private var sections: [(String, [(String, String)])] = []

    init(selected: String) {
        self.selectedID = selected
        super.init(nibName: nil, bundle: nil)
        buildSections()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildSections() {
        var result: [(String, [(String, String)])] = []
        // 主推：微信读书 4 音色（已做情感调优）
        result.append(("微信读书 AI 音色", TTSPlayer.primaryVoices.map { ($0.id, $0.name) }))
        // 按语种分组
        for group in TTSPlayer.voiceGroups {
            result.append((group.title, group.voices.map { ($0.id, $0.name) }))
        }
        sections = result
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: 0xF5F5F7)

        view.addSubview(titleLabel)
        view.addSubview(closeButton)
        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = Theme.textTertiary
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = .clear
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "v")
        view.addSubview(tableView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width
        titleLabel.frame = CGRect(x: 60, y: 20, width: w - 120, height: 24)
        closeButton.frame = CGRect(x: w - 44, y: 14, width: 32, height: 32)
        tableView.frame = CGRect(x: 0, y: 56, width: w, height: view.bounds.height - 76)
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }
}

extension TTSVoicePickerPanel: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].1.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "v", for: indexPath)
        let item = sections[indexPath.section].1[indexPath.row]
        var config = cell.defaultContentConfiguration()
        config.text = item.1
        config.textProperties.font = Fonts.regular(16)
        cell.contentConfiguration = config
        cell.backgroundColor = .white
        cell.accessoryType = (item.0 == selectedID) ? .checkmark : .none
        cell.tintColor = Theme.green
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = sections[indexPath.section].1[indexPath.row]
        selectedID = item.0
        tableView.reloadData()
        onSelect?(item.0)
        dismiss(animated: true)
    }
}