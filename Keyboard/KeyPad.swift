import UIKit

enum Look {
    static let key = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
    static let sub = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.27, alpha: 1) : UIColor(red: 0.67, green: 0.70, blue: 0.75, alpha: 1) }
    static let select = UIColor.systemBlue
}

/// キー1個。見た目と、押したときの動きだけを持つ。指の動きは KeyPad がまとめて見る。
final class Key: UIView {
    let col: Int, row: Int, span: Int, isSub: Bool, small: Bool
    /// 並びは 中央・左・上・右・下
    var chars: [Character] = []
    var onInput: ((Int) -> Void)?
    var onTap: (() -> Void)?
    /// 押した瞬間に動き、押し続けると繰り返す
    var onRepeat: ((Int) -> Void)?
    var onHold: (() -> Void)?
    /// 長押ししたまま動かした分（カーソル移動）
    var onDrag: ((Int) -> Void)?
    var tint: UIColor? { didSet { paint() } }
    var pressed = false { didSet { if pressed != oldValue { paint() } } }
    let label = UILabel()

    init(_ title: String, col: Int, row: Int, span: Int = 1, sub: Bool = false, small: Bool = false) {
        self.col = col; self.row = row; self.span = span; isSub = sub; self.small = sub || small
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = 5.5
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 0
        layer.shadowOffset = CGSize(width: 0, height: 1)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        addSubview(label)
        set(title)
        paint()
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ title: String) {
        if title.hasPrefix("sf:") {
            let a = NSTextAttachment()
            a.image = UIImage(systemName: String(title.dropFirst(3)), withConfiguration: UIImage.SymbolConfiguration(pointSize: 19))?.withTintColor(.label)
            label.attributedText = NSAttributedString(attachment: a)
        } else {
            label.attributedText = nil
            label.font = .systemFont(ofSize: small ? 16 : (title.count > 1 ? 18 : 24))
            label.text = title
        }
    }
    private func paint() {
        backgroundColor = pressed ? (isSub ? Look.key : Look.sub) : (tint ?? (isSub ? Look.sub : Look.key))
        label.textColor = tint != nil && !pressed ? .white : .label
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 5.5).cgPath
    }
}

/// 読み上げ用。目で見えるキーと同じ場所に置く。
private final class KeyElement: UIAccessibilityElement {
    var action: (() -> Void)?
    override func accessibilityActivate() -> Bool { action?(); return true }
}

/// すべてのキーの指の動きを1か所で受ける。すき間を押しても一番近いキーが反応し、
/// 前の指を離す前に次のキーを押しても、押した順に入る。
final class KeyPad: UIView {
    private final class Press {
        let key: Key, start: CGPoint
        var dir = 0, timer: Timer?, held = false, last: CGFloat, count = 0
        init(_ k: Key, _ p: CGPoint) { key = k; start = p; last = p.x }
    }
    private(set) var keys: [Key] = []
    private var active: [(touch: UITouch, press: Press)] = []
    private var bubbles: [UILabel] = []
    private let flick: CGFloat = 13

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        // 透明だと、すき間のタッチが届かないことがある
        backgroundColor = UIColor(white: 0.5, alpha: 0.004)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setKeys(_ k: [Key]) {
        cancelAll()
        keys.forEach { $0.removeFromSuperview() }
        keys = k
        k.forEach(addSubview)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width / 5, h = bounds.height / 4
        for k in keys {
            k.frame = CGRect(x: CGFloat(k.col) * w, y: CGFloat(k.row) * h, width: w, height: h * CGFloat(k.span)).insetBy(dx: 3, dy: 3)
        }
        refreshAccessibility()
    }

    func refreshAccessibility() {
        accessibilityElements = keys.map { k in
            let e = KeyElement(accessibilityContainer: self)
            e.accessibilityLabel = k.accessibilityLabel ?? k.label.text
            e.accessibilityTraits = .keyboardKey
            e.accessibilityFrameInContainerSpace = k.frame
            e.action = { k.onRepeat?(0); k.onTap?(); k.onInput?(0) }
            return e
        }
    }

