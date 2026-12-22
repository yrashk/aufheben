import json
import unittest
from pathlib import Path

import oracle
from differential import compare, h, ref
from list_minima import draw_case


class ListMinima(unittest.TestCase):
    def regenerate(self, filename):
        report = json.loads((Path(__file__).parent / "reports" / filename).read_text())
        batch, = report["batches"]
        seed = report["seed"]
        cases = []
        h.run(lambda tc: cases.append(draw_case(tc, seed)), seed=seed,
              test_cases=report["cases"], database=None, phases=[h.Phase.generate],
              print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
        self.assertEqual(cases, batch["inputs"])
        self.assertEqual(sum(f["occurrences"] for f in batch["findings"]), batch["failures"])
        return batch, cases

    def test_missing_confirmation_before_replay(self):
        batch, cases = self.regenerate("ruby-list-minima-before.json")
        finding, = batch["findings"]
        self.assertEqual(finding["occurrences"], len(cases))
        case = finding["reduced"]
        run = oracle.record(case["program"], case["seed"], case["budget"])
        trace = run["trace"]
        self.assertEqual(trace[0]["draws"], [[0, 1, 0, 1]])
        self.assertEqual(trace[1:6], [dict(trace[0], phase="unreported", choice_nodes=None)] * 5)
        self.assertEqual(trace[-1]["draws"], [[0, 0, 1]])
        # Keep the same minimum and replay, but jump directly to final replay.
        actual = dict(run, trace=trace[:1] + trace[-1:])
        diff = compare(ref.encode(run), ref.encode(actual))
        for key in ("call", "field", "category"):
            self.assertEqual(diff[key], finding["difference"][key])

    def test_regenerate_and_verify_witnesses(self):
        batch, cases = self.regenerate("list-minima-before.json")
        self.assertEqual({f["difference"]["category"] for f in batch["findings"]},
                         {"shrink:.accepted", "shrink:.choice_nodes"})
        for finding in batch["findings"]:
            self.assertIn(finding["first"], cases)
            x = finding["reduced"]
            run = oracle.record(x["program"], x["seed"], x["budget"])
            trace = run["trace"]
            at = finding["difference"]["call"]
            self.assertEqual(at, 36)
            self.assertEqual(trace[at:at+3], [trace[at]] * 3)
            self.assertEqual(trace[at]["verdict"], "interrupted")
            self.assertEqual([n["value"] for n in trace[at]["choice_nodes"]],
                             [True, 0, True, 2, True])
            # The completed draws, final blob and replay are unchanged.
            actual = dict(run, trace=trace[:at] + trace[at+1:])
            self.assertIsNotNone(compare(ref.encode(run), ref.encode(actual)))

    def test_minimum_when_one_element_can_fail(self):
        def property_(tc):
            x = draw_case(tc, 1451874)
            p = x["program"]
            result = oracle.record(p, x["seed"], x["budget"])["result"]
            if result["status"] == "fail":
                self.assertEqual(result["draws"], [[0]*(p["minimum"]-1) + [p["fail_at"]]])
        h.run(property_, seed=1451874, test_cases=32, database=None,
              print_blob=False, phases=[h.Phase.generate])
