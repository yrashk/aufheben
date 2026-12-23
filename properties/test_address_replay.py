import unittest
from unittest.mock import patch

from address_replay import probe, verify
from mixed_campaign import payload, prefix_payload


class AddressReplayTests(unittest.TestCase):
    def test_unshrunk_uuid(self):
        case = dict(program=dict(kind="uuid", version=1, allow_nil=False),
                    seed=10615391314450644882, budget=1)
        item = probe(case)
        self.assertEqual(item["event"]["draws"], ["00000000000010038000000000000010"])
        self.assertEqual(payload(item["short"]), prefix_payload(payload(item["blob"]), 1))

    def test_reject_repair_of_missing_singleton(self):
        item = probe(dict(program=dict(kind="ipv4", base=1, prefix=32), seed=42))
        self.assertEqual(payload(item["short"]), bytes(4))
        with patch("address_replay.check"), patch("address_replay.check_envelopes"), \
             patch("address_replay.request", return_value=dict(event=item["event"], blob=item["blob"])):
            with self.assertRaisesRegex(ValueError, "missing final choice"):
                verify(None, item)

    def test_wrong_bits_despite_equal_projection(self):
        item = probe(dict(program=dict(kind="uuid", version=4, allow_nil=False), seed=1))
        changed = dict(item["event"])
        nodes = list(changed["choice_nodes"])
        # Version 4 overwrites bits 12 through 15 of the high word.
        nodes[0] = dict(nodes[0], value=nodes[0]["value"] ^ 0x1000)
        changed["choice_nodes"] = nodes
        with patch("mixed_campaign.request", side_effect=[
                dict(trace=[dict(item["event"], verdict="pass", phase="generate")], result={"status": "pass"}),
                dict(event=changed, blob=item["blob"])]):
            with self.assertRaisesRegex(ValueError, "choice_nodes"):
                verify(None, item)
