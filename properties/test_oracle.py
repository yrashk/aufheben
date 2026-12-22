import base64
import ipaddress
import json
import math
from pathlib import Path
import struct
import unittest

import oracle
import mixed_replay
import mixed_campaign
import zlib
from differential import program
from oracle import g, h


class OracleProperties(unittest.TestCase):
    def test_unique_retries_and_terminal_markers(self):
        from copy import deepcopy
        p = dict(kind="unique", lo=0, hi=0, minimum=1, maximum=3)
        run = oracle.record(p, 17, 64)
        stop = next(e for e in run["trace"] if e["choice_nodes"][-1]["was_forced"])
        self.assertEqual(len(stop["choice_nodes"]), 11)
        for index in (0, -1):
            altered = deepcopy(stop)
            altered["choice_nodes"][index]["was_forced"] = False
            with self.assertRaises(ValueError):
                oracle.validate_unique(p, altered)
        for maximum in (2, 3):
            p.update(hi=1, minimum=2, maximum=maximum)
            interrupted = oracle.record(p, 1, 2)["trace"][0]
            self.assertEqual(interrupted["verdict"], "interrupted")
            interrupted["choice_nodes"].pop()
            with self.assertRaises(ValueError):
                oracle.validate_unique(p, interrupted)

    def test_distinct_order_and_lossless_attempts(self):
        from copy import deepcopy
        for kind in ("set", "unique"):
            p = dict(kind=kind, lo=2**64, hi=2**64+3, minimum=2, maximum=2)
            event = next(e for e in oracle.record(p, 3, 16)["trace"] if e["draws"])
            altered = deepcopy(event)
            values = altered["draws"][0]
            (values[1] if kind == "set" else values).reverse()
            with self.assertRaises(ValueError):
                oracle.validate_unique(p, altered)
            event["choice_nodes"][0]["value"] = 2**64
            with self.assertRaises(ValueError):
                oracle.validate_unique(p, event)

    def test_nested_branch_tapes(self):
        from copy import deepcopy
        p = dict(kind="sequence", minimum=1, maximum=2,
                 element=dict(kind="branch", parts=[
                     dict(kind="tuple", parts=[dict(kind="constant", value=0),
                                               dict(kind="boolean")]),
                     dict(kind="sequence", element=dict(kind="integer", lo=0, hi=0),
                          minimum=2, maximum=2)]))
        run = oracle.record(p, 17, 12)
        first = run["trace"][0]
        self.assertEqual(first["draws"][0][0], (0, False))
        self.assertEqual(len(first["choice_nodes"]), 4)
        for change in ("selector", "flag", "type", "short", "trailing", "wrong bounds"):
            with self.subTest(change=change):
                altered = deepcopy(run)
                event = altered["trace"][0]
                nodes = event["choice_nodes"]
                if change == "selector":
                    nodes[1]["value"] = 1
                elif change == "flag":
                    nodes[0]["was_forced"] = False
                elif change == "type":
                    event["draws"] = [[(0, 0)]]
                elif change == "short":
                    nodes.pop()
                elif change == "trailing":
                    nodes.append(nodes[-1])
                else:
                    nodes[1]["constraints"]["max_value"] = 2
                with self.assertRaises(ValueError):
                    oracle.validate_composition(p, altered, 12)

    def test_choice_free_nested_tape_stops_at_one_callback(self):
        p = dict(kind="sequence", minimum=2, maximum=2,
                 element=dict(kind="tuple", parts=[dict(kind="constant", value=2**65)]))
        run = oracle.record(p, 0, 16)
        self.assertEqual(len(run["trace"]), 1)
        self.assertEqual(run["trace"][0]["choice_nodes"], [])
        run["trace"] *= 2
        with self.assertRaisesRegex(ValueError, "termination"):
            oracle.validate_composition(p, run, 16)

    def test_product_tape_semantics(self):
        from copy import deepcopy
        parts = [dict(kind="constant", value=3), dict(kind="boolean"),
                 dict(kind="sample", values=["only"]),
                 dict(kind="affine", lo=2**64, hi=2**64+5, scale=-2, offset=7)]
        run = oracle.record(dict(kind="tuple", parts=parts), 17, 12)
        for path, value in [
            (("draws",), [(3, 0, "only", run["trace"][0]["draws"][0][-1])]),
            (("choice_nodes", 1, "value"), 1),
            (("choice_nodes", 2, "constraints", "min_value"), 2**64),
            (("choice_nodes", 2, "was_forced"), True),
            (("choice_nodes", 2, "value"), 2**64),
        ]:
            altered = deepcopy(run)
            target = altered["trace"][0]
            for key in path[:-1]:
                target = target[key]
            target[path[-1]] = value
            with self.subTest(path=path), self.assertRaises(ValueError):
                oracle.validate_product(parts, altered, 12)

    def test_empty_product_tape_termination(self):
        parts = [dict(kind="constant", value=0)] * 2
        run = oracle.record(dict(kind="tuple", parts=parts), 7, 12)
        self.assertEqual(len(run["trace"]), 1)
        run["trace"] *= 12
        with self.assertRaisesRegex(ValueError, "termination"):
            oracle.validate_product(parts, run, 12)

    def test_fixed_pair_sum(self):
        def prop(tc):
            p = program(tc, "fixed-pair-sum")
            seed = tc.draw(g.integers(0, 2**64-1))
            run = oracle.record(p, seed, 16)
            for e in run["trace"]:
                nodes = e["choice_nodes"]
                if e["verdict"] == "interrupted":
                    self.assertEqual(e["phase"], "shrink")
                    self.assertFalse(e["accepted"])
                    self.assertEqual(e["draws"], [])
                    self.assertLess(len(nodes), 2)
                    continue
                (xs,) = e["draws"]
                self.assertEqual(len(xs), 2)
                if nodes is not None:
                    self.assertEqual([n["value"] for n in nodes], xs)
                    self.assertEqual([n["type"] for n in nodes], ["integer"]*2)
                self.assertEqual(e["verdict"], "fail" if sum(xs) >= p["fail_at"] else "pass")
            if run["result"]["status"] == "fail":
                # Transfer as much of the sum as possible to the second slot.
                b = min(p["fail_at"], p["hi"])
                self.assertEqual(run["result"]["draws"], [[p["fail_at"] - b, b]])
        self.check(prop)

    def test_shifted_window_minimum(self):
        data = json.loads((Path(__file__).parent / "reports/shifted-window.json").read_text())
        outcomes = set()
        for case in data["batches"][0]["inputs"]:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            best = None
            for event in run["trace"]:
                x, = event["draws"]
                self.assertLessEqual(p["lo"], x)
                self.assertLessEqual(x, p["hi"])
                fails = p["fail_at"] <= x <= p["fail_through"]
                self.assertEqual(event["verdict"], "fail" if fails else "pass")
                if event["phase"] == "generate" and fails:
                    best = x
                if event.get("accepted"):
                    self.assertTrue(fails)
                    self.assertLess((abs(x), x < 0), (abs(best), best < 0))
                    best = x
            if best is None:
                self.assertEqual(run["result"]["status"], "pass")
                outcomes.add("pass")
            else:
                # Project zero into the failure interval, even if the generator
                # crosses zero but both failure bounds are strictly negative.
                minimum = max(p["fail_at"], min(0, p["fail_through"]))
                self.assertEqual(best, minimum)
                self.assertEqual(run["result"]["draws"], [minimum])
                outcomes.add((minimum > 0) - (minimum < 0))
        self.assertEqual(outcomes, {"pass", -1, 0, 1})

    def test_mapped_window(self):
        def prop(tc):
            p = program(tc, "mapped-window")
            seed = tc.draw(g.integers(0, 2**64-1))
            run = oracle.record(p, seed, 8)
            for event in run["trace"]:
                x, = event["draws"]
                if event["choice_nodes"] is not None:
                    node, = event["choice_nodes"]
                    self.assertEqual(x, p["offset"] + p["scale"]*node["value"])
                expected = ("reject" if x % p["multiple_of"] else
                            "fail" if p["fail_at"] <= x <= p["fail_through"] else "pass")
                self.assertEqual(event["verdict"], expected)
                if event.get("accepted"):
                    self.assertEqual(expected, "fail")
            if run["result"]["status"] == "fail":
                import reference
                replay = reference.record(p, seed, blob=run["result"]["blob"])
                self.assertEqual(replay["trace"][0]["draws"], run["result"]["draws"])
                self.assertEqual(replay["trace"][0]["verdict"], "fail")
        self.check(prop)

    def test_continuations_are_not_boolean_elements(self):
        p = dict(kind="sequence", element=dict(kind="boolean"), minimum=1, maximum=2)
        run = oracle.record(p, 7, 12)
        nodes = run["trace"][0]["choice_nodes"]
        nodes[0], nodes[1] = nodes[1], nodes[0]
        with self.assertRaisesRegex(ValueError, "continuation"):
            oracle.validate_sequence(p, run)
        fixed = dict(p, maximum=1)
        run = oracle.record(fixed, 7, 12)
        run["trace"][0]["choice_nodes"].append(nodes[-1])
        with self.assertRaisesRegex(ValueError, "fixed sequence"):
            oracle.validate_sequence(fixed, run)

    def test_interrupted_sequence_requires_an_unfinished_tape(self):
        from copy import deepcopy
        p = dict(kind="list", lo=0, hi=1, minimum=2, maximum=3, fail_at=1)
        run = oracle.record(p, 728034928049165770, 1)
        event = run["trace"][8]
        self.assertEqual(event["verdict"], "interrupted")
        for patch in [dict(accepted=True), dict(draws=[[]]), dict(phase="generate")]:
            with self.assertRaises(ValueError):
                oracle.validate_sequence(p, dict(trace=[dict(event, **patch)]))
        for key in ("value", "was_forced"):
            wrong = deepcopy(event)
            wrong["choice_nodes"][-1][key] = False
            with self.assertRaisesRegex(ValueError, "interrupted continuation"):
                oracle.validate_sequence(p, dict(trace=[wrong]))

    def test_list_precision(self):
        def prop(tc):
            p = program(tc, "list-precision")
            self.assertTrue(any(float(i)==float(i+1) for i in range(p["lo"],p["hi"])))
            seed = tc.draw(g.integers(0, 2**64-1))
            for event in oracle.record(p, seed, 12)["trace"]:
                xs, = event["draws"]
                self.assertTrue(p["minimum"] <= len(xs) <= p["maximum"])
                self.assertTrue(all(p["lo"] <= x <= p["hi"] for x in xs))
                nodes = event["choice_nodes"]
                self.assertEqual(xs, [n["value"] for n in nodes if n["type"]=="integer"])
                flags = [n for n in nodes if n["type"]=="boolean"]
                if p["minimum"] == p["maximum"]:
                    self.assertFalse(flags)
                else:
                    self.assertEqual([n["value"] for n in flags], [True]*len(xs)+[False])
                    self.assertEqual([n["was_forced"] for n in flags],
                                     [i<p["minimum"] or i==p["maximum"] for i in range(len(xs)+1)])
        self.check(prop)

    def test_filter_rejects_corrupt_history(self):
        from copy import deepcopy
        p = dict(kind="filter", lo=0, hi=1, divisor=2)
        run = oracle.record(p, 1, 2)
        first = run["trace"][0]
        self.assertEqual(first["verdict"], "interrupted")
        for change in ("missing", "accepted", "draw", "verdict", "extra", "short"):
            with self.subTest(change=change):
                altered = deepcopy(run)
                trace = altered["trace"]
                if change == "missing":
                    trace[0]["choice_nodes"].pop()
                elif change == "accepted":
                    trace[0]["choice_nodes"][0]["value"] = 1
                elif change == "draw":
                    trace[-1]["draws"] = [True]
                elif change == "verdict":
                    trace[0]["verdict"] = "reject"
                elif change == "extra":
                    trace.append(trace[-1])
                else:
                    trace.pop()
                with self.assertRaises(ValueError):
                    oracle.validate_filter(p, altered, 2)

    def test_filter_health_and_exhaustion_limits(self):
        for suppress, limit in ((False, 50), (True, 459)):
            p = dict(kind="filter", lo=0, hi=0, divisor=2, suppress_filter=suppress)
            run = oracle.record(p, 3, 2)
            self.assertEqual(len(run["trace"]), limit)
            run["result"]["status"] = "pass"
            with self.assertRaises(ValueError):
                oracle.validate_filter(p, run, 2)

    def test_filter_boundaries(self):
        def prop(tc):
            p = program(tc, "filter-boundaries")
            seed = tc.draw(g.integers(0, 2**64-1))
            run = oracle.record(p, seed, 3)
            for event in run["trace"]:
                values = [n["value"] for n in event["choice_nodes"]]
                self.assertTrue(1 <= len(values) <= 3)
                self.assertTrue(all(x % p["divisor"] == 0 for x in values[:-1]))
                if event["verdict"] == "interrupted":
                    self.assertEqual(len(values), 3)
                    self.assertEqual(values[-1] % p["divisor"], 0)
                    self.assertEqual(event["draws"], [])
                else:
                    self.assertNotEqual(values[-1] % p["divisor"], 0)
                    self.assertEqual(event["draws"], [values[-1]])
            if p["lo"] == p["hi"]:
                expected = "unsatisfiable" if p["suppress_filter"] else "health_check"
                self.assertEqual(run["result"]["status"], expected)
        self.check(prop)

    def test_sum_byte_boundaries(self):
        import reference
        def prop(tc):
            p = program(tc, "sum-byte-boundaries")
            seed = tc.draw(g.integers(0, 2**64-1))
            run = oracle.record(p, seed, 12)
            for event in run["trace"]:
                if event["verdict"] == "interrupted":
                    self.assertEqual(event["draws"], [])
                    self.assertFalse(event["accepted"])
                elif event["verdict"] == "fail":
                    xs, = event["draws"]
                    self.assertEqual(len(xs), 2)
                    self.assertGreaterEqual(sum(xs), p["fail_at"])
            if run["result"]["status"] == "fail":
                result = run["result"]
                replay = reference.record(p, seed, blob=result["blob"])
                self.assertEqual(replay["trace"][0]["draws"], result["draws"])
                self.assertEqual(replay["trace"][0]["verdict"], "fail")
        self.check(prop)

    def test_required_elements(self):
        for family, count in [("sum-pairs", 2), ("sum-wide-pairs", 2),
                              ("sum-required-triples", 3)]:
            def prop(tc):
                p = program(tc, family)
                self.assertLess((count-1)*p["hi"], p["fail_at"])
                self.assertLessEqual(p["fail_at"], count*p["hi"])
                xs = tc.draw(g.lists(g.integers(0, p["hi"]), min_size=0,
                                    max_size=p["maximum"]))
                if sum(xs) >= p["fail_at"]:
                    self.assertGreaterEqual(sum(x > 0 for x in xs), count)
            self.check(prop)

    def test_three_element_witnesses(self):
        import reference
        for hi, maximum, threshold, index, probe, accepted in [
            (3, 3, 7, 42, [1, 3, 3], True),
            (2, 4, 5, 53, [0, 2, 1], False),
        ]:
            p = dict(kind="list", lo=0, hi=hi, minimum=0, maximum=maximum, fail_at=threshold)
            run = reference.record(p, 42, budget=64)
            self.assertEqual(run["trace"][index]["draws"], [probe])
            self.assertIs(run["trace"][index]["accepted"], accepted)
            result = run["result"]
            self.assertEqual(result["draws"], [[1, hi, hi]])
            replay = reference.record(p, 0, blob=result["blob"])
            self.assertEqual(replay["trace"][-1]["draws"], result["draws"])

    def test_duplicate_membership_and_order(self):
        import reference
        for target, seed, budget, index, probes in [
            (15, 8049279563992743450, 11, 16, [[5, 5, 5], [0, 0, 0]]),
            (13, 11772612783605501880, 32, 124, [[1, 3, 3], [1, 4, 4]]),
        ]:
            p = dict(kind="list", lo=0, hi=6, minimum=0, maximum=3, fail_at=target)
            run = reference.record(p, seed, budget=budget)
            self.assertEqual([e["draws"][0] for e in run["trace"][index:index+2]], probes)
            self.assertEqual(run["result"]["draws"], [[target-12, 6, 6]])

    def test_sum_pair_shrink_and_replay(self):
        import reference
        import zlib
        seed = 4267051902068883773
        for hi, target, wanted in [(1, 2, [1, 1]), (2, 3, [1, 2]),
                                   (2, 4, [2, 2]), (4, 6, [2, 4])]:
            p = dict(kind="list", lo=0, hi=hi, minimum=0, maximum=2, fail_at=target)
            run = reference.record(p, 42 if hi == 4 else seed, budget=64 if hi == 4 else 32)
            result = run["result"]
            self.assertEqual(result["draws"], [wanted])
            self.assertGreaterEqual(sum(wanted), target)
            if hi == 2:
                index, probe = (20, [0, 1]) if target == 3 else (31, [0])
                self.assertEqual(run["trace"][index]["draws"], [probe])
            data = base64.b64decode(result["blob"])
            self.assertEqual(data[0], int(hi != 4))
            body = zlib.decompress(data[1:]) if data[0] else data[1:]
            if hi == 4:
                self.assertEqual(len(zlib.compress(body)), len(body))
            else:
                self.assertLess(len(data)-1, len(body))
            replay = reference.record(p, seed, blob=result["blob"])
            self.assertEqual(replay["trace"][-1]["draws"], [wanted])
            self.assertEqual(replay["trace"][-1]["verdict"], "fail")

    def test_boolean_boundaries_and_replay(self):
        import reference
        p = dict(kind="boolean", fail_at=1)
        failure = reference.record(p, 42, budget=12)["result"]
        self.assertEqual(failure["blob"], "AAEAAAABAQ==")
        for probability in (2.0**-53, 0.5 - 2.0**-53, 1 - 2.0**-53):
            weighted = dict(kind="weighted", p=probability)
            for event in oracle.record(weighted, 2**64 - 1, 11)["trace"]:
                node, = event["choice_nodes"]
                self.assertEqual(node["constraints"]["p"], probability)
                self.assertIs(node["was_forced"], False)

    def test_probability_half(self):
        def prop(tc):
            p = program(tc, "probability-half")
            q = p["p"]
            threshold = int(q * 2**64)
            step = 1024 if q < 0.5 else 2048
            self.assertEqual((threshold - 2**63) % step, 0)
            seed = tc.draw(g.integers(0, 2**64 - 1))
            runs = [oracle.record(dict(kind="weighted", p=x), seed, 3)
                    for x in sorted((q, 0.5))]
            for a, b in zip(*(run["trace"] for run in runs)):
                self.assertLessEqual(a["draws"][0], b["draws"][0])
                self.assertFalse(a["choice_nodes"][0]["was_forced"])
                self.assertFalse(b["choice_nodes"][0]["was_forced"])
        self.check(prop)

    def test_probability_mantissa(self):
        def prop(tc):
            p = program(tc, "probability-mantissa")
            numerator, denominator = p["p"].as_integer_ratio()
            self.assertTrue(0 < numerator < denominator <= 2**53)
            self.assertEqual(numerator % 2, 1)
            self.assertIsInstance(tc.draw(oracle.generator(p)), bool)
        self.check(prop)

    def test_descending_map_preserves_choice(self):
        import reference
        p = dict(kind="affine", lo=-100, hi=100, scale=-3, offset=1, fail_at=31)
        run = oracle.record(p, 42, 32)
        self.assertEqual(run["result"]["draws"], [31])
        self.assertEqual(run["trace"][-1]["choice_nodes"][0]["value"], -10)
        raw = reference.record(dict(kind="integer", lo=-100, hi=100,
                                    fail_at=-10, fail_through=-10),
                               42, blob=run["result"]["blob"])
        self.assertEqual(raw["trace"][0]["draws"], [-10])
        cases = []
        self.check(lambda tc: cases.append(program(tc, "descending-map")))
        for case in cases:
            for event in oracle.record(case, 42, 4)["trace"]:
                if event["choice_nodes"]:
                    raw = event["choice_nodes"][0]["value"]
                    self.assertEqual(event["draws"], [case["scale"]*raw + case["offset"]])
                    if event["verdict"] == "fail":
                        self.assertLess(raw, 0)

    def test_crossing_window(self):
        cases = [
            (-2, 2, 10913482489346013613, 3, [0, 2, 1, -1]),
            (-7, 0, 10913482489346013612, 1, [0, -1, -7, -3, -4, -5, -6]),
        ]
        for lo, hi, seed, budget, expected in cases:
            p = dict(kind="integer", lo=lo, hi=hi, fail_at=-2, fail_through=-1)
            run = oracle.record(p, seed, budget)
            self.assertEqual([e["draws"][0] for e in run["trace"] if e["phase"] == "shrink"],
                             expected)
            self.assertEqual(run["result"]["draws"], [-1])
        def prop(tc):
            p = program(tc, "crossing-window")
            self.assertTrue(p["lo"] <= p["fail_at"] <= p["fail_through"] < 0 <= p["hi"])
            value = tc.draw(g.integers(p["lo"], p["hi"]))
            self.assertTrue(p["lo"] <= value <= p["hi"])
        self.check(prop)

    def test_negative_windows(self):
        p = dict(kind="integer", lo=-8, hi=-1, fail_at=-1, fail_through=-1)
        run = oracle.record(p, 4813398660549407230, 2)
        self.assertEqual([e["draws"][0] for e in run["trace"] if e["phase"] == "shrink"],
                         [-2, -8, -3, -4, -5, -6])
        p.update(lo=-100, hi=-10, fail_at=-70, fail_through=-35)
        run = oracle.record(p, 42, 64)
        self.assertEqual(run["result"]["draws"], [-35])
        self.assertNotIn([-28], [e["draws"] for e in run["trace"] if e["phase"] == "shrink"])
        def prop(tc):
            p = program(tc, "negative-window")
            self.assertTrue(p["lo"] <= p["fail_at"] <= p["fail_through"] <= p["hi"] < 0)
            x = tc.draw(g.integers(p["lo"], p["hi"]))
            self.assertTrue(0 <= p["hi"] - x <= p["hi"] - p["lo"])
        self.check(prop)

    def test_offset_threshold(self):
        p = dict(kind="integer", lo=1, hi=8, fail_at=1)
        run = oracle.record(p, 7785142659680437999, 1)
        self.assertEqual([e["draws"][0] for e in run["trace"]],
                         [3]*6 + [1, 2, 8, 4, 5, 6, 1])
        self.assertEqual(run["result"]["draws"], [1])
        def prop(tc):
            p = program(tc, "offset-threshold")
            self.assertTrue(0 < p["lo"] <= p["fail_at"] <= p["hi"])
            x = tc.draw(g.integers(p["lo"], p["hi"]))
            self.assertTrue(0 <= x - p["lo"] <= p["hi"] - p["lo"])
        self.check(prop)

    def test_divisible_window(self):
        cases = []
        def prop(tc):
            cases.append(program(tc, "divisible-window"))
        self.check(prop)
        for p in cases:
            run = oracle.record(p, 42, 5)
            for event in run["trace"]:
                x, = event["draws"]
                verdict = ("reject" if x % p["multiple_of"] else
                           "fail" if p["fail_at"] <= x <= p["fail_through"] else "pass")
                self.assertEqual(event["verdict"], verdict)
                if event.get("accepted"):
                    self.assertEqual(verdict, "fail")

    def test_integer_seam(self):
        import reference
        def prop(tc):
            p = program(tc, "integer-seam")
            lo, hi = p["lo"], p["hi"]
            self.assertLess(min(abs(lo), abs(hi)), 2**63)
            self.assertGreaterEqual(max(abs(lo), abs(hi)), 2**63)
            x = tc.draw(g.integers(lo, hi))
            for n in (lo, hi, x):
                wire = reference.encode(n)
                if abs(n) >= 2**63:
                    self.assertEqual(wire, ["integer", str(n)])
                else:
                    self.assertIs(type(wire), int)
                    self.assertEqual(wire, n)
        self.check(prop)

    def test_integer_landmarks(self):
        landmarks = {10**k for k in range(5, 19)} | {math.factorial(k) for k in range(9, 21)}
        landmarks.update((510510, 6469693230, 304250263527210))
        def prop(tc):
            p = program(tc, "integer-landmarks")
            lo, hi = p["lo"], p["hi"]
            self.assertTrue(any(lo <= x <= hi or lo <= -x <= hi for x in landmarks))
            self.assertTrue(lo <= tc.draw(g.integers(lo, hi)) <= hi)
        self.check(prop)

    def test_integer_replay_boundaries(self):
        import reference
        for value in (-2**63, 2**64-1):
            p = dict(kind="integer", lo=value, hi=value, fail_at=value)
            result = reference.record(p, 42, budget=32)["result"]
            replay = reference.record(p, 42, blob=result["blob"], budget=32)
            self.assertEqual(replay["trace"][0]["draws"], [value])
            self.assertEqual(replay["trace"][0]["verdict"], "fail")

    def test_probability_neighbors(self):
        for pivot in (0.0, 2.0**-1022, 2.0**-64, 0.5, 1.0):
            for direction in (0.0, pivot, 1.0):
                p = math.nextafter(pivot, direction)
                run = oracle.record(dict(kind="weighted", p=p), 1, 4)
                for event in run["trace"]:
                    node, = event["choice_nodes"]
                    self.assertEqual(node["constraints"]["p"], p)
                    self.assertIs(node["was_forced"], p in (0.0, 1.0))
                    self.assertEqual(event["draws"], [node["value"]])
                    if p in (0.0, 1.0):
                        self.assertIs(node["value"], bool(p))

    def test_unicode_seams(self):
        def prop(tc):
            p = program(tc, "unicode-seams")
            value = tc.draw(oracle.generator(p))
            self.assertTrue(p["minimum"] <= len(value) <= p["maximum"])
            self.assertTrue(set(value) <= set(p["alphabet"]))
            self.assertEqual(value.encode("utf-16").decode("utf-16"), value)
        self.check(prop)

    def check(self, prop):
        h.run(prop, seed=91342, test_cases=100, database=None)

    def test_large_integer_prefixes_stay_on_the_current_side(self):
        p = dict(kind="integer", lo=-260, hi=260, multiple_of=26, fail_at=202, suppress_filter=True)
        run = oracle.record(p, 8129528345297630327, 64)
        self.assertEqual(run["result"]["draws"], [260])
        self.assertEqual([e["draws"] for e in run["trace"][64:69]], [[2], [8], [16], [32], [65]])

    def test_coarse_probe_cutoff(self):
        p = dict(kind="list", lo=0, hi=11, minimum=0, maximum=3, fail_at=10)
        for seed, initial, probe in [(7, [10], [0]), (19, [11, 1, 7], [11, 0, 7])]:
            events = oracle.record(p, seed, 1)["trace"]
            self.assertEqual(events[0]["draws"], [initial])
            self.assertEqual(events[6]["draws"], [probe])
            self.assertFalse(events[6]["accepted"])

    def test_duplicate_groups_reform_after_reduction(self):
        p = dict(kind="list", lo=0, hi=9, minimum=0, maximum=3, fail_at=9)
        events = oracle.record(p, 18121792426341327168, 1)["trace"]
        self.assertEqual(events[0]["draws"], [[3, 4, 4]])
        self.assertTrue(events[14]["accepted"])
        self.assertEqual(events[14]["draws"], [[3, 3, 3]])
        self.assertEqual([e["draws"] for e in events[16:19]], [[[n] * 3] for n in range(3)])

    def test_bisection_precedes_common_offset(self):
        p = dict(kind="list", lo=0, hi=29, minimum=0, maximum=3, fail_at=24)
        events = oracle.record(p, 7585866680429664562, 11)["trace"]
        self.assertEqual([e["draws"] for e in events[38:41]], [[[6, 15]], [[9, 11]], [[8, 14]]])

    def test_no_zero_quotient_probe(self):
        p = dict(kind="list", lo=0, hi=18, minimum=0, maximum=3, fail_at=18)
        events = oracle.record(p, 7585866819726832802, 8)["trace"]
        self.assertEqual(events[33]["draws"], [[3, 0]])
        self.assertEqual(events[41]["draws"], [[0, 15]])

    def test_prefix_order_after_redistribution(self):
        p = dict(kind="list", lo=0, hi=7, minimum=0, maximum=3, fail_at=6)
        events = oracle.record(p, 18012348902572729743, 1)["trace"]
        self.assertEqual([e["draws"] for e in events[56:59]], [[[0, 0, 6]], [[0]], [[0, 0]]])

    def test_dependent_span_mutation(self):
        p = dict(kind="dependent", lo=-(2**63), hi=2**63-1)
        events = oracle.record(p, 42, 13)["trace"]
        self.assertEqual([e["draws"] for e in events[9:]], [
            [291515283, 4822, 16411], [4822]*3, [291515283]*3, [10495, -63, 928]])
        cases = []
        self.check(lambda tc: cases.append(program(tc, "dependent-span")))
        for case in cases:
            for e in oracle.record(case, 42, 13)["trace"]:
                oracle.validate_dependent(case, e)

    def test_dependent_unsigned_wire_types(self):
        p = dict(kind="dependent", lo=2**63-3, hi=2**63+256)
        events = oracle.record(p, 42, 32)["trace"]
        mixed = False
        for event in events:
            oracle.validate_dependent(p, event)
            a, b, x = event["draws"]
            def wire(n):
                return ["integer", str(n)] if n >= 2**63 else n
            derived = event["choice_nodes"][2]
            bounds = derived["constraints"]
            self.assertEqual(derived["value"], wire(x))
            self.assertEqual(bounds["min_value"], wire(min(a, b)))
            self.assertEqual(bounds["max_value"], wire(max(a, b)))
            mixed |= min(a, b) < 2**63 <= max(a, b)
        self.assertTrue(mixed)

    def test_dynamic_constraints_are_checked_independently(self):
        p = dict(kind="dependent", lo=-(1 << 63), hi=-(1 << 63) + 256)
        event = oracle.record(p, 42, 2)["trace"][0]
        oracle.validate_dependent(p, event)
        event["choice_nodes"][2]["constraints"]["max_value"] = 0
        with self.assertRaisesRegex(ValueError, "dynamic constraints"):
            oracle.validate_dependent(p, event)

    def test_big_integer_bounds_and_tape(self):
        def prop(tc):
            anchor = 1 << tc.draw(g.sampled_from([128, 200, 512, 1024]))
            width = tc.draw(g.sampled_from([0, 1, 255, 256, anchor, 2 * anchor]))
            lo, hi = anchor - width, anchor
            if tc.draw(g.booleans()):
                lo, hi = -hi, -lo
            p = dict(kind="integer", lo=lo, hi=hi)
            for event in oracle.record(p, tc.draw(g.integers(0, 2**64 - 1)), 5)["trace"]:
                value, = event["draws"]
                node, = event["choice_nodes"]
                self.assertTrue(lo <= value <= hi)
                self.assertEqual(oracle.ref.encode(node["value"]), oracle.ref.encode(value))
                bounds = node["constraints"]
                self.assertEqual(oracle.ref.encode([bounds["min_value"], bounds["max_value"]]),
                                 oracle.ref.encode([lo, hi]))
        self.check(prop)

    def test_uuid_fields_and_nil_branch(self):
        seen_nil = False
        for p in oracle.PROGRAMS:
            if p["kind"] != "uuid":
                continue
            for event in oracle.record(p, 73, 100)["trace"]:
                nodes = iter(event["choice_nodes"])
                value = event["draws"][0]
                if p["allow_nil"] and next(nodes)["value"]:
                    self.assertEqual(list(nodes), [])
                    self.assertEqual(value, "0" * 32)
                    seen_nil = True
                    continue
                hi, lo = [int(v[1]) if isinstance(v, list) else v
                          for v in (n["value"] for n in nodes)]
                raw = bytearray(hi.to_bytes(8) + lo.to_bytes(8))
                if p["version"]:
                    raw[6] = p["version"] * 16 + raw[6] % 16
                    raw[8] = 128 + raw[8] % 64
                elif not any(raw):
                    raw[-1] = 1
                self.assertEqual(value, raw.hex())
        self.assertTrue(seen_nil)

    def test_network_endpoint_tapes(self):
        # Explicit replay covers endpoint offsets too rare for small seed sets.
        for version, blob, expected in [
            (4, "AXicY2YAAi5GIMEIocQhFAMAAtUAPQ==", "255.255.255.255"),
            (6, "AXicY2YAAi5GIMEIoYQYuASA1H9UwAgAjZsPOQ==",
             "fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"),
        ]:
            visited = []
            def prop(tc):
                visited.append(tc.draw(g.ip_addresses(v=version)))
                raise RuntimeError("endpoint")
            with self.assertRaisesRegex(RuntimeError, "endpoint"):
                h.run(prop, database=None, reproduce_blob=blob)
            self.assertEqual(visited, [ipaddress.ip_address(expected)])

    def test_ipv6_offset_and_word_order(self):
        def integer(x):
            return int(x[1]) if isinstance(x, list) and x[0] == "integer" else x

        # Observe the reference independently of every port's network table.
        seen = set()
        for event in oracle.record(dict(kind="ipv6", mixed=False), 42, 300)["trace"]:
            first, second, third = event["choice_nodes"]
            address = int(event["draws"][0], 16)
            offset = integer(third["value"])
            maximum = integer(third["constraints"]["max_value"])
            self.assertTrue(0 <= offset <= maximum)
            if first["value"] == 0:
                self.assertEqual(address, (integer(second["value"]) << 64) | offset)
            else:
                self.assertEqual(address & maximum, offset)
                seen.add(maximum.bit_length())
        self.assertIn(121, seen)

    def test_mixed_ip_choice_structure(self):
        def prop(tc):
            seed = tc.draw(g.integers(0, 2**64-1))
            for event in oracle.record(dict(kind="ipv6", mixed=True), seed, 16)["trace"]:
                value, = event["draws"]
                family, mode, *payload = event["choice_nodes"]
                v4 = family["value"] == 0
                self.assertEqual("." in value, v4)
                packed = ipaddress.IPv4Address(value).packed if v4 else bytes.fromhex(value)
                self.assertEqual(len(packed), 4 if v4 else 16)
                if mode["value"] == 0:
                    # Unrestricted addresses are four octets or two unsigned words.
                    width = 1 if v4 else 8
                    self.assertEqual(len(payload), len(packed)//width)
                    for i, node in enumerate(payload):
                        actual = int.from_bytes(packed[i*width:(i+1)*width], "big")
                        raw = node["value"]
                        self.assertEqual(actual, int(raw[1]) if isinstance(raw, list) else raw)
                else:
                    index, offset = payload
                    self.assertEqual(index["constraints"]["max_value"], 23 if v4 else 19)
                    limit = offset["constraints"]["max_value"]
                    mask = int(limit[1]) if isinstance(limit, list) else limit
                    self.assertEqual(mask & (mask+1), 0)
                    raw = offset["value"]
                    self.assertEqual(int.from_bytes(packed, "big") & mask,
                                     int(raw[1]) if isinstance(raw, list) else raw)
        self.check(prop)

    def test_ipv4_inclusive_bounds(self):
        for prefix in range(33):
            for anchor in (0, 0x7fffffff, 0x80000000, 0xffffffff):
                network = ipaddress.IPv4Network((anchor, prefix), strict=False)
                lo, hi = int(network.network_address), int(network.broadcast_address)
                p = dict(kind="ipv4", base=lo, prefix=prefix)
                for event in oracle.record(p, 123, 3)["trace"]:
                    node, = event["choice_nodes"]
                    address, = event["draws"]
                    self.assertEqual(int(ipaddress.IPv4Address(address)), node["value"])
                    self.assertEqual(node["constraints"]["min_value"], lo)
                    self.assertEqual(node["constraints"]["max_value"], hi)
                    self.assertFalse(node["was_forced"])

    def test_ipv4_network_membership(self):
        def prop(tc):
            prefix = tc.draw(g.integers(0, 32))
            base = tc.draw(g.integers(0, 2**32-1)) & (2**32 - (1 << (32-prefix)))
            addr = tc.draw(oracle.generator(dict(kind="ipv4", base=base, prefix=prefix)))
            self.assertIn(addr, ipaddress.IPv4Network((base, prefix)))
            self.assertEqual(oracle.portable(addr), str(addr))
        self.check(prop)

    def test_nan_payload_replay(self):
        # Same single-choice tape as baselines/workers/typescript-control.mjs.
        payload = 0x7fff257d70174927
        tape = base64.b64encode(struct.pack("<BIBQ", 0, 1, 2, payload)).decode()
        for width in (32, 64):
            calls = []
            def body(tc):
                x = tc.draw(g.floats(width=width))
                calls.append(int.from_bytes(struct.pack(">d", x), "big"))
                raise oracle.ref.Counterexample
            with self.assertRaises(oracle.ref.Counterexample):
                h.run(body, **oracle.ref.OPTIONS, phases=oracle.ref.PHASES,
                      seed=0, reproduce_blob=tape)
            self.assertEqual(calls, [payload])

    def test_signed_integer_tape_boundaries(self):
        for bit in (7, 15, 31, 53, 63, 64, 127, 128, 255, 511):
            for sign in (-1, 1):
                for delta in (-1, 0, 1):
                    n = sign * (1 << bit) + delta
                    parts = [dict(kind="integer", lo=n, hi=n), dict(kind="boolean")]
                    case = dict(program=dict(kind="tuple", parts=parts), seed=0)
                    event, blob = mixed_campaign.reference(case)
                    integer, flag = event["draws"][0]
                    self.assertEqual(integer, ["integer", str(n)] if abs(n) >= 2**63 else n)
                    size = (n if n >= 0 else ~n).bit_length() // 8 + 1
                    body = struct.pack("<IBBI", 2, 0, 10, size)
                    body += n.to_bytes(size, "little", signed=True) + bytes([1, flag])
                    self.assertEqual(mixed_campaign.payload(blob), body)

    def test_mixed_envelope_requires_one_complete_stream(self):
        stream = zlib.compress(b"test")
        for data in (stream[:-1], stream + b"x", stream + stream):
            with self.assertRaises(ValueError):
                mixed_campaign.payload(base64.b64encode(bytes([1]) + data))

    def test_mixed_failure_tapes(self):
        path = Path(__file__).parent / "reports/mixed-replay.json"
        self.assertEqual(mixed_replay.corpus(), json.loads(path.read_text()))

    def test_bounded_float_rank(self):
        for width, tiny in ((32, 2.0**-149), (64, 2.0**-1074)):
            for sign in (-1, 1):
                for a, b, expected in ((tiny, 2*tiny, 2*tiny), (2*tiny, 10*tiny, 8*tiny),
                                       (1/64, 1/32, 1/32), (7.125, 7.875, 7.5)):
                    lo, hi = sorted((sign*a, sign*b))
                    p = dict(kind="float", width=width, lo=lo, hi=hi)
                    node = oracle.record(p, 42, 2)["trace"][0]["choice_nodes"][0]
                    self.assertEqual(node["value"], sign*expected)
                    if a < 1e-30:
                        self.assertEqual(node["constraints"]["smallest_nonzero_magnitude"], tiny)

    def test_float_intervals_away_from_zero(self):
        def prop(tc):
            for family in ("float-subnormal", "float-fraction"):
                p = program(tc, family)
                x = tc.draw(oracle.generator(p))
                self.assertTrue(p["lo"] <= x <= p["hi"])
                self.assertNotEqual(x, 0)
                if p["width"] == 32:
                    self.assertEqual(x, struct.unpack(">f", struct.pack(">f", x))[0])
        self.check(prop)

    def test_signed_zero_bounds(self):
        for width in (32, 64):
            for lo, hi, expected in [(-0., -0., -0.), (-0., 0., 0.), (0., 0., 0.)]:
                p = dict(kind="float", width=width, lo=lo, hi=hi)
                events = oracle.record(p, 42, 32)["trace"]
                self.assertEqual(events[0]["draws"], [oracle.portable(expected)])
                for event in events:
                    node, = event["choice_nodes"]
                    for key, value in (("min_value", lo), ("max_value", hi)):
                        tag = ["float", 1 << 63] if math.copysign(1, value) < 0 else 0.
                        self.assertEqual(node["constraints"][key], tag)
                    if lo.hex() == hi.hex():
                        self.assertEqual(event["draws"], [oracle.portable(lo)])

    def test_normal_seam(self):
        def prop(tc):
            p = program(tc, "float-normal-seam")
            seed = tc.draw(g.integers(0, 2**64-1))
            narrow = p["width"]==32
            normal = 2.0**(-126 if narrow else -1022)
            step = 2.0**(-149 if narrow else -1074)
            minimum = step if p["lo"]<normal and p["hi"]>-normal else normal
            for event in oracle.record(p, seed, 12)["trace"]:
                node, = event["choice_nodes"]
                self.assertEqual(node["constraints"]["smallest_nonzero_magnitude"], minimum)
                raw = node["value"]
                self.assertTrue(p["lo"] <= raw <= p["hi"])
                rounded = struct.unpack(">f", struct.pack(">f", raw))[0] if narrow else raw
                self.assertEqual(event["draws"], [oracle.portable(rounded)])
                self.assertEqual(math.copysign(1, rounded), math.copysign(1, p["lo"]))
        self.check(prop)

    def test_float_zero_programs(self):
        def prop(tc):
            p = program(tc, "float-zero")
            x = tc.draw(oracle.generator(p))
            self.assertLessEqual(p.get("lo", -math.inf), x)
            self.assertLessEqual(x, p["hi"])
            if not x:
                if p["hi"].hex() == (-0.).hex():
                    self.assertEqual(x.hex(), (-0.).hex())
                if p.get("lo", -math.inf).hex() == (0.).hex():
                    self.assertEqual(x.hex(), (0.).hex())
        self.check(prop)

    def test_float_extremes(self):
        def prop(tc):
            p = program(tc, "float-extremes")
            x = tc.draw(oracle.generator(p))
            self.assertLessEqual(p.get("lo", -math.inf), x)
            self.assertLessEqual(x, p.get("hi", math.inf))
            if "lo" in p and "hi" in p:
                self.assertTrue(math.isfinite(x))
            if p["width"] == 32:
                self.assertEqual(x, struct.unpack(">f", struct.pack(">f", x))[0])
        self.check(prop)

    def test_finite_float_remap(self):
        event, = oracle.record(dict(kind="float", width=32), 1, 1)["trace"]
        self.assertEqual(event["choice_nodes"][0]["value"].hex(), "0x1.6c686c243a7f7p+735")
        self.assertEqual(event["draws"], [["f64", "c7c39793c0000000"]])

    def test_adjacent_float_values(self):
        def prop(tc):
            p = program(tc, "float-adjacent")
            lo, hi = p["lo"], p["hi"]
            width = p["width"]
            fmt = ">f" if width == 32 else ">d"
            def index(x):
                return int.from_bytes(struct.pack(fmt, x), "big")
            self.assertIn(abs(index(hi) - index(lo)), range(1, 5))
            x = tc.draw(oracle.generator(p))
            self.assertTrue(lo <= x <= hi)
            self.assertEqual(x, struct.unpack(fmt, struct.pack(fmt, x))[0])
        self.check(prop)

    def test_float_width_and_bounds(self):
        def prop(tc):
            width = tc.draw(g.sampled_from([32, 64]))
            a = tc.draw(g.integers(-10000, 0))
            b = tc.draw(g.integers(0, 10000))
            x = tc.draw(g.floats(a, b, width=width))
            self.assertTrue(math.isfinite(x) and a <= x <= b)
            if width == 32:
                self.assertEqual(x, struct.unpack(">f", struct.pack(">f", x))[0])
        self.check(prop)

    def test_recursive_tree_bounds(self):
        def prop(tc):
            depth = tc.draw(g.integers(0, 6))
            leaves = tc.draw(g.integers(1, 20))
            tree = tc.draw(oracle.generator(dict(kind="tree", depth=depth, leaves=leaves,
                                                  lo=-12, hi=12)))

            def check(node, level):
                self.assertLessEqual(level, depth)
                if type(node) is int:
                    self.assertTrue(-12 <= node <= 12)
                    return 1
                self.assertIsInstance(node, tuple)
                self.assertEqual(len(node), 2)
                return sum(check(x, level+1) for x in node)
            self.assertLessEqual(check(tree, 0), leaves)
        self.check(prop)

    def test_tree_abandoned_attempts_and_terminal_flags(self):
        from copy import deepcopy
        p = dict(kind="tree", depth=10, leaves=1, lo=0, hi=3)
        history = oracle.record(p, 3, 16)["trace"]
        e = next(e for e in history if len(e["choice_nodes"]) > 3)
        for change in ("discarded", "short", "terminal", "draw", "extra"):
            with self.subTest(change=change):
                altered = deepcopy(e)
                nodes = altered["choice_nodes"]
                if change == "discarded":
                    nodes[0]["was_forced"] = True
                elif change == "short":
                    nodes.pop(1)
                elif change == "terminal":
                    nodes[-1]["was_forced"] = True
                elif change == "draw":
                    altered["draws"] = [False]
                else:
                    nodes.append(nodes[-1])
                with self.assertRaises(ValueError):
                    oracle.validate_tree(p, altered)
        p["depth"] = 0
        e = oracle.record(p, 3, 2)["trace"][0]
        e["choice_nodes"][0]["was_forced"] = False
        with self.assertRaises(ValueError):
            oracle.validate_tree(p, e)

    def test_tree_retry_cap(self):
        p = dict(kind="tree", depth=1, leaves=1, lo=0, hi=0)
        split = dict(type="boolean", value=True, constraints=dict(p=1/3), was_forced=False)
        leaf = dict(type="boolean", value=False, constraints=dict(p=0.0), was_forced=True)
        x = dict(type="integer", value=0, was_forced=False,
                 constraints=dict(min_value=0, max_value=0, weights=None, shrink_towards=0))
        nodes = []
        for i in range(9):
            nodes.extend([dict(split, constraints=dict(p=1/(3+2*i))), leaf, x, leaf])
        e = dict(draws=[], verdict="interrupted", choice_nodes=nodes)
        oracle.validate_tree(p, e)
        del nodes[-4:]
        with self.assertRaises(ValueError):
            oracle.validate_tree(p, e)

    def test_tree_capacity(self):
        def prop(tc):
            p = program(tc, "tree-capacity")
            seed = tc.draw(g.integers(0, 2**64-1))
            for event in oracle.record(p, seed, 12)["trace"]:
                if event["verdict"] == "interrupted":
                    self.assertEqual(event["draws"], [])
                    continue
                tree, = event["draws"]
                expected = []

                def walk(node, level):
                    self.assertLessEqual(level, p["depth"])
                    branch = isinstance(node, (tuple, list))
                    expected.append(("boolean", branch, level == p["depth"]))
                    if not branch:
                        self.assertIs(type(node), int)
                        self.assertTrue(p["lo"] <= node <= p["hi"])
                        expected.append(("integer", node, False))
                        return 1
                    self.assertEqual(len(node), 2)
                    return sum(walk(x, level+1) for x in node)

                self.assertLessEqual(walk(tree, 0), p["leaves"])
                # Only the accepted attempt occupies this suffix. Earlier
                # choices can include a target size and abandoned attempts.
                nodes = event["choice_nodes"]
                self.assertIs(nodes[-1]["value"], False)
                self.assertEqual(nodes[-1]["constraints"], {"p": 0.5})
                actual = nodes[-len(expected)-1:-1]
                self.assertEqual([(n["type"], n["value"], n["was_forced"]) for n in actual],
                                 expected)
        self.check(prop)

    def test_recursive_limits(self):
        def prop(tc):
            p = program(tc, "tree-limits")
            stack = [(tc.draw(oracle.generator(p)), 0)]
            count = 0
            while stack:
                node, depth = stack.pop()
                self.assertLessEqual(depth, p["depth"])
                if type(node) is int:
                    count += 1
                    self.assertTrue(p["lo"] <= node <= p["hi"])
                else:
                    self.assertEqual(len(node), 2)
                    stack.extend((part, depth+1) for part in node)
            self.assertTrue(1 <= count <= min(2**p["depth"], p["leaves"]))
        self.check(prop)

    def test_bits(self):
        for bits in ("8000000000000000", "0000000000000001", "7ff0000000000000",
                     "fff0000000000000", "7ff8000000001234"):
            n, = struct.unpack(">d", bytes.fromhex(bits))
            self.assertEqual(oracle.portable(n), ["f64", bits])

    def test_raw_exceptional_choices(self):
        for width in (32, 64):
            found = set()
            for seed in (0, 2, 42, 2**64 - 1):
                run = oracle.record(dict(kind="float", width=width), seed)
                for event in run["trace"]:
                    node, = event["choice_nodes"]
                    raw = node["value"]
                    if isinstance(raw, list):
                        tag, bits = raw
                        self.assertEqual(tag, "float")
                        self.assertEqual(event["draws"], [["f64", f"{bits:016x}"]])
                        found.add(bits)
            self.assertTrue({0x8000000000000000, 0x7ff0000000000000,
                             0xfff0000000000000, 0x7fff257d70174927} <= found)

    def test_scalar_filters(self):
        def prop(tc):
            p = program(tc, "character-filters")
            c = tc.draw(oracle.generator(p))
            self.assertEqual(len(c), 1)
            self.assertFalse(0xd800 <= ord(c) <= 0xdfff)
            self.assertEqual(c.encode(p["codec"]).decode(p["codec"]), c)
            self.assertNotIn(c, p["exclude_characters"])
            self.assertTrue(c in p["include_characters"] or
                            p["min_codepoint"] <= ord(c) <= p["max_codepoint"])
        self.check(prop)
        p = dict(kind="characters", codec="ascii", min_codepoint=48, max_codepoint=57,
                 include_characters="a", exclude_characters="3")
        event = oracle.record(p, 42, 2)["trace"][0]
        self.assertEqual(event["choice_nodes"][0]["constraints"]["intervals"],
                         [[48, 50], [52, 57], [97, 97]])

    def test_alphabet_normalization(self):
        def prop(tc):
            p = program(tc, "alphabet-order")
            seed = tc.draw(g.integers(0, 2**64-1))
            alphabet = "".join(sorted(set(p["alphabet"])))
            trace = oracle.record(p, seed, 12)["trace"]
            normalized = oracle.record(dict(p, alphabet=alphabet), seed, 12)["trace"]
            self.assertEqual(trace, normalized)
            for event in trace:
                node, = event["choice_nodes"]
                value, = event["draws"]
                self.assertEqual(node["value"], value)
                self.assertTrue(p["minimum"] <= len(value) <= p["maximum"])
                self.assertTrue(set(value) <= set(alphabet))
                ranges = node["constraints"]["intervals"]
                self.assertEqual([c for a, b in ranges for c in range(a,b+1)],
                                 list(map(ord, alphabet)))
        self.check(prop)

    def test_unicode_failure_replay(self):
        for n, blob in [(1, "AAEAAAAEAQAAALIDAAA="),
                        (20, "AXicrcRBEQAACALBczSC/UOQEELw2B3gPmm7DFpgDj4=")]:
            seen = []
            def prop(tc):
                seen.append(tc.draw(g.text("🙂β", min_size=n, max_size=n)))
                raise RuntimeError("Unicode sequence")
            with self.assertRaisesRegex(RuntimeError, "Unicode sequence"):
                h.run(prop, database=None, reproduce_blob=blob)
            self.assertEqual(seen, ["β"*n])

    def test_byte_length_boundaries(self):
        def prop(tc):
            p = program(tc, "byte-lengths")
            data = tc.draw(oracle.generator(p))
            self.assertIs(type(data), bytes)
            self.assertLessEqual(p["minimum"], len(data))
            self.assertLessEqual(len(data), p["maximum"])
            tag, encoded = oracle.portable(data)
            self.assertEqual(tag, "bytes")
            self.assertEqual(base64.b64decode(encoded, validate=True), data)
        self.check(prop)

    def test_byte_plateau_trace(self):
        def prop(tc):
            p = program(tc, "byte-plateau")
            seed = tc.draw(g.integers(0, 2**64-1))
            lo, hi = p["minimum"], p["maximum"]
            for event in oracle.record(p, seed, 12)["trace"]:
                value, = event["draws"]
                node, = event["choice_nodes"]
                self.assertEqual(node, dict(type="bytes", value=value, was_forced=False,
                                            constraints=dict(min_size=lo, max_size=hi)))
                self.assertEqual(value[0], "bytes")
                raw = base64.b64decode(value[1], validate=True)
                self.assertTrue(lo <= len(raw) <= hi)
                self.assertEqual(oracle.portable(raw), value)
        self.check(prop)

    def test_byte_failure_replay(self):
        for n, blob in [(1, "AAEAAAADAQAAAAA="), (40, "AXicjcABDQAACAKwO8vQPyEV+OFjVwfJAC0=")]:
            seen = []
            def prop(tc):
                seen.append(tc.draw(g.binary(min_size=n, max_size=n)))
                raise RuntimeError("byte sequence")
            with self.assertRaisesRegex(RuntimeError, "byte sequence"):
                h.run(prop, database=None, reproduce_blob=blob)
            self.assertEqual(seen, [bytes(n)])

    def test_sequences(self):
        def prop(tc):
            a = tc.draw(g.integers(0, 8))
            b = tc.draw(g.integers(a, 20))
            alphabet = "aβ🙂\u0301\x00"
            s = tc.draw(g.text(alphabet, min_size=a, max_size=b))
            self.assertTrue(a <= len(s) <= b and set(s) <= set(alphabet))
            data = tc.draw(g.binary(min_size=a, max_size=b))
            self.assertIs(type(data), bytes)
            self.assertTrue(a <= len(data) <= b)
        self.check(prop)

    def test_unique_pressure(self):
        cases = []
        self.check(lambda tc: cases.append(program(tc, "unique-pressure")))
        interrupted = False
        for p in cases:
            for event in oracle.record(p, 42, 4)["trace"]:
                if event["verdict"] == "interrupted":
                    self.assertEqual(event["draws"], [])
                    interrupted = True
                    continue
                xs, = event["draws"]
                if p["kind"] == "set":
                    self.assertEqual(xs[0], "set")
                    xs = xs[1]
                    self.assertEqual(xs, sorted(xs))
                self.assertEqual(len(xs), len(set(xs)))
                self.assertTrue(p["minimum"] <= len(xs) <= p["maximum"])
                self.assertTrue(all(p["lo"] <= x <= p["hi"] for x in xs))
        self.assertTrue(interrupted)

    def test_selection_budget_and_phase(self):
        for p, expected in [
            (dict(kind="permutation", values=[]), 1),
            (dict(kind="permutation", values=["x"]), 9),
            (dict(kind="subsequence", values=["x"], minimum=0, maximum=0), 1),
            (dict(kind="dict", values=["a", "b"], minimum=1, maximum=2), 9),
        ]:
            run = oracle.record(p, 1, 9)
            self.assertEqual(len(run["trace"]), expected)
            with self.assertRaisesRegex(ValueError, "budget"):
                oracle.validate_selection_history(p, dict(run, trace=run["trace"][:-1]), 9)
            run["trace"][0]["phase"] = "final"
            with self.assertRaisesRegex(ValueError, "phase"):
                oracle.validate_selection_history(p, run, 9)

    def test_position_tape_errors(self):
        from copy import deepcopy
        p = dict(kind="permutation", values=["x", "x", "x"])
        e = oracle.record(p, 1, 2)["trace"][0]
        e["choice_nodes"][1]["constraints"]["max_value"] = 2
        with self.assertRaises(ValueError):
            oracle.validate_selection(p, e)

        p = dict(kind="subsequence", values=["a", "b", "c"], minimum=2, maximum=2)
        e = oracle.record(p, 1, 2)["trace"][0]
        e["draws"][0].reverse()
        with self.assertRaises(ValueError):
            oracle.validate_selection(p, e)

        p = dict(kind="dict", values=["A", "a"], minimum=1, maximum=2)
        e = next(e for e in oracle.record(p, 1, 32)["trace"] if len(e["draws"][0]) == 2)
        for field in ("marker", "bool", "missing", "extra"):
            altered = deepcopy(e)
            nodes = altered["choice_nodes"]
            if field == "marker":
                nodes[0]["was_forced"] = False
            elif field == "bool":
                nodes[2]["value"] = int(nodes[2]["value"])
            elif field == "missing":
                nodes.pop()
            else:
                nodes.append(nodes[0])
            with self.assertRaises(ValueError):
                oracle.validate_selection(p, altered)

    def test_dict_capacity(self):
        def prop(tc):
            p = program(tc, "dict-capacity")
            seed = tc.draw(g.integers(0, 2**64-1))
            for event in oracle.record(p, seed, 12)["trace"]:
                drawn, = event["draws"]
                self.assertTrue(p["minimum"] <= len(drawn) <= p["maximum"])
                remaining = list(p["values"])
                nodes = iter(event["choice_nodes"])
                for key, value in drawn.items():
                    if p["minimum"] != p["maximum"]:
                        self.assertIs(next(nodes)["value"], True)
                    index = next(nodes)
                    self.assertEqual(index["constraints"]["max_value"], len(remaining)-1)
                    self.assertEqual(remaining.pop(index["value"]), key)
                    self.assertIs(next(nodes)["value"], value)
                if remaining and p["minimum"] != p["maximum"]:
                    self.assertIs(next(nodes)["value"], False)
                self.assertEqual(list(nodes), [])
        self.check(prop)

    def test_nested_limits(self):
        def prop(tc):
            p = program(tc, "nested-limits")
            seed = tc.draw(g.integers(0, 2**64-1))
            specs = p["element"]["parts"]
            for event in oracle.record(p, seed, 16)["trace"]:
                rows, = event["draws"]
                self.assertTrue(p["minimum"] <= len(rows) <= p["maximum"])
                for row in rows:
                    self.assertEqual(len(row), 2)
                    for values, spec in zip(row, specs):
                        self.assertTrue(spec["minimum"] <= len(values) <= spec["maximum"])
                        palette = spec["element"]["parts"][1]["values"]
                        for value in values:
                            self.assertTrue(type(value) is bool or value in palette)
        self.check(prop)

    def test_mixed_records(self):
        def prop(tc):
            p = program(tc, "mixed-records")
            rows = tc.draw(oracle.ref.compile_generator(p))
            self.assertTrue(p["minimum"] <= len(rows) <= p["maximum"])
            bounds = p["element"]["parts"][0]["parts"][1]
            for pair in rows:
                self.assertEqual(len(pair), 2)
                for value in pair:
                    if isinstance(value, tuple):
                        value, flag = value
                        self.assertIs(type(flag), bool)
                    self.assertIs(type(value), int)
                    self.assertTrue(bounds["lo"] <= value <= bounds["hi"])
        self.check(prop)

    def test_repeated_populations(self):
        def prop(tc):
            p = program(tc, "repeated-populations")
            values = p["values"]
            xs = tc.draw(oracle.generator(p))
            if p["kind"] == "permutation":
                self.assertCountEqual(xs, values)
            else:
                self.assertTrue(p["minimum"] <= len(xs) <= p["maximum"])
                remaining = iter(values)
                self.assertTrue(all(x in remaining for x in xs))
        self.check(prop)

        p = dict(kind="permutation", values=["x", "x", "x"])
        event = oracle.record(p, 42, 2)["trace"][0]
        self.assertEqual([n["constraints"]["max_value"] for n in event["choice_nodes"]], [2, 1, 0])

    def test_order_and_uniqueness(self):
        def prop(tc):
            n = tc.draw(g.integers(1, 20))
            domain = list(range(n))
            perm = tc.draw(g.permutations(domain))
            self.assertEqual(sorted(perm), domain)
            sub = tc.draw(g.subsequences(domain))
            self.assertEqual(sub, sorted(set(sub)))
            self.assertTrue(set(sub) <= set(domain))
            xs = tc.draw(g.lists(g.integers(0, n - 1), max_size=n, unique=True))
            self.assertEqual(len(xs), len(set(xs)))
        self.check(prop)

    def test_collections(self):
        def prop(tc):
            n = tc.draw(g.integers(1, 6))
            keys = g.integers(0, 12)
            for x in (tc.draw(g.sets(keys, min_size=n, max_size=8)),
                      tc.draw(g.dicts(keys, g.booleans(), min_size=n, max_size=8))):
                self.assertTrue(n <= len(x) <= 8 and set(x) <= set(range(13)))
                if isinstance(x, dict):
                    self.assertTrue(all(type(v) is bool for v in x.values()))
        self.check(prop)

    def test_bind_and_filter(self):
        def prop(tc):
            n, flags = tc.draw(oracle.generator(dict(kind="flatmap", lo=0, hi=8)))
            self.assertEqual(n, len(flags))
            d = tc.draw(g.integers(2, 13))
            x = tc.draw(oracle.generator(dict(kind="filter", lo=-50, hi=50, divisor=d)))
            self.assertNotEqual(x % d, 0)
        self.check(prop)

    def test_corpus(self):
        self.assertEqual(oracle.corpus(), json.loads(oracle.FILE.read_text()))
        self.assertEqual(oracle.corpus(floats=True), json.loads(oracle.FILE.with_name("floats.json").read_text()))
