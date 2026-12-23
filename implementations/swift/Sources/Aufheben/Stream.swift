import Foundation

/// SplitMix64 seeds the parent. Each test case takes four consecutive
/// xoshiro256++ words and consumes all mixture parameters locally.
struct Root {
    var a, b, c, d: UInt64

    init(seed: UInt64) {
        var x = seed
        func mix() -> UInt64 {
            x &+= 0x9e3779b97f4a7c15
            let y = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
            let z = (y ^ (y >> 27)) &* 0x94d049bb133111eb
            return z ^ (z >> 31)
        }
        (a,b,c,d) = (mix(),mix(),mix(),mix())
    }

    init(parent: inout Root) {
        (a,b,c,d) = (parent.word(),parent.word(),parent.word(),parent.word())
    }

    mutating func word() -> UInt64 {
        let sum = a &+ d
        let result = ((sum << 23) | (sum >> 41)) &+ a
        let shift = b << 17
        c ^= a
        d ^= b
        b ^= c
        a ^= d
        c ^= shift
        d = (d << 45) | (d >> 19)
        return result
    }

    mutating func unit() -> Double { Double(word() >> 11) / 9007199254740992 }

    mutating func gamma(_ shape: Double) -> Double {
        if shape < 1 { return gamma(shape + 1) * pow(unit(), 1 / shape) }
        let delta = shape - 1.0 / 3
        while true {
            let x = sqrt(-2 * log(1 - unit())) * cos(2 * Double.pi * unit())
            let t = 1 + 1 / sqrt(9 * delta) * x
            if t <= 0 { continue }
            let v = t*t*t, u = unit()
            if u < 1 - 0.0331*x*x*x*x || u == 0 || log(u) < 0.5*x*x + delta*(1-v+log(v)) {
                return delta * v
            }
        }
    }

    mutating func pick(_ pool: [Int128]) -> Int128 {
        pool[index(pool.count)]
    }

    mutating func index(_ count: Int) -> Int {
        let n = UInt64(count)
        var x = n * (word() >> 32)
        if x & 0xffffffff > 0x100000000 - n { x += (n * (word() >> 32)) >> 32 }
        return Int(x >> 32)
    }

    mutating func product(_ n: UInt128) -> (high: UInt128, low: UInt128) {
        let lo = UInt128(word()), hi = UInt128(word())
        return (lo | (hi << 64)).multipliedFullWidth(by: n)
    }

    mutating func uniform(_ n: UInt128) -> UInt128 {
        let (high,low) = product(n)
        if low > 0 &- n && low &+ product(n).high < low { return high + 1 }
        return high
    }
}

private let edge = 0.4544300216602538, beta = 0.09113995667949251
private let alpha = 1.5128493557095921, right = 0.6996197804195076

private func cdf(_ x: Double) -> Double {
    if abs(x) <= 256 { return edge + beta*((x+256)/512) }
    let z = log2(1 + abs(x))/13
    let p = 0.5 + (x < 0 ? -0.5 : 0.5)*(z/sqrt(2+z*z))
    return x < 0 ? alpha*p : edge+beta+alpha*(p-right)
}

// Positive tail of SunPro expm1. See LICENSE.expm1.
private func tail(_ v: Double) -> Double {
    let k = (v * 1.4426950408889634).rounded()
    let hi = v - k * 0.6931471803691238
    let lo = k * 1.9082149292705877e-10
    let x = hi-lo, c = hi-x-lo, h = 0.5*x*x
    var poly = 0.0
    for term in [-2.0109921818362437e-7,4.008217827329362e-6,-7.936507578674879e-5,
                 0.0015873015872548146,-0.03333333333333313,1] {
        poly = term + h*poly
    }
    let t = 3 - poly*0.5*x
    let e = x*(h*((poly-t)/(6-x*t))-c)-c-h
    let scale = pow(2.0,k)
    if k > 56 { return (x-e+1)*scale-1 }
    if k < 20 { return (x-e+(1-1/scale))*scale }
    return (x-(e+1/scale)+1)*scale
}

private func inverse(_ u: Double) -> Double {
    if u > edge && u < edge+beta { return (-256+512*((u-edge)/beta)).rounded() }
    let p = u <= edge ? u/alpha : right+(u-edge-beta)/alpha
    let y = 13*((2*p-1)/sqrt(2*p*(1-p)))
    let x = tail(abs(y)*log(2.0)).rounded()
    return y < 0 ? -x : x
}

