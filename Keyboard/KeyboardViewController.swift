import UIKit

private enum Mode: String, CaseIterable {
    case kana = "あいう", abc = "ABC", num = "123"
    /// 並びは 中央・左・上・右・下
    var layout: [String] {
        switch self {
        case .kana: return ["あいうえお", "かきくけこ", "さしすせそ", "たちつてと", "なにぬねの", "はひふへほ",
                            "まみむめも", "や「ゆ」よ", "らりるれろ", "", "わをんー〜", "、。？！…"]
        case .abc: return ["@#/&_", "abc", "def", "ghi", "jkl", "mno", "pqrs", "tuv", "wxyz", "", "'\"()-", ".,?!:"]
        case .num: return ["1☆♪→", "2￥$€", "3%°#", "4○*・", "5+×÷", "6<=>", "7「」:", "8〒々〆", "9^|\\", "()[]", "0〜…", ".,-/"]
        }
    }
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

private let keyColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
private let subColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.27, alpha: 1) : UIColor(red: 0.67, green: 0.70, blue: 0.75, alpha: 1) }
private let red = UIColor(red: 0.85, green: 0.16, blue: 0.11, alpha: 1)

/// フリックできるキー
private final class KeyView: UIControl {
    let label = UILabel()
    var chars: [Character] = []
    var onInput: ((Character, Bool) -> Void)?
    var onTap: (() -> Void)?
    var onPress: (() -> Void)?
    private var start = CGPoint.zero
    private var dir = 0
    private let title: String
    private var timer: Timer?

    init(_ title: String, chars: [Character] = [], sub: Bool = false) {
        self.title = title
        self.chars = chars
        super.init(frame: .zero)
        backgroundColor = sub ? subColor : keyColor
        layer.cornerRadius = 6
        label.text = title
        label.textAlignment = .center
        label.numberOfLines = 2
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.font = .systemFont(ofSize: sub || title.count > 1 ? 16 : 23)
        label.layer.cornerRadius = 6
        label.clipsToBounds = true
        addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        accessibilityLabel = title
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() { super.layoutSubviews(); label.frame = bounds }

    private func direction(_ p: CGPoint) -> Int {
        let x = p.x - start.x, y = p.y - start.y
        if hypot(x, y) < 16 { return 0 }
        return abs(x) > abs(y) ? (x < 0 ? 1 : 3) : (y < 0 ? 2 : 4)
    }
    private func show(_ on: Bool) {
        guard !chars.isEmpty else { alpha = on ? 0.6 : 1; return }
        label.backgroundColor = on ? red : .clear
        label.textColor = on ? .white : .label
        label.text = on ? (dir < chars.count ? String(chars[dir]) : "") : title
    }
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        start = touch.location(in: self); dir = 0; show(true)
        if let f = onPress {
            f()
            timer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
                self?.timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in f() }
            }
        }
        return true
    }
    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let d = direction(touch.location(in: self))
        if d != dir { dir = d; show(true) }
        return true
    }
    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        stop()
        if chars.isEmpty { onTap?() } else if dir < chars.count { onInput?(chars[dir], dir > 0) }
    }
    override func cancelTracking(with event: UIEvent?) { stop() }
    private func stop() { timer?.invalidate(); timer = nil; show(false) }
    override func accessibilityActivate() -> Bool {
        if let c = chars.first { onInput?(c, false) } else { onPress?(); onTap?() }
        return true
    }
}

final class KeyboardViewController: UIInputViewController {
    private var engine: Engine?
    private var kyujitai: Kyujitai?
    private var mode = Mode.kana
    private var upper = false
    private var comp = ""
    private var cands: [(show: String, used: Int)] = []
    private var highlighted = -1
    /// 右から読むモードで、まだ左端へ戻していない英数字の数
    private var asciiRun = 0
    private var cycle: (key: Int, index: Int, time: Date)?

    private let store = UserDefaults.standard
    private var rtl: Bool { !store.bool(forKey: "ltr") }
    private var old: Bool { !store.bool(forKey: "new") }
    private var flickOnly: Bool { store.bool(forKey: "flick") }

