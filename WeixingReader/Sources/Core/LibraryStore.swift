import Foundation

struct BundledBookMeta: Codable {
    let id: String
    let title: String
    let author: String
    let intro: String
    let category: String
    let coverHue: Double
    let featured: Bool
    let charCount: Int
    let chapterCount: Int

    func makeBook() -> Book {
        Book(id: id,
             title: title,
             author: author,
             intro: intro,
             category: category,
             coverHue: coverHue,
             source: .bundled,
             fileName: "\(id).txt",
             charCount: charCount,
             chapterCount: chapterCount,
             featured: featured)
    }
}

struct LibraryState: Codable {
    var books: [Book]
    var highlights: [Highlight]
    var bookmarks: [Bookmark]
    var settings: ReaderSettings
    var stats: ReadingStats
    var initialized: Bool
    var lastUpdated: Date

    static func empty() -> LibraryState {
        LibraryState(books: [], highlights: [], bookmarks: [],
                     settings: ReaderSettings(), stats: ReadingStats(),
                     initialized: false, lastUpdated: Date())
    }
}

final class LibraryStore {
    static let shared = LibraryStore()
    static let didChangeNotification = Notification.Name("WeixingReader.LibraryDidChange")
    static let didUpdateStatsNotification = Notification.Name("WeixingReader.StatsDidUpdate")

    private init() {}

    // MARK: - 数据

    private(set) var shelfBooks: [Book] = []
    private(set) var bundledMetas: [BundledBookMeta] = []
    private(set) var highlights: [Highlight] = []
    private(set) var bookmarks: [Bookmark] = []
    private(set) var settings = ReaderSettings()
    private(set) var stats = ReadingStats()

    private var didBootstrap = false
    private var pendingReadingSeconds: Double = 0
    private let persistenceQueue = DispatchQueue(label: "com.weixing.reader.persistence", qos: .utility)

    // MARK: - 路径

