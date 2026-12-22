"""Run from implementations/python with python -S -m unittest."""
import json
import unittest
from pathlib import Path

from hegel.engine import run_program, replay
from hegel.wire import blob, choices, decode, encode


class Conformance(unittest.TestCase):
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
        for path in sorted((Path(__file__).resolve().parents[2] / "fixtures").rglob("*.json")):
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