    private let reading = UILabel()
    private let toggles = UIStackView()
    private let candScroll = UIScrollView()
    private let candStack = UIStackView()
    private let pad = UIView()
    private var keys: [(view: KeyView, col: Int, row: Int, span: Int)] = []

    // MARK: 画面

    override func viewDidLoad() {
        super.viewDidLoad()
        let b = Bundle(for: KeyboardViewController.self)
        if let d = b.url(forResource: "dict", withExtension: "txt"), let c = b.url(forResource: "connect", withExtension: "bin") {
            engine = try? Engine(dictURL: d, connURL: c)
        }
        if let u = b.url(forResource: "kyujitai", withExtension: "json"), let d = try? Data(contentsOf: u) {
            kyujitai = try? JSONDecoder().decode(Kyujitai.self, from: d)
        }
        reading.font = .systemFont(ofSize: 17, weight: .semibold)
        reading.lineBreakMode = .byTruncatingHead
        toggles.spacing = 6
        candStack.spacing = 0
        candScroll.showsHorizontalScrollIndicator = false
        candScroll.addSubview(candStack)
        for v in [reading, toggles, candScroll, pad] { view.addSubview(v); v.translatesAutoresizingMaskIntoConstraints = false }
        candStack.translatesAutoresizingMaskIntoConstraints = false
        reading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let height = view.heightAnchor.constraint(equalToConstant: 296)
        height.priority = .init(999)
        NSLayoutConstraint.activate([
            height,
            reading.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            reading.heightAnchor.constraint(equalToConstant: 32),
            reading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            toggles.centerYAnchor.constraint(equalTo: reading.centerYAnchor),
            toggles.leadingAnchor.constraint(greaterThanOrEqualTo: reading.trailingAnchor, constant: 8),
            toggles.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            candScroll.topAnchor.constraint(equalTo: reading.bottomAnchor),
            candScroll.heightAnchor.constraint(equalToConstant: 42),
            candScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            candScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            candStack.topAnchor.constraint(equalTo: candScroll.contentLayoutGuide.topAnchor),
            candStack.bottomAnchor.constraint(equalTo: candScroll.contentLayoutGuide.bottomAnchor),
            candStack.leadingAnchor.constraint(equalTo: candScroll.contentLayoutGuide.leadingAnchor),
            candStack.trailingAnchor.constraint(equalTo: candScroll.contentLayoutGuide.trailingAnchor),
            candStack.heightAnchor.constraint(equalTo: candScroll.frameLayoutGuide.heightAnchor),
            pad.topAnchor.constraint(equalTo: candScroll.bottomAnchor, constant: 4),
            pad.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            pad.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            pad.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
        ])
        buildKeys()
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        comp = ""; asciiRun = 0; cycle = nil
        buildKeys()
        refresh()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = pad.bounds.width / 5, h = pad.bounds.height / 4
        for k in keys {
            k.view.frame = CGRect(x: CGFloat(k.col) * w, y: CGFloat(k.row) * h, width: w, height: h * CGFloat(k.span)).insetBy(dx: 3, dy: 3)
        }
    }

