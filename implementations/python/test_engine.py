"""Run from implementations/python with python -S -m unittest."""
import base64
import json
import subprocess
import sys
import unittest
from pathlib import Path

from hegel.engine import run_program, replay
from hegel.wire import blob, choices, decode, encode


class Conformance(unittest.TestCase):
    def test_float_shrink_decisions(self):
        p = dict(kind="float", lo=0., hi=1., width=32, fail_at=2.**-149, fail_through=0.875)
        trace, result = run_program(p, 0, 1)
        self.assertEqual(result["blob"], blob([0.5]))
        self.assertEqual([e["choice_nodes"][0]["value"] for e in trace if e.get("accepted")],
                         [2.**-i for i in range(10, 0, -1)])
        self.assertEqual([e["accepted"] for e in trace[-3:-1]], [False, False])
        self.assertEqual(replay(p, blob([1.]))["verdict"], "pass")

    def test_float_prefix_shrink(self):
        p = dict(kind="float-prefix", width=32, fail_transform="magnitude_bits",
                 fail_at=0x7ff0000000000001, suffix=[dict(kind="boolean")])
        fixed, long = run_program(p, 84, 1)
        self.assertEqual(long["blob"], "AAIAAAACAAAAAAAA+H8BAA==")
        self.assertEqual([i for i,e in enumerate(fixed) if e.get("accepted")], [7])
        trace, short = run_program(dict(p, skip_bits="7ff8000000000000"), 84, 1)
        self.assertEqual(short["blob"], "AAEAAAACAAAAAAAA+H8=")
        self.assertEqual([i for i,e in enumerate(trace) if e.get("accepted")], [7, 12])
        self.assertEqual(len(trace), 78)
        interrupted = [e for e in trace if e["verdict"] == "interrupted"]
        self.assertEqual(len(interrupted), 60)
        self.assertTrue(all(len(e["choice_nodes"]) == 1 and not e["accepted"]
                            for e in interrupted))

    def test_nan_tie(self):
        start = 0xfff7e8e054619116
        canonical = 0x7ff8000000000000
        p = dict(kind="float", width=32, fail_transform="magnitude_bits", fail_at=0x7ff0000000000001)
        trace, winner = run_program(p, 324, 1)
        self.assertEqual(trace[0]["choice_nodes"][0]["value"], ["float", start])
        self.assertEqual(trace[10]["choice_nodes"][0]["value"], ["float", canonical])
        self.assertFalse(any(event.get("accepted") for event in trace))
        self.assertEqual(winner["blob"], "AAEAAAACAAAAAAAA+H8=")
        exact = dict(p, fail_at=start % 2**63, fail_through=start % 2**63)
        self.assertEqual(replay(exact, winner["blob"])["verdict"], "pass")
        trace, retained = run_program(exact, 324, 1)
        self.assertEqual(trace[10]["verdict"], "pass")
        self.assertFalse(any(event.get("accepted") for event in trace))
        self.assertEqual(retained["blob"], "AAEAAAACFpFhVODo9/8=")
        self.assertEqual(replay(p, retained["blob"])["verdict"], "fail")
        trace, _ = run_program(dict(p, fail_at=p["fail_at"]-1), 324, 1)
        self.assertEqual([e["draws"] for e in trace if e.get("accepted")],
                         [[["f64", "7ff0000000000000"]]])

    def test_float_sign_window(self):
        import math
        p = dict(kind="float", width=32, fail_transform="negate",
                 fail_at=float.fromhex("0x1.fffffep127"))
        trace, result = run_program(p, 203, 1)
        self.assertEqual(result["blob"], blob([-math.inf]))
        self.assertEqual(trace[9]["choice_nodes"][0]["value"], -sys.float_info.max)
        self.assertEqual(trace[9]["draws"], [["f64", "47efffffe0000000"]])
        self.assertEqual(trace[9]["verdict"], "pass")
        p["fail_transform"] = "abs"
        self.assertEqual(replay(p, result["blob"])["verdict"], "fail")
        trace, result = run_program(p, 203, 1)
        self.assertTrue(trace[8]["accepted"])
        self.assertEqual(trace[9]["choice_nodes"][0]["value"], sys.float_info.max)
        self.assertTrue(trace[9]["accepted"])
        p["fail_transform"] = "negate"
        self.assertEqual(replay(p, result["blob"])["verdict"], "pass")
        p["fail_through"] = p["fail_at"]
        self.assertEqual(replay(p, blob([-math.inf]))["verdict"], "pass")
        p["fail_transform"] = "unknown"
        with self.assertRaises(ValueError):
            run_program(p, 203, 1)

    def test_infinity_shrink(self):
        import math
        edge = float.fromhex("0x1.fffffep127")
        p = dict(kind="float", width=32, fail_at=edge)
        trace, result = run_program(p, 25, 1)
        self.assertEqual(result["blob"], "AAEAAAAC/P//+///D0g=")
        self.assertEqual(trace[8]["choice_nodes"][0]["value"], float.fromhex("0x1.fffffffffffffp1023"))
        self.assertEqual(sum(bool(e.get("accepted")) for e in trace), 19)
        p["fail_at"] = math.nextafter(edge, math.inf)
        self.assertEqual(replay(p, result["blob"])["verdict"], "pass")
        trace, result = run_program(p, 25, 1)
        self.assertEqual(result["blob"], blob([math.inf]))
        self.assertFalse(any(e.get("accepted") for e in trace))
        self.assertEqual([e["choice_nodes"][0]["value"][1] for e in trace[-6:-1]],
                         [0xfff7ffffffffffff, 0x7ff8000000000000, 0xfff8000000000000,
                          0x7ff8000000000001, 0xfff8000000000001])

    def test_large_float_search_limits(self):
        # The growth pass stops before doubling overflows usize. The
        # ratio pass retains only the low 128 bits of a shifted mantissa.
        for power, length, position, raw in [(80,244,60,0x4360fffec0000000),
                                             (128,197,74,0x47c0000000000000)]:
            threshold = 1.25 * 2.**power
            trace, result = run_program(dict(kind="float", width=64, fail_at=threshold), 25, 1)
            self.assertEqual(result["blob"], blob([threshold]))
            self.assertEqual(len(trace), length)
            self.assertEqual(trace[position]["draws"], [["f64", f"{raw:016x}"]])

    def test_float_rank_bisection(self):
        p = dict(kind="float", width=64, lo=-20/256, hi=-1/256,
                 fail_at=-9/256, fail_through=-6/256)
        trace, result = run_program(p, 1, 3)
        attempts = [e["choice_nodes"][0]["value"] for e in trace if "accepted" in e]
        self.assertEqual(result["blob"], blob([-1/32]))
        self.assertEqual(len(attempts), 46)
        self.assertEqual(attempts[:3], [-1/16, -1/32, -0.06250000000001416])

    def test_float_overflow_clamp(self):
        for high, bits in [(-1., "bff0000000000000"), (-0., "8000000000000000"),
                           (0., "0000000000000000")]:
            with self.subTest(high=high):
                program = dict(kind="float", width=32, hi=high)
                event = replay(program, "AAEAAAAC/////////8c=", fail_always=True)
                self.assertEqual(event["draws"], [["f64", bits]])
                self.assertEqual(event["choice_nodes"][0]["value"], -float.fromhex("0x1.fffffffffffffp128"))

    def test_independent_float_flags(self):
        spec = dict(kind="float", width=32, allow_infinity=False, allow_nan=True)
        with self.assertRaises(ValueError):
            replay(spec, blob([2.0**128]), fail_always=True)
        event = replay(spec, "AAEAAAACAQAAAAAA8H8=", fail_always=True)
        self.assertEqual(event["draws"], [["f64", "7ff0000000000001"]])
        node = event["choice_nodes"][0]
        self.assertEqual(node["constraints"]["max_value"], float.fromhex("0x1.fffffep127"))
        with self.assertRaises(ValueError):
            replay(dict(spec, allow_nan=False), "AAEAAAACAQAAAAAA8H8=", fail_always=True)

    def test_forced_product_consumes_one_slot(self):
        flag = dict(kind="weighted", p=1.0)
        number = dict(kind="integer", lo=1, hi=9)
        pair = dict(kind="tuple", parts=[flag, number])
        event = replay(pair, blob([5, 6]), fail_always=True)
        self.assertEqual(event["draws"], [[True, 6]])
        self.assertTrue(event["choice_nodes"][0]["was_forced"])
        with self.assertRaises(ValueError):
            replay(pair, blob([5]), fail_always=True)
        with self.assertRaises(ValueError):
            replay(dict(pair, parts=[dict(kind="boolean"), number]), blob([5, 6]), fail_always=True)
        tail = replay(dict(pair, parts=[number, flag]), blob([5]), fail_always=True)
        self.assertEqual(tail["draws"], [[5, True]])

    def test_dependent_predicate(self):
        p = dict(kind="dependent", lo=0, hi=4, multiple_of=2)
        trace, _ = run_program(p, 0, 11)
        self.assertEqual(len(trace), 17)
        self.assertEqual(trace[3]["draws"], [3,1,2])
        self.assertEqual(trace[3]["verdict"], "pass")
        for endpoints in ([3,1], [1,3]):
            saved = blob(endpoints+[2])
            self.assertEqual(replay(dict(p, fail_at=2), saved)["verdict"], "fail")
            self.assertEqual(replay(dict(p, fail_at=3), saved)["verdict"], "pass")
        with self.assertRaises(ValueError):
            replay(p, blob([1,1,2]))

    def test_counted_total(self):
        receipt = blob([2, 3, 4, 8])
        p = dict(kind="counted-sum", lo=0, hi=8, sized=True, fail_at=7, fail_through=7)
        event = replay(p, receipt)
        self.assertEqual(event["draws"], [2, 3, 4])
        self.assertEqual(event["verdict"], "fail")
        self.assertEqual(replay(dict(p, multiple_of=2), receipt)["verdict"], "reject")
        self.assertEqual(replay(dict(p, fail_at=8, fail_through=8), receipt)["verdict"], "pass")
        self.assertEqual(replay(dict(p, fail_at=0), blob([0, 7]))["verdict"], "fail")
        with self.assertRaisesRegex(ValueError, "shrink=false"):
            run_program(p, 1)

    def test_total_probes_preserve_partial_counts(self):
        p = dict(kind="counted-sum", lo=0, hi=5, sized=False, fail_at=0,
                 fail_through=0, shrink=True)
        for divisor, verdict in [(1, "pass"), (3, "reject")]:
            trace, result = run_program(dict(p, multiple_of=divisor), 0, 2)
            self.assertEqual(result["draws"], [0])
            self.assertEqual([(e["draws"], e["verdict"]) for e in trace[6:9]],
                             [([1, 4], verdict), ([5, 2, 3, 0, 4, 5], verdict),
                              ([2], "interrupted")])

    def test_first_reading_survives(self):
        p = dict(kind="counted-sum", lo=0, hi=2, sized=False, fail_at=1, shrink=True)
        for program, last in [(p, "fail"), (dict(p, fail_through=1), "pass")]:
            trace, result = run_program(program, 42, 16)
            self.assertEqual(result["draws"], [1, 1])
            self.assertEqual([e["draws"] for e in trace if e.get("accepted")], [[1, 1]])
            self.assertEqual(trace[-2]["verdict"], last)

    def test_deleted_count_and_lowered_reading(self):
        p = dict(kind="counted-sum", lo=0, hi=10, sized=False, fail_at=1, shrink=True)
        trace, result = run_program(p, 275, 1)
        self.assertEqual(result["draws"], [1, 1])
        self.assertEqual([e["draws"] for e in trace if e.get("accepted")], [[1, 7], [1, 1]])
        probes = [e for e in trace if e["phase"] == "shrink"]
        self.assertEqual(len(probes), 64)
        self.assertEqual([(e["draws"], e["verdict"]) for e in probes[3:5]],
                         [([7], "interrupted")]*2)
        trace, _ = run_program(dict(p, hi=2), 12, 1)
        self.assertFalse(any(e["verdict"] == "interrupted" for e in trace))

    def test_code_length_limit(self):
        # Removing choices from seed 713414 still forces an eight-bit code
        # in the seven-bit DEFLATE header alphabet.
        values = [-63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769, 2983,
                  -8, 12456, 27038, -2876, -371, 6469, 2019, -407, -29,
                  -20379, -24741, 335, -981, -32768, 20419, -571, 17403,
                  8989, -3263]
        expected = ('AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/'
                    '7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4F'
                    'Pg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=')
        self.assertEqual(blob(values), expected)

    def test_long_distance_recording(self):
        marker = int.from_bytes(b"ABCDEFGHIJK", "little")
        value = marker | (marker << 8000) | (1 << 8104)
        tape = "AXic7dM5EQAwCATAY9LFVf7Pv5XU0GKBufWwApN/Akptfcy1z30gopjcc1ED/gcK"
        self.assertEqual(blob([value]), tape)
        self.assertEqual(list(choices(tape)), [value])
        value = marker | (marker << 32400) | (1 << 32680)
        tape = "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
        self.assertEqual(blob([value]), tape)
        self.assertEqual(list(choices(tape)), [value])


    def test_counted_distance_8171(self):
        xs = [1024, 65600] + [1]*14 + [128]*1008 + [65600]
        self.assertEqual(blob(xs), "AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4")

    def test_boolean_copy_group_ignores_probability(self):
        fair = dict(kind="boolean")
        for p, seed, expected in [
                (0.0, 0, [False, False, False]),
                (0.125, 0, [False, False, False]),
                (0.5, 1, [True, True, False])]:
            with self.subTest(p=p):
                parts = [fair, dict(kind="weighted", p=p), fair]
                trace, _ = run_program(dict(kind="tuple", parts=parts), seed, 11)
                self.assertEqual(trace[10]["draws"], [expected])
                middle = trace[10]["choice_nodes"][1]
                self.assertEqual(middle["constraints"], {"p": p})
                self.assertEqual(middle["was_forced"], p == 0.0)

    def test_short_block_match_search(self):
        import zlib
        from hegel.short_deflate import compress

        raw = bytes(300)
        self.assertEqual(zlib.decompress(compress(raw)), raw)
        x = 1 << 480
        program = dict(kind='streams', lo=0, hi=1, fail_at=2*x+1,
                       steps=[['clone', 0], ['int', 1, x, x], ['int', 1, x+1, x+1]])
        self.assertEqual(run_program(program, 42, 1)[1]['blob'],
                         'AXicpcwxDQBACMDA9pNf8IR/W5DgAG7oWIH/OkRy4yxkzwI8IgCa')

    def test_address_failure_fields(self):
        for program, values, draw in [
            (dict(kind="uuid", version=1, allow_nil=False), [3, 16], "00000000000010038000000000000010"),
            (dict(kind="uuid", version=0, allow_nil=True), [True], "0"*32),
            (dict(kind="ipv6", mixed=True), [0, 0, 255, 1, 2, 3], "255.1.2.3"),
            (dict(kind="ipv6", mixed=False), [1, 18, 2**121-1], "fd" + "ff"*15),
            (dict(kind="ipv4", base=1, prefix=32), [1], "0.0.0.1"),
        ]:
            event = replay(program, blob(values), fail_always=True)
            self.assertEqual(event["draws"], [draw])
            self.assertEqual([n["value"] for n in event["choice_nodes"]], values)
            with self.assertRaises(ValueError):
                replay(program, blob(values[:-1]), fail_always=True)

    def test_only_forced_tree_stops_can_be_omitted(self):
        p = dict(kind="tree", depth=0, leaves=1, lo=1, hi=3)
        attempts = [False, 1, True, False, 2, True, False, 3]
        for suffix in ([], [True], [2]):
            e = replay(p, blob(attempts + suffix), fail_always=True)
            self.assertEqual(e["draws"], [3])
            self.assertEqual([n["value"] for n in e["choice_nodes"]], attempts + [False])
            self.assertTrue(e["choice_nodes"][-1]["was_forced"])
        for length in (2, 5):
            with self.assertRaises(ValueError):
                replay(p, blob(attempts[:length]), fail_always=True)

    def test_recursive_replay_preserves_completed_retry(self):
        p = dict(kind="tree", depth=2, leaves=11, lo=-3, hi=3)
        tape = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
        event = replay(p, tape, fail_always=True)
        self.assertEqual(event["draws"], [[3, 0]])
        self.assertEqual([n["value"] for n in event["choice_nodes"]], choices(tape))
        with self.assertRaises(ValueError):
            replay(p, blob(choices(tape)[:-1]), fail_always=True)

    def test_counted_filter_precedes_threshold(self):
        p = dict(kind="counted", lo=0, hi=2, fail_at=1, multiple_of=2)
        trace, result = run_program(p, 0, 1)
        self.assertEqual(len(trace), 17)
        self.assertEqual(result["draws"], [2, 0, 0])
        self.assertEqual(trace[-1], replay(p, result["blob"]))
        self.assertEqual(run_program(dict(p, fail_through=1), 0, 1)[1]["status"], "pass")
        three = dict(p, hi=3, multiple_of=3, fail_at=2)
        trace, result = run_program(three, 0, 1)
        self.assertEqual(len(trace), 31)
        self.assertEqual(result["draws"], [3, 0, 0, 0])
        self.assertEqual(trace[-1], replay(three, result["blob"]))
        for hi, calls, fours in ((8, 309, 0), (9, 386, 60)):
            wide = dict(kind="counted", lo=0, hi=hi, fail_at=3, sized=True)
            trace, result = run_program(wide, 0, 32)
            self.assertEqual(len(trace), calls)
            self.assertEqual(result["draws"], [3, 0, 0, 0])
            self.assertEqual(trace[-1], replay(wide, result["blob"]))
            self.assertEqual(sum(e["verdict"] == "interrupted" and e["draws"][0] == 4
                                 for e in trace), fours)
        for minimum, calls in ((4,120), (5,127), (6,134)):
            wide = dict(kind="counted", lo=0, hi=9, fail_at=minimum)
            trace, result = run_program(wide, 0, 32)
            self.assertEqual(len(trace), calls)
            self.assertEqual(result["draws"], [minimum] + [0]*minimum)
            self.assertEqual(trace[-1], replay(wide, result["blob"]))
        for minimum, calls in ((7,146), (8,149), (9,167), (10,182)):
            wide = dict(kind="counted", lo=0, hi=10, fail_at=minimum)
            trace, result = run_program(wide, 1, 32)
            self.assertEqual(len(trace), calls)
            self.assertEqual(result["draws"], [minimum] + [0]*minimum)
            self.assertEqual(trace[-1], replay(wide, result["blob"]))
        with self.assertRaises(ValueError):
            run_program(dict(three, hi=11, multiple_of=11), 16, 1)

    def test_counted_replay_consumes_only_valid_prefix(self):
        for hi in range(2, 33):
            p = dict(kind="counted", lo=0, hi=hi, sized=True, fail_at=1)
            event = replay(p, blob([1, hi, 0]))
            self.assertEqual(event["draws"], [1, hi])
            self.assertEqual(event["verdict"], "fail")
            self.assertEqual(len(event["choice_nodes"]), 2)
            for tape in ([2, hi, 0], [2, 0], [True, 1], [1, True]):
                with self.assertRaises(ValueError):
                    replay(p, blob(tape))

    def test_clone_only_replay_prefix(self):
        # Stop after creating two siblings. Neither of their saved draws
        # belongs to the consumed prefix, and the empty sum is zero.
        p = dict(kind="streams", steps=[["clone", 0], ["clone", 0]], lo=-10, hi=10)
        saved = blob([(3,), (5,)])
        requests = [dict(op="replay", program=dict(p, **predicate), blob=saved)
                    for predicate in ({"fail_at": 0}, {"fail_at": 1}, {})]
        for worker in ("worker.py", "frontend_worker.py"):
            with self.subTest(worker=worker):
                output = subprocess.check_output(
                    [sys.executable, "-S", str(Path(__file__).with_name(worker))],
                    input="".join(json.dumps(row) + "\n" for row in requests), text=True)
                failed, passing, removed = map(json.loads, output.splitlines())
                self.assertEqual(failed["event"]["draws"], [])
                self.assertEqual(failed["event"]["verdict"], "fail")
                self.assertEqual(choices(failed["blob"]), [(), ()])
                self.assertEqual(passing, dict(failed, event=dict(failed["event"], verdict="pass")))
                self.assertIn("error", removed)

    def test_replay_changed_child_limit(self):
        def plan(limit):
            return dict(kind="streams", steps=[["clone", 0], ["int", 1], ["int", 1, 0, limit]],
                        lo=0, hi=10, shrink=True, fail_at=1)

        trace, result = run_program(plan(1), 11, 1)
        self.assertEqual(trace[0]["draws"], [8, 0])
        self.assertEqual(result["draws"], [0, 1])
        event = replay(plan(2), result["blob"])
        self.assertEqual(event["draws"], [0, 1])
        nodes = event["choice_nodes"][0]["value"]
        self.assertEqual([n["constraints"]["max_value"] for n in nodes], [10, 2])
        with self.assertRaises(ValueError):
            replay(plan(0), result["blob"])

    def test_list_probe_boundary(self):
        for maximum in (9, 10):
            p = dict(kind="list", minimum=1, maximum=maximum, lo=0, hi=1, fail_at=1)
            trace = run_program(p, 12133076547877604449, 1)[0]
            probe = trace[19]
            self.assertEqual(len(probe["choice_nodes"]), len(trace[18]["choice_nodes"])+16)
            self.assertEqual(probe["choice_nodes"][-1]["was_forced"], maximum == 9)
            self.assertEqual(probe["choice_nodes"][-1]["value"], maximum == 10)
            self.assertEqual(probe["verdict"], "fail" if maximum == 9 else "interrupted")
            self.assertEqual(probe["draws"], [[1]*9] if maximum == 9 else [])
            self.assertEqual(trace[20]["draws"], [[1, 0]])

    def test_required_prefix(self):
        for seed in range(32):
            minimum, threshold = 1+seed%5, 1+(seed//5)%5
            p = dict(kind="list", lo=0, hi=5, minimum=minimum, maximum=minimum+2,
                     fail_at=threshold)
            trace, result = run_program(p, seed, 32)
            self.assertEqual(result["draws"], [[0]*(minimum-1)+[threshold]])
            self.assertEqual(replay(p, result["blob"]), trace[-1])
            for event in trace:
                if event["draws"]:
                    self.assertGreaterEqual(len(event["draws"][0]), minimum)
                for i, flag in enumerate((event["choice_nodes"] or [])[::2]):
                    self.assertEqual(flag["was_forced"], i < minimum or i == p["maximum"])

    def test_repeat_cuts_preserve_forced_state(self):
        from hegel.engine import bool_node, int_node
        from hegel.shrink import repeat_cuts
        forced = bool_node(True, 0.75, True)
        optional = bool_node(True, 0.75, False)
        one = int_node(0, 2, 1)
        # Adjacent boolean and integer choices are distinct in the tape.
        self.assertEqual(repeat_cuts([forced, one, forced, one, optional]), [(1, 3), (0, 2)])
        self.assertEqual(repeat_cuts([forced, one, optional]), [])

    def test_priority_after_list_deletion(self):
        p = dict(kind="list", lo=0, hi=3, minimum=3, maximum=5, fail_at=9)
        trace, result = run_program(p, 1451900, 3)
        self.assertEqual(len(trace), 198)
        self.assertTrue(trace[130]["accepted"])
        self.assertEqual([e["draws"][0] for e in trace[131:137]],
                         [[3, 0, 3], [3, 1, 3], [3, 3, 0], [3, 3, 1], [3, 3, 2], [1, 1, 1]])
        self.assertEqual(replay(p, result["blob"]), trace[-1])

    def test_required_prefix_interruptions(self):
        for threshold in (1, 2):
            p = dict(kind="list", lo=0, hi=2, minimum=3, maximum=4, fail_at=threshold)
            trace, result = run_program(p, 1451875, 1)
            self.assertEqual(result["draws"], [[0, 0, threshold]])
            self.assertEqual(replay(p, result["blob"]), trace[-1])
            for event in trace[36:39]:
                self.assertEqual(event["verdict"], "interrupted")
                self.assertFalse(event["accepted"])
                self.assertEqual([n["value"] for n in event["choice_nodes"]], [True, 0, True, 2, True])

    def test_signed_pair_pass_order(self):
        for seed, budget, limit, divisor, index, pair in [
            (3355328039777939958, 1, 10, 2, 13, [0,2]),
            (9, 3, 15, 3, 39, [-4,8]),
            (5868043997076835850, 1, 15, 3, 37, [-5,4]),
        ]:
            p = dict(kind="list", minimum=2, maximum=2, lo=-limit, hi=limit,
                     multiple_of=divisor, fail_at=1, fail_through=2*divisor, suppress_filter=True)
            trace, _ = run_program(p, seed, budget)
            self.assertEqual(trace[index]["draws"], [pair])

    def test_signed_pair_reprobe(self):
        p = dict(kind="list", minimum=2, maximum=2, lo=-84, hi=84,
                 multiple_of=3, fail_at=37, fail_through=79, suppress_filter=True)
        trace, result = run_program(p, 5868043997076834849, 31)
        self.assertEqual(trace[67]["draws"], [[0,58]])
        self.assertEqual(trace[67]["verdict"], "reject")
        self.assertEqual(result["draws"], [[0,39]])
        self.assertEqual(replay(dict(p,fail_at=40), result["blob"])["verdict"], "pass")

    def test_singleton_choice(self):
        scalar = dict(kind="integer", lo=-100, hi=100, multiple_of=2, fail_at=-100, fail_through=-9)
        p = dict(scalar, kind="list", minimum=1, maximum=1)
        trace, result = run_program(p, 0, 12)
        raw, expected = run_program(scalar, 0, 12)
        self.assertEqual(trace, [dict(e, draws=[e["draws"]]) for e in raw])
        self.assertEqual(result, dict(expected, draws=[[-10]]))
        self.assertEqual(replay(scalar, result["blob"])["verdict"], "fail")
        self.assertEqual(replay(dict(p, fail_through=-11), result["blob"])["verdict"], "pass")

    def test_scalar_mutation_snapshot(self):
        p = dict(kind="integer", lo=32762, hi=32793, multiple_of=3,
                 fail_at=32764, fail_through=32769, suppress_filter=True)
        trace, result = run_program(p, 9573317098187249366, 8)
        self.assertEqual(result["draws"], [32766])
        self.assertTrue(trace[51]["accepted"])
        self.assertEqual([e["draws"][0] for e in trace[51:]], [32766, 32773, 32774, 32766])

    def test_inverse_tail_rounding(self):
        p = dict(kind="integer", lo=-(2**61), hi=-(2**51))
        trace, _ = run_program(p, 11941615908667851908, 31)
        self.assertEqual(trace[29]["draws"], [-427015873581530304])

    def test_blob(self):
        tape = [True, False, -129, -128, -1, 0, 127, 128, 2**64-1]
        self.assertEqual(choices(blob(tape)), tape)
        with self.assertRaises(ValueError):
            choices(blob(tape)[:-4])

    def test_compressed_pair(self):
        encoded = "AXicY2VgYGBkZOBiBNNwBgMAAe4AIw=="
        self.assertEqual(blob([True, 1, True, 1, False]), encoded)
        p = dict(kind="list", lo=0, hi=1, minimum=0, maximum=2, fail_at=2)
        self.assertEqual(replay(p, encoded)["draws"], [[1, 1]])
        with self.assertRaises(ValueError):
            choices(encoded[:-4])

    def test_duplicate_groups_and_pass_order(self):
        for target, seed, budget, index, proposal in [
            (15, 8049279563992743450, 11, 17, [0, 0, 0]),
            (13, 11772612783605501880, 32, 124, [1, 3, 3]),
        ]:
            p = dict(kind="list", lo=0, hi=6, minimum=0, maximum=3, fail_at=target)
            trace, result = run_program(p, seed, budget)
            self.assertEqual(trace[index]["draws"], [proposal])
            self.assertEqual(replay(p, result["blob"]), trace[-1])

    def test_empty_alphabet(self):
        empty = dict(kind="text", minimum=0, maximum=0, alphabet="")
        trace, _ = run_program(empty, 5)
        self.assertEqual(len(trace), 1)
        self.assertEqual(trace[0]["choice_nodes"], [])
        trace, _ = run_program(dict(empty, alphabet="α"), 5)
        self.assertEqual(len(trace), 32)
        for event in trace:
            self.assertEqual(event["choice_nodes"][0]["type"], "string")
            self.assertEqual(event["draws"], [""])

    def test_frozen(self):
        count = 0
        root = Path(__file__).resolve().parents[2]
        paths = sorted((root / "fixtures").rglob("*.json"))
        for path in paths + sorted((root / "properties/fixtures").glob("clone-*.json")):
            corpus = json.loads(path.read_text())
            for i, run in enumerate(corpus["runs"]):
                with self.subTest(path=path.name, index=i):
                    program, seed = decode(run["program"]), decode(run["seed"])
                    trace, result = run_program(program, seed, run.get("budget", corpus["settings"]["test_cases"]))
                    self.assertEqual(encode(trace), run["trace"])
                    self.assertEqual(encode(result), run["result"])
                    if "blob" in result:
                        self.assertEqual(encode(replay(program, result["blob"])), run["trace"][-1])
                    count += 1
        self.assertGreaterEqual(count, 690)


class MixedChoices(unittest.TestCase):
    def test_raw_and_compressed_primitives(self):
        from hegel.engine import key
        from hegel.floats import real
        for length in (0, 1, 64):
            tape = [False, -(2**129), -0., float("inf"), real(0x7ffdb2498bc19a4f),
                    b"\0\xff"*length, "🙂β\0"*length, 2**129]
            self.assertEqual(key(choices(blob(tape))), key(tape))
        self.assertNotEqual(key([-0.]), key([0.]))
        self.assertNotEqual(key([real(0x7ffdb2498bc19a4f)]), key([float("nan")]))

    def test_unused_non_scalar_text(self):
        first = dict(kind="boolean")
        both = dict(kind="tuple", parts=[first, dict(kind="text", minimum=1, maximum=1, alphabet="a")])
        prefix = bytes([0, 2, 0, 0, 0, 1, 1, 4, 1, 0, 0, 0])
        for cp in (0xd800, 0x110000, 0xffffffff):
            tape = base64.b64encode(prefix + cp.to_bytes(4, "little")).decode()
            values = choices(tape)
            self.assertEqual(choices(blob(values)), values)
            self.assertEqual(replay(first, tape)["draws"], [True])
            with self.assertRaisesRegex(ValueError, "invalid choice"):
                replay(both, tape)
        with self.assertRaisesRegex(ValueError, "truncated"):
            choices(base64.b64encode(prefix + bytes(3)))

    def test_bad_primitive_tapes(self):
        for tape in ("AAEAAAAE/////w==", "AAEAAAAD/////w==", "AAEAAAACAA=="):
            with self.assertRaises(ValueError):
                choices(tape)
