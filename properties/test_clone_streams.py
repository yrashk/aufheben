import json
from pathlib import Path
import unittest

import oracle
import reference as ref
from clone_replay import edits, stream_cases
from differential import draw, h


class CloneStreams(unittest.TestCase):
    def test_idle_chain_isolates_earlier_sibling(self):
        cases = []
        h.run(lambda tc: cases.append(draw(tc, "clone-idle-chain", 37191, budget=1)),
              seed=37191, database=None, test_cases=48)
        changed = False
        for case in cases:
            p, seed = case["program"], case["seed"]
            steps = p["steps"]
            owner = steps[-4][1]
            leaf = steps[-1][1]
            plain = dict(p, steps=steps[:-4] + steps[-3:])
            event = oracle.record(p, seed, 1)["trace"][0]
            other = oracle.record(plain, seed, 1)["trace"][0]
            self.assertEqual(event["draws"][::2], other["draws"][::2])
            if owner != leaf:
                self.assertEqual(event["draws"], other["draws"])
            elif event["draws"] != other["draws"]:
                changed = True
            # Walk in creation order, including the empty branch. The leaf
            # can have a child of its own before either of its direct draws.
            streams = [iter(event["choice_nodes"])]
            for op, source, *_ in steps:
                node = next(streams[source])
                if op == "clone":
                    self.assertEqual(node["type"], "clone")
                    streams.append(iter(node["value"]))
            self.assertEqual(list(streams[-1]), [])
            self.assertTrue(all(list(stream) == [] for stream in streams))
        self.assertTrue(changed)

    def test_unsigned_clone_minimum_and_wire_type(self):
        path = Path(__file__).parent / "reports/go-clone-offset-before.json"
        batch = json.loads(path.read_text())["batches"][-1]
        case = batch["findings"][0]["reduced"]
        cases = [case]
        h.run(lambda tc: cases.append(draw(tc, "clone-unsigned-seam", 91312, True)),
              seed=91312, database=None, test_cases=32)
        widths = set()
        for case in cases:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            if run["result"]["status"] != "fail":
                continue
            x, = run["result"]["draws"]
            self.assertEqual(x, p["fail_at"])
            widths.add(x.bit_length())
            event = run["trace"][-1]
            nodes = event["choice_nodes"]
            for _ in p["steps"][:-1]:
                child, = nodes
                self.assertEqual(child["type"], "clone")
                nodes = child["value"]
            leaf, = nodes
            self.assertEqual(leaf["value"], ["integer", str(x)])
            changes = {label: steps for label, steps, _ in edits(p, event)}
            self.assertEqual(changes["wider"][-1][2:], [p["lo"], p["hi"] + 1])
            self.assertEqual(changes["excluded"][-1][2:], [p["lo"], x - 1])
        self.assertEqual(widths, {64, 65})

    def test_nested_offset_windows(self):
        from mixed_campaign import payload
        cases = []
        h.run(lambda tc: cases.append(draw(tc, "clone-offset-window", 2817, True)),
              seed=2817, database=None, test_cases=48)
        shapes = set()
        for case in cases:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            if run["result"]["status"] != "fail":
                continue
            depth = len(p["steps"]) - 1
            target = p["fail_at"] if p["lo"] > 0 else p["fail_through"]
            self.assertEqual(run["result"]["draws"], [target])
            shapes.add((depth, target > 0))
            width = target.bit_length() // 8 + 1
            expected = bytes([1,0,0,0,5]) * depth + bytes([1,0,0,0,0,10])
            expected += width.to_bytes(4, "little") + target.to_bytes(width, "little", signed=True)
            self.assertEqual(payload(run["result"]["blob"]), expected)
            deleted = set()
            for event in run["trace"]:
                if event["verdict"] == "interrupted":
                    nodes = event["choice_nodes"]
                    level = 0
                    while nodes:
                        node, = nodes
                        self.assertEqual(node["type"], "clone")
                        nodes = node["value"]
                        level += 1
                    deleted.add(level)
                    self.assertFalse(event["accepted"])
                elif event.get("accepted"):
                    x, = event["draws"]
                    self.assertTrue(p["fail_at"] <= x <= p["fail_through"])
            self.assertEqual(deleted, set(range(1, depth + 1)))
        self.assertEqual(shapes, {(d, sign) for d in (1,2,3) for sign in (True,False)})

    def test_changed_clone_predicate_encodes_only_worker_input(self):
        from recheck import changed_predicate
        n = 2**256
        p = dict(kind="streams", lo=0, hi=1, fail_at=0,
                 steps=[["clone", 0], ["int", 1, n, n], ["int", 0, 2, 2]])
        result = oracle.record(p, 1, 1)["result"]
        edited = changed_predicate(dict(program=p, seed=1), result)["program"]
        self.assertEqual(edited["steps"][1][2], ref.encode(n))
        self.assertEqual(edited["fail_at"], ref.encode(n+1))
        self.assertEqual(p["steps"][1][2], n)

    def test_interleaved_clone_tape_and_draw_order(self):
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, "clone-interleaved", 883, True)),
              seed=883, database=None, test_cases=40)
        shapes = set()
        for case in inputs:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            shapes.add((p["steps"][3][1], len(p["steps"])))
            for event in run["trace"]:
                draws = event["draws"]
                self.assertEqual(event["verdict"], "fail" if sum(draws) >= p["fail_at"] else "pass")
                if event["phase"] == "unreported":
                    self.assertIsNone(event["choice_nodes"])
                    continue
                streams = [iter(event["choice_nodes"])]
                values = []
                for op, source, *bounds in p["steps"]:
                    node = next(streams[source])
                    if op == "clone":
                        self.assertEqual(node["type"], "clone")
                        streams.append(iter(node["value"]))
                        continue
                    value = node["value"]
                    if op == "boolean":
                        self.assertIs(type(value), bool)
                    else:
                        lo, hi = bounds or (p["lo"], p["hi"])
                        self.assertIs(type(value), int)
                        self.assertTrue(lo <= value <= hi)
                    values.append(value)
                self.assertEqual(values, draws)
                self.assertTrue(all(not list(stream) for stream in streams))
        self.assertEqual(shapes, {(1,11), (2,11), (1,12), (2,12)})

    def test_replay_selects_streams_independent_of_family_name(self):
        original = dict(program=dict(kind="streams"), seed=1)
        reduced = dict(program=dict(kind="streams"), seed=0)
        batch = dict(family="future-family", findings=[dict(reduced=reduced)],
                     inputs=[original, dict(program=dict(kind="integer"))])
        self.assertEqual(list(stream_cases(dict(batches=[batch]))), [reduced, original])

    def test_singleton_sibling_deletion_both_orders(self):
        for order in ((1, 2), (2, 1)):
            steps = [["clone", 0], ["clone", 0]] + [["int", i, 0, i-1] for i in order]
            p = dict(kind="streams", steps=steps, lo=0, hi=1, shrink=True,
                     fail_at=0, fail_through=1)
            trace = oracle.record(p, 3, 1)["trace"]
            self.assertEqual(len(trace), 78)
            self.assertEqual(trace[0]["draws"], [i-1 for i in order])
            event = trace[6]
            self.assertEqual((event["draws"], event["verdict"]), ([], "interrupted"))
            spans = [len(n["constraints"]["spans"]) for n in event["choice_nodes"]]
            self.assertEqual(spans, [2, 0] if order[0] == 1 else [0, 2])

    def test_threaded_original_matches_serial_schedule(self):
        report = Path(__file__).resolve().parents[1] / "baselines/reports/python-clones.json"
        p = dict(kind="streams", lo=0, hi=10, fail_at=0,
                 steps=[["clone", 0], ["clone", 0], ["int", 0], ["int", 1], ["int", 2]])
        for case in json.loads(report.read_text())["runs"]:
            run = oracle.record(p, case["seed"], 1)
            self.assertEqual(len(run["trace"]), case["calls"])
            self.assertEqual(run["result"], dict(status="fail", blob=case["blob"], draws=case["values"]))

    def test_shrinking_is_a_separate_phase(self):
        p = dict(kind="streams", steps=[["clone", 0], ["int", 1]], lo=0, hi=100, fail_at=4)
        generation = oracle.record(p, 1, 20)
        full = ref.record(p, 1, budget=20)
        self.assertEqual(generation["result"]["draws"], [97])
        self.assertEqual(full["result"]["draws"], [4])
        self.assertEqual(len(full["trace"]), 59)
        self.assertEqual(full, oracle.record(dict(p, shrink=True), 1, 20) | {"program": p})
        self.assertEqual([e["draws"] for e in full["trace"] if e.get("accepted")],
                         [[33], [16], [8], [4]])
        self.assertEqual(sum(e["verdict"] == "interrupted" for e in full["trace"]), 38)

    def test_child_freeze(self):
        def report(suffix):
            path = Path(__file__).parent / 'reports' / ('python-child-freeze'+suffix+'.json')
            return json.loads(path.read_text())

        before = report('-before')
        repaired = report('')
        self.assertEqual(repaired, report('-direct'))
        self.assertEqual([b['inputs'] for b in before['batches']],
                         [b['inputs'] for b in repaired['batches']])
        failed = before['batches'][-1]
        self.assertEqual(failed['failures'], 20)
        witness, = failed['findings']
        self.assertEqual(witness['difference']['field'], '.choice_nodes[0].constraints.spans[0][2]')
        self.assertEqual(witness['reduced'], failed['inputs'][0])

        for batch, seed in [(repaired, 1600321), (report('-fresh'), 1600409)]:
            self.assertEqual(batch['seed'], seed)
            self.assertEqual([(b['family'], b['failures'], len(b['inputs'])) for b in batch['batches']],
                             [(name, 0, 24) for name in ('threshold','exhausted','clone-failures','clone-shrink')])
            reached = set()
            hits = visits = 0
            for case in batch['batches'][-1]['inputs']:
                p = case['program']
                depth = len(p['steps']) - 1
                run = oracle.record(p, case['seed'], case['budget'])
                prior = visits
                for event in run['trace']:
                    nodes = event['choice_nodes']
                    for _ in range(depth):
                        if not nodes:
                            break
                        child, = nodes
                        nodes = child['value']
                        spans = child['constraints']['spans']
                    else:
                        if not nodes:
                            reached.add(depth)
                            visits += 1
                            self.assertEqual((event['phase'],event['verdict'],event['accepted']),
                                             ('shrink','interrupted',False))
                            self.assertEqual([span[1:] for span in spans], [[0,0,False]]*2)
                hits += visits > prior
            self.assertEqual(reached, {1,2,3,4})
            if seed == 1600321:
                self.assertEqual((hits, visits), (20, 1264))

    def test_nested_deletions(self):
        p = dict(kind="streams", steps=[["clone", 0], ["clone", 1], ["int", 2]],
                 lo=0, hi=100, fail_at=4, shrink=True)
        full = oracle.record(p, 1, 20)
        self.assertEqual(full["result"]["draws"], [4])
        self.assertEqual(len(full["trace"]), 118)
        interrupted = [e for e in full["trace"] if e["verdict"] == "interrupted"]
        self.assertEqual(len(interrupted), 96)
        depths = set()
        for event in interrupted:
            self.assertFalse(event["accepted"])
            self.assertEqual(event["draws"], [])
            outer, = event["choice_nodes"]
            self.assertEqual(outer["constraints"]["spans"], [])
            depths.add(1 + len(outer["value"]))
            if outer["value"]:
                inner, = outer["value"]
                self.assertEqual(inner["value"], [])
                self.assertEqual([s[1:] for s in inner["constraints"]["spans"]],
                                 [[0, 0, False]] * 2)
        self.assertEqual(depths, {1, 2})

    def test_sibling_seam_order(self):
        cases = []
        h.run(lambda tc: cases.append(draw(tc, "clone-sibling-seams", 7617, True)),
              seed=7617, database=None, test_cases=40)
        edges = set()
        for case in cases:
            p = case["program"]
            steps = p["steps"]
            swapped = dict(p, steps=steps[:2] + steps[2:][::-1])
            a, b = (oracle.record(program, case["seed"], case["budget"])
                    for program in (p, swapped))
            for left, right in zip(a["trace"], b["trace"], strict=True):
                self.assertEqual(left["verdict"], right["verdict"])
                self.assertEqual(left.get("accepted"), right.get("accepted"))
                if left["verdict"] != "interrupted":
                    self.assertEqual(left["choice_nodes"], right["choice_nodes"])
                    self.assertEqual(left["draws"], right["draws"][::-1])
            if a["result"]["status"] != "fail":
                continue
            self.assertEqual(a["result"]["blob"], b["result"]["blob"])
            total = sum(a["result"]["draws"])
            self.assertTrue(p["fail_at"] <= total <= p["fail_through"])
            for _, _, lo, hi in steps[2:]:
                edges.update(edge for edge in (2**63, 2**64, -2**63, -2**64)
                             if lo < edge < hi)
        self.assertEqual(edges, {2**63, 2**64, -2**63, -2**64})

    def test_opposite_sibling_offsets(self):
        cases = []
        h.run(lambda tc: cases.append(draw(tc, "clone-sibling-offsets", 612, True)),
              seed=612, database=None, test_cases=48)
        orders = set()
        for case in cases:
            p = case["program"]
            steps = p["steps"]
            run = oracle.record(p, case["seed"], case["budget"])
            if run["result"]["status"] != "fail":
                continue
            orders.add((steps[2][1], steps[2][2] > 0))
            result = run["result"]
            nearest = max(p["fail_at"], min(p["fail_through"], 0))
            self.assertEqual(sum(result["draws"]), nearest)
            for x, (_, _, lo, hi) in zip(result["draws"], steps[2:], strict=True):
                self.assertTrue(lo <= x <= hi)
            # Reorder whole draws, keeping each explicit range on its child.
            swapped = dict(p, steps=steps[:2] + steps[2:][::-1])
            other = oracle.record(swapped, case["seed"], case["budget"])
            self.assertEqual(result["blob"], other["result"]["blob"])
            self.assertEqual(result["draws"], other["result"]["draws"][::-1])
            self.assertEqual(run["trace"][-1]["choice_nodes"], other["trace"][-1]["choice_nodes"])
        self.assertEqual(orders, {(i, positive) for i in (1,2) for positive in (False,True)})

    def test_sibling_creation_order(self):
        def run(order):
            steps = [["clone", 0], ["clone", 0]] + [["int", i] for i in order]
            p = dict(kind="streams", steps=steps, lo=0, hi=100, fail_at=4, shrink=True)
            return oracle.record(p, 1, 1)

        left, right = run([1, 2]), run([2, 1])
        self.assertEqual(left["result"]["blob"], right["result"]["blob"])
        self.assertEqual(left["result"]["draws"], [0, 4])
        self.assertEqual(right["result"]["draws"], [4, 0])
        for run in (left, right):
            self.assertEqual(len(run["trace"]), 111)
            self.assertEqual(sum(e["verdict"] == "interrupted" for e in run["trace"]), 80)
        for a, b in zip(left["trace"], right["trace"]):
            self.assertEqual(a.get("accepted"), b.get("accepted"))
            if a["verdict"] != "interrupted":
                self.assertEqual(a["draws"], b["draws"][::-1])
                self.assertEqual(a["choice_nodes"], b["choice_nodes"])
        # A missing root clone interrupts creation before any child draw.
        self.assertEqual(len(left["trace"][6]["choice_nodes"]), 1)
        self.assertEqual(left["trace"][6]["choice_nodes"][0]["constraints"]["spans"], [])
        # Emptying the first child lets only the reverse schedule draw first.
        self.assertEqual(left["trace"][9]["draws"], [])
        self.assertEqual(right["trace"][9]["draws"], [14])

    def test_pair_transfer_minimum(self):
        cases = []
        h.run(lambda tc: cases.append(draw(tc, "clone-pair-transfer", 1861, True)),
              seed=1861, database=None, test_cases=40)
        depths = set()
        limits = set()
        for case in cases:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            if run["result"]["status"] != "fail":
                continue
            limit = p["steps"][-1][-1]
            depths.add(len(p["steps"]) - 2)
            limits.add(limit)
            self.assertEqual(run["result"]["draws"], [p["fail_at"]-limit, limit])
            for event in run["trace"]:
                if event.get("accepted"):
                    x, y = event["draws"]
                    self.assertTrue(0 <= x <= p["hi"] and 0 <= y <= limit)
                    self.assertGreaterEqual(x+y, p["fail_at"])
        self.assertEqual(depths, {1, 2, 3, 4})
        self.assertIn(0, limits)
        self.assertGreater(max(limits), 1)

    def test_nested_pair_limits_and_windows(self):
        cases = []
        h.run(lambda tc: cases.append(draw(tc, "clone-pair-limit-window", 443, True)),
              seed=443, database=None, test_cases=64)
        shapes = set()
        for case in cases:
            p = case["program"]
            a, b = p["hi"], p["steps"][-1][-1]
            run = oracle.record(p, case["seed"], case["budget"])
            if run["result"]["status"] != "fail":
                continue
            shapes.add((a > b, min(a,b) == 0))
            # Minimize the first draw, then the second, under x+y >= start.
            start = p["fail_at"]
            self.assertEqual(run["result"]["draws"], [max(0,start-b), min(start,b)])
            for event in run["trace"]:
                draws = event["draws"]
                for x, limit in zip(draws, (a,b)):
                    self.assertTrue(0 <= x <= limit)
                if event["verdict"] == "interrupted":
                    self.assertLess(len(draws), 2)
                    self.assertFalse(event["accepted"])
                else:
                    self.assertEqual(len(draws), 2)
                    fails = start <= sum(draws) <= p["fail_through"]
                    self.assertEqual(event["verdict"], "fail" if fails else "pass")
        self.assertEqual(shapes, {(x,y) for x in (True,False) for y in (True,False)})

    def test_pair_exhaustion_and_joint_lowering(self):
        steps = [["clone", 0], ["int", 1], ["int", 1]]
        p = dict(kind="streams", steps=steps, lo=0, hi=10, fail_at=4, shrink=True)
        trace = oracle.record(p, 1, 1)["trace"]
        self.assertEqual(len(trace), 70)
        self.assertEqual(trace[0]["draws"], [10, 6])
        self.assertEqual(trace[10]["draws"], [6])
        self.assertEqual(trace[10]["verdict"], "interrupted")
        child, = trace[10]["choice_nodes"]
        self.assertEqual([n["value"] for n in child["value"]], [6])
        self.assertEqual([s[1:] for s in child["constraints"]["spans"]],
                         [[0, 1, False]] * 2 + [[1, 1, False]] * 2)
        self.assertEqual([e["draws"] for e in trace if e.get("accepted")], [[0, 6], [0, 4]])
        trace = oracle.record(dict(p, hi=11, fail_at=11), 1787, 12)["trace"]
        self.assertEqual(len(trace), 82)
        self.assertEqual(trace[32]["draws"], [1, 8])
        self.assertFalse(trace[32]["accepted"])
        self.assertEqual(trace[33]["draws"], [0, 11])
        self.assertTrue(trace[33]["accepted"])

    def test_reduced_pair_probe(self):
        path = Path(__file__).parent / "reports/clone-pair-before.json"
        finding, = json.loads(path.read_text())["batches"][0]["findings"]
        case = finding["reduced"]
        run = oracle.record(case["program"], case["seed"], case["budget"])
        i = finding["difference"]["call"]
        self.assertEqual(run["trace"][i]["draws"], [1, 2])
        self.assertFalse(run["trace"][i]["accepted"])
        self.assertEqual(run["trace"][i+1]["draws"], [1, 4])
        self.assertTrue(run["trace"][i+1]["accepted"])
        self.assertEqual(run["result"]["draws"], [1, 4])

    def test_signed_pair_order(self):
        from signed_pairs import minimum, starts, thresholds
        cases = list(starts(-3, 3))
        self.assertEqual(len(cases), 49)
        p, pair, seed = next(case for case in cases if case[1] == (-3, -1))
        self.assertEqual(seed, 68)
        for predicate in thresholds(pair, -3, 3):
            spec = dict(p, shrink=True, **predicate)
            run = oracle.record(spec, seed, 1)
            self.assertEqual(run["result"]["draws"], minimum(spec))
        trace = oracle.record(dict(p, shrink=True, fail_at=-6, fail_through=-4), seed, 1)["trace"]
        self.assertEqual(len(trace), 78)
        self.assertEqual([e["draws"] for e in trace if e.get("accepted")], [[-1, -3]])
        self.assertEqual([e["draws"] for e in trace[24:28]],
                         [[1, -3], [-1, 3], [0, -2], [0, 2]])
        self.assertTrue(all(not e["accepted"] for e in trace[24:28]))

    def test_offset_pair_integer_tags(self):
        from signed_pairs import minimum
        for seed, sign in [(5, 1), (0, -1)]:
            mid = sign * 2**63
            p = dict(kind="streams", steps=[["clone", 0], ["int", 1], ["int", 1]],
                     lo=mid-1, hi=mid+1, shrink=True)
            if sign > 0:
                p.update(fail_at=2*mid)
            else:
                p.update(fail_at=2*mid-2, fail_through=2*mid)
            run = oracle.record(p, seed, 1)
            self.assertEqual(run["result"]["draws"], minimum(p))
            self.assertEqual(len(run["trace"]), 59)
            self.assertEqual([e["draws"] for e in run["trace"] if e.get("accepted")],
                             [[mid, mid], [mid-sign, mid+sign]])
            interrupted = run["trace"][12]
            self.assertEqual(interrupted["verdict"], "interrupted")
            self.assertEqual(interrupted["draws"], [mid])
            node, = interrupted["choice_nodes"][0]["value"]
            self.assertEqual(node["value"], ["integer", str(mid)])
            final = run["trace"][-1]["choice_nodes"][0]["value"]
            self.assertEqual([n["value"] for n in final],
                             [mid-sign, ["integer", str(mid+sign)]])

    def test_incompatible_moves(self):
        for a, b, seed, threshold, expected in [(10, 1, 11, 1, [0, 1]),
                                                (3, 10, 1, 7, [0, 7]),
                                                (10, 3, 1, 7, [4, 3])]:
            p = dict(kind="streams", steps=[["clone", 0], ["int", 1], ["int", 1, 0, b]],
                     lo=0, hi=a, shrink=True, fail_at=threshold)
            run = oracle.record(p, seed, 1)
            self.assertEqual(run["result"]["draws"], expected)
            trace = run["trace"]
            if seed == 11:
                self.assertEqual(trace[0]["draws"], [8, 0])
                self.assertEqual(trace[8]["draws"], [0, 1])
                self.assertTrue(trace[8]["accepted"])
            elif a == 3:
                self.assertEqual(trace[10]["verdict"], "interrupted")
                self.assertEqual(trace[10]["draws"], [1])
            else:
                self.assertEqual(trace[10], trace[11])
                self.assertEqual(trace[10]["draws"], [0, 1])
                self.assertFalse(trace[10]["accepted"])

    def test_singleton_first_limit(self):
        path = Path(__file__).parent / "reports/clone-limits-before.json"
        for finding in json.loads(path.read_text())["batches"][0]["findings"]:
            case = finding["reduced"]
            trace = oracle.record(case["program"], case["seed"], case["budget"])["trace"]
            probe = trace[finding["difference"]["call"]]
            self.assertEqual(probe["draws"], [0, 1])
            self.assertFalse(probe["accepted"])

    def test_sibling_prefix_prediction(self):
        p = dict(kind="streams", steps=[["clone", 0], ["clone", 0],
                                        ["int", 1, 0, 2], ["int", 2, 5, 9]],
                 lo=0, hi=1, shrink=True, fail_at=0)
        for seed, expected in [(2, [6, 7, 80, 81]), (7, [89, 90])]:
            run = oracle.record(p, seed, 1)
            self.assertEqual(run["result"]["draws"], [0, 5])
            self.assertEqual([i for i, e in enumerate(run["trace"])
                              if len(e["choice_nodes"] or []) == 1], expected)

    def test_parent_mutation(self):
        p = dict(kind="streams", lo=0, hi=1,
                 steps=[["clone", 0], ["int", 0], ["int", 0], ["int", 1]])
        trace = oracle.record(p, 1363375060803595729, 11)["trace"]
        self.assertEqual([e["draws"] for e in trace[-2:]], [[0, 0, 1], [1, 0, 0]])

    def test_nested_observations(self):
        cases = []
        for family in ("clone-streams", "clone-failures", "clone-cancellation"):
            h.run(lambda tc: cases.append(draw(tc, family, 127, True)),
                  seed=345732, database=None, test_cases=32)
        for case in cases:
            p = case["program"]
            run = oracle.record(p, case["seed"], case["budget"])
            for event in run["trace"]:
                if event["phase"] == "unreported":
                    self.assertIsNone(event["choice_nodes"])
                    continue
                streams = [iter(event["choice_nodes"])]
                draws = []
                for op, source, *bounds in p["steps"]:
                    node = next(streams[source])
                    self.assertEqual(node["type"], "integer" if op == "int" else op)
                    if op == "clone":
                        spans = node["constraints"]["spans"]
                        indices = [i for i, n in enumerate(node["value"]) if n["type"] != "clone"]
                        self.assertEqual([s[1:] for s in spans],
                                         [[i, i+1, False] for i in indices for _ in range(2)])
                        streams.append(iter(node["value"]))
                    else:
                        if bounds:
                            actual = [node["constraints"][k] for k in ("min_value", "max_value")]
                            self.assertEqual(ref.encode(bounds), actual)
                        draws.append(node["value"])
                self.assertTrue(all(not list(stream) for stream in streams))
                self.assertEqual(draws, ref.encode(event["draws"]))
                fail = "fail_at" in p and sum(event["draws"]) >= p["fail_at"]
                self.assertEqual(event["verdict"], "fail" if fail else "pass")
            if run["result"]["status"] == "fail":
                self.assertEqual([e["phase"] for e in run["trace"][-6:]],
                                 ["generate"] + ["unreported"]*4 + ["final"])
                for label, steps, draws in edits(p, run["trace"][-1]):
                    if label == "rescheduled":
                        self.assertEqual(sum(draws), sum(run["result"]["draws"]))

    def test_repeated_deletions_after_scalar_improvement(self):
        p = dict(kind="streams", steps=[["clone",0],["int",1]], lo=0, hi=1,
                 fail_at=0, shrink=True)
        for seed, length, partial in [(0,18,10), (1,46,38)]:
            run = oracle.record(p,seed,1)
            self.assertEqual(len(run["trace"]),length)
            self.assertEqual(sum(e["verdict"] == "interrupted" for e in run["trace"]),partial)
            self.assertEqual(run["result"]["draws"],[0])

    def test_child_tag_and_exhaustion(self):
        from contextlib import redirect_stderr
        from io import StringIO
        p = dict(kind="streams", steps=[["clone",0],["clone",1],["int",2]],
                 lo=0, hi=1, fail_at=0)
        run = oracle.record(p,1,1)
        invalid = {"integer-as-child", "child-as-integer", "missing-sibling"}
        for label, steps, draws in edits(p,run["trace"][-1]):
            if label in invalid:
                invalid.remove(label)
                self.assertIsNone(draws)
                with redirect_stderr(StringIO()), self.assertRaises(ref.h.DidNotReproduce):
                    ref.record(dict(p,steps=steps),1,run["result"]["blob"])
        self.assertFalse(invalid)
