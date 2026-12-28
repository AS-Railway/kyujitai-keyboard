import Foundation

struct Word { let s: String; let c: Int; let l: Int; let r: Int }
struct Candidate { let text: String; let used: Int }

/// 辞書はメモリに広げず、ファイルのまま二分探索する（キーボードは使えるメモリが少ないため）
final class Engine {
    private let dict: Data
    private let conn: [UInt8]
    private let n: Int
    private let bos: Int
    private var cache: [String: [Word]] = [:]
    private lazy var unknown: Int = get("ほん").first?.l ?? 0

    init(dictURL: URL, connURL: URL) throws {
        dict = try Data(contentsOf: dictURL, options: .alwaysMapped)
        let raw = [UInt8](try Data(contentsOf: connURL))
        n = Int(raw[0]) | Int(raw[1]) << 8
        bos = Int(raw[2]) | Int(raw[3]) << 8
        conn = Array(raw[4...])
    }

    private func link(_ a: Int, _ b: Int) -> Int { Int(conn[a * n + b]) * 64 }

    /// key 以上の最初の行の位置
    private func lowerBound(_ key: [UInt8], _ p: UnsafeBufferPointer<UInt8>) -> Int {
        var lo = 0, hi = p.count
        while lo < hi {
            let mid = (lo + hi) / 2
            var s = mid
            while s > lo && p[s - 1] != 10 { s -= 1 }
            var i = 0, less = false
            while true {
                let c = p[s + i]
                if c == 9 { less = i < key.count; break }
                if i >= key.count { break }
                if c != key[i] { less = c < key[i]; break }
                i += 1
            }
            if less {
                var e = mid
                while e < p.count && p[e] != 10 { e += 1 }
                lo = min(e + 1, p.count)
            } else { hi = s }
        }
        return lo
    }

    private func line(_ p: UnsafeBufferPointer<UInt8>, _ s: Int) -> (key: String, words: [Word], next: Int) {
        var e = s
        while e < p.count && p[e] != 10 { e += 1 }
        let parts = String(decoding: p[s..<e], as: UTF8.self).split(separator: "\t")
        let words = parts.dropFirst().compactMap { x -> Word? in
            let f = x.split(separator: ",")
            guard f.count >= 3, let c = Int(f[1]), let l = Int(f[2]) else { return nil }
            return Word(s: String(f[0]), c: c, l: l, r: f.count > 3 ? Int(f[3]) ?? l : l)
        }
        return (parts.first.map(String.init) ?? "", words, min(e + 1, p.count))
    }

    private func bytes<T>(_ f: (UnsafeBufferPointer<UInt8>) -> T) -> T {
        dict.withUnsafeBytes { f($0.bindMemory(to: UInt8.self)) }
    }

    func get(_ y: String) -> [Word] {
        if let w = cache[y] { return w }
        let w: [Word] = bytes { p in
            let s = lowerBound(Array(y.utf8), p)
            guard s < p.count else { return [] }
            let r = line(p, s)
            return r.key == y ? r.words : []
        }
        if cache.count > 1500 { cache.removeAll() }
        cache[y] = w
        return w
    }

    private func predict(_ y: String) -> [String] {
        let found: [(String, Int)] = bytes { p in
            var out: [(String, Int)] = [], s = lowerBound(Array(y.utf8), p)
            for _ in 0..<300 {
                guard s < p.count else { break }
                let r = line(p, s)
                guard r.key.hasPrefix(y) else { break }
                if r.key != y {
                    for w in r.words where w.s.count > 1 { out.append((w.s, w.c + (r.key.count - y.count) * 350)) }
                }
                s = r.next
            }
            return out
        }
        return found.sorted { $0.1 < $1.1 }.prefix(8).map { $0.0 }
    }

    private static func isKatakana(_ s: String) -> Bool {
        s.unicodeScalars.allSatisfy { (0x30A1...0x30F6).contains($0.value) || $0.value == 0x30FC }
    }

