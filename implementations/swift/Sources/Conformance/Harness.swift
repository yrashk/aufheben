import Foundation
import Aufheben

private enum Problem: Error { case unsupported, malformed, mismatch(String,Int), noCases, counterexample }

// Keep integers exact and preserve Double tokens at the probability endpoints.
private enum JSON: Decodable, Equatable {
    case null, bool(Bool), int(Int64), float(Double), string(String), array([JSON]), object([String:JSON])

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() { self = .null }
        else if let b = try? box.decode(Bool.self) { self = .bool(b) }
        else if let i = try? box.decode(Int64.self) {
            if i == 0, let f = try? box.decode(Double.self), f.sign == .minus { self = .float(f) }
            else { self = .int(i) }
        }
        else if let f = try? box.decode(Double.self) { self = .float(f) }
        else if let s = try? box.decode(String.self) { self = .string(s) }
        else if let a = try? box.decode([JSON].self) { self = .array(a) }
        else { self = .object(try box.decode([String:JSON].self)) }
    }

    subscript(_ key: String) -> JSON {
        if case .object(let fields) = self { return fields[key] ?? .null }
        return .null
    }
    var list: [JSON]? { if case .array(let a) = self { return a }; return nil }
    var text: String? { if case .string(let s) = self { return s }; return nil }
    var number: Int128? {
        if case .int(let n) = self { return Int128(n) }
        if let a = list, a.count == 2, a[0].text == "integer", let s = a[1].text { return Int128(s) }
        return nil
    }
    var wide: WideInteger? {
        if let n = number { return WideInteger(n) }
        if let a = list, a.count == 2, a[0].text == "integer", let s = a[1].text { return WideInteger(s) }
        return nil
    }
    var usesWide: Bool {
        let kind = self["kind"].text
        return (kind == "integer" || kind == "dependent") &&
            (self["lo"].number == nil || self["hi"].number == nil)
    }
    static func wire(_ n: WideInteger) -> JSON {
        if let x = n.int128 { return .wire(x) }
        return .array([.string("integer"),.string(n.description)])
    }
    var double: Double? {
        if case .float(let x) = self { return x }
        return number.map(Double.init)
    }
    static func wire(_ n: Int128) -> JSON {
        n.magnitude >= 1<<63 ? .array([.string("integer"),.string(String(n))]) : .int(Int64(n))
    }
    var encoded: String {
        switch self {
        case .null: "null"
        case .bool(let b): String(b)
        case .int(let i): String(i)
        case .float(let f): String(f)
        case .string(let s): String(decoding: try! JSONEncoder().encode(s),as: UTF8.self)
        case .array(let a): "[" + a.map(\.encoded).joined(separator: ",") + "]"
        case .object(let o):
            "{" + o.map { JSON.string($0.key).encoded + ":" + $0.value.encoded }.joined(separator: ",") + "}"
        }
    }

    var shape: SpanLabel {
        switch self["kind"].text {
        case "tuple": .tuple(self["parts"].list!.map(\.shape))
        case "branch": .branch(self["parts"].list!.map(\.shape))
        case "sequence": .sequence(self["element"].shape)
        // Probability constrains the leaf without changing its enclosing tuple label.
        case "weighted": .named("boolean")
        default: .named(self["kind"].text!)
        }
    }

    static func bytes(_ value: [UInt8]) -> JSON {
        .array([.string("bytes"),.string(Data(value).base64EncodedString())])
    }

    static func floating(_ x: Double) -> JSON {
        if !x.isFinite || (x == 0 && x.sign == .minus) {
            return .array([.string("float"),.wire(Int128(x.bitPattern))])
        }
        return .float(x)
    }

    // The portable observer uses the pinned frontend's generator and primitive labels.
    private static func childLabels(_ span: ChildSpan) -> [JSON] {
        let labels = span.kind == .integer ? ["12151622342271564127","4292566895643532246"]
            : ["11831254163728645249","14264759746430117512"]
        return labels.map { .array([.string($0), .int(Int64(span.range.lowerBound)),
                                    .int(Int64(span.range.upperBound)), .bool(false)]) }
    }

    static func choice(_ node: Node) -> JSON {
        switch node {
        case .clone(let children, let spans):
            .object(["type": .string("clone"), "value": .array(children.map(choice)), "was_forced": .bool(false),
                     "constraints": .object(["spans": .array(spans.flatMap(childLabels))])])
        case .floating(let bits,let r,let minimum):
            .object(["type":.string("float"),"value":.floating(Double(bitPattern:bits)),"was_forced":.bool(false),
                     "constraints":.object(["min_value":.floating(r.lowerBound),"max_value":.floating(r.upperBound),
                                            "allow_nan":.bool(r.lowerBound == -.infinity && r.upperBound == .infinity),
                                            "allow_infinity":.bool(r.lowerBound == -.infinity || r.upperBound == .infinity),
                                            "smallest_nonzero_magnitude":.float(minimum)])])
        case .bytes(let data,let r):
            .object(["type":.string("bytes"),"value":.bytes(data),"was_forced":.bool(false),
                     "constraints":.object(["min_size":.int(Int64(r.lowerBound)),"max_size":.int(Int64(r.upperBound))])])
        case .string(let xs,let r,let intervals):
            .object(["type":.string("string"),"value":.string(String(decoding:xs,as:UTF32.self)),"was_forced":.bool(false),
                     "constraints":.object(["min_size":.int(Int64(r.lowerBound)),"max_size":.int(Int64(r.upperBound)),
                       "intervals":.array(intervals.map { .array([.int(Int64($0.lowerBound)),.int(Int64($0.upperBound))]) })])])
        case .wide(let n,let r):
            .object(["type":.string("integer"),"value":.wire(n),"was_forced":.bool(false),
                     "constraints":.object(["min_value":.wire(r.lowerBound),"max_value":.wire(r.upperBound),
                                            "shrink_towards":.int(0),"weights":.null])])
        case .integer(let n,let r):
            .object(["type":.string("integer"),"value":.wire(n),"was_forced":.bool(false),
                     "constraints":.object(["min_value":.wire(r.lowerBound),"max_value":.wire(r.upperBound),
                                            "shrink_towards":.int(0),"weights":.null])])
        case .continuation(let b,let p,let forced):
            .object(["type":.string("boolean"),"value":.bool(b),"was_forced":.bool(forced),
                     "constraints":.object(["p":.float(p)])])
        case .boolean(let b,let p):
            .object(["type":.string("boolean"),"value":.bool(b),"was_forced":.bool(p == 0 || p == 1),
                     "constraints":.object(["p":.float(p)])])
        }
    }
}

