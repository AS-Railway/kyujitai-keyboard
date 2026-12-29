import UIKit

private enum Mode: String {
    case kana = "あいう", abc = "ABC", num = "☆123"
    /// 並びは 中央・左・上・右・下
    var layout: [String] {
        switch self {
        case .kana: return ["あいうえお", "かきくけこ", "さしすせそ", "たちつてと", "なにぬねの", "はひふへほ",
                            "まみむめも", "や「ゆ」よ", "らりるれろ", "", "わをんー〜", "、。？！…"]
        case .abc: return ["@#/&_", "abc", "def", "ghi", "jkl", "mno", "pqrs", "tuv", "wxyz", "", "'\"()-", ".,?!:"]
        case .num: return ["1☆♪→", "2￥$€", "3%°#", "4○*・", "5+×÷", "6<=>", "7「」:", "8〒々〆", "9^|\\", "()[]", "0〜…", ".,-/"]
        }
    }
    /// 同じキーを続けて押したときの順番
    func ring(_ key: Int) -> [Character] {
        switch (self, key) {
        case (.kana, 0): return Array("あいうえおぁぃぅぇぉ")
        case (.kana, 3): return Array("たちつてとっ")
        case (.kana, 7): return Array("やゆよゃゅょ")
        case (.kana, 10): return Array("わをんゎー〜")
        case (.abc, 1...8): return Array(layout[key] + layout[key].uppercased())
        default: return Array(layout[key])
        }
    }
    func title(_ key: Int) -> String {
        let s = layout[key]
        switch self {
        case .kana: return key == 11 ? "、。?!" : String(s.prefix(1))
        case .abc: return s.uppercased()
        case .num: return key == 9 ? "()[]" : key == 11 ? ".,-/" : String(s.prefix(1))
        }
    }
    var next: Mode { self == .kana ? .abc : self == .abc ? .num : .kana }
}

private let modifiers: [Character: Character] = {
    var m: [Character: Character] = [:]
    for g in ["かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ", "ただ", "ちぢ", "つっづ", "てで", "とど",
              "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ", "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "やゃ", "ゆゅ", "よょ", "わゎ"] {
        let a = Array(g)
        for i in a.indices { m[a[i]] = a[(i + 1) % a.count] }
    }
    return m
}()

private let faces = ["(^_^)", "(^^)", "(^o^)", "(^^;", "(T_T)", "(>_<)", "(-_-)", "(´・ω・`)", "(*^^*)", "m(_ _)m", "(´∀｀)", "( ;∀;)", "Σ(・□・;)", "(ﾟ∀ﾟ)", "\\(^o^)/", "orz"]

/// 指の動きと変換の両方から触る値
private final class Shared<T> {
    private let lock = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return v }
        set { lock.lock(); v = newValue; lock.unlock() }
    }
}

private struct Shown { let show: String, raw: String, used: Int }

final class KeyboardViewController: UIInputViewController {
    // 変換は時間がかかるので、指の動きを止めないよう別の列で行う
    private let queue = DispatchQueue(label: "convert", qos: .userInteractive)
    private let wanted = Shared("")
    private var engine: Engine?
    private var kyujitai: Kyujitai?

    private var mode = Mode.kana
    private var comp = ""
    private var cands: [Shown] = []
    /// cands がどの読みの候補か
    private var candsFor = ""
    private var highlighted = -1
    private var showingFaces = false
    private var cycle: (key: Int, index: Int)?
    private var lastEdit = Date.distantPast
    /// 直前の削除で行が空になったときの、その時刻
    private var emptiedAt: Date?
    /// 直前の確定。左上の下の矢印で読みに戻せる。
    private var last: (reading: String, written: String)?
    /// 変換を始めたとき、カーソルのすぐ右にあった英数字の数
    private var asciiAfter = 0

    private var rtl = true, old = true, flickOnly = false, shared = false
    private var learned: [String: [String]] = [:]
    private var userWords: [String: [String]] = [:]

    private let bar = CandidateBar()
    private let pad = KeyPad()
    private let menu = UIStackView()
    private var globe: UIButton?
    private var heightRule: NSLayoutConstraint!
    private var padTop: NSLayoutConstraint!
    private var barHeight: NSLayoutConstraint!
    private var modKey: Key?, spaceKey: Key?, enterKey: Key?

    // MARK: 画面