final class Stream {
    var root: Root
    let weights: [Double]
    let floatWeights: [Double]

    // Clones take four words but share the distribution chosen for this test.
    init(cloning parent: Stream) {
        root = Root(parent: &parent.root)
        weights = parent.weights
        floatWeights = parent.floatWeights
    }

    init(_ parent: inout Root) {
        var child = Root(parent: &parent)
        let raw = [0.08,0.8,0.12,2.2].map { child.gamma($0) }
        let total = raw.reduce(0,+)
        weights = raw.map { $0 / total }
        let draws = (0...16).map { i in
            child.gamma(i == 16 ? 4 : (9...13).contains(i) ? 0.125 : 0.25)
        }
        let sum = draws.reduce(0,+)
        floatWeights = draws.map { $0 / sum }
        root = child
    }

    static let common: [Int128] = {
        var a = Array(Int128(-8)...8)
        for i in 4...13 {
            let x = Int128(1) << i
            a += [x,x-1,-x,1-x]
        }
        for i in [15,31,63] {
            let x = Int128(1) << i
            a += [-x,x-1]
        }
        return Array(Set(a)).sorted()
    }()

    static let landmarks: [Int128] = {
        var points: [Int128] = [510510,6469693230,304250263527210,32589158477190044730]
        for i in 16...65 { points.append(1 << i) }
        var ten: Int128 = 1, factorial: Int128 = 1
        for i in 1...20 {
            ten *= 10
            factorial *= Int128(i)
            if (5...19).contains(i) { points.append(ten) }
            if i >= 9 { points.append(factorial) }
        }
        var xs = Set<Int128>()
        for x in points {
            for y in [x-1,x,x+1] { xs.insert(y); xs.insert(-y) }
        }
        return xs.sorted()
    }()

    func integer(_ range: ClosedRange<Int128>) -> Int128 {
        let lo = range.lowerBound, hi = range.upperBound
        if lo == hi { return lo }
        let span = UInt128(bitPattern: hi &- lo)
        let u = root.unit()
        if span < 256 {
            var pool: Set<Int128> = [lo,hi]
            pool.formUnion(Self.common.filter(range.contains))
            pool.formUnion(Self.landmarks.filter(range.contains))
            if u < min(0.5,0.01*Double(pool.count)) { return root.pick(pool.sorted()) }
        } else {
            if u < weights[0] { return root.pick([lo,hi,lo+1,hi-1]) }
            let cut = weights[0]+weights[1]
            if u < cut {
                let pool = Self.common.filter(range.contains)
                if !pool.isEmpty { return root.pick(pool) }
            }
            if u < cut+weights[2] {
                let pool = Self.landmarks.filter(range.contains)
                if !pool.isEmpty { return root.pick(pool) }
            }
        }
        let a = cdf(Double(lo)-0.5), b = cdf(Double(hi)+0.5)
        if b-a < 1e-13 { return lo &+ Int128(bitPattern: root.uniform(span+1)) }
        let x = inverse(a + root.unit()*(b-a))
        if x >= Double(Int128.max) { return hi }
        if x <= Double(Int128.min) { return lo }
        return max(lo,min(hi,Int128(x)))
    }
}

public enum SpanLabel: Hashable, Sendable {
    case tree, treePair
    case rawInteger, integer, rawBoolean, boolean, sample, mapped, constant, attempt
    case tuple([SpanLabel]), branch([SpanLabel]), named(String)
    indirect case sequence(SpanLabel)
}

// Equal spans under one label count once. Group order follows first use,
// including when a containing generator finishes after its children.
struct Spans {
    private var order = [SpanLabel]()
    private var slots = [SpanLabel: Set<Range<Int>>]()
    mutating func begin(_ label: SpanLabel) {
        if slots[label] == nil { order.append(label); slots[label] = [] }
    }
    mutating func finish(_ label: SpanLabel, _ range: Range<Int>) {
        slots[label,default:[]].insert(range)
    }
    mutating func single(_ label: SpanLabel, _ i: Int) {
        begin(label)
        finish(label,i..<i+1)
    }
    var repeated: [[Range<Int>]] {
        order.compactMap { label in
            guard let ranges = slots[label], ranges.count > 1 else { return nil }
            return ranges.sorted { ($0.lowerBound,$0.upperBound) < ($1.lowerBound,$1.upperBound) }
        }
    }
}

