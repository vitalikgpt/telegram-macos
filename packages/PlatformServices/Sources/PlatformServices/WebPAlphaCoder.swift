import Foundation

struct WebPAlphaCoder {
    private enum Token {
        case literal(UInt8)
        case copy(length: Int, distance: Int)
    }

    private struct BitWriter {
        private(set) var bytes = [UInt8]()
        private var pending: UInt64 = 0
        private var count = 0

        mutating func put(_ value: Int, _ bits: Int) {
            pending |= UInt64(value) << UInt64(count)
            count += bits
            while count >= 8 {
                bytes.append(UInt8(truncatingIfNeeded: pending))
                pending >>= 8
                count -= 8
            }
        }

        mutating func finish() -> [UInt8] {
            if count > 0 { bytes.append(UInt8(truncatingIfNeeded: pending)) }
            return bytes
        }
    }

    private struct Code {
        private(set) var lengths: [UInt8]
        private var codes: [Int]

        init(_ frequencies: [Int], limit: Int = 15) {
            codes = [Int](repeating: 0, count: frequencies.count)
            lengths = [UInt8](repeating: 0, count: frequencies.count)
            guard frequencies.lazy.filter({ $0 > 0 }).count > 1 else { return }
            lengths = PlatformDeflate.codeLengths(frequencies, limit: limit)
            var next = 0
            for length in 1 ... limit {
                for symbol in lengths.indices where Int(lengths[symbol]) == length {
                    codes[symbol] = (0 ..< length).reduce(0) { $0 << 1 | next >> $1 & 1 }
                    next += 1
                }
                next <<= 1
            }
        }

        @inline(__always) func write(_ symbol: Int, to writer: inout BitWriter) {
            writer.put(codes[symbol], Int(lengths[symbol]))
        }
    }

    private static let longest = 4096
    private static let searches = 8
    private static let farthest = 1 << 20 - 120
    private static let nearbyCodes: [UInt8] = {
        var codes = [UInt8](repeating: 0, count: 128)
        for (index, place) in WebPTables.nearbyDistances.enumerated() { codes[Int(place)] = UInt8(index + 1) }
        return codes
    }()

    static func encode(_ alpha: [UInt8], width: Int, height: Int) -> [UInt8] {
        let filter = palette(alpha).count > 16 ? bestFilter(alpha, width: width, height: height) : 0
        let encoded = (filter > 0 ? [0, filter] : [0]).map { filter -> [UInt8] in
            let filtered = apply(filter, to: alpha, width: width)
            let stream = stream(filtered, width: width)
            let isSmaller = stream.count < filtered.count
            return [UInt8(filter << 2 | (isSmaller ? 1 : 0))] + (isSmaller ? stream : filtered)
        }
        return encoded.min { $0.count < $1.count } ?? [0] + alpha
    }

    private static func palette(_ values: [UInt8]) -> [UInt8] {
        var used = [Bool](repeating: false, count: 256)
        for value in values { used[Int(value)] = true }
        return used.indices.filter { used[$0] }.map(UInt8.init)
    }

    private static func apply(_ filter: Int, to alpha: [UInt8], width: Int) -> [UInt8] {
        guard filter > 0 else { return alpha }
        var filtered = alpha
        for start in stride(from: 0, to: alpha.count, by: width) {
            if start > 0 { filtered[start] = alpha[start] &- alpha[start - width] }
            for index in start + 1 ..< start + width {
                let value = alpha[index], left = alpha[index - 1]
                switch filter {
                case _ where start == 0, 1: filtered[index] = value &- left
                case 2: filtered[index] = value &- alpha[index - width]
                default: filtered[index] = value &- UInt8(gradient(Int(left), Int(alpha[index - width]), Int(alpha[index - width - 1])))
                }
            }
        }
        return filtered
    }

    @inline(__always) private static func gradient(_ left: Int, _ above: Int, _ corner: Int) -> Int { max(0, min(255, left + above - corner)) }

