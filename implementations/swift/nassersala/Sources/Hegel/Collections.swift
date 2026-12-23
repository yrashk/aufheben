// Adapted from Primitives.swift and TestCase.swift at nassersala/hegel-swift
// 4aa279f81b67a4905a75ab9f6ebad1b86577b302. See ../LICENSE.
import Aufheben

extension TestCase {
    public func drawCollection<A>(count sizes: ClosedRange<UInt64>,
                                  element: () throws -> A) throws -> [A] {
        guard let lo = Int(exactly:sizes.lowerBound) else {
            throw HegelError.invalidArgument("Collection minimum exceeds Int.max")
        }
        let hi = Int(clamping:sizes.upperBound)
        return try source.grouped(.sequence(.named(String(reflecting:A.self)))) {
            try source.list(lo...hi,drawing:element)
        }
    }
}

public func array<A>(of element: Gen<A>, count: ClosedRange<UInt64> = 0...UInt64.max) -> Gen<[A]> {
    Gen { tc in
        try tc.drawCollection(count: count) { try element.run(tc) }
    }
}

public func oneOf<A>(_ gens: [Gen<A>]) -> Gen<A> {
    precondition(!gens.isEmpty, "oneOf requires at least one generator")
    return Gen { tc in
        let index = try tc.source.branchIndex(count:gens.count)
        return try gens[index].run(tc)
    }
}

public func element<A: Sendable>(of values: [A]) -> Gen<A> {
    precondition(!values.isEmpty, "element(of:) requires at least one value")
    return Gen { tc in try tc.source.sampled(values) }
}

/// A binary tree with the same result type for leaves and branches.
public func binaryTree<A>(depth: Int, leaves: Int, leaf: Gen<A>,
                          branch: @escaping @Sendable (A,A) -> A) -> Gen<A> {
    Gen { tc in
        try tc.source.binaryTree(depth:depth,leaves:leaves,
                                 leaf:{ try tc.draw(leaf) },branch:branch)
    }
}
