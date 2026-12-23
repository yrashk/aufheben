"""Collect minimized stream counterexamples for cross-port replay."""
import json
from pathlib import Path

from differential import h

REPORTS = Path(__file__).parent / "reports"


def collect():
    examples = []
    for path in sorted(REPORTS.glob("*.json")):
        report = json.loads(path.read_bytes())
        if not isinstance(report, dict):
            continue
        for batch in report.get("batches", []):
            for finding in batch.get("findings", []):
                case = finding.get("reduced", {})
                if case.get("program", {}).get("kind") == "streams":
                    examples.append(dict(source=path.name, family=batch["family"], case=case))
    return dict(hegeltest=h.__version__, libhegel=h._native.version(), examples=examples)


if __name__ == "__main__":
    print(json.dumps(collect(), indent=2))