    var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("WeixingReader", isDirectory: true)
    }

    var importedDirectory: URL {
        supportDirectory.appendingPathComponent("Imported", isDirectory: true)
    }

    private var stateURL: URL {
        supportDirectory.appendingPathComponent("library.json")
    }

    // MARK: - 启动

    func bootstrapIfNeeded() {
        guard !didBootstrap else { return }
        didBootstrap = true
        createDirectories()
        loadBundledManifest()

        if let state = readState() {
            shelfBooks = state.books
            highlights = state.highlights
            bookmarks = state.bookmarks
            settings = state.settings
            settings.migrateLegacyVoiceIfNeeded()
            settings.migrateLegacyTypographyIfNeeded()
            stats = state.stats
            if !state.initialized {
                installDefaultShelf()
            }
        } else {
            installDefaultShelf()
        }
        save()
    }

    private func createDirectories() {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: supportDirectory, withIntermediateDirectories: true, attributes: nil)
        try? fileManager.createDirectory(at: importedDirectory, withIntermediateDirectories: true, attributes: nil)
    }

    private func loadBundledManifest() {
        guard bundledMetas.isEmpty else { return }
        let urls: [URL?] = [
            Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "Books"),
            Bundle.main.url(forResource: "manifest", withExtension: "json")
        ]
        for case let url? in urls {
            guard let data = try? Data(contentsOf: url),
                  let metas = try? JSONDecoder().decode([BundledBookMeta].self, from: data),
                  !metas.isEmpty else { continue }
            bundledMetas = metas
            return
        }
    }

    private func installDefaultShelf() {
        if bundledMetas.isEmpty {
            installFallbackGuideBook()
            return
        }
        let preferredIDs = [
            "sanguoyanyi", "hongloumeng", "xiyouji", "shuihuzhuan",
            "zhaohuaxishi", "lunyu"
        ]
        var picked: [Book] = []
        for id in preferredIDs {
            guard let meta = bundledMetas.first(where: { $0.id == id }) else { continue }
            if !picked.contains(where: { $0.id == meta.id }) {
                picked.append(meta.makeBook())
            }
        }
        if picked.count < 6 {
            for meta in bundledMetas where picked.count < 6 {
                if !picked.contains(where: { $0.id == meta.id }) {
                    picked.append(meta.makeBook())
                }
            }
        }
        shelfBooks = picked
    }

    /// 内置书缺失时的兜底：生成一本介绍本 App 的本地书，保证界面可用
    private func installFallbackGuideBook() {
        let text = """
        ## 欢迎使用微星阅读
        微星阅读是一款微信读书风格的本地阅读器，支持书架管理、仿真翻页、字体主题、划线笔记、书签、听书与书籍导入。
        内置书目录正在准备中。你可以点击「发现」查看推荐，或从下方「我的 → 导入书籍」导入自己的 TXT / EPUB 文件。
        ## 阅读小技巧
        在阅读页点击屏幕中间可以呼出顶部与底部工具栏；点击左侧或右侧翻页；长按正文可以划线、写想法或复制。
        阅读设置里可以切换白色、羊皮纸、护眼、夜间四种主题，并调整字号、字体、行距和翻页方式。
        """
        let fileName = "weixing-guide.txt"
        createDirectories()
        let url = importedDirectory.appendingPathComponent(fileName)
        try? text.data(using: .utf8)?.write(to: url, options: .atomic)
        let chapters = BookTextLoader.splitChapters(from: text)
        let book = Book(id: "imported-weixing-guide",
                        title: "微星阅读使用指南",
                        author: "微星阅读",
                        intro: "了解微星阅读的阅读技巧与功能。",
                        category: "指南",
                        coverHue: 145,
                        source: .imported,
                        fileName: fileName,
                        charCount: text.count,
                        chapterCount: chapters.count)
        shelfBooks = [book]
    }

    // MARK: - 状态读写

    private func readState() -> LibraryState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        do {
            return try JSONDecoder().decode(LibraryState.self, from: data)
        } catch {
            print("⚠️ 读取书架状态失败：\(error)")
            return nil
        }
    }

    func save() {
        let state = LibraryState(books: shelfBooks,
                                 highlights: highlights,
                                 bookmarks: bookmarks,
                                 settings: settings,
                                 stats: stats,
                                 initialized: true,
                                 lastUpdated: Date())
        let url = stateURL
        persistenceQueue.async {
            do {
                let data = try JSONEncoder().encode(state)
                try data.write(to: url, options: .atomic)
            } catch {
                print("⚠️ 保存书架状态失败：\(error)")
            }
        }
    }

    private func notifyChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: LibraryStore.didChangeNotification, object: nil)
        }
    }

    private func notifyStats() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: LibraryStore.didUpdateStatsNotification, object: nil)
        }
    }

    // MARK: - 书籍目录

    /// 全部书目（内置书 + 已导入书），未上架的书 progress 为初始值
    var catalogBooks: [Book] {
        var result: [Book] = []
        for meta in bundledMetas {
            if let shelf = shelfBooks.first(where: { $0.id == meta.id }) {
                result.append(shelf)
            } else {
                result.append(meta.makeBook())
            }
        }
        for book in shelfBooks where book.source == .imported {
            result.insert(book, at: 0)
        }
        return result
    }

    var featuredBooks: [Book] {
        catalogBooks.filter { $0.featured }
    }

    var categories: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for book in catalogBooks {
            if seen.insert(book.category).inserted {
                result.append(book.category)
            }
        }
        return result
    }

    func catalogBook(withID id: String) -> Book? {
        if let shelf = book(withID: id) { return shelf }
        if let meta = bundledMetas.first(where: { $0.id == id }) { return meta.makeBook() }
        return nil
    }

    func books(inCategory category: String) -> [Book] {
        catalogBooks.filter { $0.category == category }
    }

    var lastReadBook: Book? {
        shelfBooks.compactMap { book -> (Book, Date)? in
            guard let date = book.lastReadAt else { return nil }
            return (book, date)
        }.sorted { $0.1 > $1.1 }.first?.0
    }

    var finishedBookCount: Int {
        shelfBooks.filter { $0.finished }.count
    }

    // MARK: - 书架操作

    func book(withID id: String) -> Book? {
        shelfBooks.first { $0.id == id }
    }

    func isOnShelf(id: String) -> Bool {
        shelfBooks.contains { $0.id == id }
    }

    @discardableResult
    func addToShelf(bookID: String) -> Book? {
        if let existing = book(withID: bookID) { return existing }
        guard let meta = bundledMetas.first(where: { $0.id == bookID }) else { return nil }
        let book = meta.makeBook()
        shelfBooks.append(book)
        save()
        notifyChange()
        return book
    }

    @discardableResult
    func addToShelf(book: Book) -> Book {
        if let existing = self.book(withID: book.id) { return existing }
        shelfBooks.append(book)
        save()
        notifyChange()
        return book
    }

    func removeFromShelf(bookID: String) {
        guard let index = shelfBooks.firstIndex(where: { $0.id == bookID }) else { return }
        let book = shelfBooks[index]
        shelfBooks.remove(at: index)
        highlights.removeAll { $0.bookID == bookID }
        bookmarks.removeAll { $0.bookID == bookID }
        if book.source == .imported {
            let url = importedDirectory.appendingPathComponent(book.fileName)
            try? FileManager.default.removeItem(at: url)
        }
        save()
        notifyChange()
    }

    // MARK: - 阅读进度

    func updateProgress(bookID: String, chapterIndex: Int, charOffset: Int) {
        guard let index = shelfBooks.firstIndex(where: { $0.id == bookID }) else { return }
        shelfBooks[index].progress.chapterIndex = max(0, chapterIndex)
        shelfBooks[index].progress.charOffset = max(0, charOffset)
        shelfBooks[index].progress.updatedAt = Date()
        shelfBooks[index].lastReadAt = Date()
        if shelfBooks[index].chapterCount > 0,
           chapterIndex >= shelfBooks[index].chapterCount - 1 {
            shelfBooks[index].finished = true
        } else {
            shelfBooks[index].finished = false
        }
        save()
    }

    func addReadingTime(_ seconds: Double) {
        guard seconds > 0 else { return }
        stats.addReading(seconds: seconds)
        pendingReadingSeconds += seconds
        if pendingReadingSeconds >= 20 {
            pendingReadingSeconds = 0
            save()
            notifyStats()
        }
    }

    func todayReadingMinutes() -> Int {
        let key = ReadingStats.dayKey(for: Date())
        return Int((stats.dailySeconds[key] ?? 0) / 60.0)
    }

    // MARK: - 笔记 / 书签

    func highlights(for bookID: String) -> [Highlight] {
        highlights.filter { $0.bookID == bookID }
    }

    func addHighlight(_ highlight: Highlight) {
        highlights.append(highlight)
        save()
        notifyChange()
    }

    func removeHighlight(id: UUID) {
        highlights.removeAll { $0.id == id }
        save()
        notifyChange()
    }

    func bookmarks(for bookID: String) -> [Bookmark] {
        bookmarks.filter { $0.bookID == bookID }
    }

    func addBookmark(_ bookmark: Bookmark) {
        bookmarks.append(bookmark)
        save()
        notifyChange()
    }

    func removeBookmark(id: UUID) {
        bookmarks.removeAll { $0.id == id }
        save()
        notifyChange()
    }

    func isBookmarked(bookID: String, chapterIndex: Int, charOffset: Int) -> Bool {
        bookmarks.contains {
            $0.bookID == bookID && $0.chapterIndex == chapterIndex && abs($0.charOffset - charOffset) < 80
        }
    }

    // MARK: - 设置

    func updateSettings(_ update: (inout ReaderSettings) -> Void) {
        update(&settings)
        save()
        notifyChange()
    }

    // MARK: - 导入

    @discardableResult
    func importBook(title: String, author: String, text: String) -> Book? {
        let trimmed = BookTextLoader.normalize(text)
        guard !trimmed.isEmpty else { return nil }
        createDirectories()

        let uuid = UUID().uuidString.lowercased()
        let fileName = "\(uuid).txt"
        let url = importedDirectory.appendingPathComponent(fileName)
        do {
            try trimmed.data(using: .utf8)?.write(to: url, options: .atomic)
        } catch {
            return nil
        }

        let chapters = BookTextLoader.splitChapters(from: trimmed)
        guard !chapters.isEmpty else { return nil }
        let hue = Double(abs(uuid.hashValue % 360))
        let book = Book(id: "imported-\(uuid)",
                        title: title.isEmpty ? "未命名书籍" : title,
                        author: author.isEmpty ? "未知作者" : author,
                        intro: "本地导入的书籍",
                        category: "导入",
                        coverHue: hue,
                        source: .imported,
                        fileName: fileName,
                        charCount: trimmed.count,
                        chapterCount: chapters.count)
        shelfBooks.append(book)
        save()
        notifyChange()
        return book
    }

    @discardableResult
    func importTextFile(at url: URL, title: String?, author: String?) -> Book? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        return importBook(title: title ?? fallbackTitle, author: author ?? "", text: text)
    }
}