public indirect enum IntegerTree: Sendable {
    case leaf(Int128)
    case pair(IntegerTree,IntegerTree)

    fileprivate var wire: JSON {
        switch self {
        case .leaf(let n): .wire(n)
        case let .pair(a,b): .array([a.wire,b.wire])
        }
    }
}

public struct Harness {
    let clone: (Draws) throws -> Draws
    let floating: (Draws, Int, ClosedRange<Double>) throws -> Double
    let bytes: (Draws, ClosedRange<Int>) throws -> [UInt8]
    let text: (Draws, ClosedRange<Int>, ScalarDomain) throws -> String
    let address: (Draws, IPRange) throws -> IPAddress
    let uuid: (Draws, Int?, Bool) throws -> UUID
    let tree: (Draws,Int,Int,ClosedRange<Int128>) throws -> IntegerTree
    let integer: (Draws, ClosedRange<Int128>) throws -> Int128
    let wide: (Draws, ClosedRange<WideInteger>) throws -> WideInteger
    let boolean: (Draws, Double) throws -> Bool
    let bounds: ClosedRange<Int128>

    public init(bounds: ClosedRange<Int128> = Int128.min...Int128.max,
                clone: @escaping (Draws) throws -> Draws = { try $0.clone() },
                floating: @escaping (Draws, Int, ClosedRange<Double>) throws -> Double = { try $0.floatingPoint(width:$1,in:$2) },
                bytes: @escaping (Draws, ClosedRange<Int>) throws -> [UInt8] = { try $0.bytes($1) },
                text: @escaping (Draws, ClosedRange<Int>, ScalarDomain) throws -> String = { try $0.text($1,from:$2) },
                address: @escaping (Draws, IPRange) throws -> IPAddress = { try $0.ipAddress($1) },
                uuid: @escaping (Draws, Int?, Bool) throws -> UUID = { try $0.uuid(version: $1, allowNil: $2) },
                integer: @escaping (Draws, ClosedRange<Int128>) throws -> Int128 = { try $0.integer($1) },
                wide: @escaping (Draws, ClosedRange<WideInteger>) throws -> WideInteger = { try $0.wideInteger($1) },
                boolean: @escaping (Draws, Double) throws -> Bool = { try $0.boolean($1) },
                tree: @escaping (Draws,Int,Int,ClosedRange<Int128>) throws -> IntegerTree = { tc,d,n,r in
                    try tc.binaryTree(depth:d,leaves:n,leaf:{ .leaf(try tc.integer(r)) },branch:IntegerTree.pair)
                }) {
        self.clone = clone
        self.floating = floating
        self.bytes = bytes
        self.text = text
        self.address = address
        self.uuid = uuid
        self.tree = tree
        self.bounds = bounds
        self.integer = integer
        self.wide = wide
        self.boolean = boolean
    }