    override func viewDidLoad() {
        super.viewDidLoad()
        let b = Bundle(for: KeyboardViewController.self)
        queue.async { [weak self] in
            guard let self else { return }
            if let d = b.url(forResource: "dict", withExtension: "txt"), let c = b.url(forResource: "connect", withExtension: "bin") {
                self.engine = try? Engine(dictURL: d, connURL: c)
            }
            if let u = b.url(forResource: "kyujitai", withExtension: "json"), let d = try? Data(contentsOf: u) {
                self.kyujitai = try? JSONDecoder().decode(Kyujitai.self, from: d)
            }
        }
        learned = UserDefaults.standard.dictionary(forKey: "learned") as? [String: [String]] ?? [:]
        requestSupplementaryLexicon { [weak self] lexicon in
            var w: [String: [String]] = [:]
            for e in lexicon.entries where e.userInput != e.documentText { w[e.userInput, default: []].append(e.documentText) }
            DispatchQueue.main.async { self?.userWords = w }
        }
        bar.onChoose = { [weak self] i in self?.choose(i) }
        bar.onExpand = { [weak self] on in
            guard let self else { return }
            self.pad.isHidden = on
            self.globe?.isHidden = on
            self.barHeight.constant = on ? self.view.bounds.height : CandidateBar.height
        }
        for v in [bar, pad] { view.addSubview(v); v.translatesAutoresizingMaskIntoConstraints = false }
        heightRule = view.heightAnchor.constraint(equalToConstant: 270)
        heightRule.priority = .init(999)
        barHeight = bar.heightAnchor.constraint(equalToConstant: CandidateBar.height)
        padTop = pad.topAnchor.constraint(equalTo: view.topAnchor, constant: CandidateBar.height)
        NSLayoutConstraint.activate([
            heightRule, barHeight, padTop,
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pad.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 0),
            pad.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: 0),
            pad.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadSettings()
        reset()
        fitHeight()
        buildKeys()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 画面の端のキーだけ反応が遅れるのを防ぐ
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if !comp.isEmpty { textDocumentProxy.unmarkText() }
        reset()
        pad.cancelAll()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        fitHeight()
    }

    private func fitHeight() {
        guard heightRule != nil else { return }
        let h: CGFloat = traitCollection.verticalSizeClass == .compact ? 206 : 270
        if heightRule.constant != h { heightRule.constant = h }
    }

    private func reset() {
        comp = ""; cands = []; candsFor = ""; highlighted = -1; cycle = nil; last = nil; showingFaces = false
        bar.show([])
        updateTitles()
    }

    private func buildKeys() {
        var keys: [Key] = []
        func sub(_ t: String, _ col: Int, _ row: Int, _ span: Int = 1, name: String? = nil, _ f: (() -> Void)? = nil) -> Key {
            let k = Key(t, col: col, row: row, span: span, sub: true)
            k.accessibilityLabel = name; k.onTap = f
            keys.append(k); return k
        }
        modKey = nil
        for (i, s) in mode.layout.enumerated() {
            let col = i % 3 + 1, row = i / 3
            if s.isEmpty {
                let k = Key("", col: col, row: row)
                k.onTap = { [weak self] in self?.modify() }
                keys.append(k); modKey = k
                continue
            }
            let k = Key(mode.title(i), col: col, row: row)
            k.chars = Array(s)
            k.onInput = { [weak self] d in self?.input(i, d) }
            keys.append(k)
        }
        _ = sub("sf:arrow.right", 0, 0, name: "次の文字") { [weak self] in self?.advance() }
        _ = sub("sf:arrow.counterclockwise", 0, 1, name: "もどす") { [weak self] in self?.undo() }
        let m1 = sub(mode.next.rawValue, 0, 2) { [weak self] in self.map { $0.change($0.mode.next) } }
        if !shared { m1.onHold = { [weak self] in self?.toggleMenu() } }
        globe?.removeFromSuperview(); globe = nil
        if needsInputModeSwitchKey {
            let k = sub("sf:globe", 0, 3, name: "次のキーボード")
            let g = UIButton()
            g.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            g.accessibilityLabel = "次のキーボード"
            view.addSubview(g); globe = g
            k.onTap = { [weak self] in self?.advanceToNextInputMode() }
        } else {
            _ = sub(mode.next.next.rawValue, 0, 3) { [weak self] in self.map { $0.change($0.mode.next.next) } }
        }
        let del = sub("sf:delete.left", 4, 0, name: "削除")
        del.onRepeat = { [weak self] n in self?.backspace(n) }
        let sp = Key("空白", col: 4, row: 1, small: true)
        sp.onTap = { [weak self] in self?.space() }
        keys.append(sp)
        sp.onHold = {}
        sp.onDrag = { [weak self] n in self?.moveCursor(n) }
        spaceKey = sp
        enterKey = sub("改行", 4, 2, 2) { [weak self] in self?.enter() }
        pad.setKeys(keys)
        updateTitles()
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        globe?.frame = CGRect(x: pad.frame.minX, y: pad.frame.minY + pad.bounds.height * 3 / 4, width: pad.bounds.width / 5, height: pad.bounds.height / 4)
    }

