import Foundation

enum KaiserWindow {
    static func weight(_ position: Double, shape: Double) -> Double {
        let square = shape * shape * (1 - position * position)
        guard square >= 0 else { return 0 }
        var (term, sum) = (1.0, 1.0)
        for index in 1 ... 32 {
            term *= square / Double(4 * index * index)
            sum += term
        }
        return sum
    }
}


public final class Api {
    private var encoder: AACFrameEncoder
    public init(rate: Int, channels: Int, bitRate: Int) { encoder = AACFrameEncoder(rate: rate, channels: channels, bitRate: bitRate)! }
    public func encode(_ samples: [[Float]], _ sequence: Int) -> Data { encoder.encode(samples, sequence: AACWindowSequence(rawValue: sequence)!) }
    public static func spectrum(_ samples: [Float], _ sequence: Int) -> [Float] { var t = AACTransform(); return t.spectrum(of: samples, sequence: AACWindowSequence(rawValue: sequence)!, shapes: (.sine, .kaiser)) }
}
