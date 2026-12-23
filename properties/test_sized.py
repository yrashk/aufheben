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
