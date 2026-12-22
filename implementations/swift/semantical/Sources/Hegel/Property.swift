import Aufheben
import Synchronization
public import Testing

private struct ParameterizedHegelTestError: Error, CustomStringConvertible {
    var description: String {
        "Hegel does not support Swift Testing parameterized tests. Draw arguments from the Hegel test case instead."
    }
}

/// Configures Hegel properties and integrates their failures with Swift Testing.
public struct HegelTrait: TestTrait, SuiteTrait, TestScoping {
    private var settings: Settings?
    private var reproductions: [String] = []

    fileprivate init(settings: Settings? = nil) {
        self.settings = settings
    }

    private var configuredSettings: Settings {
        get { settings ?? Settings() }
        set { settings = newValue }
    }

    public var isRecursive: Bool {
        true
    }

    public func prepare(for test: Test) async throws {
        guard !test.isParameterized else {
            throw ParameterizedHegelTestError()
        }
    }

    public func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @concurrent @Sendable () async throws -> Void,
    ) async throws {
        let merged = Scope.settings.merging(settings ?? Settings())
        let blobs = reproductions.isEmpty ? Scope.blobs : reproductions
        let handler = IssueHandlingTrait.compactMapIssues { issue in
            guard issue.isFailure, let attempt = Scope.current else { return issue }
            attempt.message.withLock { if $0 == nil { $0 = String(describing: issue) } }
            return nil
        }
        try await Scope.$settings.withValue(merged) {
            try await Scope.$blobs.withValue(blobs) {
                try await handler.provideScope(for: test,testCase: testCase,performing: function)
            }
        }
    }
}

extension HegelTrait {
    /// Selects an engine profile, with suite and test overrides applied over it.
    public consuming func profile(_ name: String) -> Self {
        configuredSettings.profile = name
        return self
    }

    /// Prints a copy-pasteable reproduction trait after a failing search.
    public consuming func printReproduction(_ enabled: Bool = true) -> Self {
        configuredSettings.printReproduction = enabled
        return self
    }

    /// Prints recorded event statistics at the end of the run.
    public consuming func showStatistics(_ enabled: Bool = true) -> Self {
        configuredSettings.showStatistics = enabled
        return self
    }

    /// Sets the maximum number of valid test cases.
    public consuming func testCases(_ testCases: UInt64) -> Self {
        configuredSettings.testCases = testCases
        return self
    }

    public consuming func verbosity(_ verbosity: Settings.Verbosity) -> Self {
        configuredSettings.verbosity = verbosity
        return self
    }

    /// Sets a fixed seed, or `nil` to choose one at run time.
    public consuming func seed(_ seed: UInt64?) -> Self {
        configuredSettings.seed = seed.map(Settings.Seed.fixed) ?? .automatic
        return self
    }

    /// Controls whether unseeded runs derive stable seeds from test identifiers.
    public consuming func derandomize(_ derandomize: Bool?) -> Self {
        configuredSettings.derandomize = derandomize
        return self
    }

    public consuming func database(_ database: Settings.Database) -> Self {
        configuredSettings.database = database
        return self
    }

    public consuming func phases(_ phases: Settings.Phases) -> Self {
        configuredSettings.phases = phases
        return self
    }

    /// Suppresses the given health checks, or inherits with `nil`.
    public consuming func suppressingHealthChecks(
        _ healthChecks: Settings.HealthChecks?
    ) -> Self {
        configuredSettings.suppressedHealthChecks = healthChecks
        return self
    }

    /// Keeps searching after a failure for failures elsewhere, and reports each.
    public consuming func reportMultipleFailures(_ enabled: Bool = true) -> Self {
        configuredSettings.reportMultipleFailures = enabled
        return self
    }

    /// Stops generating at the first failure, or with `false`, uses the whole
    /// test-case budget before reporting.
    public consuming func stopOnFirstFailure(_ enabled: Bool = true) -> Self {
        configuredSettings.stopOnFirstFailure = enabled
        return self
    }

    public consuming func nondeterminismStrictness(
        _ strictness: Settings.NondeterminismStrictness
    ) -> Self {
        configuredSettings.nondeterminismStrictness = strictness
        return self
    }

    public consuming func backend(_ backend: Settings.Backend) -> Self {
        configuredSettings.backend = backend
        return self
    }

    /// Lets a test case make any number of choices, rather than overrunning at
    /// the engine's limit.
    public consuming func unboundedChoices(_ enabled: Bool = true) -> Self {
        configuredSettings.unboundedChoices = enabled
        return self
    }

    /// Replays Hegel examples instead of searching for new failures, adding
    /// to the examples this trait already replays.
    public consuming func reproducing(_ reproductions: String...) -> Self {
        self.reproductions += reproductions
        return self
    }
}

extension Trait where Self == HegelTrait {
    /// Integrates Hegel properties with Swift Testing.
    public static var hegel: Self {
        Self()
    }

    public static func hegel(_ settings: Settings) -> Self {
        Self(settings: settings)
    }
}

private final class Attempt: Sendable {
    let message = Mutex<String?>(nil)
}
private enum Scope {
    @TaskLocal static var settings = Settings()
    @TaskLocal static var blobs = [String]()
    @TaskLocal static var current: Attempt?
}

public struct PropertyFailure: Error {
    public let error: any Error
    public let blob: String
}

private struct Expectation: Error { let message: String }

public func property(fileID: StaticString = #fileID,line: UInt = #line,
                     _ body: (borrowing TestCase) throws -> Void) throws {
    try property(settings: Scope.settings,reproducing: Scope.blobs,body)
}

public func property(settings: Settings,reproducing blobs: [String] = [],
                     _ body: (borrowing TestCase) throws -> Void) throws {
    guard let count = Int(exactly: settings.testCases ?? 100), blobs.count <= 1,
          settings.reportMultipleFailures != true, settings.showStatistics != true,
          settings.profile == nil, settings.phases?.contains(.generate) != false
    else { throw EngineError.invalidSettings }
    if case .path = settings.database { throw EngineError.invalidSettings }
    if case .urandom = settings.backend { throw EngineError.invalidSettings }
    let seed: UInt64
    if case let .fixed(value) = settings.seed { seed = value }
    else { seed = settings.derandomize == true ? 0 : .random(in: .min ... .max) }
    let options = Options(seed: seed,budget: count,
                          suppressFilter: settings.suppressedHealthChecks?.contains(.filterTooMuch) == true,
                          shrink: settings.phases?.contains(.shrink) != false,reproduce: blobs.first)
    do {
        let failure = try check(options) { source in
            let attempt = Attempt()
            try Scope.$current.withValue(attempt) { try body(TestCase(source)) }
            if let message = attempt.message.withLock({ $0 }) { throw Expectation(message:message) }
        }
        if let failure { throw PropertyFailure(error:failure.error,blob:failure.blob) }
    } catch let error as EngineError {
        let kind: RunError.Kind = switch error {
        case .filterTooMuch: .failedHealthCheck(.filterTooMuch)
        case .unsatisfiable: .unsatisfiable
        case .flaky: .flaky
        default: .other
        }
        throw RunError(kind,description:String(describing:error))
    }
}