    private func buildKeys() {
        keys.forEach { $0.view.removeFromSuperview() }
        keys = []
        func add(_ v: KeyView, _ col: Int, _ row: Int, _ span: Int = 1) { pad.addSubview(v); keys.append((v, col, row, span)) }
        func sub(_ t: String, _ col: Int, _ row: Int, _ span: Int = 1, _ f: @escaping () -> Void) {
            let v = KeyView(t, sub: true); v.onTap = f; add(v, col, row, span)
        }
        for (i, s) in mode.layout.enumerated() {
            let col = i % 3 + 1, row = i / 3
            if s.isEmpty {
                if mode == .kana { sub("゛゜小", col, row) { [weak self] in self?.modify() } }
                else { sub(upper ? "A→a" : "a→A", col, row) { [weak self] in self?.upper.toggle(); self?.buildKeys() } }
                continue
            }
            let text = mode == .abc && upper ? s.uppercased() : s
            let title = mode == .abc ? String(text.prefix(4)) : (mode == .kana && i == 11 ? "、。?!" : String(text.prefix(1)))
            let v = KeyView(title, chars: Array(text))
            v.onInput = { [weak self] c, flicked in self?.input(c, key: i, flicked: flicked) }
            add(v, col, row)
        }
        let others = Mode.allCases.filter { $0 != mode }
        sub("→", 0, 0) { [weak self] in self?.advance() }
        for (i, m) in others.enumerated() { sub(m.rawValue, 0, i + 1) { [weak self] in self?.mode = m; self?.cycle = nil; self?.buildKeys() } }
        if needsInputModeSwitchKey {
            let g = KeyView("🌐", sub: true)
            g.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            add(g, 0, 3)
        } else {
            sub("閉じる", 0, 3) { [weak self] in self?.dismissKeyboard() }
        }
        let del = KeyView("⌫", sub: true)
        del.onPress = { [weak self] in self?.backspace() }
        add(del, 4, 0)
        sub("空白", 4, 1) { [weak self] in self?.space() }
        sub("改行\n確定", 4, 2, 2) { [weak self] in self?.enter() }
        view.setNeedsLayout()
    }

