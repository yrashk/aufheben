// RFC 1951 single-block encoder for short v1 tapes. Follow the block
// selection and tie order of miniz_oxide 0.8.9 (see LICENSE.miniz).
import CZlib

enum ShortDeflate {
    private static let lengths = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258]
    private static let distances = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145]
    private static let order = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]
    private typealias Token = (symbol: Int, length: Int, distance: Int)

    private static func tokens(_ data: [UInt8]) -> [Token] {
        var prior = Array(repeating:0,count:data.count)
        var heads = [Int:Int]()
        for i in data.indices where i > 0 && i+2 < data.count {
            let key = ((Int(data[i]) << 10) ^ (Int(data[i+1]) << 5) ^ Int(data[i+2])) & 32767
            prior[i] = heads.updateValue(i,forKey:key) ?? 0
        }
        func match(_ i: Int, _ minimum: Int = 2) -> (Int,Int) {
            let limit = min(258,data.count-i)
            var length = minimum, distance = 0, j = i
            guard limit > length else { return (length,0) }
            // The first matching suffix uses the rest of a group of three probes.
            for _ in 0..<(minimum < 32 ? 43 : 11) {
                for _ in 0..<3 {
                    j = prior[j]
                    if j == 0 { return (length,distance) }
                    if data[i+length-1] != data[j+length-1] || data[i+length] != data[j+length] { continue }
                    var n = 0
                    while n < limit && data[i+n] == data[j+n] { n += 1 }
                    if n > length {
                        length = n
                        distance = i-j
                        if length == limit { return (length,distance) }
                    }
                    break
                }
            }
            return (length,distance)
        }
        var i = 0, result = [Token]()
        while i < data.count {
            var (n,d) = match(i)
            while d > 0 && n < 128 {
                let next = match(i+1,n)
                if next.1 == 0 { break }
                result.append((Int(data[i]),0,0))
                i += 1
                (n,d) = next
            }
            if d == 0 {
                result.append((Int(data[i]),0,0))
                i += 1
            } else {
                let j = lengths.lastIndex { $0 <= n }!
                result.append((257+j,n,d))
                i += n
            }
        }
        result.append((256,0,0))
        return result
    }

    private static func widths(_ symbols: [Int], minimum: Int, limit: Int = 15) -> [Int] {
        var result = Array(repeating:0,count:max(minimum,(symbols.max() ?? -1)+1))
        let counts = Dictionary(grouping: symbols, by: { $0 }).mapValues { $0.count }
        var heap = counts.map { ($0.value,$0.key,[$0.key]) }
        if heap.count == 1 { result[heap[0].1] = 1 }
        var next = result.count
        while heap.count > 1 {
            heap.sort { ($0.0,$0.1) > ($1.0,$1.1) }
            let a = heap.removeLast(), b = heap.removeLast()
            let leaves = a.2 + b.2
            for i in leaves { result[i] += 1 }
            heap.append((a.0+b.0,next,leaves))
            next += 1
        }
        if result.contains(where: { $0 > limit }) {
            // Clamping can overfill the tree. Each shorter code split
            // preserves space, and dropping a deepest leaf frees one slot.
            var bins = Array(repeating: 0, count: limit+1)
            var occupied = 0
            for width in result where width > 0 {
                let k = min(width,limit)
                bins[k] += 1
                occupied += 1 << (limit-k)
            }
            while occupied > (1 << limit) {
                bins[limit] -= 1
                var k = limit-1
                while bins[k] == 0 { k -= 1 }
                bins[k] -= 1
                bins[k+1] += 2
                occupied -= 1
            }
            let ranked = counts.sorted { ($0.value,$0.key) < ($1.value,$1.key) }
            var width = limit
            for (symbol,_) in ranked {
                while bins[width] == 0 { width -= 1 }
                result[symbol] = width
                bins[width] -= 1
            }
        }
        return result
    }

    private static func codes(_ widths: [Int]) -> [Int] {
        var result = widths, code = 0, previous = 0
        for i in widths.indices.sorted(by: { (widths[$0],$0) < (widths[$1],$1) }) where widths[i] > 0 {
            code <<= widths[i]-previous
            previous = widths[i]
            var reversed = 0
            for j in 0..<previous { reversed = (reversed << 1) | ((code >> j) & 1) }
            result[i] = reversed
            code += 1
        }
        return result
    }

    private static func runs(_ widths: [Int]) -> [(Int,Int,Int)] {
        var out = [(Int,Int,Int)](), i = 0
        while i < widths.count {
            let w = widths[i], start = i
            while i < widths.count && widths[i] == w { i += 1 }
            var n = i-start
            if w != 0 { out.append((w,0,0)); n -= 1 }
            while n >= 3 {
                let k = min(n,w == 0 ? 138 : 6)
                if w != 0 { out.append((16,k-3,2)) }
                else if k <= 10 { out.append((17,k-3,3)) }
                else { out.append((18,k-11,7)) }
                n -= k
            }
            for _ in 0..<n { out.append((w,0,0)) }
        }
        return out
    }

    static func encode(_ data: [UInt8]) -> [UInt8]? {
        guard data.count <= 8192 else { return nil }
        var bytes: [UInt8] = [0x78,0x9c]
        var bits = 0, size = 0
        func emit(_ value: Int, _ width: Int) {
            bits |= value << size
            size += width
            while size >= 8 {
                bytes.append(UInt8(truncatingIfNeeded:bits))
                bits >>= 8
                size -= 8
            }
        }
        let items = tokens(data)
        let lit: [Int], dist: [Int]
        func index(_ d: Int) -> Int { distances.lastIndex { $0 <= d }! }
        if data.count < 48 {
            emit(3,3)
            lit = (0..<288).map { $0 < 144 ? 8 : $0 < 256 ? 9 : $0 < 280 ? 7 : 8 }
            dist = Array(repeating:5,count:32)
        } else {
            lit = widths(items.map { $0.symbol },minimum:257)
            dist = widths(items.filter { $0.distance > 0 }.map { index($0.distance) },minimum:1)
            let packed = runs(lit+dist)
            let widths = widths(packed.map { $0.0 },minimum:19,limit:7)
            let table = codes(widths)
            let count = max(4,order.lastIndex { widths[$0] != 0 }! + 1)
            emit(5,3)
            emit(lit.count-257,5)
            emit(dist.count-1,5)
            emit(count-4,4)
            for v in order.prefix(count) { emit(widths[v],3) }
            for (v,x,n) in packed { emit(table[v],widths[v]); emit(x,n) }
        }
        let literals = codes(lit), offsets = codes(dist)
        for (v,n,d) in items {
            emit(literals[v],lit[v])
            if d > 0 {
                let j = v-257, k = index(d)
                emit(n-lengths[j],j == 28 ? 0 : max(0,j/4-1))
                emit(offsets[k],dist[k])
                emit(d-distances[k],max(0,k/2-1))
            }
        }
        if size > 0 { bytes.append(UInt8(bits)) }
        let checksum = adler32(1,data,UInt32(data.count))
        for shift in [24,16,8,0] { bytes.append(UInt8(truncatingIfNeeded:checksum >> shift)) }
        return bytes
    }
}