    private func validate(_ p: JSON, replay: Bool = false) throws {
        switch p["kind"].text {
        case "streams":
            guard p["steps"].list != nil else { throw Problem.malformed }
        case "binary","text":
            guard let a = p["minimum"].number, let b = p["maximum"].number,
                  0 <= a, a <= b, b <= 1<<22 else { throw Problem.unsupported }
        case "float":
            guard let width = p["width"].number, width == 32 || width == 64,
                  (p["lo"] == .null || p["lo"].double != nil), (p["hi"] == .null || p["hi"].double != nil),
                  (p["lo"].double ?? -Double.infinity) <= (p["hi"].double ?? Double.infinity)
            else { throw Problem.malformed }
        case "characters":
            guard let a = p["min_codepoint"].number, let b = p["max_codepoint"].number,
                  0 <= a, a <= b, b <= 0x10ffff, p["codec"].text != nil else { throw Problem.malformed }
        case "ipv4":
            if p["base"] != .null || p["prefix"] != .null {
                guard let base = p["base"].number, UInt32(exactly:base) != nil,
                      let prefix = p["prefix"].number, (0...32).contains(prefix),
                      base & ((1 << (32 - prefix)) - 1) == 0 else { throw Problem.malformed }
            }
        case "ipv6":
            guard case .bool = p["mixed"] else { throw Problem.malformed }
        case "uuid":
            guard let v = p["version"].number, (0...5).contains(v),
                  case let .bool(nilOK) = p["allow_nil"], !nilOK || v == 0 else { throw Problem.malformed }
        case "tree":
            guard let d = p["depth"].number, (0...1024).contains(d),
                  let n = p["leaves"].number, (1...Int128(Int.max)).contains(n),
                  let lo = p["lo"].number, let hi = p["hi"].number,
                  lo <= hi, bounds.contains(lo), bounds.contains(hi) else { throw Problem.unsupported }
        case "constant":
            guard p["value"] != .null else { throw Problem.malformed }
        case "sample","permutation":
            guard let values = p["values"].list, !values.isEmpty || p["kind"].text == "permutation" else {
                throw Problem.malformed
            }
        case "list","sequence","dict","subsequence","unique","set":
            guard let lo = p["minimum"].number, let hi = p["maximum"].number,
                  0 <= lo, lo <= hi, hi <= 1024 else { throw Problem.unsupported }
            if ["list","unique","set"].contains(p["kind"].text) {
                guard let a = p["lo"].number, let b = p["hi"].number, a <= b,
                      bounds.contains(a), bounds.contains(b) else { throw Problem.unsupported }
            } else if p["kind"].text == "sequence" {
                try validate(p["element"])
            } else {
                guard let values = p["values"].list, hi <= values.count else { throw Problem.malformed }
                if p["kind"].text == "dict", Set(values.compactMap(\.text)).count != values.count {
                    throw Problem.unsupported
                }
            }
        case "integer","affine","dependent","filter","flatmap":
            if p.usesWide {
                guard let a = p["lo"].wide, let b = p["hi"].wide, a <= b else { throw Problem.unsupported }
                for k in ["fail_at","fail_through"] where p[k] != .null && p[k].wide == nil {
                    throw Problem.unsupported
                }
                if p["multiple_of"] != .null {
                    guard let divisor = p["multiple_of"].number, divisor.magnitude <= UInt64.max else {
                        throw Problem.unsupported
                    }
                }
                // Only shrinking needs to translate this interval into Int128
                // distances. Replay checks the recorded value directly.
                if !replay, p["fail_at"] != .null {
                    guard let span = (b-a).int128, span < Int128.max else {
                        throw Problem.unsupported
                    }
                }
                return
            }
            guard let lo = p["lo"].number, let hi = p["hi"].number,
                  bounds.contains(lo), bounds.contains(hi), lo <= hi else { throw Problem.unsupported }
            if p["kind"].text == "filter", (p["divisor"].number ?? 0) <= 0 { throw Problem.malformed }
            if p["kind"].text == "flatmap", lo < 0 || hi > 1024 { throw Problem.unsupported }
            for k in ["fail_at","fail_through","multiple_of","scale","offset"]
                where p[k] != .null && p[k].number == nil { throw Problem.unsupported }
            if p["kind"].text == "affine" {
                guard let a = p["scale"].number, let b = p["offset"].number else { throw Problem.malformed }
                for x in [lo,hi] {
                    let (n,over) = x.multipliedReportingOverflow(by:a)
                    if over || n.addingReportingOverflow(b).overflow { throw Problem.unsupported }
                }
            }
        case "boolean": break
        case "weighted":
            guard let prob = p["p"].double, (0...1).contains(prob) else { throw Problem.malformed }
        case "counted","counted-sum":
            guard p["lo"].number == 0, let hi = p["hi"].number, hi >= 0,
                  Int(exactly: hi) != nil, replay || hi <= 1024 else {
                throw Problem.malformed
            }
        case "tuple","branch":
            guard let parts = p["parts"].list, !parts.isEmpty || p["kind"].text == "tuple" else { throw Problem.malformed }
            for part in parts { try validate(part) }
        default: throw Problem.unsupported
        }
    }