    private static func bestFilter(_ alpha: [UInt8], width: Int, height: Int) -> Int {
        var used = [SIMD16<UInt8>](repeating: .zero, count: 4)
        for y in stride(from: 2, to: height - 1, by: 2) {
            var mean = Int(alpha[y * width])
            for index in stride(from: y * width + 2, to: (y + 1) * width - 1, by: 2) {
                let value = Int(alpha[index]), left = Int(alpha[index - 1]), above = Int(alpha[index - width]), corner = Int(alpha[index - width - 1])
                used[0][abs(value - mean) >> 4] = 1
                used[1][abs(value - left) >> 4] = 1
                used[2][abs(value - above) >> 4] = 1
                used[3][abs(value - gradient(left, above, corner)) >> 4] = 1
                mean = (3 * mean + value + 2) >> 2
            }
        }
        let scores = used.map { bins in bins.indices.reduce(0) { $0 + (bins[$1] > 0 ? $1 : 0) } }
        return scores.indices.min { scores[$0] < scores[$1] } ?? 0
    }

    private static func stream(_ values: [UInt8], width: Int) -> [UInt8] {
        var writer = BitWriter()
        let palette = palette(values)
        if palette.count <= 16 {
            writer.put(1 | 3 << 1, 3)
            writer.put(palette.count - 1, 8)
            let steps = palette.indices.map { $0 == 0 ? palette[0] : palette[$0] &- palette[$0 - 1] }
            write(steps.map { Token.literal($0) }, width: palette.count, isWhole: false, to: &writer)
            let bits = palette.count > 4 ? 4 : palette.count > 2 ? 2 : 1, perByte = 8 / bits, packedWidth = (width + perByte - 1) / perByte
            var places = [UInt8](repeating: 0, count: 256), packed = [UInt8](repeating: 0, count: packedWidth * (values.count / width))
            for (index, value) in palette.enumerated() { places[Int(value)] = UInt8(index) }
            for y in 0 ..< values.count / width {
                for x in 0 ..< width { packed[y * packedWidth + x / perByte] |= places[Int(values[y * width + x])] &<< UInt8(x % perByte * bits) }
            }
            writer.put(0, 1)
            write(tokens(packed, width: packedWidth), width: packedWidth, isWhole: true, to: &writer)
        } else {
            writer.put(0, 1)
            write(tokens(values, width: width), width: width, isWhole: true, to: &writer)
        }
        return writer.finish()
    }

    private static func tokens(_ values: [UInt8], width: Int) -> [Token] {
        let matches = Matches(values, width: width)
        return cheapestTokens(values, width: width, matches, Prices(matches.greedyTokens(values), width: width))
    }

    private struct Lengths {
        var left: UInt16 = 0
        var above: UInt16 = 0
        var corner: UInt16 = 0
        var right: UInt16 = 0
        var far: UInt16 = 0

        @inline(__always) var nearest: UInt16 { max(max(left, above), max(corner, right)) }
    }

    private struct Matches {
        let distances: [Int]
        private(set) var lengths: [Lengths]
        private(set) var far: [Int32]

