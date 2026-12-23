import json
from pathlib import Path
import unittest
from unittest.mock import patch

from float_bounds import probes, verify


NEW_PATHS = {"blood", "clever", "dart", "logtalk", "prolog"}


class BoundaryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.examples = {item["name"]: item for item in probes()}

    def test_published_probes(self):
        directory = Path(__file__).parent / "reports"
        report = json.loads((directory / "float-bounds-replay.json").read_text())
        self.assertEqual(report["examples"], list(self.examples.values()))
        native = json.loads((directory / "rattle-float-bounds.json").read_text())
        self.assertEqual(native["examples"], report["examples"])
        self.assertEqual(native["workers"], {"rattle": {}})
        self.assertEqual(len(report["workers"]), 16)
        self.assertFalse(any(report["workers"].values()))

    def test_new_replay_paths(self):
        from float_rounding import probes as rounding_probes
        directory = Path(__file__).parent / "reports"
        for kind, examples in [("bounds", self.examples), ("rounding", {p["name"]: p for p in rounding_probes()})]:
            before, after = (json.loads((directory / f"float-{kind}-five{suffix}.json").read_text())
                             for suffix in ("-before", ""))
            for report in (before, after):
                self.assertEqual(report["examples"], list(examples.values()))
                self.assertEqual(report["workers"].keys(), NEW_PATHS)
            for worker, errors in before["workers"].items():
                self.assertEqual(set(errors), set() if worker in ("blood","clever") else set(examples))
                for failure in errors.values():
                    self.assertEqual(failure["stage"], "replay")
                    self.assertIn("error", failure["response"])
            self.assertFalse(any(after["workers"].values()))

    def test_pharo_float_replays(self):
        from float_open_replay import probes as open_probes
        from float_rounding import probes as rounding_probes
        directory = Path(__file__).parent / "reports"
        for name, generate in [('bounds', probes), ('rounding', rounding_probes), ('open', open_probes)]:
            data = json.loads((directory / f'pharo-float-{name}.json').read_text())
            self.assertEqual(data['examples'], list(generate()))
            self.assertEqual(data['workers'], {'smalltalk': {}})
            if name != 'open':
                original = json.loads((directory / f'pharo-float-{name}-before.json').read_text())
                self.assertEqual(original['examples'], data['examples'])
                errors = original['workers']['smalltalk']
                self.assertEqual(set(errors), {item['name'] for item in data['examples']})
                self.assertTrue(all(e['stage'] == 'replay' and 'error' in e['response']
                                    for e in errors.values()))

    def test_distinct_signs_and_payloads(self):
        self.assertEqual(len(self.examples), 36)
        for width in (32, 64):
            for bits in ("7ff0000000000123", "fff8000000000123", "8000000000000000"):
                event = self.examples[f"{width}/{bits}"]["event"]
                self.assertEqual(event["draws"], [["f64", bits]])

    def test_bounds_change_must_invalidate_reproduction(self):
        item = self.examples["32/8000000000000000"]
        self.assertEqual(item["excluded"]["lo"], 0.)
        success = dict(event=item["event"], blob=item["blob"])
        with patch("float_bounds.request", return_value=success):
            self.assertEqual(verify(None, item)["stage"], "changed bounds")

    def test_nan_canonicalization_detected(self):
        item = self.examples["64/7ff8000000000123"]
        changed = dict(item["event"], draws=[["f64", "7ff8000000000000"]])
        with patch("float_bounds.request", return_value=dict(event=changed, blob=item["blob"])):
            self.assertEqual(verify(None, item)["stage"], "replay")


class RoundingTests(unittest.TestCase):
    def test_rounding_evidence(self):
        from float_rounding import probes as rounding_probes
        directory = Path(__file__).parent / "reports"
        before, after = (json.loads((directory / name).read_text()) for name in
                         ("float-rounding-before.json", "float-rounding.json"))
        items = list(rounding_probes())
        self.assertEqual(len({x["name"] for x in items}), 66)
        matrix = json.loads((directory / "matrix.json").read_text())
        paths = {k for k, row in matrix["workers"].items()
                 if row["float32"]["matched"] == matrix["count"]}
        # Rattle joined after the historical Ruby correction. Keep the
        # original revision-stamped measurements intact.
        native = json.loads((directory / "rattle-float-rounding.json").read_text())
        self.assertEqual(native["workers"], {"rattle": {}})
        self.assertEqual(before["workers"].keys(), after["workers"].keys())
        self.assertTrue(after["workers"].keys().isdisjoint(native["workers"]))
        historical = after["workers"].keys() | native["workers"].keys()
        self.assertTrue(historical.isdisjoint(NEW_PATHS))
        pharo = json.loads((directory / "pharo-float-rounding.json").read_text())
        self.assertEqual(pharo["workers"], {"smalltalk": {}})
        self.assertEqual(historical | NEW_PATHS | pharo["workers"].keys(), paths)
        for report in (before, after, native, pharo):
            self.assertEqual(report["examples"], items)
            for key in ("hegeltest", "libhegel"):
                self.assertEqual(report[key], matrix[key])
        failures = {k: set(row) for k, row in before["workers"].items() if row}
        self.assertEqual(failures, dict.fromkeys(
            ("ruby", "ruby-meganemura-adapted"), {"32/47efffffefffffff", "32/c7efffffefffffff"}))
        for k in failures:
            for name, witness in before["workers"][k].items():
                original = next(x for x in items if x["name"] == name)
                self.assertEqual(witness["response"]["event"]["choice_nodes"], original["event"]["choice_nodes"])
                self.assertEqual(witness["difference"], [".draws[0][1]", original["event"]["draws"][0][1],
                                                         "47efffffa0000000"])
        self.assertFalse(any(after["workers"].values()))

    def test_halfway_rounds_to_even_on_both_sides_of_one(self):
        from float_rounding import probes as rounding_probes
        draws = {x["name"]: x["event"]["draws"][0][1] for x in rounding_probes()}
        # Midpoints above 1.0 and above its successor round in opposite directions.
        self.assertEqual(draws["32/3ff0000010000000"], "3ff0000000000000")
        self.assertEqual(draws["32/3ff0000030000000"], "3ff0000040000000")
        self.assertEqual(draws["32/bff0000010000000"], "bff0000000000000")
        self.assertEqual(draws["32/bff0000030000000"], "bff0000040000000")
