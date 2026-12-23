import json
import unittest
from pathlib import Path

import oracle
from historical_workers import workers_33
from differential import BUDGETS, compare, h, ref
from list_minima import draw_case


class ListMinima(unittest.TestCase):
    def regenerate(self, filename):
        report = json.loads((Path(__file__).parent / "reports" / filename).read_text())
        batch, = report["batches"]
        seed = report["seed"]
        cases = []
        multiple = batch["family"] == "sum-minima-multiple"
        extra = batch["family"] == "sum-minima-extra"
        seams = batch["family"] == "sum-minima-seams"
        h.run(lambda tc: cases.append(draw_case(tc, seed, multiple=multiple, extra=extra, seams=seams)), seed=seed,
              test_cases=report["cases"], database=None, phases=[h.Phase.generate],
              print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
        self.assertEqual(cases, batch["inputs"])
        self.assertEqual(sum(f["occurrences"] for f in batch["findings"]), batch["failures"])
        return batch, cases

    def test_list_marker_reports(self):
        import hashlib
        from list_markers import PROGRAM, probes
        root = Path(__file__).parent / "reports"
        first = json.loads((root / "list-markers-first.json").read_text())
        replay = json.loads((root / "list-markers-first-replay.json").read_text())
        self.assertEqual(first["program"], PROGRAM)
        cases = {k: dict(blob=c["blob"], expected=e) for k, c, e in probes()}
        self.assertEqual(first["cases"], cases)
        self.assertEqual(len(cases), 21)
        self.assertEqual(first["workers"].keys(), workers_33(json.loads((root / "matrix.json").read_text())))
        repaired = set(replay["passing_callbacks"])
        self.assertEqual(len(repaired), 12)
        for k in ("revision", "hegeltest", "libhegel"):
            self.assertEqual(replay[k], first[k])
        self.assertEqual((replay["failures"], replay["nonfailures"]), (55, 59))
        self.assertEqual(replay["sha256"], {
            name: hashlib.sha256((root / name).read_bytes()).hexdigest() for name in replay["inputs"]})
        rejected = {k: "rejected" for k, c in cases.items() if c["expected"] is not None
                    and k not in ("ordinary-stop-yes", "full-yes-no")}
        for key, row in first["workers"].items():
            errors = {} if key in repaired else rejected
            self.assertEqual(row, dict(matched=21-len(errors), errors=errors), key)

        after = json.loads((root / "list-markers-after.json").read_text())
        for field in ("hegeltest", "libhegel", "program", "cases"):
            self.assertEqual(first[field], after[field])
        self.assertEqual(after["workers"], {
            k: dict(matched=len(cases), errors={}) for k in first["workers"]})

        final = json.loads((root / "list-markers-after-replay.json").read_text())
        self.assertEqual(final["revision"], after["revision"])
        self.assertEqual(final["passing_callbacks"], sorted(after["workers"]))
        for field in ("hegeltest", "libhegel", "request", "errors", "sha256", "focused",
                      "inputs", "failures", "nonfailures"):
            self.assertEqual(final[field], replay[field])

    def test_forced_list_shrink_interruptions(self):
        import hashlib
        root = Path(__file__).parent / "reports"
        path = root / "list-marker-cuts.json"
        sample = json.loads(path.read_text())
        counts = []
        for example in sample["examples"]:
            run = oracle.record(example["case"]["program"], example["case"]["seed"],
                                example["case"]["budget"])
            counts.append((len(run["trace"]), sum(e["verdict"] == "interrupted" for e in run["trace"])))
        self.assertEqual(counts, [(63, 9), (58, 41), (63, 47)])
        after = json.loads((root / "list-markers-after.json").read_text())
        for stem, count in [("list-marker-cuts", 3), ("list-marker-fresh", 48)]:
            path = root / (stem + ".json")
            sample = json.loads(path.read_text())
            report = json.loads((root / (stem + "-matrix.json")).read_text())
            if "batches" in sample:
                self.assertEqual(sample["seed"], 1452721)
                self.assertEqual([(b["family"], len(b["inputs"]), b["failures"]) for b in sample["batches"]],
                                 [(name, 16, 0) for name in ("sum-window", "sum-required-triples", "sum-continuation")])
            self.assertEqual(report["sources"], {
                path.name: dict(sha256=hashlib.sha256(path.read_bytes()).hexdigest(), start=0, count=count)})
            for field in ("hegeltest", "libhegel", "revision"):
                self.assertEqual(report[field], after[field])
            self.assertEqual(report["workers"], {
                k: {path.name: dict(matched=count, differences=0, errors=0)} for k in after["workers"]})

    def test_forced_list_replay(self):
        from list_forced import probes
        directory = Path(__file__).parent / "reports"
        def read(name):
            return json.loads((directory / (name + ".json")).read_text())

        before = read("list-forced-before")
        after = read("list-forced-racket")
        self.assertEqual(before["inputs"], dict(probes()))
        self.assertEqual(before["workers"].keys(), workers_33(read("matrix")))
        for field in ("inputs", "hegeltest", "libhegel"):
            self.assertEqual(before[field], after[field])
        canonical = before["workers"]["racket"]["continue"]
        self.assertEqual(canonical["event"]["draws"], [[1]])
        self.assertTrue(canonical["event"]["choice_nodes"][0]["was_forced"])
        self.assertEqual(canonical["blob"], before["inputs"]["continue"]["blob"])
        for key, rows in before["workers"].items():
            self.assertEqual(rows["continue"], canonical, key)
            self.assertTrue(rows["stop"]["error"], key)
        self.assertEqual(after["workers"], {"racket": {"continue": canonical, "stop": canonical}})

    def test_passing_replay_requires_evidence(self):
        from list_replay import check, variants
        report = json.loads((Path(__file__).parent / "reports/list-replay-before.json").read_text())
        after = json.loads((Path(__file__).parent / "reports/list-replay-after.json").read_text())
        root = Path(__file__).parent / "reports"
        current = json.loads((root / "list-replay-current.json").read_text())
        matrix = json.loads((root / "matrix.json").read_text())
        self.assertEqual(set(current["passing_callbacks"]), workers_33(matrix) - {"blood", "clever", "v"})
        self.assertEqual(current["errors"], {})
        for key in ("request", "inputs", "failures", "nonfailures", "hegeltest", "libhegel"):
            self.assertEqual(after[key], report[key])
            self.assertEqual(current[key], report[key])
        for sample in (report, after, current):
            self.assertFalse(set(sample["passing_callbacks"]) & sample["errors"].keys())
            self.assertEqual(len(set(sample["passing_callbacks"]) | sample["errors"].keys()), 30)
            self.assertTrue(all(r["count"] == sample["failures"] for r in sample["errors"].values()))
        self.assertLess(set(report["passing_callbacks"]), set(after["passing_callbacks"]))
        cases = list(variants())
        self.assertEqual(current["focused"], [label for label, _, _ in cases])
        _, case, expected = cases[1]
        self.assertEqual(report["request"], case)
        for entry in report["errors"].values():
            with self.assertRaises(ValueError):
                check(expected, {"error": entry["example"]})
        response = dict(event=expected["trace"][-1], blob=case["blob"])
        check(expected, response)
        # Returning the unconsumed suffix or losing the choices must fail,
        # even when the reported verdict is correct.
        _, trailing, _ = cases[2]
        with self.assertRaises(ValueError):
            check(expected, dict(response, blob=trailing["blob"]))
        with self.assertRaises(ValueError):
            check(expected, dict(response, event=dict(response["event"], choice_nodes=[])))
        check(cases[4][2], response)
        with self.assertRaises(ValueError):
            check(cases[4][2], {"error": "early stop"})
        for _, _, invalid in cases[3:4] + cases[5:]:
            with self.assertRaises(ValueError):
                check(invalid, response)

    def test_pass_order_after_deletion(self):
        batch, _ = self.regenerate("list-multiple-high-before.json")
        finding, = batch["findings"]
        case = finding["reduced"]
        run = oracle.record(case["program"], case["seed"], case["budget"])
        trace = run["trace"]
        self.assertTrue(trace[130]["accepted"])
        self.assertEqual([e["draws"][0] for e in trace[131:137]],
                         [[3, 0, 3], [3, 1, 3], [3, 3, 0], [3, 3, 1], [3, 3, 2], [1, 1, 1]])
        # Move the duplicate-group probe ahead of the productive scalar pass.
        # The result, tape and total number of calls all remain unchanged.
        reordered = trace.copy()
        reordered.insert(131, reordered.pop(136))
        diff = compare(ref.encode(run), ref.encode(dict(run, trace=reordered)))
        self.assertEqual(diff, finding["difference"])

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

    def test_reduced_redistribution(self):
        batch, cases = self.regenerate("nim-redistribution-before.json")
        self.assertEqual(cases, self.regenerate("list-minima-multiple.json")[1])
        witness, = batch["findings"]
        self.assertIn(witness["first"], cases)
        case = witness["reduced"]
        self.assertEqual(case["budget"], 1)
        run = oracle.record(case["program"], case["seed"], case["budget"])
        diff = witness["difference"]
        self.assertEqual(diff["category"], "shrink:.accepted")
        step = run["trace"][diff["call"]]
        self.assertEqual(step["draws"], diff["rust_draws"])
        self.assertTrue(step["accepted"])
        self.assertLess(sum(diff["candidate_draws"][0]), case["program"]["fail_at"])
        self.assertEqual(run["result"]["draws"], [[0, 3, 3]])

    def test_redistribution_needs_another_pass(self):
        _, cases = self.regenerate("list-minima-multiple.json")
        case, = [x for x in cases if x["seed"] == 4347296510]
        run = oracle.record(case["program"], case["seed"], case["budget"])
        trace = run["trace"]
        self.assertEqual(len(trace), 164)
        self.assertEqual([e["draws"][0] for e in trace[89:93]],
                         [[0, 1, 1, 0, 2], [0, 1, 0, 1, 2],
                          [0, 0, 1, 1, 2], [0, 0, 0, 2, 2]])
        self.assertTrue(all(e["accepted"] for e in trace[89:93]))
        # A replay check alone cannot distinguish these runs. Move the
        # rejected probe forward, preserving every event and the blob.
        altered = trace.copy()
        altered[92], altered[94] = altered[94], altered[92]
        diff = compare(ref.encode(run), ref.encode(dict(run, trace=altered)))
        self.assertEqual((diff["call"], diff["category"]), (92, "shrink:.accepted"))
        self.assertEqual(diff["candidate_draws"], [[0, 0, 0, 0, 2]])

    def test_minimum_when_several_elements_must_contribute(self):
        batch, cases = self.regenerate("list-minima-multiple.json")
        self.assertEqual(batch["failures"], 0)
        failed = 0
        sizes = set()
        for case in cases:
            p = case["program"]
            with self.subTest(case=case):
                self.assertGreater(p["fail_at"], p["hi"])
                self.assertLessEqual(p["fail_at"], p["minimum"] * p["hi"])
                run = oracle.record(p, case["seed"], case["budget"])
                result = run["result"]
                if result["status"] == "pass":
                    self.assertEqual(len(run["trace"]), case["budget"])
                    continue
                failed += 1
                # The smallest value possible at each position leaves the
                # remaining slots just enough capacity to reach the sum.
                remaining = p["fail_at"]
                expected = []
                for slots in reversed(range(p["minimum"])):
                    value = max(0, remaining - slots*p["hi"])
                    expected.append(value)
                    remaining -= value
                sizes.add(sum(v > 0 for v in expected))
                self.assertEqual(result["draws"], [expected])
                # Rotating preserves the verdict and sum, but changes the
                # final ordered draw for nonconstant lists.
                rotated = expected[1:] + expected[:1]
                if rotated != expected:
                    replay = dict(run["trace"][-1], draws=[rotated])
                    altered = dict(run, trace=run["trace"][:-1] + [replay],
                                   result=dict(result, draws=[rotated]))
                    self.assertEqual(compare(ref.encode(run), ref.encode(altered))["call"],
                                     len(run["trace"])-1)
        self.assertEqual(sizes, {2, 3, 4, 5})
        self.assertEqual(failed, 34)

    def test_transfers_around_powers_of_two(self):
        batch, cases = self.regenerate("list-minima-seams.json")
        self.assertEqual(batch["failures"], 0)
        self.assertEqual({c["program"]["hi"] for c in cases},
                         {power + offset for power in (8, 16, 32) for offset in (-1, 0, 1)})
        self.assertEqual({c["budget"] for c in cases}, set(BUDGETS))
        calls = failures = accepted = equal_sums = 0
        for case in cases:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            calls += len(run["trace"])
            result = run["result"]
            target, upper = p["fail_at"], p["hi"]
            self.assertLess(upper, target)
            self.assertLessEqual(target, upper * p["minimum"])
            if result["status"] == "pass":
                self.assertEqual(len(run["trace"]), case["budget"])
                continue
            failures += 1
            # The least list packs capacity into its rightmost positions.
            full, first = divmod(target - 1, upper)
            least = [0] * (p["minimum"] - 1 - full) + [first + 1] + [upper] * full
            self.assertEqual(result["draws"], [least])
            previous = None
            for event in run["trace"]:
                if not event.get("accepted"):
                    continue
                accepted += 1
                xs, = event["draws"]
                self.assertGreaterEqual(sum(xs), target)
                if previous is not None:
                    self.assertLess((len(xs), xs), (len(previous), previous))
                    if len(xs) == len(previous) and sum(xs) == sum(previous):
                        equal_sums += 1
                previous = xs
        self.assertEqual((calls, failures, accepted, equal_sums), (10045, 32, 217, 123))

    def test_failure_requires_optional_elements(self):
        batch, cases = self.regenerate("list-minima-extra.json")
        self.assertEqual(batch["failures"], 0)
        # The first 64 draws lack a failure requiring three optional slots.
        boundary = json.loads((Path(__file__).parent / "reports/list-extra-boundary.json").read_text())
        example, = boundary["examples"]
        generated = []
        seed = boundary["seed"]
        h.run(lambda tc: generated.append(draw_case(tc, seed, extra=True)),
              seed=seed, test_cases=example["index"]+1, database=None,
              phases=[h.Phase.generate], print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
        self.assertEqual(generated[-1], example["case"])
        cases.append(example["case"])
        extras = set()
        stops = set()
        for case in cases:
            p = case["program"]
            hi, threshold = p["hi"], p["fail_at"]
            self.assertLess(p["minimum"] * hi, threshold)
            self.assertLessEqual(threshold, p["maximum"] * hi)
            run = oracle.record(p, case["seed"], case["budget"])
            if run["result"]["status"] != "fail":
                continue
            # Pack as many maximal elements on the right as possible.
            # Anything shorter cannot reach the threshold.
            full, first = divmod(threshold - 1, hi)
            expected = [first + 1] + [hi] * full
            self.assertEqual(run["result"]["draws"], [expected])
            extras.add(len(expected) - p["minimum"])
            last = run["trace"][-1]
            nodes = last["choice_nodes"]
            self.assertEqual([n["value"] for n in nodes[::2]], [True]*len(expected) + [False])
            self.assertEqual([n["was_forced"] for n in nodes[::2]],
                             [i < p["minimum"] or i == p["maximum"] for i in range(len(expected)+1)])
            stops.add(nodes[-1]["was_forced"])
            # Change only the first optional marker's forced flag.
            edited = nodes.copy()
            idx = 2 * p["minimum"]
            edited[idx] = dict(nodes[idx], was_forced=True)
            actual = dict(run, trace=run["trace"][:-1] + [dict(last, choice_nodes=edited)])
            diff = compare(ref.encode(run), ref.encode(actual))
            self.assertEqual(diff["call"], len(run["trace"])-1)
            self.assertIn("was_forced", diff["field"])
        self.assertEqual(extras, {1, 2, 3})
        self.assertEqual(stops, {False, True})

    def test_minimum_when_one_element_can_fail(self):
        def property_(tc):
            x = draw_case(tc, 1451874)
            p = x["program"]
            result = oracle.record(p, x["seed"], x["budget"])["result"]
            if result["status"] == "fail":
                self.assertEqual(result["draws"], [[0]*(p["minimum"]-1) + [p["fail_at"]]])
        h.run(property_, seed=1451874, test_cases=32, database=None,
              print_blob=False, phases=[h.Phase.generate])
