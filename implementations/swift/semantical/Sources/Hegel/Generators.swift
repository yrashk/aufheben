// MARK: - Numbers

extension Generators {
    public struct Integers<Value: FixedWidthInteger>: Generator {
        var range: ClosedRange<Value>
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            let value = try testCase.integer(in: range)
            printer.text(reflecting: value)
            return value
        }
    }

    public struct Booleans: Generator {
        var probability: Double
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Bool {
            let value = try testCase.boolean(probability: probability)
            printer.text(reflecting: value)
            return value
        }
    }
}
// MARK: - Simple recipes

extension Generators {
    public struct Constant<Value>: Generator {
        var value: Value
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) -> Value {
            printer.text(reflecting: value)
            return value
        }
    }

    public struct Sampled<Value>: Generator {
        var values: [Value]
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            let value = values[try testCase.integer(in: 0...(values.count - 1))]
            printer.text(reflecting: value)
            return value
        }
    }

    public struct OneOf<Value>: Generator {
        var generators: [AnyGenerator<Value>]
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            let index = try testCase.integer(in: 0...(generators.count - 1))
            return try testCase.draw(generators[index], printingTo: &printer)
        }
    }
}

// MARK: - Composition

extension Generators {
    public struct Mapped<Base: Generator, Value>: Generator {
        var base: Base
        var transform: (Base.Value) throws -> Value
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            let value = try transform(testCase.drawSilently(base))
            printer.text(reflecting: value)
            return value
        }
    }

    public struct FlatMapped<Base: Generator, Next: Generator>: Generator {
        var base: Base
        var transform: (Base.Value) throws -> Next
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Next.Value {
            let next = try transform(testCase.drawSilently(base))
            return try testCase.draw(next, printingTo: &printer)
        }
    }
}
extension Generator {
    /// Transforms generated values without changing their choices.
    public func map<NewValue>(
        _ transform: @escaping (Value) throws -> NewValue
    ) -> Generators.Mapped<Self, NewValue> {
        .init(
            base: self,
            transform: transform,
            label: GeneratorLabel("hegel-swift.map", components: [label]),
        )
    }

    public func flatMap<Next: Generator>(
        _ transform: @escaping (Value) throws -> Next
    ) -> Generators.FlatMapped<Self, Next> {
        .init(
            base: self,
            transform: transform,
            label: GeneratorLabel("hegel-swift.flatMap", components: [label]),
        )
    }
}

extension Generator {
    public static func constant<Output>(_ value: Output) -> Self
    where Self == Generators.Constant<Output> {
        .init(
            value: value,
            label: GeneratorLabel("hegel-swift.constant<\(String(describing: Output.self))>"),
        )
    }

    /// Generates one of the supplied values in their stable iteration order.
    public static func sampled<Output>(from values: some BidirectionalCollection<Output>) -> Self
    where Self == Generators.Sampled<Output> {
        let values = Array(values)
        precondition(!values.isEmpty)
        return .init(
            values: values,
            label: GeneratorLabel("hegel-swift.sampled<\(String(describing: Output.self))>"),
        )
    }

    /// Generates one of the supplied values after putting them in a deterministic total order.
    public static func sampled<Output>(
        from values: some Collection<Output>,
        sortedBy areInIncreasingOrder: (Output, Output) -> Bool,
    ) -> Self where Self == Generators.Sampled<Output> {
        .sampled(from: values.sorted(by: areInIncreasingOrder))
    }

    /// Generates one of the supplied values after putting them in a deterministic total order.
    @_disfavoredOverload
    public static func sampled<Output: Comparable>(from values: some Collection<Output>) -> Self
    where Self == Generators.Sampled<Output> {
        .sampled(from: values.sorted())
    }

    public static func sampledIfPresent<Output>(
        from values: some BidirectionalCollection<Output>
    ) -> Self? where Self == Generators.Sampled<Output> {
        guard !values.isEmpty else { return nil }
        return .sampled(from: values)
    }

    public static func sampledIfPresent<Output>(
        from values: some Collection<Output>,
        sortedBy areInIncreasingOrder: (Output, Output) -> Bool,
    ) -> Self? where Self == Generators.Sampled<Output> {
        guard !values.isEmpty else { return nil }
        return .sampled(from: values, sortedBy: areInIncreasingOrder)
    }

    public static func cases<Output: CaseIterable>(of _: Output.Type) -> Self
    where Self == Generators.Sampled<Output>, Output.AllCases: BidirectionalCollection {
        .sampled(from: Output.allCases)
    }

    /// Generates a value from one of the supplied generators, skipping `nil` ones.
    public static func oneOf<Output>(_ generators: (any Generator<Output>)?...) -> Self
    where Self == Generators.OneOf<Output> {
        .oneOf(generators.compactMap(\.self))
    }

    public static func oneOf<Output>(_ generators: [any Generator<Output>]) -> Self
    where Self == Generators.OneOf<Output> {
        precondition(!generators.isEmpty)
        return .init(
            generators: generators.map { AnyGenerator($0) },
            label: GeneratorLabel("hegel-swift.oneOf", components: generators.map(\.label)),
        )
    }
}

// MARK: - Numbers

extension Generator {
    public static func integers<Integer: FixedWidthInteger>(
        in range: some RangeBounds<Integer>
    ) -> Self where Self == Generators.Integers<Integer> {
        let minimum = inclusiveLowerBound(range.lowerEndpoint, default: Integer.min)
        let maximum = inclusiveUpperBound(range.upperEndpoint) ?? Integer.max
        precondition(minimum <= maximum)
        return .init(
            range: minimum...maximum,
            label: GeneratorLabel("hegel-swift.integers<\(String(describing: Integer.self))>"),
        )
    }

    public static func integers<Integer: FixedWidthInteger>(_: Integer.Type) -> Self
    where Self == Generators.Integers<Integer> {
        .integers(in: Integer.min...Integer.max)
    }
}
extension Generator where Self == Generators.Integers<Int> {
    public static var integers: Self {
        .integers(Int.self)
    }
}

extension Generator where Self == Generators.Booleans {
    public static var booleans: Self {
        .booleans()
    }

    public static func booleans(probability: Double = 0.5) -> Self {
        precondition((0...1).contains(probability))
        return .init(probability: probability, label: GeneratorLabel("hegel-swift.booleans"))
    }
}
