import Foundation

public struct PlatformPCMFormat: Equatable {
    public let sampleRate: Int
    public let channels: Int

    public init(sampleRate: Int, channels: Int) {
        self.sampleRate = sampleRate
        self.channels = channels
    }

    public var bytesPerFrame: Int { channels * MemoryLayout<Int16>.size }
}

public protocol PlatformPCMSource: AnyObject {
    func render(into bytes: inout [UInt8], count: Int) -> Int
}

