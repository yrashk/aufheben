import Aufheben

public struct GeneratorLabel: Hashable, Sendable {
    private let raw: UInt64

    public init(_ name: String) {
        raw = name.utf8.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
    }

    public init(_ name: String, components: [Self]) {
        self.init(combining: [Self(name)] + components)
    }

    public init(combining labels: [Self]) {
        var hash: UInt64 = 0xcbf29ce484222325
        for label in labels {
            for i in 0..<8 { hash = (hash ^ ((label.raw >> (8*i)) & 255)) &* 0x100000001b3 }
        }
        raw = hash
    }
}

public struct Printer {
    public static var discarding: Printer { Printer() }
    public var shouldPrint: Bool { false }
    public mutating func text(reflecting value: some Any) {}
    public mutating func text(_ text: String) {}
}

public struct TestCase: ~Copyable {
    package let source: Draws
    package init(_ source: Draws) { self.source = source }

    /// Split an independent stream within this test case.
    public func clone() throws -> TestCase { TestCase(try source.clone()) }

    public func draw<Value>(_ generator: some Generator<Value>) throws -> Value {
        try generator.draw(in:self)
    }

    public func drawSilently<Value>(_ generator: some Generator<Value>) throws -> Value {
        try generator.draw(in:self)
    }

    public func draw<Value>(_ generator: some Generator<Value>, printingTo printer: inout Printer) throws -> Value {
        try generator.draw(in:self,printingTo:&printer)
    }

    public func assume(_ condition: @autoclosure () -> Bool) throws { try source.assume(condition()) }

    func integer<T: FixedWidthInteger>(in range: ClosedRange<T>) throws -> T {
        guard let lo = Int128(exactly: range.lowerBound), let hi = Int128(exactly: range.upperBound)
        else { throw EngineError.invalidSettings }
        return T(try source.integer(lo...hi))
    }

    func boolean(probability p: Double) throws -> Bool { try source.boolean(p) }
}