        init(_ values: [UInt8], width: Int) {
            let count = values.count, distances = [1, width, width + 1, max(1, width - 1)]
            self.distances = distances
            (lengths, far) = ([Lengths](repeating: Lengths(), count: count), [Int32](repeating: 0, count: count))
            let words = Self.words(values), first = distances.indices.map { distances.firstIndex(of: distances[$0]) == $0 ? distances[$0] : count }
            let (left, above, corner, right) = (first[0], first[1], first[2], first[3])
            var runs = Lengths(), index = count
            while index > 0 {
                index -= 1
                let value = values[index]
                @inline(__always) func extend(_ run: UInt16, _ distance: Int) -> UInt16 {
                    index >= distance && values[index - distance] == value ? min(UInt16(longest), run &+ 1) : 0
                }
                runs = Lengths(left: extend(runs.left, left), above: extend(runs.above, above), corner: extend(runs.corner, corner), right: extend(runs.right, right))
                lengths[index] = runs
            }
            var heads = [Int32](repeating: -1, count: 1 << 14), previous = [Int32](repeating: -1, count: count)
            for index in 0 ..< max(0, count - 3) {
                let word = UInt32(truncatingIfNeeded: words[index]), slot = Int((word &* 0x9E37_79B1) >> 18), limit = min(256, count - index)
                var candidate = Int(heads[slot]), steps = 0
                var best = max(3, Int(lengths[index].nearest))
                (previous[index], heads[slot]) = (heads[slot], Int32(index))
                if index >= searches, lengths[index].left > 3, lengths[index - searches + 1].left >= searches { continue }
                while candidate >= 0, index - candidate <= farthest, steps < searches, best < limit {
                    let ends = words[candidate + best - 3] ^ words[index + best - 3]
                    if UInt32(truncatingIfNeeded: ends) == 0, UInt32(truncatingIfNeeded: words[candidate]) == word {
                        let length = Self.length(words, candidate, index, limit: limit)
                        if length > best {
                            best = length
                            lengths[index].far = UInt16(length)
                            far[index] = Int32(index - candidate)
                        }
                    }
                    candidate = Int(previous[candidate])
                    steps += 1
                }
            }
        }

        private static func words(_ values: [UInt8]) -> [UInt64] {
            var words = [UInt64](repeating: 0, count: values.count), word: UInt64 = 0, index = values.count
            while index > 0 {
                index -= 1
                word = word << 8 | UInt64(values[index])
                words[index] = word
            }
            return words
        }

        @inline(__always) private static func length(_ words: [UInt64], _ first: Int, _ second: Int, limit: Int) -> Int {
            var length = 0
            while length < limit {
                let difference = words[first + length] ^ words[second + length]
                guard difference == 0 else { return min(limit, length + difference.trailingZeroBitCount / 8) }
                length += 8
            }
            return limit
        }

        func distance(_ place: Int, at index: Int) -> Int { place < 4 ? distances[place] : Int(far[index]) }

        func greedyTokens(_ values: [UInt8]) -> [Token] {
            var tokens = [Token](), index = 0
            while index < values.count {
                let found = lengths[index]
                var best = (length: 2, place: 0)
                for (place, length) in [found.left, found.above, found.corner, found.right, found.far].enumerated() where Int(length) > best.length { best = (Int(length), place) }
                let isCopy = best.length > 2
                tokens.append(isCopy ? .copy(length: best.length, distance: distance(best.place, at: index)) : .literal(values[index]))
                index += isCopy ? best.length : 1
            }
            return tokens
        }
    }

    private struct Prices {
        let literals: [Float]
        let lengths: [(length: Int, price: Float)]
        private let distances: [Float]

        init(_ tokens: [Token], width: Int) {
            let (literals, distances) = frequencies(tokens, width: width)
            func prices(_ frequencies: [Int]) -> [Float] {
                let total = log2(Float(max(1, frequencies.reduce(0, +))))
                return frequencies.map { $0 > 0 ? total - log2(Float($0)) : total + 2 }
            }
            let prices = (prices(literals), prices(distances))
            (self.literals, self.distances) = prices
            lengths = (0 ..< 24).map { code in
                let bits = max(0, (code - 2) / 2)
                return (code < 4 ? code + 1 : (3 + code % 2) << bits, prices.0[256 + code] + Float(bits))
            }
        }

        func price(length: Int) -> Float {
            let (code, bits, _) = prefix(length)
            return literals[256 + code] + Float(bits)
        }

        func price(distance: Int, width: Int) -> Float {
            let (code, bits, _) = prefix(distanceCode(distance, width: width))
            return distances[code] + Float(bits)
        }
    }

    private struct Node {
        var total: Float
        var step: Int32
        var place: Int32
    }

