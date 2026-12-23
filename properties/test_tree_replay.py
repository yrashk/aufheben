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
        for name in ("tree-varied", "tree-discard-control", "cpp-tree-map-before", "cpp-adapted-values", "ocaml-trees", "ocaml-root-before",
                     "haskell-trees", "swift-trees", "lean-trees", "odin-trees", "zig-trees",
                     "v-trees", "blood-trees", "clever-trees"):
            report = json.loads((REPORTS / (name + ".json")).read_text())
            for batch in report["batches"]:
                family = batch["family"]
                salt = (report["seed"] + SALT_ORDER.index(family) * 0x9e3779b97f4a7c15) % 2**64
                inputs = []
                h.run(lambda tc: inputs.append(draw(tc, family, salt, vary_budget=True)),
                      seed=salt, test_cases=report["cases"], phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                self.assertEqual(batch["inputs"], inputs)

    def test_integer_tree_inputs_and_shrunk_controls(self):
        import tree_integers
        for name in ("cpp-tree-integers-before", "tree-integers-control"):
            report = json.loads((REPORTS / (name + ".json")).read_text())
            batch, = report["batches"]
            inputs = []
            h.run(lambda tc: inputs.append(tree_integers.draw(tc, report["seed"])),
                  seed=report["seed"], test_cases=report["cases"], phases=[h.Phase.generate],
                  database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
            self.assertEqual(inputs, batch["inputs"])
            finding, = batch["findings"]
            case = finding["reduced"]
            run = oracle.record(case["program"], case["seed"], case["budget"])
            response = ref.encode(dict(trace=run["trace"], result=run["result"]))
            diff = finding["difference"]
            event = response["trace"][diff["call"]]
            minimum = ["integer", str(-(2**63))]
            if report["control"]:
                self.assertEqual(event["draws"], [minimum])
                with patch("differential.request", return_value=response):
                    self.assertEqual(Campaign(None, control=True).check(case), diff)
                self.assertEqual(diff["rust_draws"], diff["candidate_draws"])
            else:
                self.assertEqual(event["draws"], [[minimum, minimum]])
                self.assertEqual(diff["candidate"], {"integer": minimum[1]})
                oracle.validate_tree(case["program"], event, fresh=True, encoded=True)
                with self.assertRaisesRegex(ValueError, "tree choices disagree"):
                    oracle.validate_tree(case["program"], dict(event, draws=diff["candidate_draws"]),
                                         fresh=True, encoded=True)

    def test_forced_replay_decisions(self):
        import tree_markers as markers
        saved = json.loads((REPORTS / "tree-markers-before.json").read_text())
        cases = {label: dict(blob=blob, expected=expected) for label, blob, expected in markers.probes()}
        self.assertEqual(cases, saved["cases"])
        self.assertEqual(saved["program"], markers.PROGRAM)
        self.assertEqual(len(cases), 11)
        for label in ("omit-1", "omit-2"):
            self.assertIsNone(cases[label]["expected"])
        last = cases["stop-3"]["expected"]
        for label in ("omit-3", "forced-true", "forced-int"):
            self.assertEqual(cases[label]["expected"], last)
        self.assertEqual(last["event"]["draws"], [3])
        self.assertIsNone(markers.mismatch(last, last))
        bad = dict(last, blob=cases["omit-3"]["blob"])
        self.assertEqual(markers.mismatch(bad, last), "incorrect consumed tape")
        item = dict(program=markers.PROGRAM, seed=0, **last)
        with patch("tree_replay.check"), patch("tree_replay.check_envelopes"), \
             patch("tree_replay.request", return_value=last) as replay:
            verify(None, item)
            self.assertEqual(replay.call_args.args[1]["blob"], cases["omit-3"]["blob"])
            replay.return_value = {"error": "short tape"}
            with self.assertRaisesRegex(ValueError, "missing forced stop"):
                verify(None, item)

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


class TreePositionTests(unittest.TestCase):
    def test_published_position_edits(self):
        import tree_positions
        items = list(tree_positions.probes())
        report = json.loads((REPORTS / 'tree-positions.json').read_text())
        self.assertEqual(report['examples'], items)
        by_name = {item['name']: item for item in items}
        self.assertEqual(len(by_name), 24)
        self.assertEqual(sum(item['expected'] is not None for item in items), 8)
        for label in ('pair-3-integer', 'pair-5-true', 'overflow-1-true', 'overflow-3-integer'):
            item = by_name[label]
            expected = item['expected']
            self.assertIsNotNone(expected)
            self.assertNotEqual(item['blob'], expected['blob'])
            stale = dict(expected, blob=item['blob'])
            with patch('tree_positions.request', return_value=stale):
                self.assertEqual(tree_positions.verify(None, item)['stage'], 'forced choice')
        item = by_name['overflow-4-integer']
        self.assertIsNone(item['expected'])
        with patch('tree_positions.request', return_value=expected):
            self.assertEqual(tree_positions.verify(None, item)['stage'], 'required choice')

    def test_new_tree_inputs(self):
        import tree_integers
        for port in ('v', 'blood', 'clever'):
            report = json.loads((REPORTS / f'{port}-tree-integers.json').read_text())
            batch, = report['batches']
            generated = []
            h.run(lambda tc: generated.append(tree_integers.draw(tc, report['seed'])),
                  seed=report['seed'], test_cases=report['cases'], phases=[h.Phase.generate],
                  database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
            self.assertEqual(batch['inputs'], generated)
            self.assertFalse(batch['findings'])
