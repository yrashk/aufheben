public enum EngineError: Error { case invalidTape, invalidSettings, rejected, filterTooMuch, unsatisfiable, flaky }

public struct ChildSpan: Equatable, Sendable {
    public enum Kind: Sendable { case integer, boolean }
    public let kind: Kind
    public let range: Range<Int>
}

public enum Node: Equatable, Sendable {
    case clone([Node], [ChildSpan])
    case floating(UInt64, ClosedRange<Double>, Double)
    case bytes([UInt8], ClosedRange<Int>)
    case string([UInt32], ClosedRange<Int>, [ClosedRange<UInt32>])
    case integer(Int128, ClosedRange<Int128>)
    case wide(WideInteger, ClosedRange<WideInteger>)
    case boolean(Bool, Double)
    case continuation(Bool, Double, forced: Bool)

    public var value: Value {
        switch self {
        case .clone(let nodes,_): .clone(nodes.map(\.value))
        case .floating(let bits,_,_): .floating(bits)
        case .bytes(let data,_): .bytes(data)
        case .string(let scalars,_,_): .string(scalars)
        case .integer(let n,_): .integer(n)
        case .wide(let n,_): .exact(n)
        case .boolean(let b,_), .continuation(let b,_,_): .boolean(b)
        }
    }
}

public enum Phase: String, Sendable { case generate, unreported, shrink, final }
public enum Verdict: String, Sendable { case pass, reject, fail, interrupted }
public struct Event: Sendable {
    public let phase: Phase
    public let verdict: Verdict
    public let nodes: [Node]
    public let accepted: Bool
    public var blob: String { Tape.encode(nodes.map(\.value)) }
}

public struct Options: Sendable {
    public var seed: UInt64
    public var budget: Int
    public var suppressFilter: Bool
    public var shrink: Bool
    public var reproduce: String?

    public init(seed: UInt64, budget: Int = 100, suppressFilter: Bool = false,
                shrink: Bool = true, reproduce: String? = nil) {
        self.seed = seed
        self.budget = budget
        self.suppressFilter = suppressFilter
        self.shrink = shrink
        self.reproduce = reproduce
    }
}

public struct Failure: Sendable {
    public let error: any Error
    public let blob: String
}

private struct TreeOverflow: Error {}
private struct ExhaustedFilter: Error {}

public final class Draws {
    fileprivate var spans = Spans()
    private var integerLabel: SpanLabel? = .integer

    /// Associate the generator with the choices consumed by its body.
    public func grouped<T>(_ label: SpanLabel, _ body: () throws -> T) rethrows -> T {
        let start = nodes.count
        spans.begin(label)
        defer { spans.finish(label, start..<nodes.count) }
        return try body()
    }

    public func filtered<T>(_ draw: () throws -> T, keeping predicate: (T) -> Bool) throws -> T {
        for _ in 0..<3 {
            let value = try grouped(.attempt, draw)
            if predicate(value) { return value }
        }
        throw ExhaustedFilter()
    }

    public func sampled<T>(_ values: [T],
        using draw: (Draws, ClosedRange<Int128>) throws -> Int128 = { try $0.integer($1) }
    ) throws -> T {
        let previous = integerLabel
        defer { integerLabel = previous }
        integerLabel = .sample
        guard !values.isEmpty else { throw EngineError.invalidSettings }
        let index = try draw(self,0...Int128(values.count-1))
        guard let i = Int(exactly:index), values.indices.contains(i) else { throw EngineError.invalidSettings }
        return values[i]
    }

    public func branchIndex(count: Int,
        using draw: (Draws, ClosedRange<Int128>) throws -> Int128 = { try $0.integer($1) }
    ) throws -> Int {
        guard count > 0 else { throw EngineError.invalidSettings }
        let previous = integerLabel
        defer { integerLabel = previous }
        integerLabel = nil
        let index = try draw(self,0...Int128(count-1))
        guard let i = Int(exactly:index), (0..<count).contains(i) else { throw EngineError.invalidSettings }
        return i
    }