    @inline(__always)
    private static func reach(_ nodes: inout [Node], _ index: Int, _ found: UInt16, after last: UInt16, _ place: Int32, _ start: Float, _ wholePrices: [Float], _ partPrices: [(length: Int, price: Float)]) {
        guard found > 1 else { return }
        let length = Int(found), whole = start + wholePrices[length]
        if whole < nodes[index + length].total { nodes[index + length] = Node(total: whole, step: Int32(length), place: place) }
        if last < found { reachParts(&nodes, index, length, place, start, partPrices) }
    }

    @inline(never)
    private static func reachParts(_ nodes: inout [Node], _ index: Int, _ length: Int, _ place: Int32, _ start: Float, _ prices: [(length: Int, price: Float)]) {
        for (part, price) in prices {
            guard part < length else { return }
            if start + price < nodes[index + part].total { nodes[index + part] = Node(total: start + price, step: Int32(part), place: place) }
        }
    }

    private static func cheapestTokens(_ values: [UInt8], width: Int, _ matches: Matches, _ prices: Prices) -> [Token] {
        let count = values.count, nearbyPrices = matches.distances.map { prices.price(distance: $0, width: width) }
        let nearby = (nearbyPrices[0], nearbyPrices[1], nearbyPrices[2], nearbyPrices[3]), partPrices = Array(prices.lengths.dropFirst())
        let wholePrices = [0] + (1 ... longest).map { prices.price(length: $0) }
        var nodes = [Node](repeating: Node(total: .infinity, step: 1, place: -1), count: count + 1), last = Lengths()
        var far = (distance: Int32(0), price: Float(0))
        nodes[0].total = 0
        for index in 0 ..< count {
            let total = nodes[index].total, literal = total + prices.literals[Int(values[index])], found = matches.lengths[index]
            if literal < nodes[index + 1].total { nodes[index + 1] = Node(total: literal, step: 1, place: -1) }
            reach(&nodes, index, found.left, after: last.left, 0, total + nearby.0, wholePrices, partPrices)
            reach(&nodes, index, found.above, after: last.above, 1, total + nearby.1, wholePrices, partPrices)
            reach(&nodes, index, found.corner, after: last.corner, 2, total + nearby.2, wholePrices, partPrices)
            reach(&nodes, index, found.right, after: last.right, 3, total + nearby.3, wholePrices, partPrices)
            if found.far > 1 {
                if far.distance != matches.far[index] { far = (matches.far[index], prices.price(distance: Int(matches.far[index]), width: width)) }
                reach(&nodes, index, found.far, after: last.far, 4, total + far.price, wholePrices, partPrices)
            }
            last = found
        }
        var tokens = [Token](), index = count
        while index > 0 {
            let length = Int(nodes[index].step), place = Int(nodes[index].place)
            index -= length
            tokens.append(place < 0 ? .literal(values[index]) : .copy(length: length, distance: matches.distance(place, at: index)))
        }
        return tokens.reversed()
    }

    private static func frequencies(_ tokens: [Token], width: Int) -> (literals: [Int], distances: [Int]) {
        var literals = [Int](repeating: 0, count: 256 + 24), distances = [Int](repeating: 0, count: 40)
        for token in tokens {
            switch token {
            case let .literal(value): literals[Int(value)] += 1
            case let .copy(length, distance):
                literals[256 + prefix(length).code] += 1
                distances[prefix(distanceCode(distance, width: width)).code] += 1
            }
        }
        return (literals, distances)
    }

    private static func distanceCode(_ distance: Int, width: Int) -> Int {
        let rows = distance / width, rest = distance % width
        if rest <= 8, rows < 8, nearbyCodes[rows * 16 + 8 - rest] > 0 { return Int(nearbyCodes[rows * 16 + 8 - rest]) }
        if rest > width - 8, rows < 7, nearbyCodes[(rows + 1) * 16 + 8 + width - rest] > 0 { return Int(nearbyCodes[(rows + 1) * 16 + 8 + width - rest]) }
        return distance + 120
    }

