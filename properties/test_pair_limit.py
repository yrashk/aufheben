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


class PairHistory(unittest.TestCase):
    def test_cache_campaign_matches_published_examples(self):
        from pair_cache import campaign as cached_pairs
        self.assertEqual(cached_pairs(), json.loads((ROOT / "reports/pair-cache.json").read_text()))

    def test_cached_failure_can_become_final_without_visible_acceptance(self):
        import oracle
        p = dict(kind="list", minimum=2, maximum=2, lo=0, hi=5, fail_at=1)
        run = oracle.record(p, 0, 32)
        trace = run["trace"]
        self.assertEqual(trace[1]["draws"], [[4, 1]])
        self.assertFalse(any(event.get("accepted") for event in trace))
        self.assertEqual(trace[7]["draws"], [[0, 1]])
        self.assertEqual(trace[-1]["draws"], [[0, 1]])
        self.assertEqual(trace[7]["verdict"], "fail")
        for index, patch, message in [
            (2, dict(draws=[[3, 1]]), "confirmation"),
            (7, dict(verdict="pass"), "verdict"),
            (9, dict(accepted=True), "improve"),
            (10, dict(accepted=True), "interrupted"),
            (-1, dict(draws=[[1, 2]]), "unseen"),
            (-1, dict(draws=[[5, 1]]), "worse"),
        ]:
            with self.subTest(index=index, patch=patch):
                altered = trace.copy()
                altered[index] = dict(trace[index], **patch)
                with self.assertRaisesRegex(ValueError, message):
                    oracle.validate_sum_history(p, dict(run, trace=altered))
        with self.assertRaisesRegex(ValueError, "result"):
            oracle.validate_sum_history(p, dict(run, result=dict(run["result"], draws=[[4, 1]])))

    def test_visible_improvements_must_be_strict(self):
        import oracle
        p = dict(kind="list", minimum=2, maximum=2, lo=0, hi=5, fail_at=5)
        run = oracle.record(p, 0, 32)
        trace = run["trace"]
        first = next(i for i, event in enumerate(trace) if event.get("accepted"))
        trace.insert(first, trace[first])
        with self.assertRaisesRegex(ValueError, "improve"):
            oracle.validate_sum_history(p, run)

    def test_list_improvement_orders_length_before_elements(self):
        import oracle
        p = dict(kind="list", minimum=1, maximum=3, lo=0, hi=5, fail_at=3)
        def trial(xs, phase, **extra):
            return dict(phase=phase, verdict="fail", draws=[xs], choice_nodes=None, **extra)
        start = [0, 3]
        trace = [trial(start, "generate")] + [trial(start, "unreported") for _ in range(5)]
        trace.extend([trial([3], "shrink", accepted=True), trial([3], "final")])
        run = dict(trace=trace, result=dict(status="fail", draws=[[3]]))
        oracle.validate_sum_history(p, run)
        trace.insert(-1, trial(start, "shrink", accepted=True))
        with self.assertRaisesRegex(ValueError, "improve"):
            oracle.validate_sum_history(p, run)

    def test_minimum_two_deletion_history(self):
        import oracle
        p = dict(kind="list", minimum=2, maximum=10, lo=0, hi=1, fail_at=1)
        run = oracle.record(p, 12128749746589158075, 1)
        trace = run["trace"]
        self.assertEqual(trace[18], trace[19])
        self.assertEqual(trace[19]["verdict"], "interrupted")
        for index, patch, message in [
            (1, dict(draws=[[1, 0]]), "confirmation"),
            (19, dict(accepted=True), "interrupted"),
            (20, dict(verdict="fail"), "verdict"),
            (-1, dict(draws=[[1, 1]]), "worse"),
        ]:
            with self.subTest(index=index):
                changed = trace.copy()
                changed[index] = dict(trace[index], **patch)
                with self.assertRaisesRegex(ValueError, message):
                    oracle.validate_sum_history(p, dict(run, trace=changed))
