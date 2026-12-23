// Adapted from CollectionGenerators.swift and GeneratorFactories.swift at
// Semantical/hegel-swift 5ae3a97bbaa1829662be08beed6f4b5761a20b3f. See LICENSE.
import Aufheben

extension Generators {
    public struct Arrays<Element: Generator>: Generator {
        var element: Element
        var size: ClosedRange<Int>
        var uniqueness: (() -> (Element.Value) -> Bool)?
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase,
                         printingTo printer: inout Printer) throws -> [Element.Value] {
            let keep = uniqueness?() ?? { _ in true }
            let result = try testCase.source.grouped(.sequence(.named(String(describing:element.label)))) {
                try testCase.source.list(size,accepting:keep) { try testCase.draw(element) }
            }
            printer.text(reflecting:result)
            return result
        }

        public func uniqued<Key: Hashable>(on key: @escaping (Element.Value) -> Key) -> Self {
            var arrays = self
            arrays.uniqueness = {
                var keys: Set<Key> = []
                return { keys.insert(key($0)).inserted }
            }
            return arrays
        }
    }

    public struct Sets<Element: Generator>: Generator where Element.Value: Hashable {
        var arrays: Arrays<Element>
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase,
                         printingTo printer: inout Printer) throws -> Set<Element.Value> {
            let result = Set(try testCase.draw(arrays.uniqued()))
            printer.text(reflecting:result)
            return result
        }
    }

    public struct Permutations<Value>: Generator {
        var values: [Value]
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase,
                         printingTo printer: inout Printer) throws -> [Value] {
            let result = try testCase.source.withoutReplacement(
                from:values.count,size:values.count...values.count
            ) { values[$0] }
            printer.text(reflecting:result)
            return result
        }
    }
}

extension Generators.Arrays where Element.Value: Hashable {
    public func uniqued() -> Self { uniqued { $0 } }
}

extension Generator {
    public static func arrays<Element: Generator>(of element: Element) -> Self
    where Self == Generators.Arrays<Element> {
        .arrays(of:element,size:0...)
    }

    public static func arrays<Element: Generator>(of element: Element, size: some RangeBounds<Int>) -> Self
    where Self == Generators.Arrays<Element> {
        let lo = inclusiveLowerBound(size.lowerEndpoint,default:0)
        let hi = inclusiveUpperBound(size.upperEndpoint) ?? Int.max
        precondition(lo >= 0 && lo <= hi)
        return .init(element:element,size:lo...hi,
                     label:GeneratorLabel("hegel-swift.arrays",components:[element.label]))
    }

    public static func sets<Element: Generator>(of element: Element) -> Self
    where Self == Generators.Sets<Element> {
        .sets(of:element,size:0...)
    }

    public static func sets<Element: Generator>(of element: Element, size: some RangeBounds<Int>) -> Self
    where Self == Generators.Sets<Element> {
        .init(arrays:.arrays(of:element,size:size),
              label:GeneratorLabel("hegel-swift.sets",components:[element.label]))
    }

    public static func permutations<Output>(of values: some BidirectionalCollection<Output>) -> Self
    where Self == Generators.Permutations<Output> {
        .init(values:Array(values),label:GeneratorLabel("hegel-swift.permutations<\(String(describing:Output.self))>"))
    }
}

extension Generator {
    /// Both child draws share the root leaf budget.
    public static func binaryTree<G: Generator>(depth: Int, leaves: Int, leaf: G,
                                                branch: @escaping (G.Value,G.Value) -> G.Value)
      -> Self where Self == Gen<G.Value> {
        Gen(name:"binaryTree") { tc in
            try tc.source.binaryTree(depth:depth,leaves:leaves,
                                     leaf:{ try tc.draw(leaf) },branch:branch)
        }
    }
}