struct Copies {
    var seen = Set<[Value]>()
    var remaining = 0
    var source = [Node]()
    var groups = [[Range<Int>]]()

    mutating func next(_ root: inout Root) -> [Value]? {
        while remaining > 0 {
            remaining -= 1
            let group = groups[root.index(groups.count)]
            let i = root.index(group.count)
            let other = root.index(group.count-1)
            let j = other >= i ? other+1 : other
            let a = group[min(i,j)], b = group[max(i,j)]
            guard !a.isEmpty, !b.isEmpty else { continue }
            switch (source[a.lowerBound],source[b.lowerBound]) {
            case let (.integer(_,x),.integer(_,y)) where x == y: break
            case let (.wide(_,x),.wide(_,y)) where x == y: break
            case let (.boolean(_,x),.boolean(_,y)),
                 let (.continuation(_,x,_),.continuation(_,y,_)),
                 let (.boolean(_,x),.continuation(_,y,_)),
                 let (.continuation(_,x,_),.boolean(_,y)):
                guard x == y else { continue }
            default: continue
            }
            var tape = source.map(\.value)
            if a.upperBound >= b.upperBound {
                tape.insert(contentsOf: Array(tape[a.lowerBound..<b.lowerBound]),at:b.lowerBound)
            } else {
                let donor = Array(tape[root.word() >> 63 == 1 ? a : b])
                tape.replaceSubrange(b,with:donor)
                tape.replaceSubrange(a,with:donor)
            }
            if !seen.contains(tape) { return tape }
        }
        return nil
    }

    mutating func record(_ nodes: [Node], _ spans: Spans, start: Bool) {
        seen.insert(nodes.map(\.value))
        guard start else { return }
        groups = spans.repeated
        if !groups.isEmpty { source = nodes; remaining = 5 }
    }
}

extension Stream {
    /// The large-integer distribution uses a sampled bit width around
    /// the closest value to zero, then a rejection draw within that width.
    func wide(_ range: ClosedRange<WideInteger>) -> WideInteger {
        let lo = range.lowerBound, hi = range.upperBound
        if lo == hi { return lo }
        if let a = lo.int128, let b = hi.int128 { return WideInteger(integer(a...b)) }
        let zero = WideInteger(0), one = WideInteger(1)
        let u = root.unit()
        if u < weights[0] {
            var endpoints = [lo,hi]
            for x in [lo+one,hi-one] where !endpoints.contains(x) { endpoints.append(x) }
            return endpoints[root.index(endpoints.count)]
        }
        let cut = weights[0]+weights[1]
        if u < cut {
            let pool = Self.common.map(WideInteger.init).filter(range.contains)
            if !pool.isEmpty { return pool[root.index(pool.count)] }
        }
        if u < cut+weights[2] {
            var pool = [WideInteger]()
            for i in 1...min(128,(hi-lo).bitCount) {
                let x = WideInteger.power(i)
                if range.contains(-x) { pool.append(-x) }
                if range.contains(x) { pool.append(x) }
            }
            if !pool.isEmpty { return pool.sorted()[root.index(pool.count)] }
        }

        let center = max(lo,min(zero,hi))
        let below = center-lo, above = hi-center
        let span = max(above,below)
        let a = cdf(-0.5), b = cdf(min(span.approximateMagnitude,Double.greatestFiniteMagnitude)+0.5)
        let size = inverse(a+root.unit()*(b-a))
        let width = size < 1 ? 0 : min(span.bitCount,size.exponent+1)
        var magnitude = zero
        if width > 0 {
            let floor = WideInteger.power(width-1)
            let room = min(floor-one,span-floor)
            let bits = room.bitCount
            repeat {
                var bytes = (0..<((bits+7)/8)).map { _ in UInt8(truncatingIfNeeded:root.word() >> 32) }
                if bits%8 > 0 { bytes[bytes.count-1] &= (1 << (bits%8))-1 }
                magnitude = WideInteger(magnitude:bytes)
            } while magnitude > room
            magnitude = magnitude + floor
        }
        if magnitude <= below && (magnitude > above || root.word() >> 63 == 1) { return center-magnitude }
        return center+magnitude
    }
}