    private func more(_ index: Int, _ size: ClosedRange<Int>, stop: Bool = false) throws -> Bool {
        let lo = size.lowerBound, hi = size.upperBound
        if lo == hi { return index < hi }
        let target = min(Double(max(lo,5)),Double(hi-lo)/2)
        let p = 1 - 1/(2+target)
        let forced = stop || index < lo || index >= hi
        let value: Bool
        if forced && replaying {
            value = index < lo
        } else if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count else { throw EngineError.invalidTape }
            if stream != nil {
                value = forced ? index < lo : tape[nodes.count] != .boolean(false)
            } else {
                guard case .boolean(let b) = tape[nodes.count], !forced || b == (index < lo)
                    else { throw EngineError.invalidTape }
                value = b
            }
        } else if !forced, let stream {
            let cutoff = UInt64(min(255,max(1,256*(1-p))))
            value = stream.root.word() & 255 >= cutoff
        } else { value = index < lo }
        nodes.append(.continuation(value,p,forced:forced))
        return value
    }

    public func list<T>(_ size: ClosedRange<Int>, accepting keep: (T) -> Bool = { _ in true },
                        drawing draw: () throws -> T) throws -> [T] {
        guard size.lowerBound >= 0 else { throw EngineError.invalidSettings }
        listCalls += 1
        let start = nodes.count
        var result = [T](), rejected = 0
        while true {
            let stop = rejected > max(3,2*result.count)
            if stop && result.count < size.lowerBound { throw ExhaustedFilter() }
            guard try more(result.count,size,stop:stop) else {
                if start == 0 && listCalls == 1 && rejected == 0 {
                    listSpan = (size,nodes.count)
                }
                return result
            }
            let value = try draw()
            if keep(value) { result.append(value) } else { rejected += 1 }
        }
    }

    /// Values are sampled by position. A dictionary can draw its payload
    /// immediately after each key. Empty pools have no terminal marker.
    public func withoutReplacement<T>(from count: Int, size: ClosedRange<Int>,
        using draw: (Draws, ClosedRange<Int128>) throws -> Int128 = { try $0.integer($1) },
        transform: (Int) throws -> T
    ) throws -> [T] {
        guard size.lowerBound >= 0, size.upperBound <= count else { throw EngineError.invalidSettings }
        var pool = Array(0..<count), result = [T]()
        while !pool.isEmpty {
            guard try more(result.count,size) else { break }
            let i = try branchIndex(count:pool.count,using:draw)
            result.append(try transform(pool.remove(at:i)))
        }
        return result
    }

    let replaying: Bool
    let tape: [Value]?
    let stream: Stream?
    var nodes = [Node]()
    fileprivate var counted: Counted?
    private var listCalls = 0
    private var listSpan: (size: ClosedRange<Int>, end: Int)?
    fileprivate var listSize: ClosedRange<Int>? {
        listCalls == 1 && listSpan?.end == nodes.count ? listSpan?.size : nil
    }

    /// Draw the length followed by the elements. The returned array includes the length.
    public func countedIntegers(upTo high: Int, sized: Bool = false,
        using draw: (Draws, ClosedRange<Int128>) throws -> Int128 = { try $0.integer($1) }
    ) throws -> [Int128] {
        guard high >= 0, replaying || high <= 1024 else { throw EngineError.invalidSettings }
        let spec = Counted(high: high,sized: sized)
        if nodes.isEmpty { counted = spec }
        let n = try draw(self,0...Int128(high))
        guard (0...Int128(high)).contains(n) else { throw EngineError.invalidSettings }
        // A replay can specify a wide domain but still consume very few values.
        // Validate before map reserves storage for the recorded count.
        if replaying {
            guard let tape, n <= Int128(tape.count - nodes.count) else { throw EngineError.invalidTape }
        }
        let limit = Int128(spec.limit(Int(n)))
        return [n] + (try (0..<Int(n)).map { _ in try draw(self,0...limit) })
    }

    private let depth: Int
    private var children = [(slot: Int, child: Draws)]()
    private var childSpans = [ChildSpan]()

    /// Reserve a tape slot now, so siblings can draw in any order.
    public func clone() throws -> Draws {
        guard depth < 100 else { throw EngineError.invalidSettings }
        var prefix: [Value]?
        if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count, case .clone(let xs) = tape[nodes.count] else {
                throw EngineError.invalidTape
            }
            prefix = xs
        }
        let child = Draws(prefix, stream.map(Stream.init(cloning:)), depth: depth + 1, replaying: replaying)
        children.append((nodes.count, child))
        nodes.append(.clone([], []))
        return child
    }

    fileprivate func collectChildren() {
        for (slot, child) in children {
            child.collectChildren()
            nodes[slot] = .clone(child.nodes, child.childSpans)
        }
    }

    private func recordChild(_ kind: ChildSpan.Kind, from start: Int) {
        if depth > 0 { childSpans.append(.init(kind: kind, range: start..<nodes.count)) }
    }

    fileprivate init(_ tape: [Value]?, _ stream: Stream?, depth: Int = 0, replaying: Bool = false) {
        self.replaying = replaying
        self.depth = depth
        self.tape = tape
        self.stream = stream
    }

    public func integer(_ range: ClosedRange<Int128>) throws -> Int128 {
        try integer(range, recordSpans: true)
    }

    func integer(_ range: ClosedRange<Int128>, recordSpans: Bool) throws -> Int128 {
        let start = nodes.count
        defer { recordChild(.integer, from: start) }
        let x: Int128
        if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count else { throw EngineError.invalidTape }
            if case let .integer(n) = tape[nodes.count], range.contains(n) { x = n }
            else if stream != nil {
                // Mutation may move a choice into a different recipe. Repair
                // it with the first noncentral value. Replay remains strict.
                let center = max(range.lowerBound,min(0,range.upperBound))
                x = center < range.upperBound ? center+1 : center > range.lowerBound ? center-1 : center
            } else { throw EngineError.invalidTape }
        } else {
            x = stream?.integer(range) ?? max(range.lowerBound,min(0,range.upperBound))
        }
        if recordSpans {
            if let integerLabel { spans.single(integerLabel, nodes.count) }
            spans.single(.rawInteger, nodes.count)
        }
        nodes.append(.integer(x,range))
        return x
    }

    public func wideInteger(_ range: ClosedRange<WideInteger>) throws -> WideInteger {
        let center = max(range.lowerBound,min(WideInteger(0),range.upperBound))
        let start = nodes.count
        defer { recordChild(.integer, from: start) }
        let value: WideInteger
        if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count else { throw EngineError.invalidTape }
            if let n = tape[nodes.count].wideValue, range.contains(n) { value = n }
            else if stream != nil {
                let one = WideInteger(1)
                value = center < range.upperBound ? center+one : center > range.lowerBound ? center-one : center
            } else { throw EngineError.invalidTape }
        } else {
            value = stream?.wide(range) ?? center
        }
        if let integerLabel { spans.single(integerLabel,nodes.count) }
        spans.single(.rawInteger,nodes.count)
        nodes.append(.wide(value,range))
        return value
    }

    public func boolean(_ p: Double = 0.5) throws -> Bool {
        try flag(p,labeled:true)
    }

    func flag(_ p: Double, labeled: Bool = false, recordSpan: Bool = true) throws -> Bool {
        guard (0...1).contains(p) else { throw EngineError.invalidSettings }
        let start = nodes.count
        defer { recordChild(.boolean, from: start) }
        let x: Bool
        if !labeled && p == 0 { x = false }
        else if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count else { throw EngineError.invalidTape }
            if stream != nil {
                x = p == 1 || (p != 0 && tape[nodes.count] != .boolean(false))
            } else {
                guard case let .boolean(b) = tape[nodes.count], (p != 0 || !b) && (p != 1 || b)
                    else { throw EngineError.invalidTape }
                x = b
            }
        } else if let stream, p > 0 && p < 1 {
            x = stream.root.word() < UInt64(p * 18446744073709551616.0)
        } else { x = p == 1 }
        if labeled { spans.single(.boolean, nodes.count) }
        if recordSpan { spans.single(.rawBoolean, nodes.count) }
        nodes.append(.boolean(x,p))
        return x
    }

    private func treeTarget(_ limit: Int) throws -> Int {
        let range = Int128(2)...Int128(limit)
        let value: Int
        if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count else { throw EngineError.invalidTape }
            if case let .integer(n) = tape[nodes.count], range.contains(n) { value = Int(n) }
            else if stream != nil { value = min(3,limit) }
            else { throw EngineError.invalidTape }
        } else if let stream {
            let n = UInt64(limit-1)
            var (high,low) = stream.root.word().multipliedFullWidth(by:n)
            if low > 0 &- n && low &+ stream.root.word().multipliedFullWidth(by:n).high < low {
                high += 1
            }
            value = 2 + Int(high)
        } else { value = 2 }
        spans.single(.rawInteger,nodes.count)
        nodes.append(.integer(Int128(value),range))
        return value
    }

    // The marker records a decision without sampling another random word.
    private func treeRetry(_ proposed: Bool, forced: Bool) throws -> Bool {
        let retry: Bool
        if forced { retry = false }
        else if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count else { throw EngineError.invalidTape }
            if stream != nil { retry = tape[nodes.count] != .boolean(false) }
            else {
                guard case .boolean(let b) = tape[nodes.count]
                    else { throw EngineError.invalidTape }
                retry = b
            }
        } else { retry = stream != nil && proposed }
        spans.single(.rawBoolean,nodes.count)
        nodes.append(.continuation(retry,0.5,forced:forced))
        return retry
    }

    /// Both children share the leaf budget. The root spans all attempts.
    public func binaryTree<T>(depth: Int, leaves: Int, leaf: () throws -> T,
                              branch: (T,T) -> T) throws -> T {
        guard depth >= 0 && leaves > 0 else { throw EngineError.invalidSettings }
        return try grouped(.tree) {
            let target = try leaves >= 2 && flag(0.75) ? treeTarget(leaves) : 1
            var retries = 0
            func grow(_ x: Double) -> Double { (1 - 0.95) + 1.9*x }
            for attempt in 0..<9 {
                let goal = Double(max(1,target >> attempt))
                let tail = 1.0 / Double(3 + 2*attempt)
                var low = (1-tail)/(1-2*tail), boundary = 0
                while boundary < depth && grow(low) < goal {
                    low = grow(low)
                    boundary += 1
                }
                let middle = grow(low) <= goal ? 0.95 : low >= goal ? tail :
                    tail + (0.95-tail)*((goal-low)/(grow(low)-low))
                var used = 0
                func subtree(_ level: Int) throws -> T {
                    let p = level >= depth ? 0 : level < boundary ? 0.95 : level == boundary ? middle : tail
                    if try flag(p) {
                        return try grouped(.treePair) {
                            let a = try grouped(.tree) { try subtree(level+1) }
                            let b = try grouped(.tree) { try subtree(level+1) }
                            return branch(a,b)
                        }
                    }
                    guard used < leaves else { throw TreeOverflow() }
                    used += 1
                    return try leaf()
                }
                let value: T
                do { value = try subtree(0) }
                catch is TreeOverflow { continue }
                var reachable = 1.0
                if depth > 0 {
                    for _ in 0...depth {
                        if 2*reachable >= goal { break }
                        reachable = grow(reachable)
                    }
                }
                if try treeRetry(Double(used)*2 < goal && goal <= 2*reachable,forced:retries >= 2) {
                    retries += 1
                } else { return value }
            }
            throw ExhaustedFilter()
        }
    }

    public func assume(_ condition: Bool) throws {
        if !condition { throw EngineError.rejected }
    }
}

