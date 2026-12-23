import Foundation
import UIKit

enum BookSource: String, Codable {
    case bundled
    case imported
}

struct ReadingProgress: Codable, Equatable {
    var chapterIndex: Int = 0
    var charOffset: Int = 0
    var updatedAt: Date = Date()
}

struct Book: Codable, Equatable {
    let id: String
    var title: String
    var author: String
    var intro: String
    var category: String
    var coverHue: Double
    var source: BookSource
    var fileName: String
    var charCount: Int
    var chapterCount: Int
    var featured: Bool
    var progress: ReadingProgress
    var addedAt: Date
    var lastReadAt: Date?
    var finished: Bool

    init(id: String,
         title: String,
         author: String,
         intro: String,
         category: String,
         coverHue: Double,
         source: BookSource,
         fileName: String,
         charCount: Int,
         chapterCount: Int,
         featured: Bool = false) {
        self.id = id
        self.title = title
        self.author = author
        self.intro = intro
        self.category = category
        self.coverHue = coverHue
        self.source = source
        self.fileName = fileName
        self.charCount = charCount
        self.chapterCount = chapterCount
        self.featured = featured
        self.progress = ReadingProgress()
        self.addedAt = Date()
        self.lastReadAt = nil
        self.finished = false
    }

    var hasProgress: Bool {
        lastReadAt != nil || progress.chapterIndex > 0 || progress.charOffset > 0
    }

    var progressPercent: Double {
        guard chapterCount > 0 else { return 0 }
        let chapterPart = Double(progress.chapterIndex) / Double(chapterCount)
        return min(max(chapterPart, 0), 1)
    }

    var readingTimeText: String {
        let chars = max(charCount, 1)
        let hours = Double(chars) / 30000.0
        if hours >= 10 { return String(format: "%.1f 小时可读完", hours) }
        if hours >= 1 { return String(format: "%.1f 小时可读完", hours) }
        return "\(max(Int(hours * 60), 5)) 分钟可读完"
    }

    static func == (lhs: Book, rhs: Book) -> Bool {
        lhs.id == rhs.id && lhs.progress == rhs.progress && lhs.lastReadAt == rhs.lastReadAt && lhs.finished == rhs.finished
    }
}

struct Highlight: Codable, Identifiable, Equatable {
    let id: UUID
    let bookID: String
    var chapterIndex: Int
    var start: Int
    var end: Int
    var colorIndex: Int
    var note: String?
    var text: String
    var createdAt: Date

    init(bookID: String, chapterIndex: Int, start: Int, end: Int, colorIndex: Int, note: String?, text: String) {
        self.id = UUID()
        self.bookID = bookID
        self.chapterIndex = chapterIndex
        self.start = start
        self.end = end
        self.colorIndex = colorIndex
        self.note = note
        self.text = text
        self.createdAt = Date()
    }
}

struct Bookmark: Codable, Identifiable, Equatable {
    let id: UUID
    let bookID: String
    var chapterIndex: Int
    var charOffset: Int
    var chapterTitle: String
    var excerpt: String
    var createdAt: Date

    init(bookID: String, chapterIndex: Int, charOffset: Int, chapterTitle: String, excerpt: String) {
        self.id = UUID()
        self.bookID = bookID
        self.chapterIndex = chapterIndex
        self.charOffset = charOffset
        self.chapterTitle = chapterTitle
        self.excerpt = excerpt
        self.createdAt = Date()
    }
}

struct ReadingStats: Codable {
    var totalSeconds: Double = 0
    var readingDays: Set<String> = []
    var dailySeconds: [String: Double] = [:]

    var totalMinutes: Int { Int(totalSeconds / 60.0) }
    var dayCount: Int { readingDays.count }

    var totalTimeText: String {
        if totalSeconds < 60 { return "0 分钟" }
        let minutes = Int(totalSeconds / 60.0)
        if minutes < 60 { return "\(minutes) 分钟" }
        return String(format: "%.1f 小时", Double(minutes) / 60.0)
    }

    mutating func addReading(seconds: Double, date: Date = Date()) {
        guard seconds > 0 else { return }
        totalSeconds += seconds
        let key = ReadingStats.dayKey(for: date)
        readingDays.insert(key)
        dailySeconds[key, default: 0] += seconds
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func dayKey(for date: Date) -> String {
        dayFormatter.string(from: date)
    }
}

/// 正文字体（对齐微信读书的字体选择）
enum ReaderFontFamily: String, Codable, CaseIterable {
    case cangerjinkai  // 仓耳今楷（微信读书字体）
    case system        // 系统（苹方）
    case songti        // 宋体
    case kaiti         // 楷体
    case yuanti        // 圆体
    case lanting       // 兰亭黑

    var displayName: String {
        switch self {
        case .cangerjinkai: return "仓耳今楷"
        case .system: return "系统"
        case .songti: return "宋体"
        case .kaiti: return "楷体"
        case .yuanti: return "圆体"
        case .lanting: return "黑体"
        }
    }

