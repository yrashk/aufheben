import Foundation

private let fractionMask = (UInt64(1) << 52) - 1

private extension Root {
    mutating func flip() -> Bool { word() >> 63 == 1 }

    /// Inclusive 64-bit range, with the same rare second product as the integer sampler.
    mutating func between(_ lo: UInt64, _ hi: UInt64) -> UInt64 {
        let n = hi - lo + 1
        let (high,low) = n.multipliedFullWidth(by:word())
        if low > 0 &- n && low &+ n.multipliedFullWidth(by:word()).high < low {
            return lo + high + 1
        }
        return lo + high
    }

    mutating func band(_ lo: Double, _ hi: Double) -> Double? {
        guard lo <= hi else { return nil }
        let a = lo.bitPattern, b = hi.bitPattern
        let base = between(a >> 52,b >> 52) << 52
        return Double(bitPattern:between(max(a,base),min(b,base + fractionMask)))
    }
}

/// The requested precision determines the categories. All choices remain binary64.
private struct FloatDomain {
    let lo, hi, normal, tiny, largest, minimum: Double
    let exponent, mantissa: Int
    var narrow: Bool { mantissa == 23 }

    init(_ width: Int, _ bounds: ClosedRange<Double>) throws {
        lo = bounds.lowerBound
        hi = bounds.upperBound
        guard lo.isTotallyOrdered(belowOrEqualTo:hi), !lo.isNaN, !hi.isNaN else {
            throw EngineError.invalidSettings
        }
        switch width {
        case 32:
            guard Double(Float(lo)) == lo, Double(Float(hi)) == hi else { throw EngineError.invalidSettings }
            (normal,tiny,largest) = (Double(Float.leastNormalMagnitude),Double(Float.leastNonzeroMagnitude),
                                     Double(Float.greatestFiniteMagnitude))
            (exponent,mantissa) = (127,23)
        case 64:
            (normal,tiny,largest) = (.leastNormalMagnitude,.leastNonzeroMagnitude,.greatestFiniteMagnitude)
            (exponent,mantissa) = (1023,52)
        default: throw EngineError.invalidSettings
        }
        minimum = lo < normal && hi > -normal ? tiny : normal
    }

    func contains(_ x: Double) -> Bool {
        if x.isNaN { return lo == -.infinity && hi == .infinity }
        return lo.isTotallyOrdered(belowOrEqualTo:x) && x.isTotallyOrdered(belowOrEqualTo:hi)
            && (x == 0 || abs(x) >= minimum)
    }

    var simplest: Double {
        func positive(_ a: Double, _ b: Double) -> Double {
            if ceil(a) <= b { return ceil(a) }
            var bits = b.bitPattern
            while bits & fractionMask != 0 && bits & (bits - 1) >= a.bitPattern { bits &= bits - 1 }
            return Double(bitPattern:bits)
        }
        if lo > 0 { return positive(max(minimum,lo),hi) }
        if hi < 0 { return -positive(max(minimum,-hi),-lo) }
        return hi == 0 ? hi : 0
    }

    func project(_ raw: Double) -> Double {
        guard narrow, raw.isFinite else { return raw }
        let x = Float(raw)
        if x.isFinite { return Double(x) }
        // The raw mantissa locates a point inside the finite interval on overflow.
        let a = max(lo,-largest), b = min(hi,largest)
        let t = Double(raw.bitPattern & fractionMask) / Double(fractionMask)
        return Double(Float(a + (b - a)*t))
    }

    private func bits(_ x: Double) -> UInt64 { narrow ? UInt64(Float(x).bitPattern) : x.bitPattern }
    private func real(_ n: UInt64) -> Double { narrow ? Double(Float(bitPattern:UInt32(n))) : Double(bitPattern:n) }
    private func successor(_ x: Double) -> Double {
        if !narrow && x.bitPattern == (-0.0).bitPattern { return 0 }
        if x == 0 { return tiny }
        return real(x < 0 ? bits(x)-1 : bits(x)+1)
    }

    private func signed(_ s: Stream, _ body: (Double,Double) -> Double?) -> Double? {
        let first = s.root.flip()
        for negative in [first,!first] {
            let a = max(minimum,negative ? -hi : lo)
            let b = min(Double.greatestFiniteMagnitude,negative ? -lo : hi)
            if a <= b, let v = body(a,b) { return negative ? -v : v }
        }
        return nil
    }

    private func edge(_ s: Stream, nearOne: Bool) -> Double? {
        signed(s) { a,b in
            let l = bits(a), h = bits(min(b,largest))
            if nearOne {
                let one = bits(1)
                let span = UInt64(1) << (mantissa - 1 - s.root.index(mantissa))
                var ranges = [(one,one+span-1),(one-2*span+1,one-1)]
                if s.root.flip() { ranges.reverse() }
                for (x,y) in ranges where max(l,x) <= min(h,y) {
                    return real(s.root.between(max(l,x),min(h,y)))
                }
            } else {
                let first = max(1,(l + (1 << mantissa) - 1) >> mantissa)
                if first <= h >> mantissa {
                    let v = s.root.between(first,h >> mantissa) << mantissa
                    return real(s.root.flip() && v > l ? v - 1 : v)
                }
            }
            return nil
        }
    }

