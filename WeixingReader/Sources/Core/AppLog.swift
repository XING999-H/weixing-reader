import Foundation

/// 统一日志工具：所有关键流程同时输出到控制台和系统日志，
/// 方便通过 `xcrun simctl spawn booted log show` 或真机 Console 排查。
enum AppLog {

    static func tts(_ message: String) {
        print(message)
        NSLog("%@", message)
    }

    static func net(_ message: String) {
        print(message)
        NSLog("%@", message)
    }

    static func info(_ message: String) {
        print(message)
    }
}