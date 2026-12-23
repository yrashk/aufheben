import unittest

from address_replay import probe
from mixed_campaign import payload
from oracle import record, validate_sized


class SizedTests(unittest.TestCase):
    def test_overlapping_inclusions(self):
        p = dict(kind="characters", codec="ascii", min_codepoint=0, max_codepoint=64,
                 include_characters="09", exclude_characters="")
        event, = record(p, 2148698493665118744, 1)["trace"]
        self.assertEqual(event["draws"], ["\x04"])
        constraints = event["choice_nodes"][0]["constraints"]
        self.assertEqual(constraints["intervals"], [[0, 64]])
        constraints["intervals"].append([57, 57])
        with self.assertRaises(ValueError):
            validate_sized(p, event)

    def test_unicode_history(self):
        p = dict(kind="text", minimum=0, maximum=1)
        event = record(p, 7083964852767277447, 64)["trace"][35]
        self.assertEqual(event["draws"], ["?"])
        event["draws"] = ['"']
        with self.assertRaises(ValueError):
            validate_sized(p, event)
        event["draws"] = ["\ud800"]
        event["choice_nodes"][0]["value"] = "\ud800"
        with self.assertRaises(ValueError):
            validate_sized(p, event)

    def test_bytes(self):
        p = dict(kind="binary", minimum=1, maximum=1)
        event, = record(p, 1, 1)["trace"]
        for encoded in ("AB==", "", "!!!"):
            value = ["bytes", encoded]
            event["draws"] = [value]
            event["choice_nodes"][0]["value"] = value
            with self.assertRaises(ValueError):
                validate_sized(p, event)

    def test_empty_replay(self):
        empty = probe(dict(program=dict(kind="text", alphabet="", minimum=0, maximum=0), seed=1))
        binary = probe(dict(program=dict(kind="binary", minimum=0, maximum=0), seed=1))
        self.assertIsNone(empty["short"])
        self.assertEqual(binary["short"], empty["blob"])
        self.assertEqual(len(binary["event"]["choice_nodes"]), 1)

    def test_scalar_count(self):
        p = dict(kind="text", alphabet="🚀", minimum=1, maximum=1)
        item = probe(dict(program=p, seed=1))
        self.assertEqual(payload(item["blob"]), bytes.fromhex("01000000 04 01000000 80f60100"))

    def test_alphabet_equivalence(self):
        import json
        from pathlib import Path
        from alphabet_equivalence import examples
        path = Path(__file__).parent / 'reports/alphabet-equivalence.json'
        rows = json.loads(path.read_text())['examples']
        self.assertEqual(len(rows), 63)
        self.assertEqual(rows, list(examples()))

    def test_combining_marks_are_distinct_choices(self):
        p = dict(kind='text', minimum=1, maximum=3, alphabet='🙂é🙂')
        trace = record(p, 42, 8)['trace']
        self.assertEqual([e['draws'][0] for e in trace],
                         ['é', 'ééé', '🙂🙂', '🙂', '🙂', '🙂🙂🙂', 'é', '🙂'])
        decomposed = dict(p, alphabet='e\u0301🙂')
        other = record(decomposed, 42, 8)['trace']
        self.assertEqual(other[0]['draws'], ['e'])
        self.assertEqual(other[1]['draws'], ['\u0301' * 3])
        with self.assertRaisesRegex(ValueError, 'outside scalar domain'):
            validate_sized(p, other[0])
        with self.assertRaisesRegex(ValueError, 'outside scalar domain'):
            validate_sized(decomposed, trace[0])

    def test_sized_replay_omissions(self):
        import json
        from pathlib import Path
        from oracle import scalar_ranges
        path = Path(__file__).parent / 'reports/clever-sized.json'
        programs = [case['program'] for batch in json.loads(path.read_text())['batches']
                    for case in batch['inputs']]
        self.assertEqual(len(programs), 480)
        empty = [p for p in programs if p['kind'] != 'binary' and not scalar_ranges(p)]
        self.assertEqual(len(empty), 10)
        self.assertTrue(all(p['kind'] == 'text' and p['minimum'] == 0 for p in empty))
