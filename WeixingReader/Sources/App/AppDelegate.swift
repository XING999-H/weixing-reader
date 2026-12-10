import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    /// 启动时检查离线 TTS 可用性（CI 可通过 simctl log 验证）
    private func logTTSStatus() {
        let compiled = LocalTTS.isCompiledWithSherpa
        let ready = LocalTTS.shared.isAvailable
        var details: [String] = []
        for voice in LocalTTS.Voice.all {
            let modelOK = LocalTTS.isModelBundled(voice)
            details.append("\(voice.id)=\(modelOK ? "model" : "nomodel")")
        }
        print("[TTS] compiledWithSherpa=\(compiled) available=\(ready) voices=[\(details.joined(separator: ","))]")
        #if DEBUG
        NSLog("[TTS] compiledWithSherpa=%d available=%d voices=%@", compiled ? 1 : 0, ready ? 1 : 0, details.joined(separator: ","))
        #endif
    }
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        logBundledFonts()
        logTTSStatus()
        LibraryStore.shared.bootstrapIfNeeded()
        return true
    }

    /// 启动时检查内置字体是否注册成功（CI 可通过 simctl log 验证）
    private func logBundledFonts() {
        let expected = ["TsangerJinKai02-W04", "TsangerJinKai02", "TsangerJinKai"]
        let families = UIFont.familyNames
        var found: [String] = []
        for family in families {
            for name in UIFont.fontNames(forFamilyName: family) {
                if expected.contains(where: { name.hasPrefix($0) }) || family.contains("Tsanger") {
                    found.append("\(family) / \(name)")
                }
            }
        }
        if found.isEmpty {
            // 列出所有含 Cai/Kai 的字体族，便于排查
            let kaiFamilies = families.filter { $0.contains("Kai") || $0.contains("Tsang") || $0.contains("Canger") }
            print("[FONT] TsangerJinKai NOT registered. Kai-ish families: \(kaiFamilies)")
            #if DEBUG
            NSLog("[FONT] TsangerJinKai NOT registered. Kai-ish: %@", kaiFamilies.joined(separator: ","))
            #endif
        } else {
            print("[FONT] TsangerJinKai registered: \(found)")
            #if DEBUG
            NSLog("[FONT] TsangerJinKai registered: %@", found.joined(separator: " | "))
            #endif
        }
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }
}