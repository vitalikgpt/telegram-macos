import Foundation
import New
import Old

struct Random { var s: UInt64; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; var x = s; x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; return x ^ (x >> 33) }; mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) } }
final class Tape: Old.PlatformPCMSource, New.PlatformPCMSource {
    let bytes: [UInt8]; var at = 0
    init(_ bytes: [UInt8]) { self.bytes = bytes }
    func render(into out: inout [UInt8], count: Int) -> Int {
        let n = min(count, bytes.count - at)
        for i in 0 ..< n { out[i] = bytes[at + i] }
        for i in n ..< count { out[i] = 0 }
        at += n; return n
    }
}
func sound(_ kind: Int, rate: Int, channels: Int, frames: Int, _ r: inout Random) -> [UInt8] {
    var b: [UInt8] = []; b.reserveCapacity(frames * channels * 2); var phase = 0.0, walk = 0
    for f in 0 ..< frames { for c in 0 ..< channels {
        let t = Double(f) / Double(rate); var v = 0
        switch kind {
        case 0:
            if c == 0 { phase += (120 + 30 * sin(t * 5)) / Double(rate) }
            var x = 0.0; for h in 1 ... 12 { x += sin(phase * 2 * .pi * Double(h) + Double(c)) / Double(h) }
            v = Int(x * 6000 * max(0, sin(t * 9))) + r.below(200) - 100
        case 1: v = r.below(65536) - 32768
        case 2: v = 0
        case 3: v = (f / 37) % 2 == 0 ? 32767 : -32768
        case 4: walk = max(-32768, min(32767, walk + r.below(401) - 200)); v = walk
        case 5: v = r.below(3) - 1
        default: v = r.below(500) == 0 ? r.below(65536) - 32768 : 0
        }
        let u = UInt16(bitPattern: Int16(clamping: v)); b.append(UInt8(truncatingIfNeeded: u)); b.append(UInt8(truncatingIfNeeded: u >> 8))
    } }
    return b
}
func old(_ s: [UInt8], _ rate: Int, _ ch: Int, _ calls: [(Int, Double)]) -> [UInt8] {
    let p = Old.WindowsPCMProcessor(format: .init(sampleRate: rate, channels: ch)), t = Tape(s); var all: [UInt8] = []
    for (n, speed) in calls { var o = [UInt8](repeating: 0, count: n); p.render(into: &o, count: n, speed: speed, gain: 1, source: t); all += o }
    return all
}
func new(_ s: [UInt8], _ rate: Int, _ ch: Int, _ calls: [(Int, Double)]) -> [UInt8] {
    let p = New.WindowsPCMProcessor(format: .init(sampleRate: rate, channels: ch)), t = Tape(s); var all: [UInt8] = []
    for (n, speed) in calls { var o = [UInt8](repeating: 0, count: n); p.render(into: &o, count: n, speed: speed, gain: 1, source: t); all += o }
    return all
}
func one(_ f: () -> Void) -> Double { let d = ContinuousClock().measure(f); return Double(d.components.seconds) * 1e3 + Double(d.components.attoseconds) / 1e15 }
func med(_ x: [Double]) -> Double { x.sorted()[x.count / 2] }
var r = Random(s: 11)
let mode = CommandLine.arguments.dropFirst().first ?? ""
if mode == "old" || mode == "new" {
    let s = sound(0, rate: 48000, channels: 1, frames: 48000 * 4, &r), calls = [(Int, Double)](repeating: (1920, 1.5), count: 100)
    _ = mode == "old" ? old(s, 48000, 1, calls) : new(s, 48000, 1, calls); exit(0)
}
for (rate, ch, speed) in [(48000, 1, 1.5), (48000, 1, 2.0), (48000, 2, 1.5), (48000, 2, 2.0), (48000, 2, 0.5), (44100, 2, 1.5), (48000, 2, 1.0)] {
    let s = sound(0, rate: rate, channels: ch, frames: rate * 24, &r), chunk = rate / 50 * ch * 2, calls = [(Int, Double)](repeating: (chunk, speed), count: 500)
    var a: [Double] = [], b = a, same = true
    for i in 0 ..< 11 { var x: [UInt8] = [], y = x; let o = { x = old(s, rate, ch, calls) }, w = { y = new(s, rate, ch, calls) }; if i % 2 == 0 { a.append(one(o)); b.append(one(w)) } else { b.append(one(w)); a.append(one(o)) }; same = same && x == y }
    print("RESULT ten seconds \(rate) Hz \(ch) ch speed \(speed): \(med(a)) -> \(med(b)) ms same \(same)")
}
let end = Date().addingTimeInterval(Double(ProcessInfo.processInfo.environment["FUZZ"] ?? "") ?? 120)
var runs = 0, bytes = 0, different = 0
while Date() < end {
    let rate = [8000, 11025, 16000, 22050, 24000, 32000, 44100, 48000, 96000][r.below(9)], ch = 1 + r.below(3)
    let s = sound(r.below(7), rate: rate, channels: ch, frames: r.below(rate) + 1, &r)
    var speed = 0.25 + Double(r.below(3750)) / 1000
    var calls: [(Int, Double)] = []
    for _ in 0 ..< 2 + r.below(30) { if r.below(6) == 0 { speed = r.below(3) == 0 ? 1 : 0.25 + Double(r.below(3750)) / 1000 }; calls.append((r.below(rate / 20 * ch * 2) + 1, speed)) }
    let x = old(s, rate, ch, calls), y = new(s, rate, ch, calls)
    runs += 1; bytes += x.count; if x != y { different += 1 }
}
print("RESULT random sounds \(runs) bytes \(bytes) different \(different)")
