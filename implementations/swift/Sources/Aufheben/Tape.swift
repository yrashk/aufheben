import Foundation
import CZlib

public enum Value: Hashable, Sendable {
    case floating(UInt64)
    case bytes([UInt8])
    case string([UInt32])
    case integer(Int128)
    case boolean(Bool)
    case clone([Value])
    case wide(WideInteger)

    static func exact(_ n: WideInteger) -> Value { n.int128.map(Value.integer) ?? .wide(n) }
    var wideValue: WideInteger? {
        switch self {
        case .integer(let n): WideInteger(n)
        case .wide(let n): n
        default: nil
        }
    }
}

enum Tape {
    static let limit = 16 << 20

    static func encode(_ values: [Value]) -> String {
        var raw = [UInt8]()
        func put(_ x: Int) {
            for i in 0..<4 { raw.append(UInt8(truncatingIfNeeded: x >> (8*i))) }
        }
        func records(_ values: [Value]) {
            put(values.count)
            for v in values {
                switch v {
                case .floating(let bits):
                    raw.append(2)
                    for i in 0..<8 { raw.append(UInt8(truncatingIfNeeded:bits >> (8*i))) }
                case .bytes(let bytes):
                    raw.append(3)
                    put(bytes.count)
                    raw += bytes
                case .string(let scalars):
                    raw.append(4)
                    put(scalars.count)
                    for scalar in scalars { put(Int(scalar)) }
                case .clone(let children): raw.append(5); records(children)
                case .boolean(let b): raw += [1,b ? 1 : 0]
                case .wide(let n):
                    let bytes = n.signed
                    raw += [0,10]
                    put(bytes.count)
                    raw += bytes
                case .integer(let n):
                    raw += [0,10]
                    let size = (128 - (n < 0 ? ~n : n).leadingZeroBitCount)/8 + 1
                    put(size)
                    for i in 0..<size { raw.append(UInt8(truncatingIfNeeded: n >> (8*i))) }
                }
            }
        }
        records(values)
        if let block = ShortDeflate.encode(raw) {
            let bytes = block.count < raw.count ? [1] + block : [0] + raw
            return Data(bytes).base64EncodedString()
        }
        var count = UInt(raw.count)
        var packed = [UInt8](repeating: 0,count: raw.count)
        if compress(&packed,&count,raw,UInt(raw.count)) == Z_OK && count < raw.count {
            return Data([1]+packed.prefix(Int(count))).base64EncodedString()
        }
        return Data([0]+raw).base64EncodedString()
    }

    static func decode(_ blob: String) throws -> [Value] {
        guard blob.utf8.count <= 2*limit, let data = Data(base64Encoded: blob),
              let header = data.first, header < 2 else { throw EngineError.invalidTape }
        var raw = Array(data.dropFirst())
        if header == 1 {
            var capacity = min(limit,max(1024,raw.count*4))
            while true {
                var count = UInt(capacity)
                var out = [UInt8](repeating: 0,count: capacity)
                let rc = uncompress(&out,&count,raw,UInt(raw.count))
                if rc == Z_OK {
                    raw = Array(out.prefix(Int(count)))
                    break
                }
                guard rc == Z_BUF_ERROR && capacity < limit else { throw EngineError.invalidTape }
                capacity = min(limit,capacity*2)
            }
        }
        var pos = 0
        func byte() throws -> UInt8 {
            guard pos < raw.count else { throw EngineError.invalidTape }
            defer { pos += 1 }
            return raw[pos]
        }
        func length() throws -> Int {
            var n = 0
            for i in 0..<4 { n |= Int(try byte()) << (8*i) }
            return n
        }
        func records(_ depth: Int) throws -> [Value] {
            guard depth <= 100 else { throw EngineError.invalidTape }
            let count = try length()
            guard raw.count <= limit, count <= min(1<<20,(raw.count-pos)/2) else {
                throw EngineError.invalidTape
            }
            var values = [Value]()
            for _ in 0..<count {
                let kind = try byte()
                if kind == 5 { values.append(.clone(try records(depth+1))); continue }
                if kind == 2 {
                    var bits: UInt64 = 0
                    for i in 0..<8 { bits |= UInt64(try byte()) << (8*i) }
                    values.append(.floating(bits))
                    continue
                }
                if kind == 3 {
                    let n = try length()
                    guard n <= raw.count-pos else { throw EngineError.invalidTape }
                    values.append(.bytes(Array(raw[pos..<pos+n])))
                    pos += n
                    continue
                }
                if kind == 4 {
                    let n = try length()
                    guard n <= (raw.count-pos)/4 else { throw EngineError.invalidTape }
                    var xs = [UInt32]()
                    xs.reserveCapacity(n)
                    for _ in 0..<n {
                        let x = UInt32(try length())
                        guard Unicode.Scalar(x) != nil else { throw EngineError.invalidTape }
                        xs.append(x)
                    }
                    values.append(.string(xs))
                    continue
                }
                let tag = try byte()
                if kind == 1 { values.append(.boolean(tag != 0)); continue }
                guard kind == 0, tag <= 10 else { throw EngineError.invalidTape }
                let size = tag == 10 ? try length() : 1 << (tag%5)
                guard pos+size <= raw.count else { throw EngineError.invalidTape }
                if size > 16 || (tag == 9 && raw[pos+size-1] >= 128) {
                    var bytes = Array(raw[pos..<pos+size])
                    if tag == 9 { bytes.append(0) }
                    values.append(.exact(WideInteger(signed:bytes)))
                    pos += size
                    continue
                }
                let negative = (tag < 5 || tag == 10) && size > 0 && raw[pos+size-1] >= 128
                var n: Int128 = negative ? -1 : 0
                for b in raw[pos..<pos+size].reversed() { n = n << 8 | Int128(b) }
                guard negative || n >= 0 else { throw EngineError.invalidTape }
                pos += size
                values.append(.integer(n))
            }
            return values
        }
        return try records(0)
    }
}
