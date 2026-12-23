/// An exact signed integer for generation, choice records and reproduction.
/// The canonical magnitude is little endian, with no redundant high bytes.
public struct WideInteger: Sendable, Hashable, Comparable, CustomStringConvertible {
    private let bytes: [UInt8]
    private let negative: Bool

    init(magnitude: [UInt8], negative: Bool = false) {
        var m = magnitude
        while m.last == 0 { m.removeLast() }
        bytes = m
        self.negative = negative && !m.isEmpty
    }

    public init(_ value: Int128) {
        var m = value.magnitude
        var digits = [UInt8]()
        while m > 0 {
            digits.append(UInt8(truncatingIfNeeded:m))
            m >>= 8
        }
        self.init(magnitude:digits,negative:value < 0)
    }

    public init?(_ decimal: String) {
        let negative = decimal.first == "-"
        let digits = decimal.utf8.dropFirst(negative ? 1 : 0)
        guard !digits.isEmpty else { return nil }
        var magnitude = [UInt8]()
        for d in digits {
            guard (48...57).contains(d) else { return nil }
            var carry = Int(d-48)
            for i in magnitude.indices {
                carry += Int(magnitude[i])*10
                magnitude[i] = UInt8(truncatingIfNeeded:carry)
                carry >>= 8
            }
            if carry > 0 { magnitude.append(UInt8(carry)) }
        }
        self.init(magnitude:magnitude,negative:negative)
    }

    public var description: String {
        if bytes.isEmpty { return "0" }
        var m = bytes, digits = [UInt8]()
        while !m.isEmpty {
            var remainder = 0
            for i in m.indices.reversed() {
                let x = remainder*256 + Int(m[i])
                m[i] = UInt8(x/10)
                remainder = x%10
            }
            digits.append(UInt8(remainder+48))
            while m.last == 0 { m.removeLast() }
        }
        if negative { digits.append(45) }
        return String(decoding:digits.reversed(),as:UTF8.self)
    }

    public var int128: Int128? {
        guard bytes.count <= 16 else { return nil }
        let n = bytes.reversed().reduce(UInt128(0)) { ($0 << 8) | UInt128($1) }
        if negative && n == Int128.min.magnitude { return .min }
        guard let i = Int128(exactly:n) else { return nil }
        return negative ? -i : i
    }

    public func isMultiple(of divisor: UInt64) -> Bool {
        guard divisor != 0 else { return bytes.isEmpty }
        var remainder: UInt128 = 0
        for b in bytes.reversed() { remainder = ((remainder << 8) | UInt128(b)) % UInt128(divisor) }
        return remainder == 0
    }

    public static func < (a: Self, b: Self) -> Bool {
        if a.negative != b.negative { return a.negative }
        if a.bytes.count != b.bytes.count { return a.negative ? a.bytes.count > b.bytes.count : a.bytes.count < b.bytes.count }
        for i in a.bytes.indices.reversed() where a.bytes[i] != b.bytes[i] {
            return a.negative ? a.bytes[i] > b.bytes[i] : a.bytes[i] < b.bytes[i]
        }
        return false
    }

    public static prefix func - (a: Self) -> Self { Self(magnitude:a.bytes,negative:!a.negative) }
    public static func - (a: Self, b: Self) -> Self { a + (-b) }

    public static func + (a: Self, b: Self) -> Self {
        let subtract = a.negative != b.negative
        if subtract && (a.negative ? -a : a) < (b.negative ? -b : b) { return b+a }
        var digits = [UInt8]()
        var carry = 0
        for i in 0..<max(a.bytes.count,b.bytes.count) {
            if i < a.bytes.count { carry += Int(a.bytes[i]) }
            if i < b.bytes.count { carry += (subtract ? -1 : 1) * Int(b.bytes[i]) }
            digits.append(UInt8(truncatingIfNeeded:carry))
            carry >>= 8
        }
        if carry != 0 { digits.append(UInt8(carry)) }
        return Self(magnitude:digits,negative:a.negative)
    }

    var bitCount: Int { bytes.count * 8 - (bytes.last?.leadingZeroBitCount ?? 0) }
    static func power(_ i: Int) -> Self {
        var digits = [UInt8](repeating:0,count:i/8+1)
        digits[i/8] = 1 << (i%8)
        return Self(magnitude:digits)
    }

    // Intervals here are nonnegative. Saturate at the largest finite
    // double used by the integer distribution, without rounding endpoints.
    var approximateMagnitude: Double {
        if bitCount > 1023 { return Double(description) ?? .greatestFiniteMagnitude }
        if let n = int128 { return Double(n) }
        return Double(description)!
    }

    private static func complement(_ bytes: [UInt8]) -> [UInt8] {
        var carry = 1
        return bytes.map { b in
            carry += Int(~b)
            defer { carry >>= 8 }
            return UInt8(truncatingIfNeeded:carry)
        }
    }

    init(signed bytes: [UInt8]) {
        let neg = (bytes.last ?? 0) >= 128
        self.init(magnitude:neg ? Self.complement(bytes) : bytes,negative:neg)
    }

    var signed: [UInt8] {
        var result = negative ? Self.complement(bytes) : bytes
        if result.isEmpty || ((result.last! >= 128) != negative) { result.append(negative ? 255 : 0) }
        return result
    }
}
