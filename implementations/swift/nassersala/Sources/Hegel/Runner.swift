import Aufheben
public enum HegelError: Error {
    /// HEGEL_E_STOP_TEST (-1): abort the test body; mark the case OVERRUN.
    case stopTest
    /// HEGEL_E_ASSUME (-2): the test case is invalid; mark it INVALID.
    case assume
    /// HEGEL_E_BACKEND (-3)
    case backend(String)
    /// HEGEL_E_INVALID_HANDLE (-4) / HEGEL_E_INVALID_ARG (-5)
    case invalidArgument(String)
    /// HEGEL_E_ALREADY_COMPLETE (-6) / HEGEL_E_NOT_COMPLETE (-7)
    case lifecycle(String)
    /// HEGEL_E_INTERNAL (-8)
    case internalError(String)
    /// HEGEL_E_CONCURRENT_USE (-9)
    case concurrentUse(String)
    /// Any code this binding does not know yet.
    case unknown(code: Int32, message: String)
}
public struct Failure: Sendable {
    public let origin: String
    public let reproduceBlob: String?
    public let counterexample: String?
    public let error: (any Error)?
    public let errorIsFromShrunkCase: Bool
}

public struct PropertyFailure: Error, CustomStringConvertible {
    public let failures: [Failure]
    public let runError: String?

    public var description: String {
        if let runError { return "hegel run errored: \(runError)" }
        let lines = failures.map { f in
            "  counterexample: \(f.counterexample ?? "<unavailable>")"
                + (f.error.map { "\n  \($0)" + (f.errorIsFromShrunkCase ? "" : " (from a larger case)") } ?? "")
                + (f.reproduceBlob.map { "\n  reproduce blob: \($0)" } ?? "")
        }
        return "property failed with \(failures.count) distinct bug(s)\n"
            + lines.joined(separator: "\n")
    }
}
public func forAll<A>(
    _ gen: Gen<A>,
    testCases: UInt64? = nil,
    seed: UInt64? = nil,
    database: String? = nil,
    settings: Settings = Settings(),
    output: ((String) -> Void)? = nil,
    origin explicitOrigin: String? = nil,
    file: StaticString = #fileID,
    line: UInt = #line,
    _ property: (A) throws -> Void
) throws {
    try forAll(
        gen, testCases: testCases, seed: seed, database: database,
        settings: settings, output: output, origin: explicitOrigin,
        file: file, line: line
    ) { value, _ in try property(value) }
}
public func forAll<A>(
    _ gen: Gen<A>,
    testCases: UInt64? = nil,
    seed: UInt64? = nil,
    database: String? = nil,
    settings: Settings = Settings(),
    output: ((String) -> Void)? = nil,
    origin explicitOrigin: String? = nil,
    file: StaticString = #fileID,
    line: UInt = #line,
    _ property: (A, TestCase) throws -> Void
) throws {
    let budget = settings.mode == .singleTestCase ? 1 : testCases ?? settings.testCases
    let phases = settings.phases ?? [.generate,.shrink]
    guard let count = Int(exactly: budget), count > 0,
          (database ?? settings.database ?? "").isEmpty,
          settings.reportMultipleFailures != true, phases.contains(.generate),
          settings.statefulStepCount == nil else { throw HegelError.invalidArgument("Unsupported settings") }
    let actualSeed = seed ?? settings.seed ?? (settings.derandomize == true ? 0 : .random(in: .min ... .max))
    let opts = Options(seed: actualSeed,budget: count,shrink: phases.contains(.shrink))
    var sample: String?
    do {
        let failure = try check(opts) { source in
            let tc = TestCase(source)
            sample = nil
            do {
                let value = try gen.run(tc)
                sample = String(describing:value)
                try property(value,tc)
            } catch HegelError.assume { throw EngineError.rejected }
            catch HegelError.stopTest { throw EngineError.invalidTape }
        }
        if let failure {
            let item = Failure(origin: explicitOrigin ?? "\(file):\(line)", reproduceBlob: failure.blob,
                               counterexample: sample,error: failure.error,errorIsFromShrunkCase: true)
            throw PropertyFailure(failures: [item],runError: nil)
        }
    } catch let e as EngineError {
        throw PropertyFailure(failures: [],runError: String(describing:e))
    }
}

public struct TestCase {
    package let source: Draws
    package init(_ source: Draws) { self.source = source }

    /// Split an independent stream within this test case.
    public func clone() throws -> TestCase { TestCase(try source.clone()) }

    public func draw<A>(_ gen: Gen<A>) throws -> A { try gen.run(self) }

    public func drawInteger(in range: ClosedRange<Int64>) throws(HegelError) -> Int64 {
        do { return Int64(try source.integer(Int128(range.lowerBound)...Int128(range.upperBound))) }
        catch { throw .stopTest }
    }

    public func drawBool(probability p: Double = 0.5) throws(HegelError) -> Bool {
        guard (0...1).contains(p) else { throw .invalidArgument("Invalid probability") }
        do { return try source.boolean(p) } catch { throw .stopTest }
    }
}

public func replay<A>(_ gen: Gen<A>,blob: String,settings: Settings = Settings(),
                      output: ((String) -> Void)? = nil) throws -> A {
    var result: A?
    let failure = try check(.init(seed: 0,reproduce: blob)) { source in
        result = try gen.run(TestCase(source))
    }
    if let failure { throw failure.error }
    guard let result else { throw HegelError.stopTest }
    return result
}
