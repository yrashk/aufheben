"""Exercise the same public calls under isolated upstream and native imports."""
import json
from pathlib import Path
import sys

if sys.flags.no_site:
    local = Path(__file__).resolve().parents[1] / "implementations/python"
    sys.path.insert(0, str(local))
elif not sys.flags.isolated:
    raise RuntimeError("use -I for the original or -S for the native package")

import hegel as h
from hegel import generators as g

if sys.flags.no_site:
    if Path(h.__file__).resolve().parent != local / "hegel":
        raise RuntimeError("wrong native package")
elif (h.__version__, h._native.version()) != ("0.6.1", "0.53.8"):
    raise RuntimeError("wrong original package")


def replay(p):
    calls, hints = [], []
    visits = {}
    schedule = dict(p["schedule"])
    gen = g.integers(p["lo"], p["hi"]).map(lambda x: p["scale"] * x + p["offset"])

    def prop(tc):
        y = tc.draw(gen, name="reading")
        i = visits[y] = visits.get(y, 0) + 1
        step = schedule[y][i-1]
        calls.append([y, step])
        tc.assume(step != "reject")
        if step == "key":
            raise KeyError(y)
        if step == "value":
            raise ValueError(y)

    def hint(blob):
        hints.append(blob)
        return "saved " + blob

    try:
        h.run(prop, database=None, seed=p["seed"], test_cases=p["budget"],
              reproduce_blob=p["blobs"], reproducer=hint, print_blob=p["print_blob"])
    except h.DidNotReproduce:
        status, errors = "fixed", []
    except h.MultipleFailures as group:
        status, errors = "group", group.exceptions
    except (KeyError, ValueError) as error:
        status, errors = "single", [error]
    else:
        status, errors = "returned", []
    return dict(calls=calls, hints=hints, status=status,
                errors=[[type(e).__name__, list(e.args), getattr(e, "__notes__", [])] for e in errors])


if __name__ == "__main__":
    for line in sys.stdin:
        print(json.dumps(replay(json.loads(line))), flush=True)
