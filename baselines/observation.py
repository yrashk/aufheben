"""Independent single-draw check of Python's two observation channels."""
import json
import os
import sys
from importlib.metadata import version
from pathlib import Path

if not sys.flags.isolated:
    raise RuntimeError("run with python -I observation.py")
os.environ["HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES"] = "1"
import hegel as h
from hegel import generators as g


def probe(n):
    observations, draws = [], []
    with h.observe(observations.append):
        h.run(lambda tc: draws.append(tc.draw(g.integers(n, n))),
              seed=1, test_cases=1, database=None, phases=[h.Phase.generate],
              observability_phases=[h.Phase.generate])
    case, = [o for o in observations if isinstance(o, h.TestCaseObservation)]
    actual, = draws
    argument = case.arguments["draw_1"]
    node, = case.metadata.choice_nodes
    wire = ["integer", str(n)] if abs(n) >= 2**63 else n
    if type(actual) is not int or actual != n or json.dumps(node["value"]) != json.dumps(wire):
        raise ValueError((n, actual, node))
    return dict(choice=wire, argument=argument, argument_type=type(argument).__name__,
                numeric_match=argument == actual)


if __name__ == "__main__":
    if version("hegeltest") != "0.6.1" or h._native.version() != "0.53.8":
        raise RuntimeError("unexpected reference version")
    cases = [probe(n) for n in (2**63-1, 2**63, 2**63+1, -2**63-1, 2**64-1)]
    output = Path(__file__).parent / "reports/python-observation.json"
    output.write_text(json.dumps(cases, indent=2) + "\n")
    print(sum(not c["numeric_match"] for c in cases), "rounded arguments")
    sys.exit(any(not c["numeric_match"] for c in cases))