    func convert(_ y: String, _ k: Int = 4) -> [String] {
        typealias Path = (t: Int, s: String)
        let ch = Array(y), N = ch.count
        guard N > 0 else { return [] }
        var end = [[(r: Int, p: [Path])]](repeating: [], count: N + 1)
        end[0] = [(bos, [(0, "")])]
        for i in 0..<N {
            if end[i].isEmpty { continue }
            for L in 1...min(14, N - i) {
                let yy = String(ch[i..<(i + L)])
                var ws = get(yy)
                if L == 1 && ws.isEmpty { ws = [Word(s: yy, c: 9000, l: unknown, r: unknown)] }
                for w in ws {
                    let extra = w.s.count < 4 && Engine.isKatakana(w.s) ? 2500 : 0
                    var ps: [Path] = []
                    for nd in end[i] {
                        let c = link(nd.r, w.l) + w.c + extra
                        for q in nd.p { ps.append((q.t + c, q.s)) }
                    }
                    ps.sort { $0.t < $1.t }
                    var best: [Path] = []
                    for q in ps where !best.contains(where: { $0.s == q.s }) {
                        best.append(q)
                        if best.count == k { break }
                    }
                    end[i + L].append((w.r, best.map { ($0.t, $0.s + w.s) }))
                }
            }
            end[i + 1].sort { $0.p[0].t < $1.p[0].t }
            if end[i + 1].count > 40 { end[i + 1].removeLast(end[i + 1].count - 40) }
        }
        var all: [Path] = []
        for nd in end[N] { for q in nd.p { all.append((q.t + link(nd.r, bos), q.s)) } }
        all.sort { $0.t < $1.t }
        var out: [String] = []
        for q in all where !out.contains(q.s) { out.append(q.s); if out.count == k { break } }
        return out
    }

    func candidates(_ y: String) -> [Candidate] {
        guard !y.isEmpty else { return [] }
        var out: [Candidate] = [], seen = Set<String>()
        let ch = Array(y), N = ch.count
        func add(_ s: String, _ u: Int) { if seen.insert("\(u)\t\(s)").inserted { out.append(Candidate(text: s, used: u)) } }
        convert(y).forEach { add($0, N) }
        get(y).forEach { add($0.s, N) }
        if N >= 2 { predict(y).forEach { add($0, N) } }
        add(y, N)
        add(y.applyingTransform(.hiraganaToKatakana, reverse: false) ?? y, N)
        for L in stride(from: min(N - 1, 14), to: 0, by: -1) {
            let yy = String(ch[0..<L])
            for w in get(yy) where w.s != yy { add(w.s, L) }
        }
        return Array(out.prefix(100))
    }
}

/// 新字体 → 旧字体
struct Kyujitai: Decodable {
    let char: [String: String]
    let compat: [String: String]
    let word: [String: String]

    func map(_ s: String) -> String {
        let src = s.map(String.init)
        var out = src.map { c -> String in
            if let k = char[c] { return k }
            if let h = compat[c], let v = UInt32(h, radix: 16), let u = Unicode.Scalar(v) { return String(Character(u)) }
            return c
        }
        for (k, v) in word {
            let a = k.map(String.init), b = v.map(String.init)
            guard a.count == b.count, src.count >= a.count else { continue }
            for i in 0...(src.count - a.count) where Array(src[i..<(i + a.count)]) == a {
                out.replaceSubrange(i..<(i + a.count), with: b)
            }
        }
        return out.joined()
    }
}

/// 右から左の並びにする。英数字の列はそのままの順、括弧は左右を入れ替える。
func mirrored(_ s: String) -> String {
    let pairs = ["()", "（）", "「」", "『』", "【】", "[]", "〔〕", "{}", "〈〉", "《》", "<>"]
    var m: [Character: Character] = [:]
    for p in pairs { let a = Array(p); m[a[0]] = a[1]; m[a[1]] = a[0] }
    var units: [String] = [], inRun = false
    for c in s {
        let half = c.isASCII && !c.isWhitespace && m[c] == nil
        if half && inRun { units[units.count - 1].append(c) } else { units.append(String(m[c] ?? c)) }
        inRun = half
    }
    return units.reversed().joined()
}
