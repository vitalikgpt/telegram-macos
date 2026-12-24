import Foundation
import Old
import New
struct Random { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }; mutating func below(_ n: Int) -> Int { Int(next() >> 33) % n } }
func one(_ f: () -> Void) -> Double { let d = ContinuousClock().measure(f); return Double(d.components.seconds) * 1e3 + Double(d.components.attoseconds) / 1e15 }
func med(_ x: [Double]) -> Double { x.sorted()[x.count / 2] }
func sticker(_ kind: Int) -> [UInt8] {
    var p = [UInt8](repeating: 0, count: 512 * 512 * 4)
    for y in 0 ..< 512 { for x in 0 ..< 512 {
        let dx = Double(x) - 256, dy = Double(y) - 256, angle = atan2(dy, dx), radius = 200 + 35 * sin(angle * Double(3 + kind * 2)), edge = radius - (dx * dx + dy * dy).squareRoot(), i = (y * 512 + x) * 4
        p[i] = UInt8(128 + 100 * sin(Double(x) / 40)); p[i + 1] = UInt8(128 + 90 * cos(Double(y) / 55)); p[i + 2] = (x / 64 + y / 64) % 2 == 0 ? 220 : 90
        p[i + 3] = kind == 0 ? 255 : UInt8(max(0, min(255, edge * 128)))
    } }
    return p
}
if CommandLine.arguments.contains("once") { let p = sticker(1); for _ in 0 ..< 3 { _ = New.Api.whole(512, 512, p, 80) }; exit(0) }
for (name, kind) in [("opaque", 0), ("sticker 1", 1), ("sticker 2", 2)] {
    let p = sticker(kind); var a: [Double] = [], b = a, x: [UInt8] = [], y = x
    for i in 0 ..< 15 { let o = { x = Old.Api.whole(512, 512, p, 80) }, w = { y = New.Api.whole(512, 512, p, 80) }; if i % 2 == 0 { a.append(one(o)); b.append(one(w)) } else { b.append(one(w)); a.append(one(o)) } }
    print("RESULT \(name) ms \(med(a)) -> \(med(b)) bytes \(x.count) same \(x == y)")
}
do {
    let p = sticker(1)
    func part(_ n: String, _ o: () -> [UInt8], _ w: () -> [UInt8]) { var a: [Double] = [], b = a, x: [UInt8] = [], y = x; for _ in 0 ..< 15 { a.append(one { x = o() }); b.append(one { y = w() }) }; print("RESULT part \(n) \(med(a)) -> \(med(b)) same \(x == y)") }
    part("vp8+planes", { Old.Api.vp8(512, 512, p, 80) }, { New.Api.vp8(512, 512, p, 80) })
    part("alpha+planes", { Old.Api.alpha(512, 512, p) }, { New.Api.alpha(512, 512, p) })
    part("planes", { [UInt8(Old.Api.planes(512, 512, p))] }, { [UInt8(New.Api.planes(512, 512, p))] })
}
let args = ["fuzz", ProcessInfo.processInfo.environment["FUZZ"] ?? "90"]
if args.contains("fuzz") { var r = Random(s: UInt64(Date().timeIntervalSince1970 * 1e6) | 1), n = 0, bad = 0, area = 0; let end = Date().addingTimeInterval(Double(args.last!)!)
  while Date() < end { let w = 1 + r.below(90), h = 1 + r.below(90), k = r.below(6), base = r.below(256), amp = 1 + r.below(255), clear = r.below(3); var p = [UInt8](repeating: 255, count: w * h * 4)
    for y in 0..<h { for x in 0..<w { let i = (y * w + x) * 4; for c in 0..<3 { let v: Int; switch k { case 0: v = r.below(256); case 1: v = base; case 2: v = x * amp / w + y * c * 2; case 3: v = (x / 7 + y / 5) % 2 * amp; case 4: v = base + r.below(amp); default: v = (x * x + y * y) / (1 + amp) }; p[i + c] = UInt8(truncatingIfNeeded: v) }
      if clear == 1 { p[i + 3] = (x - w / 2) * (x - w / 2) + (y - h / 2) * (y - h / 2) < w * h / 6 ? 255 : 0 } else if clear == 2 { p[i + 3] = k < 3 ? UInt8(r.below(256)) : r.below(60) == 0 || i < 4 ? UInt8(r.below(20) * 13) : p[i - 1] } } }
    let q = Float([0, 1, 10, 30, 50, 75, 80, 90, 95, 98, 99, 100][r.below(12)]); n += 1; area += w * h; if Old.Api.vp8(w, h, p, q) != New.Api.vp8(w, h, p, q) || Old.Api.alpha(w, h, p) != New.Api.alpha(w, h, p) { bad += 1 } }
  print("RESULT random pictures \(n) pixels \(area) different \(bad)") }
