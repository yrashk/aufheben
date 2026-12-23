import base64
import json
from pathlib import Path
import unittest
from unittest.mock import patch

from differential import Campaign, SALT_ORDER, draw, h, oracle, ref
from tree_replay import probes, verify

REPORTS = Path(__file__).parent / "reports"


class RecursiveCampaign(unittest.TestCase):
    def test_regenerate_inputs(self):
        for name in ("tree-varied", "tree-discard-control", "cpp-tree-map-before", "cpp-adapted-values", "ocaml-trees", "ocaml-root-before"):
            report = json.loads((REPORTS / (name + ".json")).read_text())
            for batch in report["batches"]:
                family = batch["family"]
                salt = (report["seed"] + SALT_ORDER.index(family) * 0x9e3779b97f4a7c15) % 2**64
                inputs = []
                h.run(lambda tc: inputs.append(draw(tc, family, salt, vary_budget=True)),
                      seed=salt, test_cases=report["cases"], phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                self.assertEqual(batch["inputs"], inputs)

    def test_reduced_discard_control(self):
        report = json.loads((REPORTS / "tree-discard-control.json").read_text())
        finding, = report["batches"][0]["findings"]
        item = finding["reduced"]
        r = oracle.record(item["program"], item["seed"], item["budget"])
        response = ref.encode(dict(trace=r["trace"], result=r["result"]))
        with patch("differential.request", return_value=response):
            diff = Campaign(None, control=True).check(item)
        self.assertEqual(diff, finding["difference"])
        self.assertEqual(diff["rust_draws"], diff["candidate_draws"])
        with self.assertRaises(ValueError):
            oracle.validate_tree(item["program"], response["trace"][diff["call"]])

    def test_complete_leaf_can_still_require_a_retry(self):
        p = dict(kind="tree", depth=2, leaves=11, lo=-3, hi=3)
        event = oracle.record(p, 15998078693349660331, 1)["trace"][0]
        nodes = event["choice_nodes"][:5]
        self.assertEqual([n["value"] for n in nodes], [True, 7, False, -2, True])
        nodes[-1] = dict(nodes[-1], value=False)
        stopped = dict(event, choice_nodes=nodes, draws=[-2])
        # A mutation can supply this structurally valid tape. A fresh draw cannot.
        oracle.validate_tree(p, stopped)
        with self.assertRaisesRegex(ValueError, "incorrect fresh tree retry"):
            oracle.validate_tree(p, stopped, fresh=True)

    def test_probability_changes_after_overflow(self):
        p = dict(kind="tree", depth=10, leaves=1, lo=0, hi=3)
        event = oracle.record(p, 3, 16)["trace"][5]
        nodes = event["choice_nodes"]
        self.assertEqual([n["value"] for n in nodes], [True, False, 3, False, False, 0, False])
        self.assertEqual(nodes[4]["constraints"]["p"], 1/5)
        nodes[4]["constraints"]["p"] = 1/3
        with self.assertRaisesRegex(ValueError, "invalid tree decision"):
            oracle.validate_tree(p, event)

    def test_tagged_seed_and_truncated_terminal_flag(self):
        report = json.loads((REPORTS / "tree-varied.json").read_text())
        item = next(probes(report))
        self.assertGreaterEqual(item["seed"], 2**63)
        with patch("tree_replay.check") as check, patch("tree_replay.check_envelopes"), \
             patch("tree_replay.request", return_value={"event": item["event"]}) as request:
            with self.assertRaisesRegex(ValueError, "missing finish marker"):
                verify(None, item)
            self.assertEqual(check.call_args.args[1]["seed"], ["integer", str(item["seed"])])
            raw = base64.b64decode(request.call_args.args[1]["blob"])
            self.assertEqual(raw[0], 0)
            self.assertEqual(int.from_bytes(raw[1:5], "little"), len(item["event"]["choice_nodes"]) - 1)
