import unittest

from recheck import cases
from differential import compare, difference, draw, h


class HarnessTests(unittest.TestCase):
    def test_recheck_keeps_reduced_and_generated_inputs(self):
        report = dict(batches=[
            dict(family="sum", inputs=[1, 2], findings=[dict(reduced=3)]),
            dict(family="integer", inputs=[4], findings=[]),
        ])
        self.assertEqual(list(cases(report, ["sum"])),
                         [("reduced", 3), ("generated", 1), ("generated", 2)])
        self.assertEqual(list(cases(report, None))[-1], ("generated", 4))

    def test_int63_boundaries(self):
        programs = []
        h.run(lambda tc: programs.append(draw(tc, "integer-int63", 3)["program"]),
              seed=3, database=None, test_cases=64)
        pivots = set()
        for program in programs:
            lo, hi = program["lo"], program["hi"]
            pivot = -2**62 if hi < 0 else 2**62
            self.assertLess(lo, pivot)
            self.assertGreaterEqual(hi, pivot)
            pivots.add(pivot)
        self.assertEqual(pivots, {-2**62, 2**62})

    def test_type_and_missing_field(self):
        self.assertIsNotNone(difference(True, 1))
        self.assertIsNotNone(difference(1, 1.0))
        self.assertIsNotNone(difference(0.0, -0.0))
        self.assertIsNotNone(difference({"accepted": False}, {}))

    def test_first_difference(self):
        event = dict(phase="shrink", draws=[3], choice_nodes=[dict(value=3)])
        wrong = dict(event, choice_nodes=[dict(value=4)])
        expected = dict(trace=[event, event], result={"status": "fail"})
        actual = dict(trace=[event, wrong], result={"status": "pass"})
        diff = compare(expected, actual)
        self.assertEqual((diff["call"], diff["field"]), (1, ".choice_nodes[0].value"))
        actual["trace"].pop()
        self.assertEqual(compare(expected, actual)["category"], "length")
        actual["trace"].append(event)
        self.assertEqual(compare(expected, actual)["category"], "result.status")

    def test_length_preserves_health_check(self):
        full = dict(trace=[{}], result=dict(status="unsatisfiable"))
        short = dict(trace=[], result=dict(status="health_check", check="filter_too_much"))
        self.assertEqual(compare(full, short)["category"], "length:candidate:filter_too_much")
        self.assertEqual(compare(short, full)["category"], "length:rust:filter_too_much")

    def test_reproducible_generation(self):
        def generate():
            cases = []
            h.run(lambda tc: cases.append(draw(tc, "list", 11)), seed=11,
                  phases=[h.Phase.generate], test_cases=20, database=None)
            return cases

        first = generate()
        self.assertEqual(first, generate())
        self.assertGreater(len({x["seed"] for x in first}), 1)
        self.assertGreater(len({x["program"]["maximum"] for x in first}), 1)