    private func nearest(_ p: CGPoint) -> Key? {
        func d(_ r: CGRect) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }
        return keys.min { d($0.frame) < d($1.frame) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            // 先に押していたキーを、ここで確定する
            while let a = active.first { active.removeFirst(); finish(a.press) }
            let p = t.location(in: self)
            guard let k = nearest(p) else { continue }
            let press = Press(k, p)
            active.append((t, press))
            k.pressed = true
            if let f = k.onRepeat {
                f(0)
                press.timer = timer(0.5) { [weak self, weak press] in press.map { self?.repeatKey($0) } }
            } else if !k.chars.isEmpty {
                press.timer = timer(0.45) { [weak self, weak press] in
                    guard let press else { return }
                    press.held = true; self?.showBubbles(press)
                }
            } else if k.onHold != nil || k.onDrag != nil {
                press.timer = timer(0.45) { [weak press] in
                    guard let press else { return }
                    press.held = true; press.key.onHold?()
                }
            }
        }
    }

    private func timer(_ s: TimeInterval, _ f: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: s, repeats: false) { _ in f() }
        RunLoop.main.add(t, forMode: .common)
        return t
    }
    private func repeatKey(_ p: Press) {
        p.count += 1
        p.key.onRepeat?(p.count)
        p.timer = timer(0.1) { [weak self, weak p] in p.map { self?.repeatKey($0) } }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard let press = active.first(where: { $0.touch === t })?.press else { continue }
            let p = t.location(in: self)
            if !press.key.chars.isEmpty {
                let x = p.x - press.start.x, y = p.y - press.start.y
                var d = hypot(x, y) < flick ? 0 : (abs(x) > abs(y) ? (x < 0 ? 1 : 3) : (y < 0 ? 2 : 4))
                if d >= press.key.chars.count { d = 0 }
                if d != press.dir { press.dir = d; showBubbles(press) }
            } else if press.held, let f = press.key.onDrag {
                let n = Int((p.x - press.last) / 9)
                if n != 0 { press.last += CGFloat(n) * 9; f(n) }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard let i = active.firstIndex(where: { $0.touch === t }) else { continue }
            finish(active.remove(at: i).press)
        }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard let i = active.firstIndex(where: { $0.touch === t }) else { continue }
            release(active.remove(at: i).press)
        }
    }
    func cancelAll() { active.forEach { release($0.press) }; active = [] }

    private func release(_ p: Press) {
        p.timer?.invalidate(); p.timer = nil
        p.key.pressed = false
        clearBubbles()
    }
    private func finish(_ p: Press) {
        release(p)
        if !p.key.chars.isEmpty { p.key.onInput?(p.dir) } else if !p.held { p.key.onTap?() }
    }

    // MARK: フリックの吹き出し

    private func clearBubbles() { bubbles.forEach { $0.removeFromSuperview() }; bubbles = [] }

    /// ふつうは選んだ字だけ、長押し中は5方向すべてを出す
    private func showBubbles(_ p: Press) {
        clearBubbles()
        let k = p.key, step = CGSize(width: bounds.width / 5, height: bounds.height / 4)
        for (i, c) in k.chars.enumerated() where i < 5 && (p.held || (i == p.dir && i > 0)) {
            let v = UILabel(frame: k.frame.offsetBy(dx: i == 1 ? -step.width : i == 3 ? step.width : 0,
                                                    dy: i == 2 ? -step.height : i == 4 ? step.height : 0))
            v.text = String(c)
            v.font = .systemFont(ofSize: 26)
            v.textAlignment = .center
            v.backgroundColor = i == p.dir ? Look.select : Look.key
            v.textColor = i == p.dir ? .white : .label
            v.layer.cornerRadius = 7
            v.clipsToBounds = true
            addSubview(v)
            bubbles.append(v)
        }
    }
}
