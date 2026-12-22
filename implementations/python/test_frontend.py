"""Self-hosted checks using only the local frontend and the standard library."""
import unittest
import hegel
from hegel import generators as g
from hegel.wire import blob


class NativeProperties(unittest.TestCase):
    def test_mapped_zero_failure(self):
        draws = []
        def prop(tc):
            x = tc.draw(g.integers(-85, 85).map(lambda n: n + 30))
            draws.append(x)
            tc.assume(x % 5 == 0)
            if 26 <= x <= 57:
                raise ValueError(x)
        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=1, test_cases=33, database=None)
        self.assertEqual(failure.exception.args, (30,))
        self.assertEqual(draws, [30]*6 + [31, -55, 29, 32, 28, 33, 30])
        self.assertIn(blob([0]), failure.exception.__notes__[-1])

    def test_character_intervals(self):
        def prop(tc):
            value = tc.draw(g.characters(codec="ascii", min_codepoint=48, max_codepoint=57,
                                         include_characters="a", exclude_characters="3"))
            self.assertIn(value, "012456789a")
            s = tc.draw(g.text(min_codepoint=0xd7ff, max_codepoint=0xe000,
                               min_size=3, max_size=3))
            self.assertEqual(len(s), 3)
            self.assertTrue(set(s) <= {"\ud7ff", "\ue000"})
        hegel.run(prop, seed=42, database=None, test_cases=50)

    def test_nested(self):
        calls = []

        @hegel.test(seed=42, test_cases=100, database=None)
        def prop(tc):
            a, b = tc.draw(g.tuples(g.integers(-20, 0), g.integers(0, 20)))
            x = tc.draw(g.integers(a, b))
            flags = tc.draw(g.lists(g.booleans(), min_size=abs(x), max_size=abs(x)))
            self.assertLessEqual(a, x)
            self.assertLessEqual(x, b)
            self.assertEqual(len(flags), abs(x))
            calls.append(x)

        prop()
        self.assertEqual(len(calls), 100)
        self.assertGreater(len(set(calls)), 1)

    def test_shrink_and_reproduce(self):
        def false_property(tc):
            x = tc.draw(g.integers(-100, 100))
            self.assertLess(x, 10)

        with self.assertRaisesRegex(AssertionError, "10 not less than 10") as failure:
            hegel.run(false_property, seed=0, database=None)
        self.assertIn(blob([10]), failure.exception.__notes__[-1])
        with self.assertRaisesRegex(AssertionError, "10 not less than 10"):
            hegel.run(false_property, reproduce_blob=blob([10]), database=None)
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(false_property, reproduce_blob=blob([9]), database=None)

    def test_float_shrink_from_multiple_seeds(self):
        def prop(tc):
            x = tc.draw(g.floats())
            if x > 1.5:
                raise ValueError(x)

        for seed in range(40):
            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, seed=seed, database=None, test_cases=100)
            self.assertEqual(failure.exception.args, (2.0,))

    def test_smaller_unique_sample(self):
        def prop(tc):
            xs = tc.draw(g.sets(g.sampled_from([3, 2, 1]), min_size=2))
            if 1 in xs:
                raise ValueError(xs)

        for seed in range(50):
            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, seed=seed, database=None)
            self.assertEqual(failure.exception.args, ({1, 3},))

    def test_public_shrink_observations(self):
        observations = []
        def prop(tc):
            xs = tc.draw(g.lists(g.integers(0, 9), min_size=0, max_size=6))
            if sum(xs) >= 7:
                raise ValueError(xs)

        with hegel.observe(observations.append), self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=42, database=None, test_cases=32,
                      observability_phases=[hegel.Phase.generate, hegel.Phase.shrink])
        self.assertEqual(failure.exception.args, ([7],))
        cases = [x for x in observations if x.type == "test_case"]
        accepted = [o.metadata.shrink["accepted"] for o in cases if o.metadata.shrink]
        self.assertIn(True, accepted)
        self.assertIn(False, accepted)
        self.assertEqual(cases[-1].metadata.reproduction_blob, blob([True, 7, False]))
        self.assertIsNone(cases[-1].metadata.phase)

    def test_recursive_tree_budget(self):
        def leaves(x, depth):
            self.assertLessEqual(depth, 5)
            if isinstance(x, tuple):
                self.assertEqual(len(x), 2)
                return sum(leaves(child, depth+1) for child in x)
            self.assertTrue(-12 <= x <= 12)
            return 1

        def prop(tc):
            tree = g.recursive(g.integers(-12, 12), lambda t: g.tuples(t, t),
                               max_depth=5, max_leaves=7)
            self.assertLessEqual(leaves(tc.draw(tree), 0), 7)

        hegel.run(prop, seed=42, test_cases=100, database=None)