    private func draw(_ p: JSON, _ tc: Draws) throws -> JSON {
        switch p["kind"].text {
        case "binary","text":
            let size = Int(p["minimum"].number!)...Int(p["maximum"].number!)
            if p["kind"].text == "binary" { return .bytes(try bytes(tc,size)) }
            let domain = p["alphabet"].text.map { ScalarDomain(alphabet:$0) } ?? .unicode
            return .string(try text(tc,size,domain))
        case "float":
            let width = Int(p["width"].number!)
            var lo = p["lo"].double ?? -Double.infinity
            var hi = p["hi"].double ?? Double.infinity
            if p["lo_open"] == .bool(true) { lo = width == 32 ? Double(Float(lo).nextUp) : lo.nextUp }
            if p["hi_open"] == .bool(true) { hi = width == 32 ? Double(Float(hi).nextDown) : hi.nextDown }
            guard lo <= hi else { throw Problem.malformed }
            let value = try floating(tc,width,lo...hi)
            return .array([.string("f64"),.string(String(format:"%016llx",value.bitPattern))])
        case "characters":
            let domain = try ScalarDomain(codec:p["codec"].text!,
                range:UInt32(p["min_codepoint"].number!)...UInt32(p["max_codepoint"].number!),
                include:p["include_characters"].text ?? "", exclude:p["exclude_characters"].text ?? "")
            return .string(try text(tc,1...1,domain))
        case "ipv4","ipv6":
            let range: IPRange
            if p["kind"].text == "ipv6" { range = p["mixed"] == .bool(true) ? .mixed : .ipv6 }
            else if let base = p["base"].number {
                range = .subnet(base: UInt32(base), prefix: Int(p["prefix"].number!))
            } else { range = .ipv4 }
            switch try address(tc,range) {
            case .ipv4(let x):
                return .string([24,16,8,0].map { String((x >> $0) & 255) }.joined(separator: "."))
            case .ipv6(let x):
                let hex = String(x,radix:16)
                return .string(String(repeating:"0",count:32-hex.count) + hex)
            }
        case "uuid":
            let v = Int(p["version"].number!)
            let value = try uuid(tc,v == 0 ? nil : v,p["allow_nil"] == .bool(true))
            return .string(value.uuidString.lowercased().replacingOccurrences(of:"-",with:""))
        case "tree":
            return try tree(tc,Int(p["depth"].number!),Int(p["leaves"].number!),
                            p["lo"].number!...p["hi"].number!).wire
        case "constant": return tc.grouped(.constant) { p["value"] }
        case "sample": return try tc.sampled(p["values"].list!,using:integer)
        case "filter":
            let range = p["lo"].number!...p["hi"].number!
            return .wire(try tc.filtered({ try integer(tc,range) },keeping: { $0 % p["divisor"].number! != 0 }))
        case "flatmap":
            let n = try integer(tc,p["lo"].number!...p["hi"].number!)
            let flags = try tc.list(Int(n)...Int(n)) { JSON.bool(try boolean(tc,0.5)) }
            return .array([.wire(n),.array(flags)])
        case "unique","set":
            let size = Int(p["minimum"].number!)...Int(p["maximum"].number!)
            var seen = Set<Int128>()
            let values = try tc.list(size,accepting:{ seen.insert($0).inserted }) {
                try integer(tc,p["lo"].number!...p["hi"].number!)
            }
            if p["kind"].text == "set" { return .array([.string("set"),.array(values.sorted().map(JSON.wire))]) }
            return .array(values.map(JSON.wire))
        case "branch":
            let parts = p["parts"].list!
            return try tc.grouped(p.shape) {
                try draw(parts[tc.branchIndex(count:parts.count,using:integer)],tc)
            }
        case "list","sequence":
            let size = Int(p["minimum"].number!)...Int(p["maximum"].number!)
            return try tc.grouped(p.shape) {
                .array(try tc.list(size) {
                    if p["kind"].text == "sequence" { return try draw(p["element"],tc) }
                    return .wire(try integer(tc,p["lo"].number!...p["hi"].number!))
                })
            }
        case "permutation","subsequence","dict":
            let values = p["values"].list!
            let size = p["kind"].text == "permutation" ? values.count...values.count :
                Int(p["minimum"].number!)...Int(p["maximum"].number!)
            if p["kind"].text == "dict" {
                let pairs = try tc.withoutReplacement(from:values.count,size:size,using:integer) { i in
                    (values[i].text!,JSON.bool(try boolean(tc,0.5)))
                }
                return .object(Dictionary(uniqueKeysWithValues:pairs))
            }
            var indices = try tc.withoutReplacement(from:values.count,size:size,using:integer) { $0 }
            if p["kind"].text == "subsequence" { indices.sort() }
            return .array(indices.map { values[$0] })
        case "dependent":
            // Keep the same generator type even if the third interval
            // happens to fit into Int128 after drawing the endpoints.
            func triple<T: Comparable>(_ interval: ClosedRange<T>,
                using draw: (Draws, ClosedRange<T>) throws -> T,
                encode: (T) -> JSON) throws -> JSON {
                let a = try draw(tc,interval)
                let b = try draw(tc,interval)
                let c = try draw(tc,min(a,b)...max(a,b))
                return .array([encode(a),encode(b),encode(c)])
            }
            if p.usesWide {
                return try triple(p["lo"].wide!...p["hi"].wide!, using:wide, encode:JSON.wire)
            }
            return try triple(p["lo"].number!...p["hi"].number!, using:integer, encode:JSON.wire)
        case "counted","counted-sum":
            return .array(try tc.countedIntegers(upTo: Int(p["hi"].number!),
                sized: p["sized"] == .bool(true), using: integer).map(JSON.wire))
        case "tuple":
            return try tc.grouped(p.shape) { .array(try p["parts"].list!.map { try draw($0,tc) }) }
        case "affine":
            return try tc.grouped(.mapped) {
                let x = try integer(tc,p["lo"].number!...p["hi"].number!)
                return .wire(x * p["scale"].number! + p["offset"].number!)
            }
        case "boolean","weighted": return .bool(try boolean(tc,p["p"].double ?? 0.5))
        default:
            if p.usesWide { return .wire(try wide(tc,p["lo"].wide!...p["hi"].wide!)) }
            let x = try integer(tc,p["lo"].number!...p["hi"].number!)
            return .wire(x)
        }
    }

