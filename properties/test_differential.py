import unittest

from recheck import cases
from differential import compare, difference, draw, h, ref


class HarnessTests(unittest.TestCase):
    def test_position_controls_leave_collection_intact(self):
        from unittest.mock import patch
        from differential import Campaign, oracle
        for p in [dict(kind="permutation", values=["a", "a", "b"]),
                  dict(kind="subsequence", values=["a", "a", "b"], minimum=1, maximum=2),
                  dict(kind="dict", values=["a/b", "b"], minimum=1, maximum=2),
                  dict(kind="permutation", values=["a", "b"])]:
            run = oracle.record(p, 3, 32)
            actual = ref.encode(dict(trace=run["trace"], result=run["result"]))
            with patch("differential.request", return_value=actual):
                diff = Campaign(None, control=True).check(dict(program=p, seed=3, budget=32))
            if p["values"] == ["a", "b"]:
                self.assertIsNone(diff)
                continue
            self.assertIn("choice_nodes", diff["field"])
            event = actual["trace"][diff["call"]]
            self.assertEqual(event["draws"], run["trace"][diff["call"]]["draws"])
            if p["kind"] == "dict":
                with self.assertRaises(ValueError):
                    oracle.validate_selection(p, event)
            else:
                oracle.validate_selection(p, event)

    def test_alias_control_changes_only_the_selected_path(self):
        from unittest.mock import patch
        from differential import Campaign, oracle
        for minimum, maximum in ((1, 1), (1, 3), (0, 0)):
            p = dict(kind="sequence", minimum=minimum, maximum=maximum,
                     element=dict(kind="branch", parts=[dict(kind="constant", value=0),
                                                        dict(kind="integer", lo=0, hi=0)]))
            run = oracle.record(p, 3, 12)
            actual = ref.encode(dict(trace=run["trace"], result=run["result"]))
            with patch("differential.request", return_value=actual):
                diff = Campaign(None, control=True).check(dict(program=p, seed=3, budget=12))
            expected = ref.encode(dict(trace=run["trace"], result=run["result"]))
            if minimum:
                self.assertEqual(diff["call"], 0)
                i = int(minimum != maximum)
                expected["trace"][0]["choice_nodes"][i]["value"] = 1
            else:
                self.assertIsNone(diff)
            self.assertEqual(expected, actual)

    def test_tree_control_leaves_accepted_suffix_intact(self):
        from unittest.mock import patch
        from differential import Campaign, oracle
        for depth in (0, 10):
            p = dict(kind="tree", depth=depth, leaves=1, lo=0, hi=3)
            run = oracle.record(p, 3, 16)
            actual = ref.encode(dict(trace=run["trace"], result=run["result"]))
            with patch("differential.request", return_value=actual):
                diff = Campaign(None, control=True).check(dict(program=p, seed=3, budget=16))
            expected = ref.encode(dict(trace=run["trace"], result=run["result"]))
            if depth:
                i = next(i for i, e in enumerate(run["trace"]) if len(e["choice_nodes"]) > 3)
                self.assertEqual(diff["call"], i)
                expected["trace"][i]["choice_nodes"][0]["was_forced"] = True
            else:
                self.assertIsNone(diff)
            self.assertEqual(actual, expected)

    def test_duplicate_control_preserves_draws_and_verdict(self):
        from unittest.mock import patch
        from differential import Campaign, oracle
        for kind in ("unique", "set"):
            for maximum in (2, 3):
                p = dict(kind=kind, lo=0, hi=3, minimum=2, maximum=maximum)
                run = oracle.record(p, 1, 2)
                actual = ref.encode(dict(trace=run["trace"], result=run["result"]))
                with patch("differential.request", return_value=actual):
                    diff = Campaign(None, control=True).check(dict(program=p, seed=1, budget=2))
                self.assertEqual(diff["category"], "generate:.choice_nodes.length")
                expected = ref.encode(dict(trace=run["trace"], result=run["result"]))
                width = 1 if maximum == 2 else 2
                del expected["trace"][0]["choice_nodes"][width:2*width]
                self.assertEqual(actual, expected)

    def test_filter_control_only_drops_a_rejected_choice(self):
        from unittest.mock import patch
        from differential import Campaign, oracle
        for lo in (0, 1):
            p = dict(kind="filter", lo=lo, hi=1, divisor=2)
            case = dict(program=p, seed=1, budget=2)
            run = oracle.record(p, 1, 2)
            response = ref.encode(dict(trace=run["trace"], result=run["result"]))
            with patch("differential.request", return_value=response):
                diff = Campaign(None, control=True).check(case)
            expected = ref.encode(dict(trace=run["trace"], result=run["result"]))
            if lo == 0:
                self.assertEqual(diff["call"], 0)
                self.assertEqual(diff["category"], "generate:.choice_nodes.length")
                self.assertEqual(expected["trace"][0]["choice_nodes"].pop(0)["value"], 0)
            else:
                self.assertIsNone(diff)
            self.assertEqual(response, expected)

    def test_list_control_preserves_completed_draws_and_minimum(self):
        import oracle
        from differential import Campaign
        from unittest.mock import patch
        p = dict(kind="list", lo=0, hi=1, minimum=2, maximum=3, fail_at=1)
        case = dict(program=p, seed=728034928049165770, budget=1)
        run = oracle.record(p, case["seed"], 1)
        response = ref.encode(dict(trace=run["trace"], result=run["result"]))
        self.assertEqual(response["trace"][8], response["trace"][9])
        with patch("differential.request", return_value=response):
            diff = Campaign(None, control=True).check(case)
        self.assertEqual(diff["call"], 9)
        self.assertEqual(diff["category"], "shrink:.choice_nodes")
        self.assertEqual(response["result"], ref.encode(run["result"]))
        completed = lambda trace: [e for e in trace if e["verdict"] != "interrupted"]
        self.assertEqual(completed(response["trace"]), ref.encode(completed(run["trace"])))

    def test_pair_control_corrupts_only_the_first_shrink_decision(self):
        from unittest.mock import patch
        from differential import Campaign, oracle
        p = dict(kind="list", minimum=2, maximum=2, lo=0, hi=1, fail_at=1)
        case = dict(program=p, seed=8802065996235391809, budget=1)
        run = oracle.record(p, case["seed"], 1)
        response = ref.encode(dict(trace=run["trace"], result=run["result"]))
        with patch("differential.request", return_value=response):
            diff = Campaign(None, control=True).check(case)
        self.assertEqual(diff["call"], 6)
        self.assertEqual(diff["category"], "shrink:.accepted")
        self.assertEqual(diff["rust_draws"], diff["candidate_draws"])
        self.assertEqual(response["result"], ref.encode(run["result"]))

    def test_tuple_control_only_changes_choice_at_callback_eleven(self):
        from unittest.mock import patch
        from differential import Campaign, oracle
        p = dict(kind="tuple", parts=[dict(kind="boolean"), dict(kind="boolean")])
        seed = 3326683751069852454
        for budget in (10, 11):
            run = oracle.record(p, seed, budget)
            response = ref.encode(dict(trace=run["trace"], result=run["result"]))
            with patch("differential.request", return_value=response):
                diff = Campaign(None, control=True).check(dict(program=p, seed=seed, budget=budget))
            if budget == 10:
                self.assertIsNone(diff)
            else:
                self.assertEqual(diff["call"], 10)
                self.assertEqual(diff["field"], ".choice_nodes[0].was_forced")
                self.assertEqual(diff["candidate_draws"], diff["rust_draws"])

    def test_dependent_sampling_cutoff(self):
        import oracle
        examples = []
        h.run(lambda tc: examples.append(draw(tc, "dependent-pool", 785132088, budget=32)),
              seed=785132088, test_cases=32, database=None)
        sides = set()
        for case in examples:
            p = case["program"]
            self.assertTrue(256 <= p["hi"] - p["lo"] <= 264)
            for event in oracle.record(p, case["seed"], case["budget"])["trace"]:
                a, b, c = event["draws"]
                lo, hi = sorted((a, b))
                self.assertTrue(p["lo"] <= lo <= c <= hi <= p["hi"])
                nodes = event["choice_nodes"]
                for node, value, bounds in zip(nodes, (a, b, c),
                        [(p["lo"], p["hi"])] * 2 + [(lo, hi)], strict=True):
                    self.assertEqual(node["value"], ref.encode(value))
                    opts = node["constraints"]
                    self.assertEqual([opts["min_value"], opts["max_value"]], ref.encode(list(bounds)))
                if lo < hi:
                    sides.add(hi - lo < 256)
        self.assertEqual(sides, {False, True})

    def test_dependent_compact_intervals(self):
        import oracle
        examples = []
        h.run(lambda tc: examples.append(draw(tc, "dependent-compact", 922713589, budget=33)),
              seed=922713589, test_cases=24, database=None)
        shapes = set()
        for case in examples:
            p = case["program"]
            for event in oracle.record(p, case["seed"], case["budget"])["trace"]:
                a, b, c = event["draws"]
                lo, hi = sorted((a, b))
                self.assertTrue(p["lo"] <= lo <= c <= hi <= p["hi"])
                nodes = event["choice_nodes"]
                self.assertEqual([node["value"] for node in nodes], ref.encode([a, b, c]))
                bounds = nodes[2]["constraints"]
                self.assertEqual([bounds["min_value"], bounds["max_value"]], ref.encode([lo, hi]))
                shapes.add("point" if lo == hi else "full" if (lo, hi) == (p["lo"], p["hi"]) else "partial")
        self.assertEqual(shapes, {"point", "partial", "full"})

    def test_signed_endpoints(self):
        import oracle
        examples = []
        h.run(lambda tc: examples.append(draw(tc, "signed-endpoints", 3415776, True)),
              seed=3415776, test_cases=96, database=None)
        seen = set()
        for case in examples:
            p = case["program"]
            target = p["fail_at"]
            self.assertEqual(target, p["fail_through"])
            self.assertEqual(target, p["lo"] if target < 0 else p["hi"])
            run = oracle.record(p, case["seed"], case["budget"])
            for event in run["trace"]:
                if event["draws"]:
                    self.assertEqual(event["verdict"] == "fail", event["draws"] == [target])
            if run["result"]["status"] == "fail":
                self.assertEqual(run["result"]["draws"], [target])
            seen.add(target)
        self.assertEqual(seen, {x for bits in (8, 16, 32, 64)
                                for x in (-(1 << (bits - 1)), (1 << (bits - 1)) - 1)})

    def test_nested_alias_paths(self):
        import oracle
        cases = []
        h.run(lambda tc: cases.append(draw(tc, "nested-alias-paths", 18645, budget=12)),
              seed=18645, test_cases=32, database=None)
        shapes, paths = set(), set()
        for case in cases:
            p = case["program"]
            options = p["element"]["parts"][1]["element"]["parts"]
            x = options[0]["value"]
            for event in oracle.record(p, case["seed"], case["budget"])["trace"]:
                rows, = event["draws"]
                self.assertTrue(1 <= len(rows) <= p["maximum"])
                nodes = iter(n["value"] for n in event["choice_nodes"])
                for row in rows:
                    self.assertIs(next(nodes), True)
                    shape = next(nodes)
                    shapes.add(shape)
                    self.assertIsInstance(row, (tuple, list)[shape])
                    self.assertEqual(list(row), [x, x])
                    for _ in row:
                        path = next(nodes)
                        paths.add(path)
                        if path == 1:
                            self.assertEqual(next(nodes), x)
                        elif path == 2:
                            self.assertIn(next(nodes), range(len(options[2]["values"])))
                self.assertEqual(list(nodes), [False])
        self.assertEqual(shapes, {0, 1})
        self.assertEqual(paths, {0, 1, 2})

    def test_unique_precision_and_retries(self):
        import oracle
        cases = []
        h.run(lambda tc: cases.append(draw(tc, "unique-precision", 18645, budget=4)),
              seed=18645, test_cases=40, database=None)
        completed, retried = set(), set()
        for case in cases:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            expected = list(range(p["lo"], p["hi"] + 1))
            for event in run["trace"]:
                choices = [node["value"] for node in event["choice_nodes"]]
                distinct = list(dict.fromkeys(choices))
                if len(distinct) < len(choices):
                    retried.add(p["kind"])
                if event["verdict"] == "interrupted":
                    self.assertEqual(event["draws"], [])
                    continue
                completed.add(p["kind"])
                self.assertEqual(sorted(distinct), expected)
                value = ["set", expected] if p["kind"] == "set" else distinct
                self.assertEqual(event["draws"], [value])
        self.assertEqual(completed, {"unique", "set"})
        self.assertEqual(retried, completed)

    def test_list_replay_control_exceeds_the_recorded_sum(self):
        import oracle
        from recheck import changed_predicate
        p = dict(kind="list", lo=0, hi=9, minimum=0, maximum=6, fail_at=7)
        run = oracle.record(p, 42, 32)
        self.assertEqual(run["result"]["draws"], [[7]])
        edited = changed_predicate(dict(program=p, seed=42), run["result"])
        self.assertEqual(edited["program"]["fail_at"], 8)
        self.assertEqual(edited["blob"], run["result"]["blob"])
        self.assertEqual(p["fail_at"], 7)

    def test_replay_only_requires_a_complete_changed_event(self):
        import json
        import oracle
        import subprocess
        import sys
        import tempfile
        from pathlib import Path
        root = Path(__file__).resolve().parent
        p = dict(kind="list", lo=0, hi=9, minimum=0, maximum=6, fail_at=7)
        case = dict(program=p, seed=42, budget=32)
        run = ref.encode(oracle.record(p, 42, 32))
        report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                      batches=[dict(family="sum", inputs=[case], findings=[])])
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / "case.json").write_text(json.dumps(report))
            worker = path / "worker.py"
            worker.write_text(
                "import sys,json\n"
                f"event = {run['trace'][-1]!r}\n"
                "for line in sys.stdin:\n"
                "    req = json.loads(line)\n"
                "    assert req['op'] == 'replay'\n"
                "    response = dict(event=event, blob=req['blob'])\n"
                "    if req['program']['fail_at'] == 8:\n"
                "        event['verdict'] = 'pass'\n"
                "        if sys.argv[1] == 'error': response = dict(error='unsupported')\n"
                "        if sys.argv[1] == 'missing': event['choice_nodes'] = []\n"
                "    print(json.dumps(response), flush=True)\n")
            for mode in ("ok", "error", "missing"):
                result = subprocess.run([sys.executable, root / "recheck.py", path / "case.json",
                                         "--worker", f"{sys.executable} {worker} {mode}",
                                         "--replay-only", "--check-fixed", "--ids", "test",
                                         "--record", path / mode], text=True, capture_output=True)
                self.assertEqual(result.returncode, int(mode != "ok"), result.stderr)
                self.assertEqual((path / mode).exists(), mode == "ok")
                if mode == "ok":
                    recorded = json.loads((path / mode).read_text())
                    self.assertEqual(recorded["workers"]["test"], dict(replays=1, changed=1, skipped=0))
                if mode != "ok":
                    self.assertIn("replay:fixed", result.stdout)

    def test_changed_stream_requires_callback(self):
        import json
        import oracle
        import reference
        import subprocess
        import sys
        import tempfile
        from pathlib import Path
        root = Path(__file__).resolve().parent
        p = dict(kind="streams", lo=0, hi=0, fail_at=0, shrink=True,
                 steps=[["clone", 0], ["int", 1], ["int", 1, 0, 1]])
        run = reference.encode(oracle.record(p, 0, 1))
        report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                      examples=[dict(case=dict(program=p, seed=0, budget=1))])
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / "case.json").write_text(json.dumps(report))
            worker = path / "worker.py"
            worker.write_text(f"""import json, sys
run = {run!r}
for line in sys.stdin:
    req = json.loads(line)
    response = run
    if req.get("op") == "replay":
        response = dict(event=run["trace"][-1], blob=req["blob"])
        if req["program"]["fail_at"] == 1:
            response = dict(error="did not reproduce")
    print(json.dumps(response), flush=True)
""")
            result = subprocess.run([sys.executable, root / "recheck.py", path / "case.json",
                                     "--worker", f"{sys.executable} {worker}", "--replay", "--check-fixed"],
                                    text=True, capture_output=True)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(json.loads(result.stdout.splitlines()[0])["difference"]["category"], "replay:fixed")
        self.assertIn("1 differences", result.stdout)

    def test_recheck_detects_worker_ignoring_changed_predicate(self):
        import json
        import oracle
        import reference
        import subprocess
        import sys
        import tempfile
        from pathlib import Path
        root = Path(__file__).resolve().parent
        p = dict(kind="integer", lo=2**127-1, hi=2**127, fail_at=2**127)
        case = dict(program=p, seed=0, budget=1)
        report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                      batches=[dict(family="i128-failure", inputs=[case], findings=[])])
        run = reference.encode(oracle.record(p, 0, 1))
        # A worker that always repeats the same failure can pass both
        # generation and positive replay, even for a different predicate.
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / "case.json").write_text(json.dumps(report))
            worker = path / "worker.py"
            worker.write_text(
                "import sys,json\n"
                f"run = {run!r}\n"
                "for line in sys.stdin:\n"
                "    replay = json.loads(line).get('op') == 'replay'\n"
                "    response = dict(event=run['trace'][-1], blob=run['result']['blob'])\n"
                "    print(json.dumps(response if replay else run), flush=True)\n")
            result = subprocess.run([sys.executable, root / "recheck.py", path / "case.json",
                                     "--worker", f"{sys.executable} {worker}", "--replay", "--check-fixed"],
                                    text=True, capture_output=True)
        self.assertEqual(result.returncode, 1, result.stderr)
        witness = json.loads(result.stdout.splitlines()[0])
        self.assertEqual(witness["difference"]["category"], "replay:fixed")
        self.assertEqual(witness["case"]["program"]["fail_at"], reference.encode(2**127-1))
        self.assertIn("1 differences", result.stdout)

    def test_counted_positive_minimum(self):
        for count, family in enumerate(("counted-one", "counted-two", "counted-three-wide",
                                        "counted-four", "counted-five", "counted-six", "counted-seven", "counted-eight", "counted-nine", "counted-ten"), 1):
            with self.subTest(family=family):
                self.check_minimum(count, family)

    def check_minimum(self, count, family):
        import oracle
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, family, 32, True)),
              seed=189, database=None, test_cases=32)
        failures = 0
        for c in inputs:
            p = c["program"]
            run = oracle.record(p, c["seed"], c["budget"])
            for e in run["trace"]:
                n, *xs = e["draws"]
                hi = p["hi"] // max(n, 1) if p.get("sized") else p["hi"]
                self.assertTrue(0 <= n <= p["hi"] and len(xs) <= n)
                self.assertTrue(all(0 <= x <= hi for x in xs))
                if e["phase"] != "unreported":
                    self.assertEqual([v["value"] for v in e["choice_nodes"]], e["draws"])
                verdict = "fail" if p["fail_at"] <= n <= p.get("fail_through", p["hi"]) else "pass"
                if n % p.get("multiple_of", 1):
                    verdict = "reject"
                self.assertEqual(e["verdict"], "interrupted" if len(xs) < n else verdict)
            if "blob" in run["result"]:
                self.assertEqual(run["result"]["draws"], [count] + [0]*count)
                failures += 1
        self.assertGreater(failures, 0)

    def test_counted_group_order(self):
        import json
        import oracle
        from counted_replay import validate_history
        from pathlib import Path
        path = Path(__file__).parent / "reports/go-counted-before.json"
        batches = json.loads(path.read_text())["batches"]
        findings = {b["family"]: b["findings"][0] for b in batches if b["findings"]}
        self.assertEqual(set(findings), {"counted-six", "counted-ten"})
        for family, finding in findings.items():
            case = finding["reduced"]
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            validate_history(p, run)
            delta = finding["difference"]
            event = run["trace"][delta["call"]]
            self.assertTrue(event["accepted"])
            self.assertEqual(event["draws"], delta["rust_draws"])
            if family == "counted-six":
                self.assertEqual(event["draws"], [6, 0, 6, 0, 0, 0, 0])
                self.assertEqual(run["trace"][42]["draws"], [3, 0, 3, 0])

    def test_counted_coarse_probe_does_not_change_duplicate_pass(self):
        import json
        import oracle
        from counted_replay import validate_history
        from pathlib import Path
        path = Path(__file__).parent / "reports/counted-continuation-before.json"
        batch, = json.loads(path.read_text())["batches"]
        finding, = batch["findings"]
        case = finding["reduced"]
        p = case["program"]
        run = oracle.record(p, case["seed"], case["budget"])
        validate_history(p, run)
        initial, coarse, duplicates = (run["trace"][i] for i in (0,6,7))
        self.assertEqual(initial["draws"][15], 6)
        self.assertEqual(coarse["draws"][15], 0)
        self.assertFalse(coarse["accepted"])
        self.assertTrue(duplicates["accepted"])
        self.assertEqual(duplicates["draws"], [0 if v == 21 else v for v in initial["draws"]])
        self.assertEqual(run["result"]["draws"], [0])

    def test_counted_continuation_limit(self):
        import oracle
        from counted_replay import validate_history
        for hi in (15,16,17,31,32,33,63,64,65):
            for sized in (True, False):
                p = dict(kind="counted", lo=0, hi=hi, sized=sized, multiple_of=3, fail_at=0)
                run = oracle.record(p, 42, 10)
                validate_history(p, run)
                probe, = [e for e in run["trace"] if e["draws"][0] == hi]
                self.assertEqual(len(probe["draws"]), 1 + min(16, hi))
                self.assertEqual(probe["verdict"], "interrupted" if hi > 16 else
                                 "reject" if hi % 3 else "fail")

    def test_counted_empty_branch(self):
        import oracle
        for hi, status in [(16, "fail"), (17, "interrupted")]:
            p = dict(kind="counted", lo=0, hi=hi, fail_at=0)
            run = oracle.record(p, 0, 1)
            self.assertEqual(run["result"]["draws"], [0])
            probes = [e for e in run["trace"] if e["phase"] == "shrink" and e["draws"][0] == hi]
            self.assertEqual(len(probes), 2)
            self.assertNotEqual(probes[0]["draws"], probes[1]["draws"])
            for probe in probes:
                self.assertEqual(probe["verdict"], status)
                self.assertEqual(len(probe["choice_nodes"]), 17)
        for hi in (10, 11):
            p = dict(kind="counted", lo=0, hi=hi, fail_at=0)
            trace = oracle.record(p, 16, 1)["trace"]
            self.assertEqual(trace[0]["draws"][0], hi)
            empty, = [e for e in trace if e["phase"] == "shrink" and e["draws"] == [0]]
            self.assertEqual(empty["accepted"], hi > 10)

    def test_counted_mutations(self):
        import oracle
        for family in ("counted-draws", "sized-draws", "counted-filter"):
            inputs = []
            h.run(lambda tc: inputs.append(draw(tc, family, 33, True)),
                  seed=47, database=None, test_cases=48)
            for c in inputs:
                p = c["program"]
                for e in oracle.record(p, c["seed"], c["budget"])["trace"]:
                    n, *xs = e["draws"]
                    self.assertEqual(n, len(xs))
                    self.assertEqual(e["verdict"], "reject" if n % p.get("multiple_of", 1) else "pass")
                    hi = p["hi"] // max(n, 1) if p.get("sized") else p["hi"]
                    self.assertTrue(all(0 <= x <= hi for x in xs))
                    self.assertEqual([v["value"] for v in e["choice_nodes"]], e["draws"])
                    self.assertEqual([v["constraints"]["max_value"] for v in e["choice_nodes"]],
                                     [p["hi"]] + [hi] * n)
        p = dict(kind="counted", lo=0, hi=2)
        self.assertEqual([e["draws"] for e in oracle.record(p, 4, 11)["trace"][-2:]],
                         [[1, 2], [2, 2, 1]])
        p.update(hi=30, sized=True)
        trace = oracle.record(p, 64, 11)["trace"]
        self.assertEqual(trace[-2]["draws"], [1, 28])
        self.assertEqual(trace[-1]["draws"][:3], [28, 1, 0])

    def test_patterned_integer_envelopes(self):
        import base64
        import oracle
        from mixed_campaign import payload
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, "replay-block-pattern", 91, True)),
              seed=91, database=None, test_cases=64)
        tags, signs = set(), set()
        for case in inputs:
            p = case["program"]
            r = oracle.record(p, case["seed"], case["budget"])
            expected = min((p["lo"], p["hi"]), key=abs)
            result = r["result"]
            self.assertEqual(result["draws"], [expected])
            envelope = base64.b64decode(result["blob"])
            raw = payload(result["blob"])
            self.assertEqual(raw[:6], bytes([1, 0, 0, 0, 0, 10]))
            self.assertEqual(int.from_bytes(raw[6:10], "little"), len(raw)-10)
            self.assertEqual(int.from_bytes(raw[10:], "little", signed=True), expected)
            self.assertIn(len(raw), (47,48,49,64,65,75,127,128))
            if envelope[0] == 1:
                self.assertLess(len(envelope)-1, len(raw))
            tags.add(envelope[0])
            signs.add(expected < 0)
        self.assertEqual(tags, {0, 1})
        self.assertEqual(signs, {False, True})

    def test_replay_block_width(self):
        import oracle
        from mixed_campaign import payload
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, "replay-block-width", 131, True)),
              seed=131, database=None, test_cases=64)
        sizes = set()
        for case in inputs:
            p = case["program"]
            r = oracle.record(p, case["seed"], case["budget"])
            expected = p["lo"] if p["lo"] > 0 else p["hi"]
            self.assertEqual(r["result"]["draws"], [expected])
            body = payload(r["result"]["blob"])
            sizes.add(len(body))
            self.assertEqual(len(body), 10 + int.from_bytes(body[6:10], "little"))
            self.assertEqual(int.from_bytes(body[10:], "little", signed=True), expected)
        self.assertEqual(sizes, {47,48,49,64,65,75,127,128})

    def test_wide_residue(self):
        import json
        import oracle
        import reference
        from pathlib import Path
        from residue_minima import nearest
        path = Path(__file__).parent / "reports/wide-residue-local.json"
        batch, = json.loads(path.read_text())["batches"]
        finding, = batch["findings"]
        failures = gaps = 0
        for case in batch["inputs"] + [finding["reduced"]]:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            for step in run["trace"]:
                x, = step["draws"]
                if step["phase"] == "unreported":
                    self.assertIsNone(step["choice_nodes"])
                else:
                    node, = step["choice_nodes"]
                    self.assertEqual(node["value"], reference.encode(x))
                self.assertTrue(p["lo"] <= x <= p["hi"])
                fails = p["fail_at"] <= x <= p.get("fail_through", p["hi"])
                expected = "reject" if x % p["multiple_of"] else "fail" if fails else "pass"
                self.assertEqual(step["verdict"], expected)
            if run["result"]["status"] == "fail":
                actual, = run["result"]["draws"]
                self.assertEqual(actual, x)
                self.assertEqual(expected, "fail")
                self.assertGreaterEqual(abs(actual), abs(nearest(p)))
                if case is finding["reduced"]:
                    self.assertEqual((nearest(p), actual), (2**63 + 13, 2**63 + 83))
                else:
                    failures += 1
                    gaps += abs(actual) > abs(nearest(p))
        self.assertEqual(run["result"]["status"], "fail")
        self.assertEqual((failures, gaps), (124, 24))
        self.assertEqual(gaps, batch["failures"])

    def test_wide_offset_minimum_and_signed_bytes(self):
        import oracle
        from mixed_campaign import payload
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, "wide-offset-failure", 91, True)),
              seed=91, database=None, test_cases=64)
        signs = set()
        for case in inputs:
            p = case["program"]
            r = oracle.record(p, case["seed"], case["budget"])
            if r["result"]["status"] != "fail":
                continue
            target = p.get("fail_through", p["fail_at"])
            self.assertEqual(r["result"]["draws"], [target])
            signs.add(target < 0)
            magnitude = ~target if target < 0 else target
            size = magnitude.bit_length() // 8 + 1
            self.assertEqual(payload(r["result"]["blob"]),
                             bytes([1,0,0,0,0,10]) + size.to_bytes(4,"little") +
                             target.to_bytes(size,"little",signed=True))
        self.assertEqual(signs, {True,False})

    def test_signed_cardinality(self):
        import json
        from pathlib import Path
        from differential import SALT_ORDER, oracle
        sizes, signs = set(), set()
        for name in ("signed-cardinality-before", "odin-wide-padding", "signed-cardinality-extra", "signed-wide"):
            report = json.loads((Path(__file__).parent / "reports" / (name + ".json")).read_text())
            for batch in report["batches"]:
                family = batch["family"]
                salt = (report["seed"] + SALT_ORDER.index(family) * 0x9e3779b97f4a7c15) % 2**64
                inputs = []
                h.run(lambda tc: inputs.append(draw(tc, family, salt, vary_budget=True)),
                      seed=salt, test_cases=report["cases"], phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                self.assertEqual(batch["inputs"], inputs)
                probes = [f["reduced"] for f in batch["findings"]]
                if family == "signed-cardinality" and name != "signed-cardinality-before":
                    probes.extend(inputs)
                for case in probes:
                    p = case["program"]
                    lo, hi = p["lo"], p["hi"]
                    if family == "signed-cardinality":
                        self.assertTrue(lo < 2**127 <= hi or lo < -(2**127) <= hi)
                        sizes.add(hi - lo + 1)
                        signs.add(hi < 0)
                    for event in oracle.record(p, case["seed"], case["budget"])["trace"]:
                        value, = event["draws"]
                        node, = event["choice_nodes"]
                        self.assertTrue(lo <= value <= hi)
                        self.assertEqual(node["value"], ref.encode(value))
                        self.assertEqual(node["constraints"]["min_value"], ref.encode(lo))
                        self.assertEqual(node["constraints"]["max_value"], ref.encode(hi))
        self.assertEqual(signs, {False, True})
        for bits in (8, 64, 127, 128, 129):
            self.assertTrue({2**bits + delta for delta in (-1, 0, 1)} <= sizes)

    def test_wide_signed_seam(self):
        import oracle
        import reference
        from mixed_campaign import payload
        signs = set()
        for family in ("integer-i128-seam", "i128-failure"):
            inputs = []
            h.run(lambda tc: inputs.append(draw(tc, family, 33, True)),
                  seed=41, database=None, test_cases=48)
            for c in inputs:
                p = c["program"]
                r = oracle.record(p, c["seed"], c["budget"])
                for e in r["trace"]:
                    if e["choice_nodes"]:
                        x, = e["draws"]
                        self.assertTrue(p["lo"] <= x <= p["hi"])
                        self.assertEqual(e["choice_nodes"][0]["value"], reference.encode(x))
                if r["result"]["status"] == "fail":
                    x, = r["result"]["draws"]
                    signs.add(x < 0)
                    self.assertTrue(p["fail_at"] <= x <= p.get("fail_through", p["hi"]))
                    self.assertFalse(-(1 << 127) <= x < (1 << 127))
                    self.assertEqual(payload(r["result"]["blob"]),
                                     bytes([1,0,0,0,0,10,17,0,0,0]) +
                                     x.to_bytes(17, "little", signed=True))
        self.assertEqual(signs, {True, False})

    def test_replay_requires_event_and_tape(self):
        import base64
        import oracle
        from recheck import replay_difference, tape_payload
        p = dict(kind="integer", lo=2**127-1, hi=2**127, fail_at=2**127)
        r = oracle.record(p, 0, 1)
        raw = bytes([0]) + tape_payload(r["result"]["blob"])
        response = dict(event=r["trace"][-1], blob=base64.b64encode(raw).decode())
        self.assertIsNone(replay_difference(r, response))
        self.assertEqual(replay_difference(r, response, exact_blob=True), dict(
            category="replay:envelope", rust=r["result"]["blob"], candidate=response["blob"]))
        canonical = dict(response, blob=r["result"]["blob"])
        self.assertIsNone(replay_difference(r, canonical, exact_blob=True))
        for change, category in [
            (dict(error="unsupported"), "error"),
            (dict(event=dict(response["event"], verdict="pass")), "event"),
            (dict(blob="AQAAAA=="), "invalid-blob"),
            (dict(blob=base64.b64encode(raw[:-1]).decode()), "tape"),
        ]:
            self.assertEqual(replay_difference(r, response | change)["category"], "replay:" + category)

    def test_list_probe_boundary(self):
        import oracle
        for maximum in (9, 10):
            p = dict(kind="list", minimum=1, maximum=maximum, lo=0, hi=1, fail_at=1)
            trace = oracle.record(p, 12133076547877604449, 1)["trace"]
            probe = trace[19]
            self.assertEqual(len(probe["choice_nodes"]), len(trace[18]["choice_nodes"])+16)
            self.assertEqual(probe["choice_nodes"][-1]["was_forced"], maximum == 9)
            self.assertEqual(probe["choice_nodes"][-1]["value"], maximum == 10)
            self.assertEqual(probe["verdict"], "fail" if maximum == 9 else "interrupted")
            self.assertEqual(probe["draws"], [[1]*9] if maximum == 9 else [])
            self.assertEqual(trace[20]["draws"], [[1, 0]])

    def test_recheck_keeps_reduced_and_generated_inputs(self):
        report = dict(batches=[
            dict(family="sum", inputs=[1, 2], findings=[dict(reduced=3)]),
            dict(family="integer", inputs=[4], findings=[]),
        ])
        self.assertEqual(list(cases(report, ["sum"])),
                         [("reduced", 3), ("generated", 1), ("generated", 2)])
        self.assertEqual(list(cases(report, None))[-1], ("generated", 4))

    def test_fixed_pair_confirmation_and_reduction(self):
        import oracle
        p = dict(kind="list", minimum=2, maximum=2, lo=0, hi=1, fail_at=1)
        run = oracle.record(p, 4662251092761699030, 1)
        self.assertEqual(run["trace"][0]["draws"], [[1, 0]])
        for e in run["trace"][1:6]:
            self.assertEqual(e, dict(draws=[[1, 0]], verdict="fail",
                                     phase="unreported", choice_nodes=None))
        first = run["trace"][6]
        self.assertEqual(first["draws"], [[0, 0]])
        self.assertEqual([n["type"] for n in first["choice_nodes"]], ["integer"] * 2)
        self.assertEqual(run["result"]["draws"], [[0, 1]])
        # Force both coordinates to stay nonzero. The smallest first element
        # is the threshold minus the capacity of the second.
        for hi in (3, 9, 31, 127, 256):
            target = hi + hi // 2
            r = oracle.record(dict(p, hi=hi, fail_at=target), 1, 256)
            self.assertEqual(r["result"]["draws"], [[target - hi, hi]])
            self.assertEqual(len(r["trace"][-1]["choice_nodes"]), 2)

    def test_fixed_vector_copy_round(self):
        import oracle
        p = dict(kind="list", minimum=4, maximum=4, lo=0, hi=2)
        trace = oracle.record(p, 13, 18)["trace"]
        rows = [e["draws"][0] for e in trace]
        self.assertEqual(rows[9], [1, 0, 0, 1])
        # Each novel mutation starts from the same source. Skipped attempts
        # consume root words before random generation resumes.
        for xs in rows[10:13]:
            self.assertEqual(sum(x != y for x, y in zip(xs, rows[9])), 1)
            self.assertTrue(set(xs) <= set(rows[9]))
            self.assertNotIn(xs, rows[:10])
        self.assertEqual(rows[13], [0, 0, 1, 2])
        for event in trace:
            self.assertEqual([node["value"] for node in event["choice_nodes"]],
                             event["draws"][0])

    def test_tagged_integer_confirmations(self):
        import oracle
        pivot = -(1 << 59)
        program = dict(kind="integer", lo=pivot-1, hi=pivot+2, fail_at=pivot,
                       fail_through=pivot+1, even_only=False)
        run = oracle.record(program, 7337355583677352384, 1)
        self.assertEqual([e["draws"][0]-pivot for e in run["trace"]],
                         [1]*6 + [2, 0, -1, 1])
        self.assertEqual(run["result"]["blob"], "AAEAAAAACggAAAABAAAAAAAA+A==")
        # The probe at the pivot also fails. It is farther from zero.
        self.assertEqual(run["trace"][7]["verdict"], "fail")
        self.assertFalse(run["trace"][7]["accepted"])

    def test_coarse_integer_probe(self):
        import oracle
        for lo, hi, seed, start, accepted in [
            (0, 2, 1, 1, False), (0, 12, 0, 10, False),
            (0, 12, 4, 11, True), (1, 3, 1, 2, True),
        ]:
            passes = []
            def observe(o):
                if isinstance(o, h.TestCaseObservation) and o.metadata.shrink:
                    passes.append(o.metadata.shrink["pass"])
            with h.observe(observe):
                r = oracle.record(dict(kind="integer", lo=lo, hi=hi, fail_at=lo), seed, 1)
            self.assertEqual(r["trace"][0]["draws"], [start])
            e = r["trace"][6]
            self.assertEqual((e["draws"], e["verdict"], e["accepted"]), ([lo], "fail", accepted))
            self.assertEqual(passes[0], "try_trivial_spans" if accepted else "reduce_each_alternative")
            self.assertEqual(r["result"]["draws"], [lo])

    def test_reflected_individual_pass(self):
        import oracle
        p = dict(kind="integer", lo=-170, hi=-1, multiple_of=5,
                 fail_at=-170, fail_through=-26, suppress_filter=True)
        phases = []
        def observe(o):
            if isinstance(o, h.TestCaseObservation) and o.metadata.shrink:
                phases.append(o.metadata.shrink["pass"])
        with h.observe(observe):
            r = oracle.record(p, 52, 1)
        self.assertEqual(r["trace"][0]["draws"], [-170])
        self.assertEqual([e["draws"][0] for e in r["trace"][41:44]], [-35, -34, -3])
        self.assertEqual(phases[35:38], ["mutate_and_shrink", "minimize_individual_choices",
                                         "binary_search_integer_towards_zero"])
        self.assertEqual(r["result"]["draws"], [-30])

    def test_affine_copies(self):
        import oracle
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, "affine-copies", 33, True)),
              seed=39, database=None, test_cases=64)
        arities = set()
        for c in inputs:
            p = c["program"]
            arities.add(len(p["parts"]))
            r = oracle.record(p, c["seed"], c["budget"])
            self.assertEqual(len(r["trace"]), c["budget"])
            for event in r["trace"]:
                nodes = event["choice_nodes"]
                self.assertEqual(len(nodes), len(p["parts"]))
                expected = []
                for node, part in zip(nodes, p["parts"]):
                    x = node["value"]
                    self.assertTrue(part["lo"] <= x <= part["hi"])
                    expected.append(x * part["scale"] + part["offset"])
                self.assertEqual(list(event["draws"][0]), expected)
        self.assertEqual(arities, {2, 3, 4, 5})
        p = dict(kind="tuple", parts=[dict(kind="affine", lo=-9, hi=9, scale=a, offset=b)
                                      for a, b in [(4, 2), (3, 7)]])
        event = oracle.record(p, 6672676797920625857, 11)["trace"][10]
        self.assertEqual([n["value"] for n in event["choice_nodes"]], [-6, -6])
        self.assertEqual(list(event["draws"][0]), [-22, -11])

    def test_signed_wide_tail(self):
        import oracle
        import reference
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, "signed-wide-tail", 33, True)),
              seed=37, database=None, test_cases=96)
        ends = set()
        for c in inputs:
            p = c["program"]
            lo, hi = p["lo"], p["hi"]
            ends.add(lo if lo < 0 else hi)
            r = oracle.record(p, c["seed"], c["budget"])
            self.assertEqual(len(r["trace"]), c["budget"])
            for e in r["trace"]:
                x, = e["draws"]
                self.assertTrue(lo <= x <= hi)
                node, = e["choice_nodes"]
                self.assertEqual(node["value"], reference.encode(x))
                self.assertEqual(reference.encode(x), ["integer", str(x)])
        self.assertTrue({-(1 << 127), (1 << 127)-1}.issubset(ends))

    def test_bounded_integral(self):
        import oracle
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, "bounded-integral", 33, True)),
              seed=36, database=None, test_cases=64)
        endpoints = set()
        for c in inputs:
            p = c["program"]
            lo, hi = p["lo"], p["hi"]
            self.assertTrue(lo <= p["fail_at"] <= p["fail_through"] <= hi)
            self.assertLessEqual(p["fail_through"] - p["fail_at"], 3)
            endpoints.add(lo if p["fail_at"] == lo and lo <= 0 else hi)
            r = oracle.record(p, c["seed"], c["budget"])
            for e in r["trace"]:
                x, = e["draws"]
                self.assertTrue(lo <= x <= hi)
                self.assertEqual(e["verdict"] == "fail", p["fail_at"] <= x <= p["fail_through"])
        self.assertTrue({0, -128, 255, 32767}.issubset(endpoints))

    def test_signed_byte_windows(self):
        import base64
        import oracle
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, "integer-byte-window", 37, True)),
              seed=37, database=None, test_cases=96)
        sides = set()
        for case in inputs:
            p = case["program"]
            trace = oracle.record(p, case["seed"], case["budget"])["trace"]
            for event in trace:
                x, = event["draws"]
                self.assertTrue(p["lo"] <= x <= p["hi"])
                fails = p["fail_at"] <= x <= p["fail_through"]
                self.assertEqual(event["verdict"], "fail" if fails else "pass")
                if fails:
                    sides.add(x < 0)
        self.assertEqual(sides, {False, True})
        # Isolate serialization from the sampler and the shrink schedule.
        for n in range(1, 8):
            edge = 1 << (8*n - 1)
            for value, width in [(edge-1, n), (edge, n+1), (-edge, n), (-edge-1, n+1)]:
                p = dict(kind="integer", lo=value, hi=value, fail_at=value)
                blob = oracle.record(p, 1, 2)["result"]["blob"]
                raw = base64.b64decode(blob)
                self.assertEqual(raw, bytes([0, 1, 0, 0, 0, 0, 10, width, 0, 0, 0])
                                 + value.to_bytes(width, "little", signed=True))

    def test_int32_windows(self):
        self.assert_integer_windows("int32-window", 31)
        self.assert_integer_windows("integer-tag-window", 59)

    def assert_integer_windows(self, family, exponent):
        import oracle
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, family, 17, True)),
              seed=17, database=None, test_cases=48)
        pivots = set()
        failed = set()
        for case in inputs:
            p = case["program"]
            pivot = 2**exponent if p["hi"] > 0 else -2**exponent
            pivots.add(pivot)
            self.assertLess(p["lo"], p["fail_at"])
            self.assertLessEqual(p["fail_at"], pivot)
            self.assertLessEqual(pivot, p["fail_through"])
            self.assertLess(p["fail_through"], p["hi"])
            run = oracle.record(p, case["seed"], case["budget"])
            for event in run["trace"]:
                x, = event["draws"]
                self.assertTrue(p["lo"] <= x <= p["hi"])
                verdict = ("reject" if p["even_only"] and x % 2 else
                           "fail" if p["fail_at"] <= x <= p["fail_through"] else "pass")
                self.assertEqual(event["verdict"], verdict)
                if verdict == "fail":
                    failed.add(pivot)
        self.assertEqual(pivots, {-2**exponent, 2**exponent})
        self.assertEqual(failed, pivots)

    def test_int63_boundaries(self):
        programs = []
        h.run(lambda tc: programs.append(draw(tc, "integer-int63", 3)["program"]),
              seed=3, database=None, test_cases=64)
        pivots = set()
        for program in programs:
            lo, hi = program["lo"], program["hi"]
            pivot = -2**62 if hi < 0 else 2**62
            self.assertLess(lo, pivot)
            self.assertGreaterEqual(hi, pivot)
            pivots.add(pivot)
        self.assertEqual(pivots, {-2**62, 2**62})

    def test_shifted_divisibility_mutation(self):
        import oracle
        p = dict(kind="integer", lo=32762, hi=32793, multiple_of=3,
                 fail_at=32764, fail_through=32769, suppress_filter=True)
        run = oracle.record(p, 9573317098187249366, 8)
        self.assertEqual(run["result"]["draws"], [32766])
        self.assertEqual(run["trace"][40]["draws"], [32769])
        accepted = [(i, e["draws"]) for i, e in enumerate(run["trace"]) if e.get("accepted")]
        self.assertEqual(accepted, [(51, [32766])])
        # The two remaining positive offsets use the original anchor.
        self.assertEqual([e["draws"][0] for e in run["trace"][52:]], [32773, 32774, 32766])

    def test_two_scalar_bisections(self):
        import oracle
        lo = 36028797018963751
        p = dict(kind="integer", lo=lo, hi=lo+257, multiple_of=11,
                 fail_at=lo+1, fail_through=lo+208, suppress_filter=True)
        attempts = []

        def record(obs):
            if isinstance(obs, h.TestCaseObservation) and obs.metadata.shrink:
                node, = obs.metadata.choice_nodes
                attempts.append((obs.metadata.shrink["pass"], node["value"]-lo))

        with h.observe(record):
            oracle.record(p, 9573317098187249198, 10)
        self.assertIn(("bind_deletion", 97), attempts)
        self.assertEqual(attempts[-5], ("minimize_individual_choices", 6))
        self.assertEqual(attempts[-4:], [("mutate_and_shrink", d) for d in (11, 12, 5, 14)])

    def test_forced_list_replacement(self):
        import oracle
        p = dict(kind="list", minimum=2, maximum=4, lo=0, hi=9, fail_at=8)
        run = oracle.record(p, 92948307410, 33)
        self.assertEqual(run["result"]["draws"], [[0, 8]])
        self.assertEqual([e["draws"][0] for e in run["trace"][52:55]],
                         [[2, 0], [0, 3, 4], [2, 0, 4]])
        for e in run["trace"]:
            if e["draws"]:
                self.assertGreaterEqual(len(e["draws"][0]), 2)
            for i, flag in enumerate((e["choice_nodes"] or [])[::2]):
                self.assertEqual(flag["was_forced"], i < 2 or i == 4)

    def test_multi_element_minima(self):
        import oracle
        for seed, budget, hi, n, threshold in [
                (4840416558516898675, 1, 7, 2, 8),
                (16876471439365264537, 1, 127, 2, 128),
                (0, 64, 3, 4, 10)]:
            p = dict(kind="list", lo=0, hi=hi, minimum=0, maximum=n, fail_at=threshold)
            xs, = oracle.record(p, seed, budget)["result"]["draws"]
            self.assertEqual(sum(xs), threshold)
            self.assertEqual(xs, [threshold-(n-1)*hi] + [hi]*(n-1))

    def test_saturated_mutations(self):
        import oracle
        p = dict(kind="list", minimum=2, maximum=5, lo=0, hi=0)
        trace = oracle.record(p, 7, 12)["trace"]
        self.assertEqual([len(e["draws"][0]) for e in trace[-3:]], [4, 4, 3])
        for event in trace:
            xs, = event["draws"]
            flags = event["choice_nodes"][::2]
            self.assertEqual([node["value"] for node in flags], [True]*len(xs)+[False])
            self.assertEqual([node["was_forced"] for node in flags],
                             [i < 2 or i == 5 for i in range(len(xs)+1)])

    def test_span_deletion(self):
        import oracle
        programs = []
        h.run(lambda tc: programs.append(draw(tc, "sum-span", 19)["program"]),
              seed=19, database=None, test_cases=32)
        for p in programs:
            result = oracle.record(p, 19, 32)["result"]
            self.assertEqual(result["draws"], [[p["fail_at"]]])
        p = dict(kind="list", lo=0, hi=1, minimum=0, maximum=3, fail_at=1)
        trace = oracle.record(p, 0, 1)["trace"]
        self.assertEqual([e["draws"] for e in trace[8:11]], [[[1, 0]], [[1]], [[]]])

    def test_variable_sum_window(self):
        import oracle
        p = dict(kind="list", minimum=1, maximum=2, lo=0, hi=5, fail_at=6, fail_through=8)
        run = oracle.record(p, 8259400368433740188, 10)
        events = {sum(e['draws'][0]): e for e in run['trace'] if e['draws']}
        self.assertEqual([events[n]['verdict'] for n in range(5, 10)],
                         ['pass', 'fail', 'fail', 'fail', 'pass'])
        self.assertEqual(run['result']['draws'], [[1, 5]])
        for total, wrong in [(6, 'pass'), (9, 'fail')]:
            event = events[total]
            original = event['verdict']
            event['verdict'] = wrong
            with self.assertRaisesRegex(ValueError, 'list sum verdict'):
                oracle.validate_sum_history(p, run)
            event['verdict'] = original
        interrupted = next(e for e in run['trace'] if e['verdict'] == 'interrupted')
        interrupted['accepted'] = True
        with self.assertRaisesRegex(ValueError, 'invalid interrupted candidate'):
            oracle.validate_sum_history(p, run)

    def test_fixed_pair_window_endpoints(self):
        import oracle
        p = dict(kind="list", minimum=2, maximum=2, lo=0, hi=5, fail_at=3, fail_through=5)
        run = oracle.record(p, 15305450054214989925, 11)
        seen = set()
        for event in run['trace']:
            if event['draws']:
                total = sum(event['draws'][0])
                self.assertEqual(event['verdict'], 'fail' if 3 <= total <= 5 else 'pass')
                seen.add(total)
        self.assertTrue({2, 3, 5, 6} <= seen)
        self.assertEqual(run['result']['draws'], [[0, 3]])
        from recheck import above_window
        control = above_window(dict(program=p, seed=15305450054214989925), run['result'])
        self.assertEqual(control['program'], dict(p, fail_at=0, fail_through=2))
        self.assertEqual(control['blob'], run['result']['blob'])

    def test_wide_pair_bounds(self):
        programs = []
        h.run(lambda tc: programs.append(draw(tc, "fixed-pair-wide", 7)["program"]),
              seed=7, database=None, test_cases=64)
        for p in programs:
            self.assertEqual((p["minimum"], p["maximum"], p["lo"]), (2, 2, 0))
            self.assertLessEqual(1, p["fail_at"])
            self.assertLessEqual(p["fail_at"], 2*p["hi"])
            self.assertLess(2*p["hi"], 2**62)
        self.assertTrue(any(int(float(p["hi"])) != p["hi"] for p in programs))

    def test_tuple_copy_boundary(self):
        import oracle
        # F129. A constant transform hides a divergent choice stream.
        plain = dict(kind="integer", lo=0, hi=1)
        mapped = dict(plain, kind="affine", scale=0, offset=0)
        def trace(part, budget):
            return oracle.record(dict(kind="tuple", parts=[part]*3), 0, budget)["trace"]
        raw = trace(plain, 11)
        self.assertEqual(raw[:10], trace(plain, 10))
        self.assertEqual(raw[10]["draws"], [(1, 1, 1)])
        hidden = trace(mapped, 11)
        self.assertEqual(hidden[10]["draws"], [(0, 0, 0)])
        self.assertEqual([e["choice_nodes"] for e in raw],
                         [e["choice_nodes"] for e in hidden])

    def test_type_and_missing_field(self):
        self.assertIsNotNone(difference(True, 1))
        self.assertIsNotNone(difference(1, 1.0))
        self.assertIsNotNone(difference(0.0, -0.0))
        self.assertIsNotNone(difference({"accepted": False}, {}))

    def test_first_difference(self):
        event = dict(phase="shrink", draws=[3], choice_nodes=[dict(value=3)])
        wrong = dict(event, choice_nodes=[dict(value=4)])
        expected = dict(trace=[event, event], result={"status": "fail"})
        actual = dict(trace=[event, wrong], result={"status": "pass"})
        diff = compare(expected, actual)
        self.assertEqual((diff["call"], diff["field"]), (1, ".choice_nodes[0].value"))
        actual["trace"].pop()
        self.assertEqual(compare(expected, actual)["category"], "length")
        actual["trace"].append(event)
        self.assertEqual(compare(expected, actual)["category"], "result.status")

    def test_length_preserves_health_check(self):
        full = dict(trace=[{}], result=dict(status="unsatisfiable"))
        short = dict(trace=[], result=dict(status="health_check", check="filter_too_much"))
        self.assertEqual(compare(full, short)["category"], "length:candidate:filter_too_much")
        self.assertEqual(compare(short, full)["category"], "length:rust:filter_too_much")

    def test_reproducible_generation(self):
        def generate():
            cases = []
            h.run(lambda tc: cases.append(draw(tc, "list", 11)), seed=11,
                  phases=[h.Phase.generate], test_cases=20, database=None)
            return cases

        first = generate()
        self.assertEqual(first, generate())
        self.assertGreater(len({x["seed"] for x in first}), 1)
        self.assertGreater(len({x["program"]["maximum"] for x in first}), 1)
