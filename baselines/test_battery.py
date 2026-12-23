from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from battery import behavior, check
from prepare import HERE, PINS, version
from run import ROOT, PEERS, difference, fits_i64_stream, fits_stream, peer_case, unsupported


class Battery(unittest.TestCase):
    def test_findings_cover_baseline_witnesses(self):
        # These are review categories, not evidence that the causes are identical.
        data = json.loads((ROOT / "docs/findings.json").read_text())
        ids = {entry["id"] for entry in data["findings"]}
        findings = data["introduction"] + "\n".join(entry["body"] for entry in data["findings"])
        reviewed = {
            "run/dict/.trace[].draws[].a": "F47",
            "run/dict/.trace[].draws[].b": "F47",
            "run/dict/.trace[].draws[].d": "F47",
            "run/tree/.trace[].draws[]": "F48",
            "run/tree/.trace[].draws[][]": "F48",
            "replay/affine/.trace[].draws[]": "F02",
            "replay/integer/.trace[].draws[]": "F02",
            "replay/list/.trace[].draws[].length": "F02",
            "run/integer/.error": "F03",
            "run/text/.error": "F04",
            "run/float/.trace[].draws[][]": "F05 F50",
            "run/list/.trace[].draws[][]": "F06 F19 F20",
            "run/list/.trace[].draws[].length": "F07 F09 F20",
            "run/list/.trace.length": "F08",
            "run/list/.trace[].draws.length": "F09",
            "final_replay/affine": "F10 F11",
            "final_replay/integer": "F10 F11",
            "final_replay/list": "F10 F11",
            "run/integer/.status": "F12 F15",
            "run/integer/.trace.length": "F13",
            "run/integer/.trace[].draws.length": "F14",
            "run/affine/.trace[].draws.length": "F14",
            "run/boolean/.trace[].draws[]": "F15",
            "run/weighted/.trace[].draws[]": "F15",
            "run/affine/.trace[].draws[]": "F15",
            "run/integer/.trace[].draws[]": "F15",
            "run/dependent/.trace[].draws[]": "F16",
            "run.trace[].draws[]": "F90",
            "run.status": "F90",
        }
        for path in (HERE / "reports").glob("*.json"):
            report = json.loads(path.read_text())
            if isinstance(report, dict) and report.get("witnesses"):
                self.assertIn(f"(baselines/reports/{path.name})", findings, path.name)
                categories = set(report["witnesses"])
                categories.update(report.get("failure_campaign", {}).get("witnesses", {}))
                for category in categories:
                    self.assertIn(category, reviewed, f"Review {path.name} in docs/findings.json")
                    for entry in reviewed[category].split():
                        self.assertIn(entry, ids)
        for link in re.findall(r"\]\(([^)]+)\)", findings):
            if not link.startswith(("https://", "#")):
                self.assertTrue((ROOT / link.split("#")[0]).is_file(), link)

    def test_beam_integer_boundary_peers(self):
        data = json.loads((HERE / "reports/tagged.json").read_text())
        for name in ("rust", "erlang", "elixir", "odin"):
            self.assertEqual(data[name]["revision"], PINS[name])
            self.assertEqual(data[name]["identity"]["core"], version(name))
            self.assertEqual(data[name]["counts"]["run"], 96)
            self.assertEqual(data[name]["counts"]["replay"], 89)
        self.assertEqual(data["erlang_vs_odin"], dict(run=96, replay=89))
        self.assertEqual(data["rust"]["counts"]["run_match"], 96)
        self.assertEqual(data["elixir"]["counts"]["duplicate_final_replay"], 89)
        self.assertEqual(data["erlang"]["counts"]["run.trace[].draws[]"], 89)

    def test_int32_replay_checks_the_entire_trace(self):
        data = json.loads((HERE / "reports/int32.json").read_text())
        for name in ("rust", "clojure"):
            self.assertEqual(data[name]["revision"], PINS[name])
            self.assertEqual(data[name]["identity"]["core"], version(name))
            self.assertEqual(data[name]["counts"]["run"], 161)
            self.assertEqual(data[name]["counts"]["replay"], 143)
        rust = data["rust"]["counts"]
        self.assertEqual(rust["run_match"], rust["run"])
        self.assertEqual(rust["replay_match"], rust["replay"])
        clj = data["clojure"]["counts"]
        self.assertEqual(clj["replay_equals_search"], clj["replay"])
        self.assertEqual(clj["replay.trace.length"], 2)
        self.assertEqual(clj["replay.trace[].draws[]"], 141)
        self.assertEqual(clj["run.trace[].draws.length"], 143)
        self.assertIn("F75", {f["id"] for f in json.loads((ROOT / "docs/findings.json").read_text())["findings"]})

    def test_checks_more_than_counts(self):
        report = dict(
            identity=dict(runtime="1", core="0.53.8"),
            counts=dict(runs=1, run_matches=1),
            transcript_sha256="abc",
        )
        changed = dict(report, identity=dict(runtime="2", core="0.53.8"))
        self.assertIsNone(difference(behavior(changed), behavior(report)))
        changed["transcript_sha256"] = "def"
        self.assertIsNotNone(difference(behavior(changed), behavior(report)))

    def test_failed_worker_cannot_reuse_a_previous_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            previous = directory / "python.json"
            previous.write_bytes((HERE / "reports/python.json").read_bytes())
            with patch("battery.subprocess.run", return_value=subprocess.CompletedProcess([], 1)):
                with self.assertRaisesRegex(RuntimeError, "worker failed"):
                    check("python", directory, directory)

    def test_protect_reference_reports(self):
        with self.assertRaisesRegex(ValueError, "separate output"):
            check("python", HERE, HERE / "reports")

    def test_rust_peer_receives_unsigned_bits(self):
        case = dict(seed=-1)
        self.assertEqual(peer_case("ocaml", case), dict(seed=2**64 - 1))
        self.assertEqual(case["seed"], -1)

    def test_width_checks(self):
        wide = dict(kind="integer", lo=0, hi=2**64 - 1)
        for name in ("go", "rust", "cpp"):
            self.assertIsNone(unsupported(name, wide))
            self.assertIsNotNone(unsupported(name, dict(wide, fail_at=2)))
            self.assertIsNotNone(unsupported(name, dict(wide, lo=-1)))
        self.assertIsNotNone(unsupported("ocaml", dict(wide, hi=2**62)))
        self.assertIsNone(unsupported("ocaml", dict(wide, hi=2**62 - 1)))

    def test_clone_adapter_limit_explains_original_differences(self):
        old = json.loads((HERE / "reports/rust-clones-before.json").read_bytes())["rust"]
        source = ROOT / "properties/reports/clone-pair-wide.json"
        batch, = json.loads(source.read_bytes())["batches"]
        self.assertFalse(batch["findings"])
        skipped = {i for i, c in enumerate(batch["inputs"]) if not fits_i64_stream(c["program"])}
        errors = old["differences"]
        self.assertEqual({e["report"] for e in errors}, {"clone-pair-wide"})
        self.assertEqual({e["index"] for e in errors if not e["replay"]}, skipped)
        self.assertEqual({e["index"] for e in errors}, skipped)

    def test_original_rust_counted_corpus(self):
        result = json.loads((HERE / "reports/rust-counted.json").read_bytes())["rust"]
        self.assertEqual(result["revision"], PINS["rust"])
        self.assertEqual(result["identity"]["core"], version("rust"))
        digest = hashlib.sha256()
        total = Counter()
        for stem in result["reports"]:
            data = (ROOT / "properties/reports" / (stem + ".json")).read_bytes()
            digest.update(data)
            source = json.loads(data)
            part = Counter(result["per_report"][stem])
            if "runs" in source:
                self.assertEqual(part["runs"], len(source["runs"]))
                self.assertEqual(part["replays"], part["runs"])
            elif "examples" in source:
                self.assertEqual(part["runs"], len(source["examples"]))
                self.assertEqual(part["replays"], sum(e["reference"]["last"] == "fail"
                                                     for e in source["examples"]))
            else:
                batches = source["batches"]
                self.assertEqual(part["runs"], sum(len(b["inputs"]) + len(b["findings"]) for b in batches))
                self.assertEqual(part["replays"] > 0, any("fail_at" in c["program"]
                                                         for b in batches for c in b["inputs"]))
            self.assertEqual(part["runs"], part["matching_runs"])
            self.assertEqual(part["replays"], part["matching_replays"])
            total.update(part)
        self.assertEqual(result["corpus_sha256"], digest.hexdigest())
        counts = result["counts"]
        self.assertEqual(dict(total), counts)
        for key in ("runs", "replays"):
            self.assertEqual(counts[key], counts["matching_" + key])
        self.assertEqual(result["differences"], [])

    def test_original_rust_clone_corpus(self):
        self.check_original_rust_clones("rust-clones", "streams")

    def test_original_rust_stream_cross(self):
        self.check_original_rust_clones("rust-stream-cross", "stream_cross")

    def check_original_rust_clones(self, filename, suite):
        from pairs import SUITES
        result = json.loads((HERE / "reports" / (filename+".json")).read_bytes())["rust"]
        self.assertEqual(result["reports"], list(SUITES[suite]))
        self.assertEqual(result["revision"], PINS["rust"])
        self.assertEqual(result["identity"]["core"], version("rust"))
        digest = hashlib.sha256()
        total = skipped = 0
        for stem in result["reports"]:
            data = (ROOT / "properties/reports" / (stem + ".json")).read_bytes()
            digest.update(data)
            for batch in json.loads(data)["batches"]:
                cases = batch["inputs"] + [f["reduced"] for f in batch["findings"]]
                total += len(cases)
                skipped += sum(not fits_stream(c["program"]) for c in cases)
        self.assertEqual(result["corpus_sha256"], digest.hexdigest())
        counts = result["counts"]
        self.assertEqual(skipped, counts.get("outside_generator_range", 0))
        self.assertEqual(total, counts["runs"] + skipped)
        self.assertGreater(counts["callbacks"], counts["runs"])
        self.assertGreater(counts["replays"], 0)
        for key in ("runs", "replays"):
            self.assertEqual(counts[key], counts["matching_" + key])
        self.assertEqual(result["differences"], [])

    def test_reports_account_for_the_entire_corpus(self):
        digest = hashlib.sha256()
        total = 0
        for path in sorted((ROOT / "fixtures").rglob("*.json")):
            data = path.read_bytes()
            digest.update(data)
            total += len(json.loads(data)["runs"])
        for name in PINS:
            self.check_report(name, name, digest.hexdigest(), total)
        for name, peer in PEERS.items():
            report = self.check_report(name, name + "-vs-" + peer, digest.hexdigest(), total)
            target = report["identity"]["compared_to"]
            self.assertEqual(target["revision"], PINS[peer])
            self.assertEqual(target["identity"]["core"], version(name))

    def check_report(self, name, stem, digest, total):
        report = json.loads((HERE / "reports" / (stem + ".json")).read_bytes())
        self.assertEqual(report["project"], name)
        self.assertEqual(report["revision"], PINS[name])
        self.assertEqual(report["identity"]["core"], version(name))
        self.assertEqual(report["corpus_sha256"], digest)
        self.assertRegex(report["transcript_sha256"], "^[a-f0-9]{64}$")
        c = report["counts"]
        self.assertGreater(c["runs"], 0)
        self.assertEqual(c["runs"] + sum(report["skipped"].values()), total)
        known = report["frontend_differences"]
        issues = report["differences"]
        self.assertEqual(set(report["witnesses"]), set(known) | set(issues))
        self.assertEqual(
            c["runs"] + c["replays"] - c["run_matches"] - c["replay_matches"],
            sum(known.values()) + sum(issues.values()),
        )
        return report
