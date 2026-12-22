import json
from pathlib import Path
import unittest

import oracle
import reference as ref
from clone_replay import edits
from differential import draw, h


class CloneStreams(unittest.TestCase):
    def test_threaded_original_matches_serial_schedule(self):
        report = Path(__file__).resolve().parents[1] / "baselines/reports/python-clones.json"
        p = dict(kind="streams", lo=0, hi=10, fail_at=0,
                 steps=[["clone", 0], ["clone", 0], ["int", 0], ["int", 1], ["int", 2]])
        for case in json.loads(report.read_text())["runs"]:
            run = oracle.record(p, case["seed"], 1)
            self.assertEqual(len(run["trace"]), case["calls"])
            self.assertEqual(run["result"], dict(status="fail", blob=case["blob"], draws=case["values"]))

    def test_shrinking_is_a_separate_phase(self):
        p = dict(kind="streams", steps=[["clone", 0], ["int", 1]], lo=0, hi=100, fail_at=4)
        generation = oracle.record(p, 1, 20)
        full = ref.record(p, 1, budget=20)
        self.assertEqual(generation["result"]["draws"], [97])
        self.assertEqual(full["result"]["draws"], [4])
        self.assertEqual(len(full["trace"]), 59)
        self.assertEqual(full, oracle.record(dict(p, shrink=True), 1, 20) | {"program": p})
        self.assertEqual([e["draws"] for e in full["trace"] if e.get("accepted")],
                         [[33], [16], [8], [4]])
        self.assertEqual(sum(e["verdict"] == "interrupted" for e in full["trace"]), 38)

    def test_nested_deletions(self):
        p = dict(kind="streams", steps=[["clone", 0], ["clone", 1], ["int", 2]],
                 lo=0, hi=100, fail_at=4, shrink=True)
        full = oracle.record(p, 1, 20)
        self.assertEqual(full["result"]["draws"], [4])
        self.assertEqual(len(full["trace"]), 118)
        interrupted = [e for e in full["trace"] if e["verdict"] == "interrupted"]
        self.assertEqual(len(interrupted), 96)
        depths = set()
        for event in interrupted:
            self.assertFalse(event["accepted"])
            self.assertEqual(event["draws"], [])
            outer, = event["choice_nodes"]
            self.assertEqual(outer["constraints"]["spans"], [])
            depths.add(1 + len(outer["value"]))
            if outer["value"]:
                inner, = outer["value"]
                self.assertEqual(inner["value"], [])
                self.assertEqual([s[1:] for s in inner["constraints"]["spans"]],
                                 [[0, 0, False]] * 2)
        self.assertEqual(depths, {1, 2})

    def test_sibling_creation_order(self):
        def run(order):
            steps = [["clone", 0], ["clone", 0]] + [["int", i] for i in order]
            p = dict(kind="streams", steps=steps, lo=0, hi=100, fail_at=4, shrink=True)
            return oracle.record(p, 1, 1)

        left, right = run([1, 2]), run([2, 1])
        self.assertEqual(left["result"]["blob"], right["result"]["blob"])
        self.assertEqual(left["result"]["draws"], [0, 4])
        self.assertEqual(right["result"]["draws"], [4, 0])
        for run in (left, right):
            self.assertEqual(len(run["trace"]), 111)
            self.assertEqual(sum(e["verdict"] == "interrupted" for e in run["trace"]), 80)
        for a, b in zip(left["trace"], right["trace"]):
            self.assertEqual(a.get("accepted"), b.get("accepted"))
            if a["verdict"] != "interrupted":
                self.assertEqual(a["draws"], b["draws"][::-1])
                self.assertEqual(a["choice_nodes"], b["choice_nodes"])
        # A missing root clone interrupts creation before any child draw.
        self.assertEqual(len(left["trace"][6]["choice_nodes"]), 1)
        self.assertEqual(left["trace"][6]["choice_nodes"][0]["constraints"]["spans"], [])
        # Emptying the first child lets only the reverse schedule draw first.
        self.assertEqual(left["trace"][9]["draws"], [])
        self.assertEqual(right["trace"][9]["draws"], [14])

    def test_parent_mutation(self):
        p = dict(kind="streams", lo=0, hi=1,
                 steps=[["clone", 0], ["int", 0], ["int", 0], ["int", 1]])
        trace = oracle.record(p, 1363375060803595729, 11)["trace"]
        self.assertEqual([e["draws"] for e in trace[-2:]], [[0, 0, 1], [1, 0, 0]])

    def test_nested_observations(self):
        cases = []
        for family in ("clone-streams", "clone-failures"):
            h.run(lambda tc: cases.append(draw(tc, family, 127, True)),
                  seed=345732, database=None, test_cases=32)
        for case in cases:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            for event in run["trace"]:
                if event["phase"] == "unreported":
                    self.assertIsNone(event["choice_nodes"])
                    continue
                streams = [iter(event["choice_nodes"])]
                draws = []
                for op, source in p["steps"]:
                    node = next(streams[source])
                    self.assertEqual(node["type"], "integer" if op == "int" else op)
                    if op == "clone":
                        spans = node["constraints"]["spans"]
                        indices = [i for i, n in enumerate(node["value"]) if n["type"] != "clone"]
                        self.assertEqual([s[1:] for s in spans],
                                         [[i, i+1, False] for i in indices for _ in range(2)])
                        streams.append(iter(node["value"]))
                    else:
                        draws.append(node["value"])
                self.assertTrue(all(not list(stream) for stream in streams))
                self.assertEqual(draws, event["draws"])
                fail = "fail_at" in p and sum(draws) >= p["fail_at"]
                self.assertEqual(event["verdict"], "fail" if fail else "pass")
            if run["result"]["status"] == "fail":
                self.assertEqual([e["phase"] for e in run["trace"][-6:]],
                                 ["generate"] + ["unreported"]*4 + ["final"])
                for label, steps, draws in edits(p, run["trace"][-1]):
                    if label == "rescheduled":
                        self.assertEqual(sum(draws), sum(run["result"]["draws"]))
