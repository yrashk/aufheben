import Hegel
import Synchronization
import Testing

func generationSettings(testCases: UInt64 = 25) -> Settings {
    Settings(
        testCases: testCases,
        verbosity: .quiet,
        seed: .fixed(0xC0FFEE),
        database: .disabled,
        phases: [.generate],
    )
}
@Suite
struct GeneratorCombinatorTests {
    @Test(.hegel(generationSettings()))
    func `builds generators from draw closures`() throws {
        let generator = Gen<(Int, Bool)> { tc in
            let integer = try tc.draw(.integers(in: 10...20))
            let boolean = try tc.draw(.booleans)
            return (integer, boolean)
        }

        try property { tc in
            let (integer, _) = try tc.draw(generator)
            #expect((10...20).contains(integer))
        }
    }

    @Test(.hegel(generationSettings()))
    func `type erasure forwards identity and source draws`() throws {
        var draws = 0
        let source: some Generator<Int> = .constant(42).map { value in
            draws += 1
            return value
        }
        let erased = source.eraseToAnyGenerator()
        #expect(erased.label == source.label)
        try property { tc in
            draws = 0
            let value = try tc.draw(erased)
            #expect(value == 42)
            #expect(draws == 1)
        }
    }
    @Test(.hegel(generationSettings()))
    func `flatMap can depend on an earlier draw`() throws {
        try property { tc in
            let (first, second) = try tc.draw(
                .integers(in: 20...22).flatMap { .constant(($0, $0 + 1)) }
            )
            #expect(second == first + 1)
        }
    }

    @Test(.hegel(generationSettings(testCases: 10)))
    func `oneOf ignores absent generators`() throws {
        try property { tc in
            let value = try tc.draw(
                .oneOf(
                    .sampledIfPresent(from: [Int]()),
                    .sampledIfPresent(from: [42]),
                    .constant(42),
                    nil,
                )
            )
            #expect(value == 42)
        }
    }

    @Test
    func `recognizes empty samples in every ordering mode`() {
        let ordered: Generators.Sampled<_>? = .sampledIfPresent(from: [Int]())
        let sorted: Generators.Sampled<_>? = .sampledIfPresent(
            from: AnyCollection<Int>([]),
            sortedBy: <,
        )

        #expect(ordered == nil)
        #expect(sorted == nil)
    }

    @Test(.hegel(generationSettings(testCases: 50)))
    func `integer generators honor one-sided ranges`() throws {
        try property { tc in
            let lowerBounded = try tc.draw(.integers(in: 10...))
            let upperBounded = try tc.draw(.integers(in: ...10))
            let exclusiveUpper = try tc.draw(.integers(in: ..<10))

            #expect(lowerBounded >= 10)
            #expect(upperBounded <= 10)
            #expect(exclusiveUpper < 10)
        }
    }
}
