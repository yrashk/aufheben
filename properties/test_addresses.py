import json
from pathlib import Path
import unittest

import oracle


class AddressTests(unittest.TestCase):
    def test_reduced_mutation_witnesses(self):
        for worker in ("ocaml", "sbcl"):
            path = Path(__file__).parent / "reports" / f"{worker}-addresses-before.json"
            for batch in json.loads(path.read_text())["batches"]:
                for finding in batch["findings"]:
                    case = finding["reduced"]
                    delta = finding["difference"]
                    run = oracle.record(case["program"], case["seed"], case["budget"])
                    event = run["trace"][delta["call"]]
                    self.assertEqual(event["draws"], delta["rust_draws"])
                    with self.assertRaises(ValueError):
                        oracle.validate_address(case["program"], dict(event, draws=delta["candidate_draws"]))

    def test_component_constraints_and_consumption(self):
        p = dict(kind="ipv6", mixed=True)
        event = oracle.record(p, 2, 1)["trace"][0]
        nodes = event["choice_nodes"]
        for bad in (nodes[:-1], nodes + nodes[:1], [dict(nodes[0], value=True)] + nodes[1:]):
            with self.assertRaises(ValueError):
                oracle.validate_address(p, dict(event, choice_nodes=bad))
        nodes[-1]["constraints"]["max_value"] = 2**64 - 1
        with self.assertRaises(ValueError):
            oracle.validate_address(p, event)

    def test_uuid_version_and_nil_consumption(self):
        p = dict(kind="uuid", version=4, allow_nil=False)
        event = oracle.record(p, 2, 1)["trace"][0]
        with self.assertRaises(ValueError):
            oracle.validate_address(dict(p, version=5), event)
        flag = dict(type="boolean", value=True, was_forced=False, constraints=dict(p=0.1))
        nil = dict(p, version=0, allow_nil=True)
        event.update(draws=["0" * 32], choice_nodes=[flag])
        oracle.validate_address(nil, event)
        flag["value"] = False
        with self.assertRaises(ValueError):
            oracle.validate_address(nil, event)

    def test_singleton_network(self):
        p = dict(kind="ipv4", base=2**32 - 1, prefix=32)
        event = oracle.record(p, 1, 1)["trace"][0]
        self.assertEqual(event["draws"], ["255.255.255.255"])
        with self.assertRaises(ValueError):
            oracle.validate_address(dict(p, base=2**32 - 2, prefix=31), event)

    def test_prefix_schedule(self):
        from address_coverage import prefixes
        path = Path(__file__).parent / "reports/ipv4-prefixes.json"
        saved = json.loads(path.read_text())
        self.assertEqual(prefixes(saved["seed"]), saved)
        self.assertEqual([x["case"]["program"]["prefix"] for x in saved["examples"]],
                         list(range(33)))

    def test_versioned_uuid_regression(self):
        path = Path(__file__).parent / "reports/clojure-addresses-before.json"
        batch = next(b for b in json.loads(path.read_text())["batches"] if b["family"] == "uuid")
        case = batch["findings"][0]["reduced"]
        event, = oracle.record(case["program"], case["seed"], case["budget"])["trace"]
        self.assertEqual([n["value"] for n in event["choice_nodes"]], [3, 16])
        self.assertEqual(event["draws"], ["00000000000010038000000000000010"])
