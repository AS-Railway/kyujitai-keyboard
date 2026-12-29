import Foundation
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let e = try Engine(dictURL: dir.appendingPathComponent("dict.txt"), connURL: dir.appendingPathComponent("connect.bin"))
let k = try JSONDecoder().decode(Kyujitai.self, from: Data(contentsOf: dir.appendingPathComponent("kyujitai.json")))
var bad = 0
func check(_ a: String, _ b: String) { print(a == b ? "OK " : "NG ", a, a == b ? "" : "期待: \(b)"); if a != b { bad += 1 } }
let t = Date()
check(k.map(e.candidates("とうきょうえきでべんとうをかう")[0].text), "東京驛で辨當を買う")
check(k.map(e.candidates("べんごし")[0].text), "辯護士")
check(k.map(e.candidates("きょうはいいてんきですね")[0].text), "今日はいい天氣ですね")
check(k.map(e.candidates("てつどう")[0].text), "鐵道")
check(mirrored("東京驛"), "驛京東")
check(mirrored("「はい」ABC社"), "社ABC「いは」")
check(String(e.candidates("ぁゔ、").isEmpty), "false")
check(String(e.candidates("ん").isEmpty), "false")
check(e.candidates("ABc1")[0].text, "ABc1")
// 1字ずつ打っても、消しても、一度に変換したときと同じ結果になるか
let long = "とうきょうえきでべんとうをかう"
let fresh = try Engine(dictURL: dir.appendingPathComponent("dict.txt"), connURL: dir.appendingPathComponent("connect.bin"))
var step = "", worst = 0.0
for c in long {
    step.append(c)
    let a = Date(); let r = e.candidates(step).map { k.map($0.text) }; worst = max(worst, Date().timeIntervalSince(a))
    if step.count % 5 == 0 { let f = try Engine(dictURL: dir.appendingPathComponent("dict.txt"), connURL: dir.appendingPathComponent("connect.bin")); check(r.joined(separator: "/"), f.candidates(step).map { k.map($0.text) }.joined(separator: "/")) }
}
_ = fresh.candidates(long + "ために"); check(fresh.convert(long).joined(), e.convert(long).joined())
_ = fresh.convert("か"); check(fresh.convert("かう").joined(), e.convert("かう").joined())
print("1字ごとの最大時間", worst)
print("時間", Date().timeIntervalSince(t))
exit(bad == 0 ? 0 : 1)
