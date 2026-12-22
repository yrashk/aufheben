public enum EngineError: Error { case invalidTape, invalidSettings, rejected, filterTooMuch, unsatisfiable, flaky }

public enum Node: Equatable, Sendable {
    case integer(Int128, ClosedRange<Int128>)
    case boolean(Bool, Double)

    public var value: Value {
        switch self {
        case .integer(let n,_): .integer(n)
        case .boolean(let b,_): .boolean(b)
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

public final class Draws {
    private let tape: [Value]?
    private let stream: Stream?
    fileprivate var nodes = [Node]()
    fileprivate var counted: Counted?

    /// Draw the length followed by the elements. The returned array includes the length.
    public func countedIntegers(upTo high: Int, sized: Bool = false,
        using draw: (Draws, ClosedRange<Int128>) throws -> Int128 = { try $0.integer($1) }
    ) throws -> [Int128] {
        guard (0...1024).contains(high) else { throw EngineError.invalidSettings }
        let spec = Counted(high: high,sized: sized)
        if nodes.isEmpty { counted = spec }
        let n = try draw(self,0...Int128(high))
        guard (0...Int128(high)).contains(n) else { throw EngineError.invalidSettings }
        let limit = Int128(spec.limit(Int(n)))
        return [n] + (try (0..<Int(n)).map { _ in try draw(self,0...limit) })
    }

    fileprivate init(_ tape: [Value]?, _ stream: Stream?) {
        self.tape = tape
        self.stream = stream
    }

    public func integer(_ range: ClosedRange<Int128>) throws -> Int128 {
        let x: Int128
        if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count, case let .integer(n) = tape[nodes.count] else {
                throw EngineError.invalidTape
            }
            if range.contains(n) { x = n }
            // A generated prefix can collapse a dependent interval. Only
            // generation has a stream. Explicit replay must reject stale values.
            else if stream != nil && range.lowerBound == range.upperBound { x = range.lowerBound }
            else if stream != nil && range.lowerBound == 0 && range.upperBound >= 1 { x = 1 }
            else { throw EngineError.invalidTape }
        } else {
            x = stream?.integer(range) ?? max(range.lowerBound,min(0,range.upperBound))
        }
        nodes.append(.integer(x,range))
        return x
    }

    public func boolean(_ p: Double = 0.5) throws -> Bool {
        guard (0...1).contains(p) else { throw EngineError.invalidSettings }
        let x: Bool
        if let tape, stream == nil || nodes.count < tape.count {
            guard nodes.count < tape.count, case let .boolean(b) = tape[nodes.count],
                  (p != 0 || !b) && (p != 1 || b) else { throw EngineError.invalidTape }
            x = b
        } else if let stream, p > 0 && p < 1 {
            x = stream.root.word() < UInt64(p * 18446744073709551616.0)
        } else { x = p == 1 }
        nodes.append(.boolean(x,p))
        return x
    }

    public func assume(_ condition: Bool) throws {
        if !condition { throw EngineError.rejected }
    }
}

private struct Trial {
    var counted: Counted?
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
        let tc = Draws(tape,stream)
        var verdict = Verdict.pass
        var failure: (any Error)?
        do { try property(tc) }
        catch EngineError.rejected { verdict = .reject }
        catch EngineError.invalidTape where phase == .shrink { verdict = .interrupted }
        catch let e as EngineError { throw e }
        catch { verdict = .fail; failure = error }
        let trial = Trial(counted: tc.counted,nodes: tc.nodes,verdict: verdict,error: failure)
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
        copies.record(trial.nodes,start: prefix == nil && valid >= 9 && trial.verdict == .pass)
        switch trial.verdict {
        case .pass:
            if trial.nodes.isEmpty { return nil }
            valid += 1
        case .reject:
            rejected += 1
            if !options.suppressFilter && valid < 10 && rejected >= 50 {
                throw EngineError.filterTooMuch
            }
            if rejected > 458+100*valid {
                if valid == 0 { throw EngineError.unsatisfiable }
                return nil
            }
        case .interrupted: throw EngineError.invalidTape
        case .fail:
            origin = trial.origin
            var tape = trial.tape
            for _ in 0..<5 {
                guard try execute(.unreported,tape: tape).origin == origin else { throw EngineError.flaky }
            }
            let integers = trial.nodes.compactMap { node -> Int? in
                if case let .integer(x,_) = node { return Int(exactly:x) }
                return nil
            }
            if options.shrink, let spec = trial.counted, integers.count == trial.nodes.count,
               integers.first == integers.count-1, integers.count <= spec.high+1 {
                let reduced = try spec.shrink(integers,parent:&parent) { xs, eligible in
                    try execute(.shrink,tape:xs.map { .integer(Int128($0)) },eligible:eligible).origin == origin
                }
                tape = reduced.map { .integer(Int128($0)) }
            } else if options.shrink, trial.nodes.count == 1, case let .integer(x,range) = trial.nodes[0] {
                tape[0] = .integer(try withoutActuallyEscaping(execute) { run in
                    var reducer = Reducer(x,range) { value,eligible in
                        try run(.shrink,[.integer(value)],nil,eligible).origin == origin
                    }
                    return try reducer.run()
                })
            }
            let final = try execute(.final,tape: tape)
            guard final.origin == origin else { throw EngineError.flaky }
            return final.failure
        }
    }
    return nil
}
