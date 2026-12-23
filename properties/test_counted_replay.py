import json
from pathlib import Path
import unittest

from counted_replay import check, expected, oracle_check, raw, validate_history, variants


class CountedReplay(unittest.TestCase):
    def test_copied_count_revalidates_elements(self):
        from count_mutations import cases
        from differential import oracle
        folder = Path(__file__).parent / 'reports'
        report = json.loads((folder / 'count-mutations.json').read_text())
        self.assertEqual(report['examples'], [dict(case=c) for c in cases()])
        for case in cases():
            p = case['program']
            run = oracle.record(p, case['seed'], case['budget'])
            validate_history(p, run)
            one, x = run['trace'][9]['draws']
            self.assertEqual(one, 1)
            self.assertGreater(x*x, p['hi'])
            if case['budget'] < 11:
                continue
            draws = run['trace'][10]['draws']
            self.assertEqual(draws[:2], [x, 1 if p['sized'] else x])
            if case['budget'] == 11:
                # The old value is legal in the fixed-width control alone.
                stale = [x, x] + draws[2:]
                oracle_check(dict(p, fail_at=0), case['seed'], raw(stale),
                             None if p['sized'] else stale)

    def test_counted_continuation_control(self):
        from copy import deepcopy
        from differential import oracle, compare, shorten_counted_continuation

        for hi in (15, 16, 17, 65):
            p = dict(kind="counted", lo=0, hi=hi, fail_at=0, sized=True)
            run = oracle.record(p, 1, 2)
            expected = dict(trace=run["trace"], result=run["result"])
            actual = deepcopy(expected)
            self.assertEqual(shorten_counted_continuation(actual["trace"]), hi > 16)
            self.assertEqual(actual["result"], expected["result"])
            self.assertEqual(bool(compare(expected, actual)), hi > 16)

    def test_equal_elements_reduce_before_count_zero(self):
        from differential import compare, oracle
        p = dict(kind="counted", lo=0, hi=11, sized=False, fail_at=0)
        run = oracle.record(p, 16, 1)
        validate_history(p, run)
        accepted = [event["draws"] for event in run["trace"] if event.get("accepted")]
        self.assertEqual(accepted, [
            [11, 0, 3, 3, 1, 1, 3, 4, 6, 0, 8, 7],
            [11, 0, 0, 0, 1, 1, 0, 4, 6, 0, 8, 7],
            [11, 0, 0, 0, 0, 0, 0, 4, 6, 0, 8, 7],
            [0],
        ])
        # Omitting only the group reductions preserves the final tape.
        shortened = [event for event in run["trace"]
                     if not event.get("accepted") or event["draws"] == [0]]
        mismatch = compare(run, dict(run, trace=shortened))
        self.assertEqual((mismatch["call"], mismatch["category"]), (17, "shrink:.choice_nodes"))

    def test_count_search_order(self):
        import reference as ref
        # After the minimum has all-zero elements, keep complete, shorter
        # all-zero probes. This includes late mutations after integer search.
        for size, order in [(6, [5, 2, 3, 4]), (7, [6, 3, 2, 5, 4]),
                            (8, [7, 4, 2, 6, 5, 3])]:
            with self.subTest(size=size):
                p = dict(kind="counted", lo=0, hi=size, fail_at=size, sized=True)
                run = ref.record(p, 0, budget=16)
                validate_history(p, run)
                trace = run["trace"]
                start = next(i for i, e in enumerate(trace)
                             if e["draws"] == [size] + [0]*size)
                counts = []
                for event in trace[start+1:]:
                    n, *xs = event["draws"]
                    if n < size and xs == [0]*n:
                        counts.append(n)
                self.assertEqual(counts, order)

    def test_five_element_redistribution(self):
        import reference as ref
        p = dict(kind="counted", lo=0, hi=5, fail_at=5, fail_through=5)
        run = ref.record(p, 9680084366991532033, budget=8)
        validate_history(p, run)
        self.assertEqual(len(run["trace"]), 91)
        probes = run["trace"][45:54]
        self.assertEqual([e["draws"][0] for e in probes], [2, 3, 4, 2, 3, 4, 3, 4, 4])
        for event, position in zip(probes, (1, 1, 1, 2, 2, 2, 3, 3, 4)):
            xs = event["draws"]
            self.assertEqual(xs[position], 5 - xs[0])
            self.assertEqual(sum(xs), 5)
            self.assertEqual(event["verdict"], "pass")

    def test_count_change_with_and_without_a_bound_change(self):
        import reference as ref
        for hi, calls, partial, eights, completed in ((8, 309, 0, 60, 15), (9, 386, 60, 72, 20)):
            p = dict(kind="counted", lo=0, hi=hi, fail_at=3, sized=True)
            run = ref.record(p, 0, budget=32)
            validate_history(p, run)
            self.assertEqual(len(run["trace"]), calls)
            self.assertEqual(run["trace"][1]["draws"], [7, 0, 0, 1, 0, 1, 1, 1])
            self.assertEqual(run["result"]["draws"], [3, 0, 0, 0])
            probes = [e for e in run["trace"] if e["draws"][0] == 4]
            self.assertEqual(sum(e["verdict"] == "interrupted" for e in probes), partial)
            self.assertEqual(sum(e["verdict"] == "fail" for e in probes), 2)
            shrink = [e for e in run["trace"] if e["phase"] == "shrink"]
            self.assertEqual(sum(e["draws"][0] == 8 and e["verdict"] == "interrupted"
                                 for e in shrink), eights)
            self.assertEqual(sum(e["draws"][0] in (2, 3) and e["verdict"] != "interrupted"
                                 for e in shrink), completed)
            for e in probes:
                self.assertEqual(e["choice_nodes"][1]["constraints"]["max_value"], 2)
            self.assertEqual(run["trace"][-1]["choice_nodes"][1]["constraints"]["max_value"], hi // 3)

    def test_every_three_element_start(self):
        from itertools import product
        import reference as ref
        path = Path(__file__).parent / "reports/counted-three-starts.json"
        batch, = json.loads(path.read_text())["batches"]
        remaining = {(sized, *xs) for sized in (False, True)
                     for xs in product(range(2 if sized else 4), repeat=3)}
        for case in batch["inputs"]:
            p = case["program"]
            run = ref.record(p, case["seed"], budget=case["budget"])
            validate_history(p, run)
            first = run["trace"][0]
            self.assertEqual(first["verdict"], "fail")
            n, *xs = first["draws"]
            self.assertEqual(n, 3)
            remaining.remove((p["sized"], *xs))
            self.assertEqual(run["result"]["draws"], [3, 0, 0, 0])
        self.assertFalse(remaining)

    def test_generation_prefix_does_not_suppress_deletion(self):
        import reference as ref
        p = dict(kind="counted", lo=0, hi=3, fail_at=3)
        for seed in (9, 10):
            run = ref.record(p, seed, budget=32)
            validate_history(p, run)
            generated = [e["draws"] for e in run["trace"] if e["phase"] == "generate"]
            shrink = [e["draws"] for e in run["trace"] if e["phase"] == "shrink"]
            self.assertEqual(generated[-1], [3, 1, 3, 0])
            self.assertEqual([2, 0, 1] in generated, seed == 10)
            self.assertEqual([2, 0, 2] in shrink[:9], seed == 9)
            self.assertEqual([2, 0] in shrink, seed == 10)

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

    def test_fixed_requires_completed_count_and_exact_consumption(self):
        p = dict(kind="counted", lo=0, hi=6, sized=True, fail_at=3)
        xs = [2, 1, 3]
        event = expected(p, xs)
        check(dict(event=dict(event, verdict="pass"), blob=raw(xs)), p, xs, passing=True)
        for response in [dict(error="did not reproduce"), dict(event=event, blob=raw(xs)),
                         dict(event=dict(event, verdict="pass"), blob=raw(xs + [0]))]:
            with self.assertRaises(ValueError):
                check(response, p, xs, passing=True)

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

    def test_positive_count_last_bound_and_upper_threshold(self):
        p = dict(kind="counted", lo=0, hi=7, sized=True, fail_at=1)
        xs = [2, 1, 2]
        run = dict(program=p, draws=xs, blob=raw(xs))
        edits = {label: (program, tape, value) for label, program, tape, value in variants(run)}
        self.assertEqual(edits["last-bound"][2], [2, 1, 3])
        self.assertEqual(edits["last-outside"][1], raw([2, 1, 4]))
        self.assertEqual(edits["fixed-upper"][0], dict(p, fail_at=0, fail_through=1))
        for label in ("fixed-upper", "last-bound", "last-outside"):
            program, tape, value = edits[label]
            oracle_check(program, 0, tape, value)

    def test_counted_campaign_inputs(self):
        from differential import SALT_ORDER, draw, h
        root = Path(__file__).parent / "reports"
        for name in ("sbcl-counted", "erlang-counted-before", "rust-counted",
                     "typescript-counted", "java-counted"):
            report = json.loads((root / (name + ".json")).read_text())
            for batch in report["batches"]:
                family = batch["family"]
                salt = (report["seed"] + SALT_ORDER.index(family) * 0x9e3779b97f4a7c15) % 2**64
                inputs = []
                h.run(lambda tc: inputs.append(draw(tc, family, salt, vary_budget=True)),
                      seed=salt, test_cases=report["cases"], phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                self.assertEqual(batch["inputs"], inputs)

    def test_minimum_can_come_from_cached_probe(self):
        import reference as ref
        p = dict(kind="counted", lo=0, hi=2, sized=True, fail_at=1)
        run = ref.record(p, 510982787, budget=32)
        self.assertEqual(run["trace"][1]["draws"], [1, 2])
        self.assertEqual(run["trace"][8]["draws"], [1, 0])
        self.assertEqual(run["result"]["draws"], [1, 0])
        self.assertFalse(any(e.get("accepted") for e in run["trace"]))

    def test_constraints_on_interrupted_counted_suffix(self):
        import reference as ref
        p = dict(kind="counted", lo=0, hi=65, sized=True, fail_at=0)
        run = ref.record(p, 42, budget=2)
        validate_history(p, run)
        event = next(e for e in run["trace"] if e["draws"][0] == 65)
        self.assertEqual(event["verdict"], "interrupted")
        event["choice_nodes"][-1]["constraints"]["max_value"] = 65
        with self.assertRaisesRegex(ValueError, "wrong counted choice"):
            validate_history(p, run)

    def test_consistent_but_nonminimal_tape(self):
        import reference as ref
        p = dict(kind="counted", lo=0, hi=6, sized=True, fail_at=1, multiple_of=3)
        run = ref.record(p, 55, budget=32)
        validate_history(p, run)
        for xs in ([6] + [0]*6, [3, 0, 1, 0]):
            run["trace"][-1] = expected(p, xs)
            run["result"].update(draws=xs, blob=raw(xs))
            with self.assertRaisesRegex(ValueError, "nonminimal counted failure"):
                validate_history(p, run)

    def test_removed_predicate(self):
        p = dict(kind="counted", lo=0, hi=0)
        oracle_check(p, 0, raw([0]), None)
        oracle_check(dict(p, fail_at=0), 0, raw([0]), [0])

    def test_series_replay_evidence(self):
        from collections import Counter
        from hashlib import sha256
        from counted_replay import generate

        directory = Path(__file__).parent / 'reports'
        cohort = json.loads((directory / 'series-boundaries-matrix.json').read_text())['workers']
        report = json.loads((directory / 'series-counted-replay.json').read_text())
        samples = json.loads((directory / 'series-counted.json').read_text())
        self.assertEqual(samples, generate(1452161, 32, shrink=True))
        for key in ('hegeltest', 'libhegel'):
            self.assertEqual(report[key], samples[key])
        regression = 'removed-predicate-before.json'
        self.assertEqual(report['sources'], {
            name: sha256((directory / name).read_bytes()).hexdigest()
            for name in (regression, 'series-counted.json')})
        counts = Counter(label for run in samples['runs'] for label, *_ in variants(run))
        counts['removed-regression'] = len(json.loads((directory / regression).read_text())['cases'])
        self.assertEqual(sum(counts.values()), 493)
        self.assertEqual(report['workers'], dict.fromkeys(cohort, counts))
