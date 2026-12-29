import XCTest

/// シミュレーターで、実際にこのキーボードを出して打つ
final class TypingTests: XCTestCase {
    let app = XCUIApplication()
    var shots = 0

    func shot(_ name: String) {
        shots += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(shots)-\(name).png"))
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
        let r = XCTWaiter().wait(for: [ok], timeout: 4)
        shot(note)
        XCTAssertEqual(r, .completed, "\(note): 期待「\(s)」 実際「\(field.value ?? "")」")
    }
    func open() {
        continueAfterFailure = true
        app.launch()
        field.tap()
        let ok = key("あ").waitForExistence(timeout: 20)
        shot("open")
        if !ok { print(app.debugDescription); XCTFail("キーボードが出ない") }
    }
    func toukyoueki() {
        press("た", 4); press("あ", 2); press("か", 1); press("や", 4); press("小゛゜"); press("あ", 2); press("あ", 3); press("か", 1)
    }

    func test1右から() {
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

    func test2左からと設定() {
        app.launch()
        let s = app.switches["右から左に書く"]
        XCTAssertTrue(s.waitForExistence(timeout: 10), "共有の設定が使えない")
        s.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        shot("settings")
        XCTAssertEqual(s.value as? String, "0")
        field.tap()
        XCTAssertTrue(key("あ").waitForExistence(timeout: 20))
        toukyoueki(); press("次候補"); press("確定"); expect("東京驛", "ltr")
        press("もどす"); expect("とうきょうえき", "undo")
        for _ in 0..<7 { press("削除") }
        expect("", "empty")
        // 速く続けて打っても落とさない
        for _ in 0..<5 { press("か"); press("さ"); press("た") }
        expect("かさたかさたかさたかさたかさた", "fast")
        key("候補を広げる").tap(); shot("expanded")
    }
}
