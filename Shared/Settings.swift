import Foundation

/// アプリと「設定」で変え、キーボードが読む設定。
/// キーボードはフルアクセスなしでも、共有の入れ物を読むことだけはできる。
enum Settings {
    static let keys = ["rtl", "old", "flick"]
    static let defaults: [String: Bool] = ["rtl": true, "old": true, "flick": false]

    /// 署名し直すと共有の名前が変わることがあるので、署名の情報から実際の名前を読む
    static let group: String = {
        let fallback = "group.app.kyujitai.kb"
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
              let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8), in: a.lowerBound..<d.endIndex),
              let p = try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<b.upperBound], format: nil) as? [String: Any],
              let e = p["Entitlements"] as? [String: Any], let g = e["com.apple.security.application-groups"] as? [String]
        else { return fallback }
        return g.first { $0.contains("app.kyujitai.kb") } ?? g.first ?? fallback
    }()

    static var container: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }

    /// 共有の設定。アプリを一度も開いていないか、共有が使えないときは nil
    static func shared() -> [String: Any]? {
        guard let c = container else { return nil }
        if let d = UserDefaults(suiteName: group), d.bool(forKey: "ready") { return d.dictionaryRepresentation() }
        guard let d = try? Data(contentsOf: c.appendingPathComponent("Library/Preferences/\(group).plist")),
              let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], p["ready"] != nil else { return nil }
        return p
    }
}
