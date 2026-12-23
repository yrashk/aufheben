import json
from pathlib import Path
import unittest
from unittest.mock import patch

from address_bounds import probes, verify


class NetworkBoundaryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.examples = {item["network"]: item for item in probes()}

    def test_published_probes(self):
        directory = Path(__file__).parent / "reports"
        report = json.loads((directory / "address-bounds.json").read_text())
        self.assertEqual(report["examples"], list(self.examples.values()))
        self.assertFalse(any(report["workers"].values()))

    def test_both_address_families(self):
        self.assertEqual(len(self.examples), 44)
        self.assertEqual(self.examples["255.255.255.255/32"]["event"]["draws"], ["255.255.255.255"])
        v6 = self.examples["fc00::/7"]["event"]
        self.assertEqual(v6["draws"], ["fd" + "ff" * 15])
        self.assertEqual(v6["choice_nodes"][2]["value"], ["integer", str(2**121-1)])

    def test_cannot_clamp_an_invalid_offset(self):
        item = self.examples["fc00::/7"]
        success = dict(event=item["event"], blob=item["blob"])
        with patch("address_bounds.request", return_value=success):
            self.assertEqual(verify(None, item)["check"], "past last host")

    def test_cannot_return_unconsumed_bytes(self):
        item = self.examples["::1/128"]
        with patch("address_bounds.request", return_value=dict(event=item["event"], blob=item["invalid"])):
            self.assertEqual(verify(None, item)["check"], "last host")
