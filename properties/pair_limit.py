"""Probe the successful-improvement cap within fixed-pair-wide (F154)."""
import json
from pathlib import Path

import oracle

ROOT = Path(__file__).parent
BEFORE = ROOT / "reports/zig-pair-limit-before.json"


def validate(trace):
    """An accepted candidate is an improvement. Rejections spend no improvement."""
    accepted = [i for i, event in enumerate(trace) if event.get("accepted")]
    if len(accepted) > 500:
        raise ValueError("more than 500 accepted improvements")
    if len(accepted) == 500:
        last = trace[accepted[-1]]
        if accepted[-1] != len(trace) - 2 or trace[-1]["phase"] != "final":
            raise ValueError("continued searching past the improvement limit")
        if any(last[k] != trace[-1][k] for k in ("draws", "choice_nodes", "verdict")):
            raise ValueError("final callback changed the capped witness")
    return len(accepted)


def campaign():
    source = json.loads(BEFORE.read_text())
    if (source["hegeltest"], source["libhegel"]) != (oracle.h.__version__, oracle.h._native.version()):
        raise ValueError("wrong oracle versions")
    batch, = [b for b in source["batches"] if b["family"] == "fixed-pair-wide"]
    finding, = batch["findings"]
    reduced = finding["reduced"]
    cases = [finding["first"]]
    # Hold the stream fixed and walk through the transition to a capped search.
    for exponent in range(54, 62):
        high = 1 << exponent
        cases.append(dict(reduced, program=dict(reduced["program"], hi=high, fail_at=high+1)))
    assert reduced in cases
    examples = []
    for case in cases:
        trace = oracle.record(case["program"], case["seed"], case["budget"])["trace"]
        examples.append(dict(case=case, callbacks=len(trace), improvements=validate(trace),
                             final=trace[-1]["draws"]))
    if {x["improvements"] == 500 for x in examples} != {False, True}:
        raise ValueError("missing a side of the improvement limit")
    return dict(hegeltest=source["hegeltest"], libhegel=source["libhegel"], examples=examples)


if __name__ == "__main__":
    print(json.dumps(campaign(), indent=2))