    private func integral(_ s: Stream, half: Bool) -> Double? {
        signed(s) { a,b in
            let shift = half ? 0.5 : 0.0
            let limit = half ? (UInt64(1) << mantissa) - 1 : UInt64(1) << (mantissa+1)
            let start = max(half ? 0 : 1,ceil(a-shift)), end = min(Double(limit),floor(b-shift))
            guard start <= end else { return nil }
            let l = UInt64(start), h = UInt64(end)
            let n = 64 - l.leadingZeroBitCount
            let k = n + s.root.index(65 - h.leadingZeroBitCount - n)
            let pow = UInt64(1) << k
            return Double(s.root.between(max(l,pow >> 1),min(h,pow-1))) + shift
        }
    }

    private func fraction(_ s: Stream) -> Double? {
        let decimal = s.root.flip()
        let q = decimal ? UInt64(pow(10.0,Double(1+s.root.index(8)))) : 2*s.root.between(1,500)+1
        var n = s.root.between(1,decimal ? 100*q : 300)
        if n % (decimal ? 5 : q) == 0 { n += 1 }
        let x = (s.root.flip() ? -Double(n) : Double(n))/Double(q)
        if contains(x) { return x }
        if contains(-x) { return -x }
        guard (hi-lo).isFinite else { return nil }
        let d = 2*s.root.between(1,500)+1
        return lo + (hi-lo)*(Double(s.root.between(1,d-1))/Double(d))
    }

    private func category(_ i: Int, _ s: Stream) -> Double? {
        func pick(_ items: Double...) -> Double? {
            var seen = Set<UInt64>()
            let values = items.filter { contains($0) && seen.insert($0.bitPattern).inserted }
            return values.isEmpty ? nil : values[s.root.index(values.count)]
        }
        func band(_ start: Double, _ end: Double) -> Double? {
            signed(s) { a,b in s.root.band(max(start,a),min(end,b)) }
        }
        func power(_ e: Int) -> Double { Double(sign:.plus,exponent:e,significand:1) }
        switch i {
        case 0: return pick(lo,hi,successor(lo),lo+1,hi-1,-successor(-hi))
        case 1: return band(normal,0.1.nextDown)
        case 2: return band(tiny,normal-tiny)
        case 3,14: return edge(s,nearOne:i == 3)
        case 4,5: return integral(s,half:i == 5)
        case 6: return band(power(exponent),largest)
        case 7,8:
            let k = i == 7 ? (1+exponent)/2 : (1-exponent)/2
            return band(power(k - (i == 7 ? 1 : 2)),power(k+1).nextDown)
        case 9 where lo == -.infinity && hi == .infinity:
            let sign: UInt64 = s.root.flip() ? 1 << 63 : 0
            let payload = s.root.flip() ? 1 << 51 : s.root.between(1,fractionMask)
            return Double(bitPattern:sign | 0x7ff0000000000000 | payload)
        case 10: return pick(.infinity,-.infinity)
        case 11: return pick(largest,-largest)
        case 12: return pick(power(mantissa+1),-power(mantissa+1))
        case 13: return pick(0.0,-0.0)
        case 15: return fraction(s)
        default: return nil
        }
    }

    func sample(_ s: Stream) -> Double {
        let u = s.root.unit()
        var cut = 0.0
        for i in 0..<16 {
            cut += s.floatWeights[i]
            if u < cut {
                if let x = category(i,s), contains(x) { return x }
                break
            }
        }
        if s.root.flip(), let x = signed(s,{ s.root.band($0,$1) }) { return x }
        let t = s.root.unit()
        let x = max(lo,-Double.greatestFiniteMagnitude)*(1-t) + min(hi,Double.greatestFiniteMagnitude)*t
        return contains(x) ? x : simplest
    }
}

extension Draws {
    /// A binary32 draw is returned widened to Double, retaining all raw NaN bits.
    public func floatingPoint(width: Int = 64, in bounds: ClosedRange<Double> = -Double.infinity...Double.infinity) throws -> Double {
        let domain = try FloatDomain(width,bounds)
        let x: Double
        if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count else { throw EngineError.invalidTape }
            if case .floating(let bits) = tape[nodes.count], domain.contains(Double(bitPattern:bits)) {
                x = Double(bitPattern:bits)
            } else if stream != nil {
                x = domain.simplest
            } else {
                throw EngineError.invalidTape
            }
        } else {
            x = stream.map(domain.sample) ?? domain.simplest
        }
        nodes.append(.floating(x.bitPattern,bounds,domain.minimum))
        return domain.project(x)
    }
}
