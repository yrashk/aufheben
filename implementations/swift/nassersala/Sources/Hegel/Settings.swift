public struct Settings: Sendable {
    public var testCases: UInt64
    public var seed: UInt64?
    public var derandomize: Bool?
    public var database: String?
    public var databaseKey: String?
    public var phases: Phases?
    public var reportMultipleFailures: Bool?
    public var verbosity: Verbosity?
    public var mode: Mode?
    public var statefulStepCount: Int64?

    public init(
        testCases: UInt64 = 100,
        seed: UInt64? = nil,
        derandomize: Bool? = nil,
        database: String? = nil,
        databaseKey: String? = nil,
        phases: Phases? = nil,
        reportMultipleFailures: Bool? = nil,
        verbosity: Verbosity? = nil,
        mode: Mode? = nil,
        statefulStepCount: Int64? = nil
    ) {
        self.testCases = testCases
        self.seed = seed
        self.derandomize = derandomize
        self.database = database
        self.databaseKey = databaseKey
        self.phases = phases
        self.reportMultipleFailures = reportMultipleFailures
        self.verbosity = verbosity
        self.mode = mode
        self.statefulStepCount = statefulStepCount
    }

    public struct Phases: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        public static let explicit = Phases(rawValue: 1 << 0)
        public static let reuse = Phases(rawValue: 1 << 1)
        public static let generate = Phases(rawValue: 1 << 2)
        public static let target = Phases(rawValue: 1 << 3)
        public static let shrink = Phases(rawValue: 1 << 4)
        public static let all: Phases = [.explicit, .reuse, .generate, .target, .shrink]
    }

    public enum Verbosity: UInt32, Sendable {
        case normal = 0
        case quiet = 1
        case verbose = 2
        case debug = 3
    }

    public enum Mode: UInt32, Sendable {
        case testRun = 0
        case singleTestCase = 1
    }
}
