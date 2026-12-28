import SwiftUI

@main struct KyujitaiApp: App {
    var body: some Scene { WindowGroup { Guide() } }
}

struct Guide: View {
    @State private var text = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("最初の設定") {
                    Text("1. 下のボタンで設定を開く")
                    Text("2.「キーボード」を押す")
                    Text("3.「旧字体」をオンにする")
                    Button("設定を開く") {
                        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                    }
                }
                Section("ためし書き") {
                    TextField("ここを押して、地球儀キーで切り替え", text: $text, axis: .vertical)
                        .lineLimit(5...10)
                        .multilineTextAlignment(.trailing)
                }
                Section {
                    NavigationLink("変換辞書のライセンス") {
                        ScrollView { Text(license).font(.footnote).padding() }
                    }
                } footer: { Text("打った文字を外に送ることはありません。") }
            }
            .navigationTitle("旧字体キーボード")
        }
    }
    private var license: String {
        Bundle.main.url(forResource: "license", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}