    /// 候选字体名（依次尝试，取第一个可用的）
    var fontNameCandidates: [String] {
        switch self {
        case .cangerjinkai: return ["TsangerJinKai02-W04", "TsangerJinKai02", "TsangerJinKai", "TsangerJinKai02-W04-Regular"]
        case .system: return ["PingFangSC-Regular", "PingFang SC"]
        case .songti: return ["SongtiSC-Regular", "STSongti-SC-Regular", "STSong", "Songti SC"]
        case .kaiti: return ["KaitiSC-Regular", "STKaiti-SC-Regular", "STKaiti", "Kaiti SC"]
        case .yuanti: return ["YuantiSC-Regular", "STYuanti-SC-Regular", "STYuanti", "Yuanti SC"]
        case .lanting: return ["PingFangSC-Medium", "PingFang SC", "HelveticaNeue-Medium"]
        }
    }

    /// 字体按钮上预览用的字号（用字体本身渲染字体名，更直观）
    func displayFont(size: CGFloat) -> UIFont {
        for name in fontNameCandidates {
            if let font = UIFont(name: name, size: size) {
                if self == .lanting {
                    return UIFont.systemFont(ofSize: size, weight: .medium)
                }
                return font
            }
        }
        return UIFont.systemFont(ofSize: size, weight: .regular)
    }
}

enum PageTurnMode: String, Codable, CaseIterable {
    case curl
    case slide
    case scroll

    var displayName: String {
        switch self {
        case .curl: return "仿真"
        case .slide: return "平移"
        case .scroll: return "上下"
        }
    }
}

/// 朗读风格：影响音调起伏幅度
enum SpeechStyle: String, Codable, CaseIterable {
    case natural   // 自然（默认）
    case vivid     // 生动：起伏大
    case gentle    // 温柔：起伏小、语速慢
    case broadcast // 播音：平稳但清晰
    case story     // 讲故事：大起伏
    case calm      // 沉稳：低沉

    var displayName: String {
        switch self {
        case .natural:   return "自然"
        case .vivid:     return "生动"
        case .gentle:    return "温柔"
        case .broadcast: return "播音"
        case .story:     return "讲故事"
        case .calm:      return "沉稳"
        }
    }

    /// 音调起伏倍率
    var pitchFactor: Double {
        switch self {
        case .natural:   return 1.0
        case .vivid:     return 2.0
        case .gentle:    return 0.6
        case .broadcast: return 0.8
        case .story:     return 0
        case .calm:      return 0.5
        }
    }

    /// 语速修正（乘数）
    var rateFactor: Float {
        switch self {
        case .natural:   return 1.0
        case .vivid:     return 1.05
        case .gentle:    return 0.92
        case .broadcast: return 0.98
        case .story:     return 0.94
        case .calm:      return 0.95
        }
    }

    /// 基础音调偏移（Hz）
    var basePitch: Int {
        switch self {
        case .natural:   return 0
        case .vivid:     return 0
        case .gentle:    return 0
        case .broadcast: return -2
        case .story:     return 0
        case .calm:      return -5
        }
    }
}

struct ReaderSettings: Codable {
    var fontSize: CGFloat = 21
    /// 默认使用黑体（贴近参考截图）；原有字体仍可在排版面板选择
    var fontFamily: ReaderFontFamily = .lanting
    var lineSpacing: CGFloat = 6
    var paragraphSpacing: CGFloat = 21
    /// 首行缩进字数（0=顶格，2=缩进两字）
    var firstLineIndent: CGFloat = 2
    /// 阅读亮度 0.35...1.0（1 为最亮，0.35 最暗）；通过遮罩实现，不改系统亮度
    var brightness: CGFloat = 1.0
    /// 默认白色背景（微信读书「颜色」第 1 个）
    var themeIndex: Int = 0
    var pageTurnMode: PageTurnMode = .curl
    /// 听书语速（0.5x~3.0x）
    var speechRate: Float = 1.0
    /// 听书音色标识：ai_male_2025a / ai_male_2025b / ai_female_2025a / ai_female_2025b
    var speechVoice: String = "ai_female_2025a"
    /// 朗读风格（影响音调起伏）
    var speechStyle: SpeechStyle = .natural

    /// 排版观感升级只迁移一次：保留此后的手动字号/字体/行距选择。
    mutating func migrateLegacyTypographyIfNeeded() {
        let key = "weixing.typography.screenshotLayout.v2"
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: key) { return }
        defaults.set(true, forKey: key)
        fontSize = 21
        fontFamily = .lanting
        lineSpacing = 6
        paragraphSpacing = 21
        firstLineIndent = 2
    }
    /// 兼容旧版本设置：把「AI女声 2025A」这类占位音色名迁移到真实语音包 id
    mutating func migrateLegacyVoiceIfNeeded() {
        // 有效值
        let valid = ["ai_female_2025a", "ai_female_2025b", "ai_male_2025a", "ai_male_2025b",
                     "xiaoxiao", "xiaoyi", "yunxi", "yunyang", "yunxia", "yunjian",
                     "xiaobei", "xiaoni", "hiugaai", "hiumaan", "wanlung",
                     "hsiaochen", "hsiaoyu", "yunjhe"]
        if valid.contains(speechVoice) { return }
        // 把各种历史值/离线的模型 id 映射回在线音色
        let male = speechVoice.contains("male") || speechVoice == "chaowen"
        speechVoice = male ? "ai_male_2025a" : "ai_female_2025a"
    }

    func font() -> UIFont {
        let size = fontSize
        for name in fontFamily.fontNameCandidates {
            if let font = UIFont(name: name, size: size) {
                if fontFamily == .lanting {
                    return UIFont.systemFont(ofSize: size, weight: .medium)
                }
                return font
            }
        }
        return UIFont.systemFont(ofSize: size, weight: .regular)
    }
}
