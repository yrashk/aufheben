import json
import unittest
from pathlib import Path

import oracle
from differential import compare, h, ref
from list_minima import draw_case


class ListMinima(unittest.TestCase):
    def test_regenerate_and_verify_witnesses(self):
        report = json.loads((Path(__file__).parent / "reports/list-minima-before.json").read_text())
        batch, = report["batches"]
        seed = report["seed"]
        cases = []
        h.run(lambda tc: cases.append(draw_case(tc, seed)), seed=seed,
              test_cases=report["cases"], database=None, phases=[h.Phase.generate],
              print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
        self.assertEqual(cases, batch["inputs"])
        self.assertEqual(sum(f["occurrences"] for f in batch["findings"]), batch["failures"])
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
