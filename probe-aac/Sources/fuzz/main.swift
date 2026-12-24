import Foundation
import Old
import New
func med(_ x: [Double]) -> Double { x.sorted()[x.count / 2] }
struct Random { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }; mutating func unit() -> Float { Float(next() >> 40) / 16_777_216 }; mutating func below(_ n: Int) -> Int { Int(next() >> 33) % n } }
func music(_ count: Int) -> [[Float]] {
    var r = Random(s: 99); let notes = [220.0, 277.2, 329.6, 440, 554.4, 659.3, 880, 110]
    return (0..<2).map { c in (0..<count).map { i in let t = Double(i) / 44100, beat = t.truncatingRemainder(dividingBy: 0.5); var v = 0.0
        for (k, n) in notes.enumerated() where (Int(t * 2) + k) % 3 != 0 { for h in 1...6 { v += 0.05 / Double(h) * sin(2 * .pi * n * Double(h) * t + Double(c * k)) * exp(-2 * beat) } }
        return Float((v + 0.15 * Double(r.unit() - 0.5) * exp(-30 * beat)) * 32768) } }
}
func frames(_ s: [[Float]], _ channels: Int) -> [([[Float]], Int)] {
    var out: [([[Float]], Int)] = []; var last = 0, start = 0
    while start + 2048 <= s[0].count { let k = out.count % 23; let q = k == 11 ? 1 : k == 12 || k == 13 ? 2 : k == 14 ? 3 : 0; last = q; out.append(((0..<channels).map { Array(s[$0][start..<start + 2048]) }, q)); start += 1024 }
    _ = last; return out
}

func one(_ f: () -> Void) -> Double { let d = ContinuousClock().measure(f); return Double(d.components.seconds) * 1e3 + Double(d.components.attoseconds) / 1e15 }
for (channels, rate) in [(1, 64000), (2, 128000)] {
    let f = frames(music(44100 * 5), channels); var a: [Double] = [], b = a, x: [Data] = [], y = x
    for i in 0..<21 { let o = { let e = Old.Api(rate: 44100, channels: channels, bitRate: rate); x = f.map { e.encode($0.0, $0.1) } }, w = { let e = New.Api(rate: 44100, channels: channels, bitRate: rate); y = f.map { e.encode($0.0, $0.1) } }
        if i % 2 == 0 { a.append(one(o)); b.append(one(w)) } else { b.append(one(w)); a.append(one(o)) } }
    let n = Double(f.count); print("RESULT \(channels) channels ms per frame \(med(a) / n) -> \(med(b) / n) same \(x == y)")
}
let args = ["", "fuzz", "60"]
if args.count > 2, args[1] == "fuzz" {
    var r = Random(s: UInt64(Date().timeIntervalSince1970 * 1e6) | 1), n = 0, bad = 0, enc = 0; let end = Date().addingTimeInterval(Double(args[2])!), rates = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000]
    while Date() < end { let rate = rates[r.below(rates.count)], ch = 1 + r.below(2), br = [8000, 24000, 48000, 64000, 128000, 192000, 320000, 1_000_000][r.below(8)]
        let o = Old.Api(rate: rate, channels: ch, bitRate: br), w = New.Api(rate: rate, channels: ch, bitRate: br); enc += 1
        for _ in 0..<12 { let kind = r.below(7), amp = powf(10, r.unit() * 6 - 0.5), f0 = r.unit() * 0.5, same = r.below(3) == 0
            var s = (0..<ch).map { _ in (0..<2048).map { i -> Float in switch kind { case 0: return 0; case 1: return amp * (r.unit() - 0.5); case 2: return amp * sinf(f0 * Float(i)); case 3: return i == 1000 ? amp : 0; case 4: return amp * sinf(f0 * Float(i)) + amp * 0.01 * (r.unit() - 0.5); case 5: return i > 1200 ? amp * (r.unit() - 0.5) : 0; default: return amp * (sinf(f0 * Float(i)) + sinf(f0 * 1.7 * Float(i)) * 0.3) } } }
            if same, ch == 2 { s[1] = s[0] }
            let q = r.below(4); n += 1; if o.encode(s, q) != w.encode(s, q) { bad += 1 } } }
    print("RESULT random encoders \(enc) frames \(n) different \(bad)") }
