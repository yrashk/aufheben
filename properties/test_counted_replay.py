import json
from pathlib import Path
import unittest

from counted_replay import check, expected, oracle_check, raw, validate_history, variants


class CountedReplay(unittest.TestCase):
    def test_filtered_minima_and_stale_blobs(self):
        import reference as ref
        path = Path(__file__).parent / "reports/filtered-minimum-before.json"
        for example in json.loads(path.read_text())["examples"]:
            case = example["case"]
            p = case["program"]
            run = ref.record(p, case["seed"], budget=case["budget"])
            validate_history(p, run)
            self.assertEqual(run["result"], example["reference"]["result"])
            self.assertEqual(len(run["trace"]), example["reference"]["callbacks"])
        # The final example used to attach an earlier tape to the minimum.
        bad = dict(run["result"], blob=example["frontend"]["result"]["blob"])
        with self.assertRaisesRegex(ValueError, "stale counted blob"):
            validate_history(p, dict(run, result=bad))
        rejected = dict(run["trace"][-1], draws=[2, 0, 0], verdict="reject")
        with self.assertRaisesRegex(ValueError, "invalid final failure"):
            validate_history(p, dict(run, trace=[rejected], result=example["racket"]["result"]))

    def test_suffix_repair_is_forbidden_on_explicit_replay(self):
        p = dict(kind="counted", lo=0, hi=6, sized=True, fail_at=0)
        oracle_check(p, 0, raw([1, 6, 0]), [1, 6])
        oracle_check(p, 0, raw([2, 6, 0]), None)
        response = dict(event=expected(p, [1, 6]), blob=raw([1, 6, 0]))
        with self.assertRaises(ValueError):
            check(response, p, [1, 6])
        response["blob"] = raw([1, 6])
        check(response, p, [1, 6])
        response["event"]["choice_nodes"][1]["constraints"]["max_value"] = 3
        with self.assertRaises(ValueError):
            check(response, p, [1, 6])
        with self.assertRaises(ValueError):
            check(response, p, None)

    def test_frozen_minima_and_controls(self):
        root = Path(__file__).parent / "reports"
        for name in ("counted-replay", "counted-replay-shrunk"):
            runs = json.loads((root / (name + ".json")).read_bytes())["runs"]
            self.assertTrue(runs)
            for run in runs:
                p = run["program"]
                if name.endswith("-shrunk"):
                    n = p["fail_at"]
                    self.assertEqual(run["draws"], [n] + [0]*n)
                    self.assertGreaterEqual(run["first"][0], n)
                labels = {k for k, _, _, _ in variants(run)}
                self.assertTrue({"fixed", "removed", "truncated", "wrong-count-type"} <= labels)
                oracle_check(p, run["seed"], run["blob"], run["draws"])

    def test_minimum_can_come_from_cached_probe(self):
        import reference as ref
        p = dict(kind="counted", lo=0, hi=2, sized=True, fail_at=1)
        run = ref.record(p, 510982787, budget=32)
        self.assertEqual(run["trace"][1]["draws"], [1, 2])
        self.assertEqual(run["trace"][8]["draws"], [1, 0])
        self.assertEqual(run["result"]["draws"], [1, 0])
        self.assertFalse(any(e.get("accepted") for e in run["trace"]))

    def test_removed_predicate(self):
        p = dict(kind="counted", lo=0, hi=0)
        oracle_check(p, 0, raw([0]), None)
        oracle_check(dict(p, fail_at=0), 0, raw([0]), [0])
