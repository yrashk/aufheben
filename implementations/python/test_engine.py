"""Run from implementations/python with python -S -m unittest."""
import json
import unittest
from pathlib import Path

from hegel.engine import run_program, replay
from hegel.wire import blob, choices, decode, encode


class Conformance(unittest.TestCase):
    def test_blob(self):
        tape = [True, False, -129, -128, -1, 0, 127, 128, 2**64-1]
        self.assertEqual(choices(blob(tape)), tape)
        with self.assertRaises(ValueError):
            choices(blob(tape)[:-4])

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
                if run["program"]["kind"] == "float":
                    continue
                with self.subTest(path=path.name, index=i):
                    program, seed = decode(run["program"]), decode(run["seed"])
                    trace, result = run_program(program, seed, run.get("budget", corpus["settings"]["test_cases"]))
                    self.assertEqual(encode(trace), run["trace"])
                    self.assertEqual(encode(result), run["result"])
                    if "blob" in result:
                        self.assertEqual(encode(replay(program, result["blob"])), run["trace"][-1])
                    count += 1
        self.assertGreaterEqual(count, 649)
