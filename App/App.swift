import SwiftUI

@main struct KyujitaiApp: App {
    init() {
        // キーボードが、共有の設定を読めるか見分けるための印
        guard Settings.container != nil, let d = UserDefaults(suiteName: Settings.group) else { return }
        d.set(true, forKey: "ready")
    }
    var body: some Scene { WindowGroup { Guide() } }
}

struct Guide: View {
    @State private var text = ""
    @AppStorage("rtl", store: UserDefaults(suiteName: Settings.group)) private var rtl = true
    @AppStorage("old", store: UserDefaults(suiteName: Settings.group)) private var old = true
    @AppStorage("flick", store: UserDefaults(suiteName: Settings.group)) private var flick = false

    var body: some View {
        NavigationStack {
            Form {
                Section("ためし書き") {
                    TextEditor(text: $text)
                        .frame(minHeight: 110)
                        .multilineTextAlignment(rtl ? .trailing : .leading)
                        .accessibilityIdentifier("try")
                }
                Section {
                    if Settings.container != nil {
                        Toggle("右から左に書く", isOn: $rtl)
                        Toggle("旧字体に変換", isOn: $old)
                        Toggle("フリックのみ", isOn: $flick)
                    } else {
                        Text("キーボードの左下にある「ABC」キーを長押しすると、設定が出ます。")
                    }
                    Button("「設定」アプリで開く") {
                        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                    }
                } header: { Text("設定") } footer: { Text("次にキーボードを出したときから変わります。") }
                Section("キーボードの追加") {
                    Text("「設定」アプリで、一般 → キーボード → キーボード → 新しいキーボードを追加 → 旧字体")
                }
                Section {
                    NavigationLink("変換辞書のライセンス") {
                        ScrollView { Text(license).font(.footnote).padding() }
                    }
                } footer: { Text("打った文字を外に送ることはありません。版 \(version)　共有 \(Settings.container == nil ? "なし" : Settings.group)") }
            }
            .navigationTitle("旧字体キーボード")
        }
    }
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    private var license: String {
        Bundle.main.url(forResource: "license", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}
