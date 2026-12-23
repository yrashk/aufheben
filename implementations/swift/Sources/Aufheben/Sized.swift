import Foundation

/// A set of Unicode scalars represented by disjoint, sorted intervals.
public struct ScalarDomain: Sendable {
    let intervals: [ClosedRange<UInt32>]
    let count, pivot, end: Int

    private init(_ ranges: [ClosedRange<UInt32>]) {
        var merged = [ClosedRange<UInt32>]()
        for r in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, r.lowerBound <= last.upperBound + 1 {
                merged[merged.count-1] = last.lowerBound...max(last.upperBound,r.upperBound)
            } else { merged.append(r) }
        }
        func below(_ n: Int) -> Int {
            merged.reduce(0) { $0 + max(0,min(n,Int($1.upperBound)+1)-Int($1.lowerBound)) }
        }
        intervals = merged
        count = below(0x110000)
        pivot = below(48)
        end = min(count,below(90)+1)
    }

    public init(alphabet: String) {
        self.init(alphabet.unicodeScalars.map { $0.value...$0.value })
    }

    public static let unicode = ScalarDomain([0...0xd7ff,0xe000...0x10ffff])

    public init(codec: String, range: ClosedRange<UInt32>, include: String = "", exclude: String = "") throws {
        let limit: UInt32
        switch codec {
        case "ascii": limit = 127
        case "latin-1", "iso-8859-1": limit = 255
        case "utf-8": limit = 0x10ffff
        default: throw EngineError.invalidSettings
        }
        let added = Set(include.unicodeScalars.map(\.value))
        let removed = Set(exclude.unicodeScalars.map(\.value))
        guard added.allSatisfy({ $0 <= limit }), added.isDisjoint(with:removed) else {
            throw EngineError.invalidSettings
        }
        var spans = added.map { $0...$0 }
        for base in Self.unicode.intervals {
            var lo = max(base.lowerBound,range.lowerBound)
            let hi = min(limit,base.upperBound,range.upperBound)
            for x in removed.sorted() where lo <= x && x <= hi {
                if lo < x { spans.append(lo...(x-1)) }
                lo = x+1
            }
            if lo <= hi { spans.append(lo...hi) }
        }
        self.init(spans)
    }

    func contains(_ x: UInt32) -> Bool { intervals.contains { $0.contains(x) } }

    // Start at '0', include the first scalar at or above 'Z', then
    // visit lower characters in reverse before continuing upwards.
    subscript(index: Int) -> UInt32 {
        var i = index < end-pivot ? index+pivot : index < end ? end-1-index : index
        for r in intervals {
            if i < r.count { return r.lowerBound + UInt32(i) }
            i -= r.count
        }
        preconditionFailure("invalid scalar rank")
    }
}

extension Draws {
    private func sized<T>(_ size: ClosedRange<Int>, pool: [[T]],
                          unpack: (Value) -> [T]?, sample: (Stream, () -> Int) -> [T]) throws -> [T] {
        if let tape, stream == nil || nodes.count < tape.count {
            if tape.indices.contains(nodes.count), let xs = unpack(tape[nodes.count]), size.contains(xs.count) {
                return xs
            }
            if stream == nil { throw EngineError.invalidTape }
            return pool[0]
        }
        guard let stream else { return pool[0] }
        if stream.root.unit() < min(0.5,Double(pool.count)*0.01) {
            return pool[stream.root.index(pool.count)]
        }
        return sample(stream) {
            let a = size.lowerBound, b = size.upperBound
            if a == b { return a }
            let p = 1 - 1/(2+min(Double(max(a,5)),Double(b-a)/2))
            let u = stream.root.unit()
            return u == 0 ? b : min(b,a + Int(log(u)/log(p)))
        }
    }

    public func bytes(_ size: ClosedRange<Int>) throws -> [UInt8] {
        guard size.lowerBound >= 0, size.upperBound <= Tape.limit else { throw EngineError.invalidSettings }
        var pool = [[UInt8](repeating:0,count:size.lowerBound)]
        if size.lowerBound == 0 && size.upperBound > 0 { pool.append([0]) }
        if size.contains(1) { pool.append([255]) }
        let data = try sized(size,pool:pool,unpack:{ if case .bytes(let v) = $0 { return v }; return nil }) {
            stream, length in
            (0..<length()).map { _ in UInt8(truncatingIfNeeded:stream.root.word() >> 32) }
        }
        nodes.append(.bytes(data,size))
        return data
    }

    public func text(_ size: ClosedRange<Int>, from domain: ScalarDomain = .unicode) throws -> String {
        guard size.lowerBound >= 0, size.upperBound <= Tape.limit/4 else { throw EngineError.invalidSettings }
        if domain.count == 0 {
            guard size.lowerBound == 0 else { throw EngineError.invalidSettings }
            return ""
        }
        var pool = [[UInt32](repeating:domain[0],count:size.lowerBound)]
        if size.lowerBound == 0 && size.upperBound > 0 { pool.append([]) }
        for n in 1...2 where size.contains(n) { pool.append(Array(repeating:domain[0],count:n)) }
        pool += stringPool.filter { size.contains($0.count) && $0.allSatisfy(domain.contains) }
        let data = try sized(size,pool:pool,unpack:{ v in
            if case .string(let xs) = v, xs.allSatisfy(domain.contains) { return xs }
            return nil
        }) { stream, length in
            let n = domain.count
            let subset = (0...stream.root.index(min(10,n))).map { _ -> UInt32 in
                if n <= 256 { return domain[stream.root.index(n)] }
                if stream.root.unit() < 0.2 { return domain[256+stream.root.index(n-256)] }
                return domain[stream.root.index(256)]
            }
            return (0..<length()).map { _ in subset[stream.root.index(subset.count)] }
        }
        nodes.append(.string(data,size,domain.intervals))
        return String(decoding:data,as:UTF32.self)
    }
}
