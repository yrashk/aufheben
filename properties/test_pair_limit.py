import json
import unittest

from pair_limit import ROOT, campaign, validate


class PairLimit(unittest.TestCase):
    def test_cap_boundary_matches_published_witnesses(self):
        self.assertEqual(campaign(), json.loads((ROOT / "reports/pair-limit.json").read_text()))

    def test_counts_adoptions_and_prohibits_followup_probes(self):
        event = dict(phase="shrink", verdict="fail", draws=[[1, 2]], choice_nodes=[], accepted=True)
        final = dict(event, phase="final")
        del final["accepted"]
        attempts = [event, dict(event, accepted=False)] * 499 + [event]
        self.assertEqual(validate(attempts + [final]), 500)
        with self.assertRaisesRegex(ValueError, "continued"):
            validate(attempts + [dict(event, accepted=False), final])
        with self.assertRaisesRegex(ValueError, "more than"):
            validate(attempts + [event, final])
        with self.assertRaisesRegex(ValueError, "changed"):
            validate(attempts + [dict(final, draws=[[0, 3]])])