    private static func prefix(_ value: Int) -> (code: Int, bits: Int, extra: Int) {
        let value = value - 1
        guard value >= 4 else { return (value, 0, 0) }
        let bits = Int.bitWidth - 2 - value.leadingZeroBitCount
        return (2 * bits + 2 + value >> bits & 1, bits, value & (1 << bits - 1))
    }

    private static func write(_ tokens: [Token], width: Int, isWhole: Bool, to writer: inout BitWriter) {
        let (literals, distances) = frequencies(tokens, width: width)
        writer.put(0, isWhole ? 2 : 1)
        let literalCode = Code(literals), distanceCode = Code(distances), unused = [Int](repeating: 0, count: 256)
        write(literalCode, of: literals, to: &writer)
        for _ in 0 ..< 3 { write(Code(unused), of: unused, to: &writer) }
        write(distanceCode, of: distances, to: &writer)
        for token in tokens {
            switch token {
            case let .literal(value): literalCode.write(Int(value), to: &writer)
            case let .copy(length, distance):
                let (lengthPrefix, distancePrefix) = (prefix(length), prefix(self.distanceCode(distance, width: width)))
                literalCode.write(256 + lengthPrefix.code, to: &writer)
                writer.put(lengthPrefix.extra, lengthPrefix.bits)
                distanceCode.write(distancePrefix.code, to: &writer)
                writer.put(distancePrefix.extra, distancePrefix.bits)
            }
        }
    }

    private static func write(_ code: Code, of frequencies: [Int], to writer: inout BitWriter) {
        let used = frequencies.indices.filter { frequencies[$0] > 0 }
        if used.count <= 2, used.allSatisfy({ $0 < 256 }) {
            writer.put(1, 1)
            writer.put(max(0, used.count - 1), 1)
            let first = used.first ?? 0
            writer.put(first < 2 ? 0 : 1, 1)
            writer.put(first, first < 2 ? 1 : 8)
            if used.count == 2 { writer.put(used[1], 8) }
            return
        }
        let runs = self.runs(code.lengths)
        var counts = [Int](repeating: 0, count: 19)
        for run in runs { counts[run.symbol] += 1 }
        let lengthCode = Code(counts, limit: 7), order = [17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
        let isSingle = counts.lazy.filter { $0 > 0 }.count == 1
        let lengths = order.map { isSingle ? (counts[$0] > 0 ? 1 : 0) : Int(lengthCode.lengths[$0]) }
        let written = max(4, (lengths.lastIndex { $0 > 0 } ?? 0) + 1)
        writer.put(0, 1)
        writer.put(written - 4, 4)
        for length in lengths[..<written] { writer.put(length, 3) }
        writer.put(0, 1)
        for run in runs {
            lengthCode.write(run.symbol, to: &writer)
            writer.put(run.extra, run.bits)
        }
    }

    private static func runs(_ lengths: [UInt8]) -> [(symbol: Int, extra: Int, bits: Int)] {
        var runs = [(symbol: Int, extra: Int, bits: Int)](), index = 0
        while index < lengths.count {
            let length = lengths[index], end = lengths[index...].firstIndex { $0 != length } ?? lengths.count
            if length > 0 {
                runs.append((Int(length), 0, 0))
                index += 1
            }
            while index < end {
                let count = end - index, repeats = min(count, length > 0 ? 6 : 138)
                switch (count, length) {
                case (..<3, _): runs += [(symbol: Int, extra: Int, bits: Int)](repeating: (Int(length), 0, 0), count: count)
                case (_, 1...): runs.append((16, repeats - 3, 2))
                case (3 ... 10, _): runs.append((17, repeats - 3, 3))
                default: runs.append((18, repeats - 11, 7))
                }
                index += count < 3 ? count : repeats
            }
        }
        return runs
    }
}