    private func updateTitles() {
        let busy = !comp.isEmpty
        modKey?.set(mode == .kana ? (busy ? "小゛゜" : "^_^") : "a/A")
        spaceKey?.set(busy ? "次候補" : "空白")
        if busy { enterKey?.set("確定"); enterKey?.tint = nil } else {
            let names: [UIReturnKeyType: String] = [.go: "開く", .google: "検索", .yahoo: "検索", .search: "検索", .send: "送信", .next: "次へ", .done: "完了", .join: "接続", .route: "経路", .continue: "続ける"]
            let t = textDocumentProxy.returnKeyType ?? .default
            enterKey?.set(names[t] ?? "改行")
            enterKey?.tint = names[t] == nil || t == .next ? nil : Look.select
        }
        pad.refreshAccessibility()
    }

    // MARK: 設定

    private func loadSettings() {
        let s = Settings.shared(), own = UserDefaults.standard
        shared = s != nil
        func value(_ k: String) -> Bool { ((s?[k] ?? (s == nil ? own.object(forKey: k) : nil)) as? Bool) ?? Settings.defaults[k]! }
        rtl = value("rtl"); old = value("old"); flickOnly = value("flick")
        menu.removeFromSuperview()
    }

    /// 「設定」アプリの値が読めないときの予備。左下の文字切り替えキーを長押しすると出る。
    private func toggleMenu() {
        if menu.superview != nil { menu.removeFromSuperview(); return }
        menu.arrangedSubviews.forEach { $0.removeFromSuperview() }
        menu.distribution = .fillEqually
        menu.backgroundColor = .secondarySystemBackground
        for (k, t, v) in [("rtl", "右から", rtl), ("old", "旧字体", old), ("flick", "フリックのみ", flickOnly)] {
            let b = UIButton(type: .system)
            b.setTitle((v ? "✓ " : "") + t, for: .normal)
            b.addAction(UIAction { [weak self] _ in
                UserDefaults.standard.set(!v, forKey: k)
                self?.commitAll(); self?.loadSettings()
            }, for: .touchUpInside)
            menu.addArrangedSubview(b)
        }
        menu.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: CandidateBar.height)
        view.addSubview(menu)
    }

    // MARK: 変換

    private func compute(_ y: String, learned: [String: [String]], user: [String: [String]], old: Bool) -> [Shown] {
        var out: [Shown] = [], seen = Set<String>()
        func add(_ s: String, _ used: Int) {
            let t = old ? kyujitai?.map(s) ?? s : s
            if seen.insert("\(used)\t\(t)").inserted { out.append(Shown(show: t, raw: s, used: used)) }
        }
        learned[y]?.forEach { add($0, y.count) }
        let all = engine?.candidates(y) ?? [Candidate(text: y, used: y.count)]
        if let c = all.first { add(c.text, c.used) }
        user[y]?.forEach { add($0, y.count) }
        all.forEach { add($0.text, $0.used) }
        return out
    }

    private func apply(_ c: [Shown], _ y: String) {
        cands = c; candsFor = y
        bar.show(c.map(\.show))
    }

    /// 読みが変わったあと。画面の字はすぐ直し、候補はできしだい出す。
    private func refresh() {
        highlighted = -1
        showingFaces = false
        mark()
        updateTitles()
        let y = comp
        wanted.value = y
        guard !y.isEmpty else { apply([], ""); return }
        let l = learned, u = userWords, o = old
        queue.async { [weak self] in
            guard let self else { return }
            // もう次の字が打たれていたら計算しない
            guard self.wanted.value == y else { return }
            let c = self.compute(y, learned: l, user: u, old: o)
            DispatchQueue.main.async { if self.comp == y, self.candsFor != y { self.apply(c, y) } }
        }
    }

    private func learn(_ reading: String, _ text: String) {
        guard reading != text else { return }
        var a = learned[reading] ?? []
        a.removeAll { $0 == text }
        a.insert(text, at: 0)
        learned[reading] = Array(a.prefix(3))
        if learned.count > 1500 { learned.keys.prefix(200).forEach { learned[$0] = nil } }
        UserDefaults.standard.set(learned, forKey: "learned")
    }

    // MARK: 相手のアプリへの書き込み

    /// 入力中の字を、下線つきでその場に出す
    private func mark() {
        lastEdit = Date()
        let p = textDocumentProxy
        guard !comp.isEmpty else {
            p.setMarkedText("", selectedRange: NSRange(location: 0, length: 0)); p.unmarkText(); return
        }
        var s = comp
        if cands.indices.contains(highlighted) { s = cands[highlighted].show + comp.dropFirst(cands[highlighted].used) }
        let m = rtl ? mirrored(s) : s
        p.setMarkedText(m, selectedRange: NSRange(location: rtl ? 0 : m.utf16.count, length: 0))
    }

    private func begin() {
        guard comp.isEmpty else { return }
        asciiAfter = rtl ? textDocumentProxy.documentContextAfterInput?.prefix(while: isHalf).count ?? 0 : 0
    }

    /// 入力中の字を text に置きかえて確定する。
    /// 右から読むときは、カーソルを左端に置いたまま確定する（確定後に動かすと、無視されることがある）。
    private func write(_ text: String) {
        guard !text.isEmpty else { return }
        lastEdit = Date()
        let p = textDocumentProxy
        let half = rtl ? String(text.prefix(while: isHalf)) : ""
        if asciiAfter > 0, !half.isEmpty {
            // 前の英数字の続きなので、その右端に足す
            let n = asciiAfter, rest = String(text.dropFirst(half.count))
            asciiAfter = rest.isEmpty ? n + half.count : rest.reversed().prefix(while: isHalf).count
            p.setMarkedText("", selectedRange: NSRange(location: 0, length: 0)); p.unmarkText()
            later { [weak self] in
                p.adjustTextPosition(byCharacterOffset: n)
                self?.later {
                    p.insertText(half)
                    p.adjustTextPosition(byCharacterOffset: -(n + half.count))
                    if !rest.isEmpty { self?.later { self?.put(rest) } }
                }
            }
            return
        }
        put(text)
        asciiAfter = rtl ? text.reversed().prefix(while: isHalf).count : 0
    }

    private func put(_ text: String) {
        let p = textDocumentProxy, m = rtl ? mirrored(text) : text
        p.setMarkedText(m, selectedRange: NSRange(location: rtl ? 0 : m.utf16.count, length: 0))
        p.unmarkText()
        if rtl { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.returnToLeft(m) } }
    }

    /// 確定でカーソルが右端へ動いてしまうアプリでは、左端へ戻す
    private func returnToLeft(_ m: String) {
        let p = textDocumentProxy
        guard comp.isEmpty, p.documentContextAfterInput?.hasPrefix(m) != true, p.documentContextBeforeInput?.hasSuffix(m) == true else { return }
        lastEdit = Date()
        p.adjustTextPosition(byCharacterOffset: -m.utf16.count)
    }

    private func later(_ f: @escaping () -> Void) {
        // カーソル移動が相手に届いてから動かす
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: f)
    }

    private func deleteOne() {
        // 行の最後の1字を消したあと、iOSは消した字を返し続けることがある。直前に空にした行かどうかは、自分で覚えておく。
        let emptied = emptiedAt == lastEdit
        emptiedAt = nil
        lastEdit = Date()
        let p = textDocumentProxy
        guard rtl, (p.selectedText ?? "").isEmpty else { p.deleteBackward(); return }
        if let after = p.documentContextAfterInput, let c = after.first, c != "\n" {
            // 最後に書いた字は、カーソルの右にある。英数字の列なら、その右端の字。
            let run = after.prefix(while: isHalf).count
            let n = run > 1 ? run : String(c).utf16.count
            let left = p.documentContextBeforeInput ?? "", line = after.prefix { $0 != "\n" }
            if run <= 1, line.count == 1, left.isEmpty || left.last == "\n" { emptiedAt = lastEdit }
            trace("delete right, line \(line.utf16.count), before \(left.utf16.count), emptied \(emptiedAt != nil)")
            p.adjustTextPosition(byCharacterOffset: n)
            later {
                p.deleteBackward()
                if run > 1 { p.adjustTextPosition(byCharacterOffset: -(run - 1)) }
            }
        } else {
            // 空の行では、前の文字が「改行」か「何もない」と返ってくる
            let before = p.documentContextBeforeInput ?? "", emptyLine = emptied || before.isEmpty || before.last == "\n"
            p.deleteBackward()
            // 空の行を消したら、一つ上の行の左端（続きを書く位置）へ
            trace("delete at line end, before \(before.utf16.count), emptyLine \(emptyLine)")
            if emptyLine { let stamp = lastEdit; later { [weak self] in self?.goLineStart(stamp) } }
        }
    }

    /// 行の左端までカーソルを動かす。相手の返事が遅れたり、一度に見える範囲が限られたりするので、くり返す。
    /// 途中で次の操作があったらやめる。返事が来ないまま3秒たったときもやめる。
    private func goLineStart(_ stamp: Date, moved: Bool = false) {
        let p = textDocumentProxy
        guard comp.isEmpty, lastEdit == stamp, Date().timeIntervalSince(stamp) < 3 else { trace("line start: stop, moved \(moved)"); return }
        let line = p.documentContextBeforeInput?.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
        trace("line start: before \(line.utf16.count), moved \(moved)")
        if line.isEmpty, moved { return }
        if !line.isEmpty { p.adjustTextPosition(byCharacterOffset: -line.utf16.count) }
        // 古い返事を見て動かしすぎないよう、動かしたあとは長めに待ってから残りを確かめる
        DispatchQueue.main.asyncAfter(deadline: .now() + (line.isEmpty ? 0.03 : 0.2)) { [weak self] in self?.goLineStart(stamp, moved: moved || !line.isEmpty) }
    }

    /// テスト版だけの記録。打った文字は残さず、文字数だけを出す。
    private func trace(_ s: @autoclosure () -> String) {
        #if DEBUG
        NSLog("%@", "KBTRACE " + s())
        #endif
    }

    /// 相手のアプリで別の場所が押されたり、送信で欄が空になったりしたら、入力中の字を手放す
    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        overrideUserInterfaceStyle = textDocumentProxy.keyboardAppearance == .dark ? .dark : .unspecified
        if Date().timeIntervalSince(lastEdit) > 0.6, !comp.isEmpty, !stillThere() {
            textDocumentProxy.unmarkText()
            reset()
        } else { updateTitles() }
    }

    /// 入力中の字が、まだカーソルの所にあるか
    private func stillThere() -> Bool {
        guard highlighted < 0 else { return Date().timeIntervalSince(lastEdit) < 2 }
        return rtl ? textDocumentProxy.documentContextAfterInput?.hasPrefix(mirrored(comp)) == true
                   : textDocumentProxy.documentContextBeforeInput?.hasSuffix(comp) == true
    }

    // MARK: キーの動き

    private func change(_ m: Mode) { mode = m; cycle = nil; buildKeys() }

    private func input(_ key: Int, _ dir: Int) {
        if highlighted >= 0 { choose(highlighted); if !comp.isEmpty { commitAll() } }
        last = nil
        let ring = mode.ring(key)
        if dir == 0, !flickOnly, let cy = cycle, cy.key == key, !comp.isEmpty {
            let i = (cy.index + 1) % ring.count
            cycle = (key, i)
            comp.removeLast(); comp.append(ring[i])
        } else {
            begin()
            cycle = dir == 0 ? (key, 0) : nil
            comp.append(Array(mode.layout[key])[dir])
        }
        refresh()
    }

    /// 選んでいる候補か、読みのままで確定する
    private func commitAll() {
        guard !comp.isEmpty else { return }
        write(comp)
        comp = ""; cycle = nil
        clear()
    }

    /// 確定のあと。mark() を呼ぶと書いた字のカーソルが乱れるので、表示だけ直す。
    private func clear() {
        highlighted = -1; showingFaces = false
        apply([], "")
        updateTitles()
    }

    private func choose(_ i: Int) {
        cycle = nil
        if showingFaces {
            guard faces.indices.contains(i) else { return }
            // 顔文字は左右の向きを変えずに入れる
            let p = textDocumentProxy
            lastEdit = Date()
            p.insertText(faces[i])
            if rtl { p.adjustTextPosition(byCharacterOffset: -faces[i].utf16.count) }
            clear(); return
        }
        guard candsFor == comp, cands.indices.contains(i) else { return }
        let c = cands[i], reading = String(comp.prefix(c.used))
        learn(reading, c.raw)
        write(c.show)
        comp = String(comp.dropFirst(c.used))
        last = comp.isEmpty ? (reading, rtl ? mirrored(c.show) : c.show) : nil
        if bar.expanded { bar.expand(false) }
        if comp.isEmpty { clear() } else { refresh() }
    }

    private func modify() {
        if highlighted >= 0 { highlighted = -1; bar.select(-1) }
        if comp.isEmpty {
            guard mode == .kana else { return }
            showingFaces.toggle()
            bar.show(showingFaces ? faces : [])
            return
        }
        guard let c = comp.last else { return }
        let m: Character
        if let x = modifiers[c] { m = x } else if c.isASCII, c.isLetter { m = Character(c.isLowercase ? c.uppercased() : c.lowercased()) } else { return }
        cycle = nil
        comp.removeLast(); comp.append(m)
        refresh()
    }

    private func advance() {
        if !comp.isEmpty { cycle = nil; return }
        moveCursor(rtl ? -1 : 1)
    }

    private func moveCursor(_ n: Int) {
        guard comp.isEmpty else { return }
        last = nil
        lastEdit = Date()
        textDocumentProxy.adjustTextPosition(byCharacterOffset: n)
    }

    /// 同じキーを押しすぎたときは一つ前の字へ。確定した直後は読みへ戻す。
    private func undo() {
        if let cy = cycle, !comp.isEmpty {
            let r = mode.ring(cy.key), i = (cy.index + r.count - 1) % r.count
            cycle = (cy.key, i)
            comp.removeLast(); comp.append(r[i])
            refresh(); return
        }
        guard comp.isEmpty, let l = last else { return }
        last = nil
        let p = textDocumentProxy
        let there = rtl ? p.documentContextAfterInput?.hasPrefix(l.written) : p.documentContextBeforeInput?.hasSuffix(l.written)
        guard there == true else { return }
        lastEdit = Date()
        if rtl { p.adjustTextPosition(byCharacterOffset: l.written.utf16.count) }
        later { [weak self] in
            for _ in l.written { p.deleteBackward() }
            self?.later { self?.begin(); self?.comp = l.reading; self?.refresh() }
        }
    }

    private func backspace(_ count: Int) {
        cycle = nil; last = nil
        if showingFaces { showingFaces = false; bar.show([]); return }
        if highlighted >= 0 { highlighted = -1; bar.select(-1); mark(); return }
        if !comp.isEmpty {
            comp.removeLast(); refresh()
        } else {
            deleteOne()
            // 長く押していると速くなる
            if count > 20 && !rtl { deleteOne(); deleteOne() }
        }
    }

    private func space() {
        cycle = nil; last = nil
        if comp.isEmpty {
            if showingFaces { clear() }
            let s = mode == .kana ? "　" : " "
            lastEdit = Date()
            textDocumentProxy.insertText(s)
            if rtl { textDocumentProxy.adjustTextPosition(byCharacterOffset: -1) }
            return
        }
        if candsFor != comp {
            // 候補がまだなら、ここでだけ待つ
            let y = comp, l = learned, u = userWords, o = old
            apply(queue.sync { compute(y, learned: l, user: u, old: o) }, y)
        }
        guard !cands.isEmpty else { return }
        highlighted = (highlighted + 1) % cands.count
        bar.select(highlighted)
        mark()
    }

    private func enter() {
        cycle = nil
        if !comp.isEmpty {
            if highlighted >= 0 { choose(highlighted) } else { commitAll() }
            return
        }
        last = nil
        lastEdit = Date()
        let p = textDocumentProxy
        if rtl, let rest = p.documentContextAfterInput?.split(separator: "\n", omittingEmptySubsequences: false).first, !rest.isEmpty {
            // 行の右端まで戻ってから改行する
            p.adjustTextPosition(byCharacterOffset: rest.utf16.count)
            later { p.insertText("\n") }
        } else { p.insertText("\n") }
    }
}