    private func pill(_ title: String, _ on: Bool, _ key: String) -> UIButton {
        let b = UIButton(type: .system)
        var c = UIButton.Configuration.filled()
        c.title = title
        c.baseBackgroundColor = on ? red : subColor
        c.baseForegroundColor = on ? .white : .label
        c.contentInsets = .init(top: 5, leading: 9, bottom: 5, trailing: 9)
        c.titleTextAttributesTransformer = .init { var a = $0; a.font = UIFont.systemFont(ofSize: 13, weight: .semibold); return a }
        b.configuration = c
        b.setContentCompressionResistancePriority(.required, for: .horizontal)
        b.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.settle()
            self.store.set(!self.store.bool(forKey: key), forKey: key)
            self.cycle = nil
            self.refresh()
        }, for: .touchUpInside)
        return b
    }

    private func refresh() {
        reading.text = comp
        toggles.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for b in [pill("右から", rtl, "ltr"), pill("旧字体", old, "new"), pill("フリックのみ", flickOnly, "flick")] { toggles.addArrangedSubview(b) }
        highlighted = -1
        cands = []
        if !comp.isEmpty {
            var seen = Set<String>()
            for c in engine?.candidates(comp) ?? [Candidate(text: comp, used: comp.count)] {
                let s = old ? kyujitai?.map(c.text) ?? c.text : c.text
                if seen.insert("\(c.used)\t\(s)").inserted { cands.append((s, c.used)) }
            }
        }
        drawCandidates()
        candScroll.contentOffset = .zero
    }

    private func drawCandidates() {
        candStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (i, c) in cands.enumerated() {
            let b = UIButton(type: .system)
            var g = UIButton.Configuration.plain()
            g.title = c.show
            g.baseForegroundColor = i == highlighted ? .white : .label
            g.background.backgroundColor = i == highlighted ? red : .clear
            g.contentInsets = .init(top: 0, leading: 13, bottom: 0, trailing: 13)
            g.titleTextAttributesTransformer = .init { var a = $0; a.font = UIFont.systemFont(ofSize: 20); return a }
            b.configuration = g
            b.addAction(UIAction { [weak self] _ in self?.choose(i) }, for: .touchUpInside)
            candStack.addArrangedSubview(b)
        }
    }

    // MARK: 相手のアプリへの書き込み

    /// 英数字を打ち終えたら、カーソルをその左へ戻す
    private func settle() {
        if asciiRun > 0 { textDocumentProxy.adjustTextPosition(byCharacterOffset: -asciiRun); asciiRun = 0 }
    }

    /// 右から読むモードでは、逆順にして入れてからカーソルを左へ戻す。続きは自然に左へ伸びる。
    private func write(_ s: String) {
        guard rtl else { textDocumentProxy.insertText(s); return }
        if s.count == 1, let c = s.first, c.isASCII, !c.isWhitespace, !"()[]{}<>".contains(c) {
            textDocumentProxy.insertText(s); asciiRun += 1; return
        }
        settle()
        let m = mirrored(s)
        textDocumentProxy.insertText(m)
        textDocumentProxy.adjustTextPosition(byCharacterOffset: -m.utf16.count)
    }

    private func deleteOne() {
        let p = textDocumentProxy
        guard rtl else { p.deleteBackward(); return }
        if asciiRun > 0 { p.deleteBackward(); asciiRun -= 1; return }
        if let c = p.documentContextAfterInput?.first, c != "\n" {
            p.adjustTextPosition(byCharacterOffset: String(c).utf16.count)
            // カーソル移動が相手に届いてから消す
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { p.deleteBackward() }
        } else if p.documentContextBeforeInput?.last == "\n" {
            // 空の行を消して、一つ上の行の左端（続きを書く位置）へ
            let line = p.documentContextBeforeInput?.dropLast().split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
            p.deleteBackward()
            p.adjustTextPosition(byCharacterOffset: -line.utf16.count)
        } else if (p.documentContextAfterInput ?? "").isEmpty {
            p.deleteBackward()
        }
    }

    // MARK: キーの動き

    private func input(_ c: Character, key: Int, flicked: Bool) {
        let layout = mode.layout[key]
        let ring = Array(mode == .kana && key == 7 ? "やゆよ" : (mode == .abc && upper ? layout.uppercased() : layout))
        if !flicked, !flickOnly, let cy = cycle, cy.key == key, Date().timeIntervalSince(cy.time) < 1 {
            let i = (cy.index + 1) % ring.count
            cycle = (key, i, Date())
            if mode == .kana { comp.removeLast(); comp.append(ring[i]); refresh(); return }
            // 直前の1字を差し替える
            deleteOne()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in self?.write(String(ring[i])) }
            return
        }
        cycle = flicked ? nil : (key, 0, Date())
        if mode == .kana { comp.append(c); refresh() } else { commitReading(); write(String(c)) }
    }

    private func commitReading() {
        guard !comp.isEmpty else { return }
        write(comp); comp = ""; refresh()
    }

    private func choose(_ i: Int) {
        guard cands.indices.contains(i) else { return }
        cycle = nil
        write(cands[i].show)
        comp = String(comp.dropFirst(cands[i].used))
        refresh()
    }

    private func modify() {
        cycle = nil
        guard let c = comp.last, let m = modifiers[c] else { return }
        comp.removeLast(); comp.append(m); refresh()
    }

    private func advance() {
        if cycle != nil { cycle = nil; return }
        settle()
        if comp.isEmpty { textDocumentProxy.adjustTextPosition(byCharacterOffset: rtl ? -1 : 1) }
    }

    private func backspace() {
        cycle = nil
        if comp.isEmpty { deleteOne() } else { comp.removeLast(); refresh() }
    }

    private func space() {
        cycle = nil
        if cands.isEmpty { write(mode == .kana ? "　" : " "); return }
        highlighted = (highlighted + 1) % cands.count
        drawCandidates()
        candStack.layoutIfNeeded()
        candScroll.layoutIfNeeded()
        candScroll.scrollRectToVisible(candStack.arrangedSubviews[highlighted].frame, animated: false)
    }

    private func enter() {
        cycle = nil
        if !comp.isEmpty {
            if highlighted >= 0 { choose(highlighted) } else { commitReading() }
            return
        }
        settle()
        if rtl, let rest = textDocumentProxy.documentContextAfterInput?.split(separator: "\n", omittingEmptySubsequences: false).first, !rest.isEmpty {
            // 行の右端まで戻ってから改行する
            textDocumentProxy.adjustTextPosition(byCharacterOffset: rest.utf16.count)
            let p = textDocumentProxy
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { p.insertText("\n") }
        } else { textDocumentProxy.insertText("\n") }
    }
}
