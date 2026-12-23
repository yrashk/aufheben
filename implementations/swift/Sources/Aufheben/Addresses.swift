import Foundation

public enum IPAddress: Equatable, Sendable {
    case ipv4(UInt32)
    case ipv6(UInt128)
}

public enum IPRange: Sendable {
    case ipv4
    case subnet(base: UInt32, prefix: Int)
    case ipv6
    case mixed
}

// Ordered special-purpose networks and host widths from Hegel's special.rs.
// See LICENSE.hegel. IPv6 offsets can span up to 121 bits.
private let v4: [(UInt32, Int)] = [
    (0x00000000, 24),
    (0x0a000000, 24),
    (0x64400000, 22),
    (0x7f000000, 24),
    (0xa9fe0000, 16),
    (0xac100000, 20),
    (0xc0000000, 8),
    (0xc0000000, 3),
    (0xc0000008, 0),
    (0xc0000009, 0),
    (0xc000000a, 0),
    (0xc00000aa, 0),
    (0xc00000ab, 0),
    (0xc0000200, 8),
    (0xc01fc400, 8),
    (0xc034c100, 8),
    (0xc0586300, 8),
    (0xc0a80000, 16),
    (0xc0af3000, 8),
    (0xc6120000, 17),
    (0xc6336400, 8),
    (0xcb007100, 8),
    (0xf0000000, 28),
    (0xffffffff, 0),
]
private let v6: [(UInt128, Int)] = [
    (0x00000000000000000000000000000001, 0),
    (0x00000000000000000000000000000000, 0),
    (0x00000000000000000000ffff00000000, 32),
    (0x0064ff9b000000000000000000000000, 32),
    (0x0064ff9b000100000000000000000000, 80),
    (0x01000000000000000000000000000000, 64),
    (0x20010000000000000000000000000000, 105),
    (0x20010000000000000000000000000000, 96),
    (0x20010001000000000000000000000001, 0),
    (0x20010001000000000000000000000002, 0),
    (0x20010002000000000000000000000000, 80),
    (0x20010003000000000000000000000000, 96),
    (0x20010004011200000000000000000000, 80),
    (0x20010010000000000000000000000000, 100),
    (0x20010020000000000000000000000000, 100),
    (0x20010db8000000000000000000000000, 96),
    (0x20020000000000000000000000000000, 112),
    (0x2620004f800000000000000000000000, 80),
    (0xfc000000000000000000000000000000, 121),
    (0xfe800000000000000000000000000000, 118),
]

extension Draws {
    // Keep the field on the tape without allowing mutation to copy it separately.
    private func field(_ high: Int128, from low: Int128 = 0) throws -> Int128 {
        try integer(low...high, recordSpans: false)
    }

    private func words() throws -> UInt128 {
        let hi = try field(Int128(UInt64.max))
        let lo = try field(Int128(UInt64.max))
        return UInt128(hi) << 64 | UInt128(lo)
    }

    /// Address bits in network order, most significant octet first.
    public func ipAddress(_ range: IPRange = .mixed) throws -> IPAddress {
        switch range {
        case .mixed:
            return try ipAddress(field(1) == 0 ? .ipv4 : .ipv6)
        case let .subnet(base, prefix):
            guard (0...32).contains(prefix) else { throw EngineError.invalidSettings }
            let mask = (Int128(1) << (32 - prefix)) - 1
            guard Int128(base) & mask == 0 else { throw EngineError.invalidSettings }
            return try .ipv4(UInt32(field(Int128(base) + mask, from: Int128(base))))
        case .ipv4:
            if try field(1) == 0 {
                var address: UInt32 = 0
                for _ in 0..<4 { address = try address << 8 | UInt32(field(255)) }
                return .ipv4(address)
            }
            let (base, bits) = v4[try Int(field(Int128(v4.count - 1)))]
            return try .ipv4(base + UInt32(field((1 << bits) - 1)))
        case .ipv6:
            if try field(1) == 0 { return try .ipv6(words()) }
            let (base, bits) = v6[try Int(field(Int128(v6.count - 1)))]
            return try .ipv6(base + UInt128(field((1 << bits) - 1)))
        }
    }

    /// A nil UUID can be requested only for an unversioned draw.
    public func uuid(version: Int? = nil, allowNil: Bool = false) throws -> UUID {
        if let version, allowNil || !(1...5).contains(version) { throw EngineError.invalidSettings }
        let bits: UInt128
        if try allowNil && flag(0.1, recordSpan: false) {
            bits = 0
        } else {
            var x = try words()
            if let version {
                x &= ~((UInt128(15) << 76) | (UInt128(3) << 62))
                x |= (UInt128(version) << 76) | (UInt128(2) << 62)
            } else if x == 0 { x = 1 }
            bits = x
        }
        return withUnsafeBytes(of: bits.bigEndian) { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}
