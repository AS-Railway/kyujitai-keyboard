import XCTest

/// シミュレーターで、実際にこのキーボードを出して打つ
final class TypingTests: XCTestCase {
    let app = XCUIApplication()
    static var shots = 0

    func shot(_ name: String) {
        Self.shots += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(Self.shots)-\(name).png"))
    }
    func key(_ name: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch }
    func press(_ name: String, _ dir: Int = 0) {
        let c = key(name).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        if dir == 0 { c.tap(); return }
        let d = [CGVector(), CGVector(dx: -45, dy: 0), CGVector(dx: 0, dy: -45), CGVector(dx: 45, dy: 0), CGVector(dx: 0, dy: 45)][dir]
        c.press(forDuration: 0.02, thenDragTo: c.withOffset(d))
    }
    var field: XCUIElement { app.textViews["try"] }
    func expect(_ s: String, _ note: String) {
        let ok = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", s), object: field)
        let r = XCTWaiter().wait(for: [ok], timeout: 20)
        shot(note)
        continueAfterFailure = true
        XCTAssertEqual(r, .completed, "\(note): 期待「\(s)」 実際「\(field.value ?? "")」")
    }
    let p = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    /// 「設定」アプリの項目を、見えるまで送って押す
    func tap(_ t: String) -> Bool {
        let found = p.cells.descendants(matching: .any).matching(NSPredicate(format: "label == %@", t))
        for _ in 0..<8 {
            _ = found.firstMatch.waitForExistence(timeout: 3)
            for x in [p.cells[t].firstMatch, found.firstMatch] where x.exists && !x.frame.isEmpty && x.frame.midY < p.frame.maxY - 110 {
                x.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(2); return true
            }
            p.swipeUp(velocity: .slow); sleep(2)
        }
        shot("no-\(t)"); print(p.debugDescription); return false
    }
    /// 「設定」アプリで、このキーボードを追加する（追加ずみなら何もしない）
    func addKeyboard() {
        p.terminate(); p.launch()
        guard tap("General"), tap("Keyboard"), tap("Keyboards") else { XCTFail("設定が開けない"); return }
        if !p.cells["旧字体"].exists, !p.staticTexts["旧字体"].exists {
            guard tap("Add New Keyboard"), tap("旧字体") else { XCTFail("キーボードを追加できない"); return }
        }
        shot("keyboards")
        p.terminate()
    }
    func showKeyboard() {
        field.tap()
        // 地球儀キーで、このキーボードが出るまで切り替える
        for _ in 0..<10 {
            // 読み込み中は、iOSが純正の見た目を仮に出す。このキーボードにしかない「もどす」を待つ。
            if key("もどす").waitForExistence(timeout: 12) { sleep(1); shot("open"); return }
            // 英語の純正キーボードが初回に出す案内を閉じる
            let tip = app.buttons["Continue"].firstMatch
            if tip.exists { tip.tap(); sleep(2) }
            // 遅い機械では、切り替え中にキーボードが閉じることがある。落ちたときは記録から分かる。
            let g = app.buttons["Next keyboard"].firstMatch
            if !g.exists { shot("closed"); print("closed: \(Date())"); field.tap(); continue }
            // 押す直前にボタンが消えても止まらないよう、場所で押す
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 43, dy: app.frame.maxY - 35)).tap()
        }
        shot("not-open"); print(app.debugDescription); XCTFail("キーボードが出ない")
    }
    func open() {
        addKeyboard()
        app.launch()
        showKeyboard()
    }
    func toukyoueki() {
        press("た", 4); press("あ", 2); press("か", 1); press("や", 4); press("小゛゜"); press("あ", 2); press("あ", 3); press("か", 1)
    }

    override func setUp() { continueAfterFailure = false }

    func test1RightToLeft() {
        open()
        toukyoueki()
        expect("きえうょきうと", "reading")
        press("次候補"); expect("驛京東", "select")
        press("確定"); expect("驛京東", "commit")
        // 確定のあと、続きが左端に入るか
        sleep(1); press("さ"); press("確定"); expect("さ驛京東", "caret"); press("削除"); expect("驛京東", "caret-delete")
        press("か"); press("か"); expect("き驛京東", "toggle")
        press("もどす"); expect("か驛京東", "reverse")
        press("次の文字"); press("か"); expect("かか驛京東", "next")
        press("確定"); press("削除"); expect("か驛京東", "delete")
        press("改行"); press("さ"); press("確定"); expect("か驛京東\nさ", "newline")
        press("削除"); press("削除"); expect("か驛京東", "join")
        press("ABC"); press("ABC"); press("DEF"); press("確定"); press("GHI"); press("確定")
        expect("adgか驛京東", "ascii")
        press("削除"); expect("adか驛京東", "ascii-delete")
    }

    func test2LeftToRight() {
        addKeyboard()
        app.launch()
        let s = app.switches["右から左に書く"]
        XCTAssertTrue(s.waitForExistence(timeout: 10), "共有の設定が使えない")
        s.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        shot("settings")
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: s)
        XCTAssertEqual(XCTWaiter().wait(for: [off], timeout: 15), .completed, "アプリの切り替えが動かない")
        showKeyboard()
        toukyoueki(); press("次候補"); press("確定"); expect("東京驛", "ltr")
        press("もどす"); expect("とうきょうえき", "undo")
        for _ in 0..<7 { press("削除") }
        expect("", "empty")
        // 速く続けて打っても落とさない
        for _ in 0..<5 { press("か"); press("さ"); press("た") }
        expect("かさたかさたかさたかさたかさた", "fast")
        key("候補を広げる").tap()
        let wide = key("候補を閉じる").waitForExistence(timeout: 40); shot("expanded")
        XCTAssertTrue(wide, "候補が広がらない")
    }

    /// 「設定」アプリで変えたことが、アプリに伝わるか
    func test3SettingsApp() {
        app.launch(); app.terminate()
        p.terminate(); p.launch()
        guard tap("Apps"), tap("旧字体") else { XCTFail("「設定」アプリに旧字体がない"); return }
        let s = p.switches["旧字体に変換"].firstMatch
        let there = s.waitForExistence(timeout: 40)
        shot("settings-app")
        if !there { print(p.debugDescription) }
        XCTAssertTrue(there, "「設定」アプリに項目がない")
        let before = s.value as? String
        s.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); sleep(2)
        shot("settings-app-changed")
        app.terminate(); app.launch()
        let a = app.switches["旧字体に変換"]
        XCTAssertTrue(a.waitForExistence(timeout: 10))
        XCTAssertEqual(a.value as? String, before == "1" ? "0" : "1", "アプリに伝わらない")
    }
}
