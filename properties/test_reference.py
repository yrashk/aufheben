import json
import unittest
from unittest.mock import patch

import hegel as h
from hegel import generators as g

import reference as ref


class Properties(unittest.TestCase):
    def check(self, property_fn):
        h.run(property_fn, seed=2026, test_cases=100, database=None)

    def test_dependent_bounds(self):
        def prop(tc):
            a = tc.draw(g.integers(-(2**63), 2**63 - 1))
            b = tc.draw(g.integers(-(2**63), 2**63 - 1))
            lo, hi = sorted((a, b))
            x = tc.draw(g.integers(lo, hi))
            self.assertIs(type(x), int)
            self.assertTrue(lo <= x <= hi)
            self.assertEqual(tc.draw(g.integers(a, a)), a)
        self.check(prop)

    def test_lists_and_booleans(self):
        def prop(tc):
            size = tc.draw(g.integers(0, 10))
            flags = tc.draw(g.lists(g.booleans(), min_size=size, max_size=size + 3))
            self.assertTrue(size <= len(flags) <= size + 3)
            self.assertTrue(all(type(flag) is bool for flag in flags))
        self.check(prop)

    def test_identical_results_have_distinct_choice_paths(self):
        def prop(tc):
            value = tc.draw(g.integers(-5, 5))
            count = tc.draw(g.integers(1, 5))
            p = dict(kind="branch", parts=[
                dict(kind="constant", value=value),
                dict(kind="integer", lo=value, hi=value),
                dict(kind="sample", values=[value] * count),
            ])
            seen = set()
            for event in ref.record(p, 42)["trace"]:
                self.assertEqual(event["draws"], [value])
                selector, *rest = event["choice_nodes"]
                index = selector["value"]
                seen.add(index)
                if index == 0:
                    self.assertEqual(rest, [])
                else:
                    node, = rest
                    lo, hi = (value, value) if index == 1 else (0, count - 1)
                    self.assertEqual(node["constraints"]["min_value"], lo)
                    self.assertEqual(node["constraints"]["max_value"], hi)
                    self.assertTrue(lo <= node["value"] <= hi)
            self.assertEqual(seen, {0, 1, 2})
        self.check(prop)

    def test_list_choice_layout(self):
        def prop(tc):
            minimum = tc.draw(g.integers(0, 16))
            maximum = minimum + tc.draw(g.sampled_from([0, 1, 2, 9, 10, 11, 32]))
            p = dict(kind="list", minimum=minimum, maximum=maximum, lo=-2, hi=2)
            seed = tc.draw(g.integers(0, 2**64 - 1))
            for event in ref.record(p, seed, budget=12)["trace"]:
                xs, = event["draws"]
                self.assertTrue(minimum <= len(xs) <= maximum)
                nodes = event["choice_nodes"]
                if minimum != maximum:
                    flags = nodes[::2]
                    self.assertEqual([n["type"] for n in flags], ["boolean"] * (len(xs) + 1))
                    self.assertEqual([n["value"] for n in flags], [True] * len(xs) + [False])
                    self.assertEqual([n["was_forced"] for n in flags],
                                     [i < minimum for i in range(len(xs))] + [len(xs) == maximum])
                    nodes = nodes[1::2]
                self.assertEqual([n["type"] for n in nodes], ["integer"] * len(xs))
                self.assertEqual([n["value"] for n in nodes], xs)
        self.check(prop)

    def test_seeded_runs(self):
        def prop(tc):
            seed = tc.draw(g.integers(0, 2**64 - 1))
            p = tc.draw(g.sampled_from(ref.PROGRAMS))
            run = ref.record(p, seed)
            self.assertEqual(run, ref.record(p, seed))
            self.check_result(run)
        self.check(prop)

    def test_threshold_shrinking(self):
        def prop(tc):
            high = tc.draw(g.sampled_from([1, 64, 255, 256, 257, 1023, 4096, 65535]))
            threshold = tc.draw(g.integers(1, high))
            seed = tc.draw(g.integers(0, 2**64 - 1))
            p = dict(kind="integer", lo=0, hi=high, fail_at=threshold)
            run = ref.record(p, seed)
            if run["result"]["status"] == "fail":
                self.assertEqual(run["result"]["draws"], [threshold])
                self.check_result(run)
        self.check(prop)

    def check_result(self, run):
        p, result = run["program"], run["result"]
        failures = [e for e in run["trace"] if e["verdict"] == "fail"]
        if not failures:
            self.assertEqual(result, {"status": "pass"})
            return
        self.assertEqual(result["status"], "fail")
        self.assertEqual(result["draws"], failures[-1]["draws"])
        self.assertTrue(result["blob"])
        replay = ref.record(p, 0, result["blob"])
        self.assertEqual(replay["result"]["draws"], result["draws"])

    def test_corpus(self):
        runs = json.loads(ref.FILE.read_text())["runs"]
        self.assertEqual(len(runs), len(ref.PROGRAMS) * len(ref.SEEDS))
        for run in runs:
            self.check_result(run)
            p = run["program"]
            if "fail_at" in p:
                expected = [7] if p["kind"] == "list" else 10
                self.assertEqual(run["result"]["draws"], [expected])
            if p["kind"] == "boolean":
                self.assertEqual({e["draws"][0] for e in run["trace"]}, {False, True})
            if p.get("even_only"):
                self.assertIn("reject", {e["verdict"] for e in run["trace"]})

    def test_lossless_observations(self):
        for n in (-(2**63), -(2**63) - 1, 2**63 - 1, 2**63 + 1, 2**100):
            p = dict(kind="integer", lo=n, hi=n)
            run = ref.record(p, 2**64 - 1)
            event = run["trace"][0]
            expected = ["integer", str(n)] if abs(n) >= 2**63 else n
            self.assertEqual(event["draws"], [n])
            self.assertEqual(event["choice_nodes"][0]["value"], expected)
            self.assertEqual(ref.encode(event)["draws"], [expected])
            self.assertEqual(ref.encode(run)["seed"], ["integer", str(2**64 - 1)])

    def test_drift(self):
        with patch.object(ref, "FILE") as file, patch("sys.argv", ["reference.py", "--check"]):
            file.read_bytes.return_value = b"{}"
            with self.assertRaisesRegex(SystemExit, "drift"):
                ref.main()
            file.write_bytes.assert_not_called()