    private func run(_ request: JSON, budget: Int = 32) throws -> JSON {
        let p = request["program"], replay = request["op"].text == "replay"
        try validate(p,replay:replay)
        // Structural, sized, address and UUID tape probes fail unconditionally.
        // A removed predicate cannot reproduce an earlier counterexample.
        if replay, p["fail_at"] == .null, !["tuple", "tree", "ipv4", "ipv6", "uuid", "binary", "text", "characters", "float"].contains(p["kind"].text ?? "") {
            throw EngineError.invalidTape
        }
        if p["kind"].text == "list", p["fail_at"] != .null {
            guard let target = p["fail_at"].number, let lo = p["minimum"].number,
                  let hi = p["maximum"].number, replay || (p["lo"].number == 0 && target > 0 &&
                  (lo < hi || lo == 2 && hi == 2)) else { throw Problem.unsupported }
        }
        guard replay || (request["op"].text ?? "run") == "run",
              let seed = UInt64(exactly: request["seed"].number ?? 0),
              let count = Int(exactly: request["budget"].number ?? Int128(budget)),
              !replay || request["blob"].text != nil else { throw Problem.malformed }
        let byTotal = p["kind"].text == "counted-sum"
        let unitSum = byTotal && !replay && p["shrink"] == .bool(true) && p["fail_at"].number == 1
        if byTotal && !replay {
            let hi = p["hi"].number!
            let plain = p["shrink"] == .bool(false) && (1...10).contains(hi) && count <= 24
            let empty = p["shrink"] == .bool(true) && p["fail_at"].number == 0 && hi <= 65
            let unitOK = unitSum && (1...10).contains(hi) && p["even_only"] != .bool(true)
                && (p["multiple_of"].number ?? 1) == 1
            guard p["fail_at"].number != nil, count >= 1, plain || empty || unitOK else {
                throw Problem.unsupported
            }
        }
        let opts = Options(seed: seed,budget: count,suppressFilter: p["suppress_filter"] == .bool(true),
                           shrink: (!byTotal && p["kind"].text != "streams") || p["shrink"] == .bool(true),
                           reproduce: replay ? request["blob"].text : nil)
        var events = [JSON](), draws = JSON.null
        var replayBlob: String?
        var unsupportedPacket = false
        func observe(_ event: Event) {
            if unitSum && event.phase == .generate && event.verdict == .fail {
                unsupportedPacket = draws.list?.dropFirst().first?.number != 1
            }
            if replay && event.verdict == .pass { replayBlob = event.blob }
            if event.verdict == .interrupted && (byTotal || p["kind"].text == "counted") {
                draws = .array(event.nodes.compactMap { node in
                    if case let .integer(x,_) = node { return JSON.wire(x) }
                    return nil
                })
            }
            var item: [String:JSON] = [
                "phase":.string(event.phase.rawValue),"verdict":.string(event.verdict.rawValue),"draws":draws,
                "choice_nodes":event.phase == .unreported ? .null : .array(event.nodes.map(JSON.choice))]
            if event.phase == .shrink { item["accepted"] = .bool(event.accepted) }
            events.append(.object(item))
        }
        var result = JSON.object(["status":.string("pass")])
        do {
            let failure = try check(opts,observe: observe) { tc in
                draws = .array([])
                if p["kind"].text == "streams" {
                    var streams = [tc], values = [JSON](), sum = WideInteger(0)
                    defer { draws = .array(values) }
                    for step in p["steps"].list! {
                        guard let xs = step.list, xs.count >= 2, let index = xs[1].number,
                              let i = Int(exactly: index), streams.indices.contains(i) else { throw Problem.malformed }
                        let owner = streams[i]
                        switch xs[0].text {
                        case "clone": streams.append(try clone(owner))
                        case "boolean":
                            let flag = try boolean(owner,0.5)
                            values.append(.bool(flag))
                            if flag { sum = sum + WideInteger(1) }
                        case "int":
                            guard xs.count == 2 || xs.count == 4,
                                  let lo = (xs.count == 4 ? xs[2] : p["lo"]).wide,
                                  let hi = (xs.count == 4 ? xs[3] : p["hi"]).wide,
                                  lo <= hi else { throw Problem.malformed }
                            let x = try wide(owner,lo...hi)
                            values.append(.wire(x))
                            sum = sum + x
                        default: throw Problem.malformed
                        }
                    }
                    if let first = p["fail_at"].wide, first <= sum && sum <= (p["fail_through"].wide ?? sum) {
                        throw Problem.counterexample
                    }
                    return
                }
                let value = try draw(p,tc)
                draws = byTotal || p["kind"].text == "counted" || p["kind"].text == "dependent" ? value : .array([value])
                if p["kind"].text == "list", let threshold = p["fail_at"].number {
                    var sum: Int128 = 0
                    for item in value.list! {
                        let (next,overflow) = sum.addingReportingOverflow(item.number!)
                        if overflow { throw Problem.unsupported }
                        sum = next
                    }
                    if sum >= threshold && sum <= (p["fail_through"].number ?? sum) {
                        throw Problem.counterexample
                    }
                    return
                }
                var subject = p["kind"].text == "counted" ? value.list?.first : value
                if byTotal {
                    // Both the count and each reading fit a nonnegative Int.
                    var total: Int128 = 0
                    for reading in value.list!.dropFirst() {
                        guard let n = reading.number else { throw Problem.malformed }
                        total += n
                    }
                    subject = .wire(total)
                }
                if p.usesWide, let x = subject?.wide {
                    if p["even_only"] == .bool(true) { try tc.assume(x.isMultiple(of:2)) }
                    if let k = p["multiple_of"].number, k != 0 { try tc.assume(x.isMultiple(of:UInt64(k.magnitude))) }
                    if let first = p["fail_at"].wide {
                        if first <= x && x <= (p["fail_through"].wide ?? x) { throw Problem.counterexample }
                        return
                    }
                } else if let x = subject?.number {
                    if p["even_only"] == .bool(true) { try tc.assume(x%2 == 0) }
                    if let k = p["multiple_of"].number, k != 0 && k != -1 { try tc.assume(x%k == 0) }
                    if let first = p["fail_at"].number {
                        if first <= x && x <= (p["fail_through"].number ?? x) { throw Problem.counterexample }
                        return
                    }
                }
                if replay && p["fail_at"] == .null { throw Problem.counterexample }
            }
            if unsupportedPacket { throw Problem.unsupported }
            if let failure {
                guard case Problem.counterexample = failure.error else { throw failure.error }
                if replay { return .object(["event":events.last!,"blob":.string(failure.blob)]) }
                result = .object(["status":.string("fail"),"draws":draws,"blob":.string(failure.blob)])
            }
        } catch EngineError.filterTooMuch {
            result = .object(["status":.string("health_check"),"check":.string("filter_too_much")])
        } catch EngineError.unsatisfiable {
            result = .object(["status":.string("unsatisfiable")])
        }
        if replay, let replayBlob { return .object(["event":events.last!,"blob":.string(replayBlob)]) }
        if replay { throw EngineError.invalidTape }
        return .object(["trace":.array(events),"result":result])
    }

