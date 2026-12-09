import Foundation

struct Chapter {
    var title: String
    var text: String
}

/// 负责从 App Bundle / 应用沙盒读取书籍原文，并切成章节
final class BookTextLoader {

    static let shared = BookTextLoader()
    private init() {}

    private let lock = NSLock()
    private var cache: [String: [Chapter]] = [:]

    func cachedChapters(for book: Book) -> [Chapter]? {
        lock.lock()
        defer { lock.unlock() }
        return cache[book.id]
    }

    /// 同步加载章节（数据量可达数 MB，请在后台线程调用）
    func loadChapters(for book: Book) -> [Chapter]? {
        if let cached = cachedChapters(for: book) { return cached }
        guard let text = loadText(for: book) else { return nil }
        let chapters = BookTextLoader.splitChapters(from: text)
        guard !chapters.isEmpty else { return nil }
        lock.lock()
        cache[book.id] = chapters
        lock.unlock()
        return chapters
    }

    func loadText(for book: Book) -> String? {
        let data: Data?
        switch book.source {
        case .bundled:
            let resourceName = (book.fileName as NSString).deletingPathExtension
            var url = Bundle.main.url(forResource: resourceName, withExtension: "txt", subdirectory: "Books")
            if url == nil {
                url = Bundle.main.url(forResource: resourceName, withExtension: "txt")
            }
            guard let fileURL = url else { return nil }
            data = try? Data(contentsOf: fileURL)
        case .imported:
            let fileURL = LibraryStore.shared.importedDirectory.appendingPathComponent(book.fileName)
            data = try? Data(contentsOf: fileURL)
        }
        guard let fileData = data else { return nil }
        return String(data: fileData, encoding: .utf8)
    }

    func removeCache(for bookID: String) {
        lock.lock()
        cache.removeValue(forKey: bookID)
        lock.unlock()
    }

    // MARK: - 文本规范化

    static func normalize(_ raw: String) -> String {
        var text = raw
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        text = text.replacingOccurrences(of: "\r", with: "\n")
        text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 章节切分

    static func splitChapters(from raw: String) -> [Chapter] {
        let text = normalize(raw)
        guard !text.isEmpty else { return [] }

        var chapters: [Chapter] = []
        var currentTitle: String?
        var paragraphs: [String] = []

        func flush() {
            let body = paragraphs.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty {
                chapters.append(Chapter(title: currentTitle ?? "正文", text: body))
            }
            paragraphs.removeAll()
        }

        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("## ") {
                flush()
                currentTitle = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("# ") {
                // 书名行，忽略
                continue
            } else {
                paragraphs.append(trimmed)
            }
        }
        flush()

        if chapters.count <= 1 {
            let regexChapters = splitByRegex(from: text)
            if regexChapters.count >= 2 {
                return regexChapters
            }
        }
        return chapters
    }

    private static let chapterRegex: NSRegularExpression? = {
        let pattern = "(?m)^(第[0-9０-９一二三四五六七八九十百千万零〇两]+[回章节卷篇][^\\n]{0,48})$"
        return try? NSRegularExpression(pattern: pattern)
    }()

    private static func splitByRegex(from text: String) -> [Chapter] {
        guard let regex = chapterRegex else { return [] }
        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        guard matches.count >= 2 else { return [] }

        var chapters: [Chapter] = []

        // 第一个章节标题之前的内容
        if let first = matches.first, first.range.location > 300 {
            let preambleRange = NSRange(location: 0, length: first.range.location)
            let preamble = nsText.substring(with: preambleRange).trimmingCharacters(in: .whitespacesAndNewlines)
            if !preamble.isEmpty {
                chapters.append(Chapter(title: "前言", text: normalizeParagraphs(preamble)))
            }
        }

        for (index, match) in matches.enumerated() {
            let title = nsText.substring(with: match.range).trimmingCharacters(in: .whitespaces)
            let bodyStart = match.range.location + match.range.length
            let bodyEnd = index + 1 < matches.count ? matches[index + 1].range.location : nsText.length
            guard bodyEnd > bodyStart else { continue }
            let bodyRange = NSRange(location: bodyStart, length: bodyEnd - bodyStart)
            let body = nsText.substring(with: bodyRange).trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty {
                chapters.append(Chapter(title: title, text: normalizeParagraphs(body)))
            }
        }
        return chapters
    }

    /// 把一段多行文本整理为「一行一段」形式
    static func normalizeParagraphs(_ text: String) -> String {
        text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}