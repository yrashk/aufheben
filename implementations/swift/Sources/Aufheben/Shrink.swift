// Distances avoid overflowing abs(Int128.min). Reflect all-negative
// intervals around their closest endpoint before trying smaller magnitudes.
struct Reducer {
    typealias N = UInt128
    private let origin: Int128
    private let reflected, coarse: Bool
    private let left, right: N
    private var best: N
    private var negative: Bool
    private var seen: [Int128:Bool]
    private let test: (Int128,Bool) throws -> Bool

    init(_ x: Int128, _ range: ClosedRange<Int128>, test: @escaping (Int128,Bool) throws -> Bool) {
        let lo = range.lowerBound, hi = range.upperBound
        reflected = hi < 0
        origin = max(lo,min(hi,0))
        coarse = lo == 0 && x <= 10
        left = reflected ? 0 : (lo-origin).magnitude
        right = reflected ? (lo-origin).magnitude : (hi-origin).magnitude
        best = (x-origin).magnitude
        negative = !reflected && x < origin
        seen = [x:true]
        self.test = test
    }

    private func restore(_ n: N, _ neg: Bool) -> Int128 {
        let delta = Int128(bitPattern: n)
        return neg || reflected ? origin &- delta : origin &+ delta
    }

    private enum Mode { case reduce, probe, inspect }
    @discardableResult
    private mutating func attempt(_ n: N, _ sign: Bool = false, _ mode: Mode = .reduce) throws -> Bool {
        let neg = sign && n != 0
        if n > (neg ? left : right) { return false }
        if n == best && neg == negative { return true }
        let better = n < best || (n == best && !neg && negative)
        if !better && mode == .reduce { return false }
        let x = restore(n,neg)
        let eligible = better && mode != .inspect && !(coarse && x == 0)
        let fails = try seen[x] ?? test(x,eligible)
        seen[x] = fails
        if better && mode != .inspect && fails {
            best = n
            negative = neg
            return true
        }
        return false
    }

    @discardableResult
    private mutating func magnitude(_ n: N) throws -> Bool {
        try attempt(n) || (n != 0 && attempt(n,true))
    }

    private enum Search { case mask, shift, step(N) }
    private mutating func search(_ kind: Search) throws {
        let base = best
        func candidate(_ k: N) -> N? {
            switch kind {
            case .mask:
                let bits = 128-base.leadingZeroBitCount
                guard k < bits else { return nil }
                return base & ((1 << (bits-Int(k)))-1)
            case .shift: return k < 128 ? base >> k : nil
            case .step(let step): return k <= base/step ? base-step*k : nil
            }
        }
        var k: N = 1
        while let x = candidate(k), try magnitude(x) {
            if k > N.max/2 { return }
            k = k < 5 ? k+1 : k*2
        }
        if k > 5 {
            var a = k/2
            while k-a > 1 {
                let mid = a+(k-a)/2
                if let x = candidate(mid), try magnitude(x) { a = mid } else { k = mid }
            }
        }
    }

    private mutating func minimize() throws {
        try magnitude(0)
        try magnitude(1)
        try search(.mask)
        let x = best
        if x > 255 {
            try magnitude(x >> (120-x.leadingZeroBitCount))
            try magnitude(x & 255)
        }
        while best > 0 {
            let start = best
            try search(.shift)
            for d: N in [3,5,7,10] where best >= d { try magnitude(best/d) }
            var n = best, d: N = 2
            while d <= 1000 && d*d <= n {
                if n%d == 0 {
                    if d > 7 { try magnitude(best/d) }
                    while n%d == 0 { n /= d }
                }
                d += 1
            }
            if n > 7 { try magnitude(best/n) }
            for base: N in [10,2] {
                var v = best
                while v > 0 && v%base == 0 { v /= base }
                if v > 1 && v < best { try magnitude(best/v) }
            }
            try search(.step(2))
            try search(.step(1))
            if best == start { break }
        }
        let bits = 128-best.leadingZeroBitCount
        if bits > 8 {
            var k = 2, step = 1
            while k < bits {
                if try attempt(best >> (bits-k),negative) { break }
                if k >= 8 && k.nonzeroBitCount == 1 { step = k/2 }
                k += step
            }
        }
    }

    private mutating func neighbor(_ base: N, _ neg: Bool, _ delta: Int) throws {
        let paired = min(left,right)
        var j = base + min(base,paired)
        if base <= paired && !neg && base > 0 { j -= 1 }
        if delta < 0 {
            guard j >= -delta else { return }
            j -= N(-delta)
        } else {
            guard delta <= left+right-j else { return }
            j += N(delta)
        }
        if j > paired*2 { try attempt(j-paired,left >= right,.probe) }
        else { try attempt(j/2+j%2,j%2 == 0,.probe) }
    }

    private enum Pass: CaseIterable { case zero, sign, magnitude, bind, individual, shorten, mutate }
    private mutating func apply(_ pass: Pass) throws {
        let old = best, neg = negative
        switch pass {
        case .zero: try attempt(0)
        case .sign: if neg { try attempt(old) }
        case .magnitude: try minimize()
        case .bind, .individual:
            if !neg && !reflected {
                var a: N = 0, b = old
                while b-a > 1 {
                    let m = a+(b-a)/2
                    if try attempt(m) { b = m } else { a = m }
                }
            }
            if pass == .individual && best == old && old > 0 { try attempt(old-1,neg,.inspect) }
        case .shorten:
            try neighbor(old,neg,1)
            try attempt(max(left,right),left >= right,.probe)
        case .mutate:
            for d in 1...5 {
                try neighbor(old,neg,d)
                try neighbor(old,neg,-d)
            }
        }
    }

    mutating func run() throws -> Int128 {
        var passes = Pass.allCases
        while true {
            var active = [Pass](), idle = [Pass]()
            for p in passes {
                let start = (best,negative)
                while true {
                    let prior = (best,negative)
                    try apply(p)
                    if p == .mutate || prior == (best,negative) { break }
                }
                if start == (best,negative) { idle.append(p) } else { active.append(p) }
            }
            if active.isEmpty { return restore(best,negative) }
            passes = active + idle
        }
    }
}