    func response(to line: String, decoder: JSONDecoder = JSONDecoder()) throws -> String {
        try run(decoder.decode(JSON.self, from: Data(line.utf8))).encoded
    }

    public func main() throws {
        let paths = CommandLine.arguments.dropFirst()
        let decoder = JSONDecoder()
        if paths.isEmpty {
            while let line = readLine() {
                do { print(try response(to: line, decoder: decoder)) }
                catch { print(JSON.object(["error":.string(String(describing:error))]).encoded) }
                fflush(nil)
            }
            return
        }
        var runs = 0, calls = 0, replays = 0, skipped = 0
        for path in paths {
            let doc = try decoder.decode(JSON.self,from: Data(contentsOf: URL(fileURLWithPath:path)))
            guard let rows = doc["runs"].list else { throw Problem.malformed }
            let count = Int(doc["settings"]["test_cases"].number ?? 32)
            for (i,row) in rows.enumerated() {
                let out: JSON
                do { out = try run(row,budget:count) }
                catch Problem.unsupported { skipped += 1; continue }
                let actual = try decoder.decode(JSON.self,from: Data(out.encoded.utf8))
                guard actual["trace"] == row["trace"], actual["result"] == row["result"],
                      let trace = row["trace"].list else { throw Problem.mismatch(path,i) }
                runs += 1
                calls += trace.count
                if let blob = row["result"]["blob"].text {
                    let replay = try run(.object(["program":row["program"],"op":.string("replay"),"blob":.string(blob)]))
                    let r = try decoder.decode(JSON.self,from: Data(replay.encoded.utf8))
                    guard r["event"] == trace.last, r["blob"].text == blob else { throw Problem.mismatch(path,i) }
                    replays += 1
                }
            }
        }
        guard runs > 0 else { throw Problem.noCases }
        print(runs,"runs",calls,"callbacks",replays,"replays",skipped,"unsupported")
    }
}
