/// Overrides of an engine profile. A `nil` field inherits from the enclosing
/// suite and the profile.
public struct Settings: Sendable {
    @nonexhaustive
    public enum Database: Sendable {
        /// The engine's default location, rather than an inherited one.
        case `default`
        case disabled
        /// A directory.
        case path(String)
    }

    @nonexhaustive
    public enum Verbosity: UInt32, Sendable {
        case quiet
        case normal
        case verbose
        case debug
    }

    public struct Phases: OptionSet, Sendable {
        public var rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static var explicit: Self { Self(rawValue: 1 << 0) }
        public static var reuse: Self { Self(rawValue: 1 << 1) }
        public static var generate: Self { Self(rawValue: 1 << 2) }
        public static var target: Self { Self(rawValue: 1 << 3) }
        public static var shrink: Self { Self(rawValue: 1 << 4) }
        public static var all: Self {
            [.explicit, .reuse, .generate, .target, .shrink]
        }
    }

    public struct HealthChecks: OptionSet, Sendable {
        public var rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static var filterTooMuch: Self { Self(rawValue: 1 << 0) }
        public static var tooSlow: Self { Self(rawValue: 1 << 1) }
        public static var testCasesTooLarge: Self { Self(rawValue: 1 << 2) }
        public static var largeInitialTestCase: Self { Self(rawValue: 1 << 3) }
        public static var all: Self {
            [.filterTooMuch, .tooSlow, .testCasesTooLarge, .largeInitialTestCase]
        }
    }

    /// How a run reacts to a test that behaves differently when replayed.
    @nonexhaustive
    public enum NondeterminismStrictness: Sendable {
        /// Confirms each failure by replaying it repeatedly before reporting it.
        case quiet
        /// Handles nondeterminism as `quiet` does, and says so once per run.
        case warn
        /// Fails the run as flaky.
        case error
    }

    /// The source of randomness a run draws from.
    @nonexhaustive
    public enum Backend: Sendable {
        /// Expands one seeded generator, so a run reproduces from its seed.
        case `default`
        /// Takes fresh entropy on every draw: from Antithesis's fuzzer when
        /// running under it, from the operating system otherwise.
        case urandom
    }

    public enum Seed: Sendable, Equatable {
        /// Clears a fixed seed; the engine still honors `derandomize` for unseeded runs.
        case automatic
        case fixed(UInt64)
    }

    public var profile: String?
    public var testCases: UInt64?
    public var verbosity: Verbosity?
    public var seed: Seed?
    public var derandomize: Bool?
    public var database: Database?
    public var phases: Phases?
    public var showStatistics: Bool?
    public var printReproduction: Bool?
    public var suppressedHealthChecks: HealthChecks?
    public var reportMultipleFailures: Bool?
    public var stopOnFirstFailure: Bool?
    public var nondeterminismStrictness: NondeterminismStrictness?
    public var backend: Backend?
    public var unboundedChoices: Bool?

    public init(
        profile: String? = nil,
        testCases: UInt64? = nil,
        verbosity: Verbosity? = nil,
        seed: Seed? = nil,
        derandomize: Bool? = nil,
        database: Database? = nil,
        phases: Phases? = nil,
        showStatistics: Bool? = nil,
        printReproduction: Bool? = nil,
        suppressedHealthChecks: HealthChecks? = nil,
        reportMultipleFailures: Bool? = nil,
        stopOnFirstFailure: Bool? = nil,
        nondeterminismStrictness: NondeterminismStrictness? = nil,
        backend: Backend? = nil,
        unboundedChoices: Bool? = nil,
    ) {
        self.profile = profile
        self.testCases = testCases
        self.verbosity = verbosity
        self.seed = seed
        self.derandomize = derandomize
        self.database = database
        self.phases = phases
        self.showStatistics = showStatistics
        self.printReproduction = printReproduction
        self.suppressedHealthChecks = suppressedHealthChecks
        self.reportMultipleFailures = reportMultipleFailures
        self.stopOnFirstFailure = stopOnFirstFailure
        self.nondeterminismStrictness = nondeterminismStrictness
        self.backend = backend
        self.unboundedChoices = unboundedChoices
    }

    func merging(_ overrides: Self) -> Self {
        Self(
            profile: overrides.profile ?? profile,
            testCases: overrides.testCases ?? testCases,
            verbosity: overrides.verbosity ?? verbosity,
            seed: overrides.seed ?? seed,
            derandomize: overrides.derandomize ?? derandomize,
            database: overrides.database ?? database,
            phases: overrides.phases ?? phases,
            showStatistics: overrides.showStatistics ?? showStatistics,
            printReproduction: overrides.printReproduction ?? printReproduction,
            suppressedHealthChecks: overrides.suppressedHealthChecks ?? suppressedHealthChecks,
            reportMultipleFailures: overrides.reportMultipleFailures ?? reportMultipleFailures,
            stopOnFirstFailure: overrides.stopOnFirstFailure ?? stopOnFirstFailure,
            nondeterminismStrictness: overrides.nondeterminismStrictness
                ?? nondeterminismStrictness,
            backend: overrides.backend ?? backend,
            unboundedChoices: overrides.unboundedChoices ?? unboundedChoices,
        )
    }
}
