import Foundation

struct WebPPlanes {
    let width: Int
    let height: Int
    let chromaWidth: Int
    private(set) var luma: [UInt8]
    private(set) var blue: [UInt8]
    private(set) var red: [UInt8]
    private(set) var alpha: [UInt8]?

    private static let linear: [UInt32] = (0 ... 255).map { UInt32(pow(Double($0) / 255, 0.8) * 4095 + 0.5) }
    private static let gamma: [UInt32] = (0 ... 32).map { UInt32(255 * pow(128 / 4095 * Double($0), 1 / 0.8) + 0.5) }

    init(width: Int, height: Int, straightRGBA pixels: [UInt8]) {
        (self.width, self.height, chromaWidth) = (width, height, (width + 1) / 2)
        let chromaCount = chromaWidth * ((height + 1) / 2)
        luma = [UInt8](repeating: 0, count: width * height)
        blue = [UInt8](repeating: 0, count: chromaCount)
        red = blue
        var opacity = [UInt8](repeating: 255, count: width * height), least: UInt8 = 255
        Self.split(pixels, &luma, &opacity, &least)
        let isTransparent = least != 255
        averageColors(pixels)
        if isTransparent {
            alpha = opacity
            flattenTransparentAreas(opacity)
        }
    }

    private static func split(_ pixels: [UInt8], _ luma: inout [UInt8], _ opacity: inout [UInt8], _ least: inout UInt8) {
        let count = luma.count
        precondition(pixels.count == count * 4 && opacity.count == count)
        for index in 0 ..< count {
            let r = Int32(pixels[index &* 4]), g = Int32(pixels[index &* 4 &+ 1]), b = Int32(pixels[index &* 4 &+ 2]), alpha = pixels[index &* 4 &+ 3]
            let bright: Int32 = 16839 &* r &+ 33059 &* g &+ 6420 &* b
            luma[index] = UInt8(truncatingIfNeeded: (bright &+ 1_081_344) &>> 16)
            opacity[index] = alpha
            least = min(least, alpha)
        }
    }

    private mutating func averageColors(_ pixels: [UInt8]) {
        let linear = Self.linear, gamma = Self.gamma
        func encoded(_ value: UInt32) -> Int {
            let position = Int(value >> 9), rest = value & 511
            return Int((gamma[position + 1] * rest + gamma[position] * (512 - rest) + 64) >> 7)
        }
        for y in 0 ..< (height + 1) / 2 {
            let top = y * 2 * width, bottom = min(y * 2 + 1, height - 1) * width
            for x in 0 ..< chromaWidth {
                let left = x * 2, right = min(left + 1, width - 1)
                let corners = ((top + left) * 4, (top + right) * 4, (bottom + left) * 4, (bottom + right) * 4)
                let weights = (UInt32(pixels[corners.0 + 3]), UInt32(pixels[corners.1 + 3]), UInt32(pixels[corners.2 + 3]), UInt32(pixels[corners.3 + 3]))
                let weight = weights.0 + weights.1 + weights.2 + weights.3
                func average(_ channel: Int) -> Int {
                    let values = (linear[Int(pixels[corners.0 + channel])], linear[Int(pixels[corners.1 + channel])],
                                  linear[Int(pixels[corners.2 + channel])], linear[Int(pixels[corners.3 + channel])])
                    guard weight > 0, weight < 4 * 255 else { return encoded(values.0 + values.1 + values.2 + values.3) }
                    let sum = weights.0 * values.0 + weights.1 * values.1 + weights.2 * values.2 + weights.3 * values.3
                    return encoded((sum * (1 << 19 / weight)) >> 17)
                }
                func chroma(_ value: Int) -> UInt8 { UInt8(max(0, min(255, (value + 1 << 17 + 128 << 18) >> 18))) }
                let (r, g, b) = (average(0), average(1), average(2)), index = y * chromaWidth + x
                blue[index] = chroma(-9719 * r - 19081 * g + 28800 * b)
                red[index] = chroma(28800 * r - 24116 * g - 4684 * b)
            }
        }
    }

    private mutating func flattenTransparentAreas(_ alpha: [UInt8]) {
        for top in stride(from: 0, to: height, by: 8) {
            var fill: (luma: UInt8, blue: UInt8, red: UInt8)?
            for left in stride(from: 0, to: width, by: 8) {
                let rows = top ..< min(top + 8, height), columns = left ..< min(left + 8, width)
                let isWhole = rows.count == 8 && columns.count == 8
                guard smoothen(rows, columns, alpha), isWhole else {
                    if isWhole { fill = nil }
                    continue
                }
                let color = fill ?? (luma[top * width + left], blue[top / 2 * chromaWidth + left / 2], red[top / 2 * chromaWidth + left / 2])
                fill = color
                for y in rows { for x in columns { luma[y * width + x] = color.luma } }
                for y in top / 2 ..< top / 2 + 4 {
                    for x in left / 2 ..< left / 2 + 4 { (blue[y * chromaWidth + x], red[y * chromaWidth + x]) = (color.blue, color.red) }
                }
            }
        }
    }

    private mutating func smoothen(_ rows: Range<Int>, _ columns: Range<Int>, _ alpha: [UInt8]) -> Bool {
        var sum = 0, count = 0
        for y in rows {
            for index in y * width + columns.lowerBound ..< y * width + columns.upperBound where alpha[index] != 0 {
                sum += Int(luma[index])
                count += 1
            }
        }
        guard count > 0 else { return true }
        guard count < rows.count * columns.count else { return false }
        for y in rows {
            for index in y * width + columns.lowerBound ..< y * width + columns.upperBound where alpha[index] == 0 { luma[index] = UInt8(sum / count) }
        }
        return false
    }
}