private struct Trial {
    var spans: Spans
    var counted: Counted?
    var list: IntegerList?
    var nodes: [Node]
    var verdict: Verdict
    var error: (any Error)?
    var origin: ObjectIdentifier? { error.map { ObjectIdentifier(type(of: $0)) } }
    var tape: [Value] { nodes.map(\.value) }
    var failure: Failure? { error.map { Failure(error: $0,blob: Tape.encode(tape)) } }
}

/// Run synchronously. Each callback gets a new source, including confirmations
/// that are hidden by the reference observer but visible to the property.
public func check(_ options: Options, observe: (Event) -> Void = { _ in },
                  _ property: (Draws) throws -> Void) throws -> Failure? {
    guard options.budget > 0 else { throw EngineError.invalidSettings }
    var origin: ObjectIdentifier?
    func execute(_ phase: Phase, tape: [Value]? = nil, stream: Stream? = nil,
                 eligible: Bool = false) throws -> Trial {
        let tc = Draws(tape,stream,replaying: phase == .final)
        var verdict = Verdict.pass
        var failure: (any Error)?
        do { try property(tc) }
        catch is ExhaustedFilter { verdict = .interrupted }
        catch EngineError.rejected { verdict = .reject }
        catch EngineError.invalidTape where phase == .shrink { verdict = .interrupted }
        catch let e as EngineError { throw e }
        catch { verdict = .fail; failure = error }
        tc.collectChildren()
        let trial = Trial(spans: tc.spans,counted: tc.counted,
                          list: phase == .generate && verdict == .fail ? IntegerList(tc.listSize,tc.nodes) : nil,
                          nodes: tc.nodes,verdict: verdict,error: failure)
        let accepted = eligible && verdict == .fail && trial.origin == origin
        observe(Event(phase: phase,verdict: verdict,nodes: tc.nodes,accepted: accepted))
        return trial
    }

    if let blob = options.reproduce {
        return try execute(.final,tape: Tape.decode(blob)).failure
    }
    var parent = Root(seed: options.seed)
    var copies = Copies()
    var valid = 0, rejected = 0
    while valid < options.budget {
        let initial = valid+rejected == 0 && options.budget > 1
        let prefix = copies.next(&parent)
        let trial = try execute(.generate,tape: prefix,stream: initial ? nil : Stream(&parent))
        copies.record(trial.nodes,trial.spans,start: prefix == nil && valid >= 9 && trial.verdict == .pass)
        switch trial.verdict {
        case .pass:
            if trial.nodes.isEmpty { return nil }
            valid += 1
        case .reject, .interrupted:
            rejected += 1
            if !options.suppressFilter && valid < 10 && rejected >= 50 {
                throw EngineError.filterTooMuch
            }
            if rejected > 458+100*valid {
                if valid == 0 { throw EngineError.unsatisfiable }
                return nil
            }
        case .fail:
            origin = trial.origin
            var tape = trial.tape
            for _ in 0..<(options.shrink ? 5 : 4) {
                guard try execute(.unreported,tape: tape).origin == origin else { throw EngineError.flaky }
            }
            let integers = trial.nodes.compactMap { node -> Int? in
                if case let .integer(x,_) = node { return Int(exactly:x) }
                return nil
            }
            if options.shrink, case .clone = trial.nodes.first {
                tape = try CloneShrink.reduce(trial.nodes) { choices, eligible in
                    try execute(.shrink,tape:choices,eligible:eligible).origin == origin
                }
            } else if options.shrink, let spec = trial.counted, integers.count == trial.nodes.count,
               integers.first == integers.count-1, integers.count <= spec.high+1 {
                let reduced = try spec.shrink(integers,parent:&parent) { xs, eligible in
                    try execute(.shrink,tape:xs.map { .integer(Int128($0)) },eligible:eligible).origin == origin
                }
                tape = reduced.map { .integer(Int128($0)) }
            } else if options.shrink, let list = trial.list {
                tape = try list.shrink(parent: &parent) { choices,eligible in
                    try execute(.shrink,tape:choices,eligible:eligible).origin == origin
                }
            } else if options.shrink, trial.nodes.count == 1, case let .integer(x,range) = trial.nodes[0] {
                tape[0] = .integer(try withoutActuallyEscaping(execute) { run in
                    var reducer = Reducer(x,range) { value,eligible in
                        try run(.shrink,[.integer(value)],nil,eligible).origin == origin
                    }
                    return try reducer.run()
                })
            }
            if options.shrink, trial.nodes.count == 1, case let .wide(x,r) = trial.nodes[0] {
                // Translate a one-sided interval without losing its sign.
                // The reducer works on distances from the nearest endpoint.
                let lo = r.lowerBound, hi = r.upperBound
                let shift = lo > WideInteger(0) ? lo-WideInteger(1) :
                            hi < WideInteger(0) ? hi+WideInteger(1) : WideInteger(0)
                if let a = (lo-shift).int128, let b = (hi-shift).int128, let n = (x-shift).int128 {
                    tape[0] = .exact(try withoutActuallyEscaping(execute) { run in
                        var reducer = Reducer(n,a...b) { value,eligible in
                            try run(.shrink,[.exact(shift+WideInteger(value))],nil,eligible).origin == origin
                        }
                        return try shift + WideInteger(reducer.run())
                    })
                }
            }
            let final = try execute(.final,tape: tape)
            guard final.origin == origin else { throw EngineError.flaky }
            return final.failure
        }
    }
    return nil
}
