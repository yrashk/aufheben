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


def divergence(p):
    from hegel.runner import with_output_override
    calls, lines = [], []
    integer = g.integers(0, p["hi"])

    def prop(tc):
        action = p["actions"][len(calls)]
        seen = []
        calls.append(seen)
        for sibling in p["path"]:
            seen.append(tc.draw(integer))
            for _ in range(sibling):
                tc.clone()
            tc = tc.clone()
        for _ in range(p["width"] if action == "end" else p["cut"]):
            seen.append(tc.draw(integer))
        if action == "reject":
            tc.assume(False)
        elif action == "pass":
            return
        elif action.startswith("clone"):
            child = tc.clone()
            seen.append("cloned")
            if action == "clone_draw":
                seen.append(child.draw(integer))
            elif action == "clone_parent":
                seen.append(tc.draw(integer))
            elif action == "clone_return":
                return
        elif action != "fail":
            gen = {"end": integer, "bounds": g.integers(-8, -1), "kind": g.booleans()}[action]
            seen.append(tc.draw(gen))
        raise KeyError("reproduced")

    with with_output_override(lines.append):
        try:
            h.run(prop, database=None, seed=p["seed"], test_cases=p["budget"],
                  verbosity=h.Verbosity.quiet if p["quiet"] else h.Verbosity.normal,
                  reproduce_blob=p["blob"])
        except h.DidNotReproduce:
            status = "miss"
        except KeyError as error:
            status = list(error.args)
        else:
            status = "returned"
    return dict(calls=calls, lines=lines, status=status)


def list_sum(request):
    p = request["program"]
    calls, reached = [], []
    gen = g.lists(g.integers(p["lo"], p["hi"]), min_size=p["minimum"], max_size=p["maximum"])

    def prop(tc):
        # An interrupted draw enters the callback but delivers no value.
        calls.append([])
        xs = tc.draw(gen)
        calls[-1].append(xs)
        reached.append(False)
        if "multiple_of" in p:
            tc.assume(sum(xs) % p["multiple_of"] == 0)
        reached[-1] = True
        if "fail_at" in p and sum(xs) >= p["fail_at"] and ("fail_through" not in p or sum(xs) <= p["fail_through"]):
            raise KeyError(xs)

    try:
        h.run(prop, database=None, seed=request.get("seed", 0), test_cases=request.get("budget", 1),
              suppress_health_check=[h.HealthCheck.filter_too_much] if p.get("suppress_filter") else [],
              reproduce_blob=request.get("blob"), phases=[h.Phase.generate, h.Phase.shrink])
    except h.FailedHealthCheck as error:
        if error.health_check != h.HealthCheck.filter_too_much:
            raise
        status = "filter_too_much"
    except h.Unsatisfiable:
        status = "unsatisfiable"
    except h.DidNotReproduce:
        status = "miss"
    except KeyError as error:
        status = list(error.args)
    else:
        status = "returned"
    if request.get("observe_rejection"):
        return dict(calls=calls, reached_assertion=reached, status=status)
    return dict(calls=calls, status=status)


def tuple_calls(request):
    def build(p):
        kind = p["kind"]
        if kind == "tuple":
            return g.tuples(*(build(child) for child in p["parts"]))
        if kind == "weighted":
            return g.weighted_booleans(p["p"])
        gen = g.integers(p["lo"], p["hi"])
        if kind == "affine":
            return gen.map(lambda x: x * p["scale"] + p["offset"])
        if kind != "integer":
            raise ValueError(kind)
        return gen

    calls = []
    p = request["program"]
    gen = build(p)

    def bound(x):
        return tuple(map(bound, x)) if isinstance(x, list) else x

    def prop(tc):
        value = tc.draw(gen)
        calls.append([value])
        if "blob" in request and ("fail_at" not in p or
                bound(p["fail_at"]) <= value <= bound(p.get("fail_through", value))):
            raise KeyError(value)

    try:
        h.run(prop, database=None, seed=request.get("seed", 0), test_cases=request.get("budget", 1),
              reproduce_blob=request.get("blob"), phases=[h.Phase.generate])
    except h.DidNotReproduce:
        status = "miss"
    except KeyError as error:
        status = list(error.args)
    else:
        status = "returned"
    return dict(calls=calls, status=status)


def affine(request):
    p = request["program"]
    calls = []
    gen = g.integers(p["lo"], p["hi"])
    if p["kind"] == "affine":
        gen = gen.map(lambda x: p["scale"] * x + p["offset"])

    def prop(tc):
        y = tc.draw(gen)
        calls.append([y])
        if p.get("even_only"):
            tc.assume(y % 2 == 0)
        if "multiple_of" in p:
            tc.assume(y % p["multiple_of"] == 0)
        if "fail_at" in p and p["fail_at"] <= y <= p.get("fail_through", y):
            raise KeyError(y)

    try:
        h.run(prop, database=None, seed=request.get("seed", 0), test_cases=request.get("budget", 1),
              suppress_health_check=[h.HealthCheck.filter_too_much] if p.get("suppress_filter") else [],
              reproduce_blob=request.get("blob"), phases=[h.Phase.generate, h.Phase.shrink])
    except h.errors.FailedHealthCheck as error:
        if error.health_check != h.HealthCheck.filter_too_much:
            raise
        status = "filter_too_much"
    except h.errors.Unsatisfiable:
        status = "unsatisfiable"
    except h.DidNotReproduce:
        status = "miss"
    except KeyError as error:
        status = list(error.args)
    else:
        status = "returned"
    return dict(calls=calls, status=status)


def dependent(request):
    p = request["program"]
    calls = []
    reached = []
    integers = g.integers(p["lo"], p["hi"])

    def prop(tc):
        values = []
        calls.append(values)
        values.append(tc.draw(integers))
        values.append(tc.draw(integers))
        x = tc.draw(g.integers(min(values), max(values)))
        values.append(x)
        reached.append(False)
        tc.assume(not p.get("even_only") or x % 2 == 0)
        tc.assume(x % p.get("multiple_of", 1) == 0)
        reached[-1] = True
        if "fail_at" in p and p["fail_at"] <= x <= p.get("fail_through", x):
            raise AssertionError("interval")

    try:
        h.run(prop, database=None, seed=request.get("seed", 0), test_cases=request.get("budget", 1),
              suppress_health_check=[h.HealthCheck.filter_too_much] if p.get("suppress_filter") else [],
              reproduce_blob=request.get("blob"))
    except h.errors.FailedHealthCheck as error:
        if error.health_check != h.HealthCheck.filter_too_much:
            raise
        status = "filter_too_much"
    except h.errors.Unsatisfiable:
        status = "unsatisfiable"
    except h.DidNotReproduce:
        status = "miss"
    except AssertionError as exc:
        if exc.args != ("interval",):
            raise
        status = "failure"
    else:
        status = "returned"
    if request.get("observe_rejection"):
        return dict(calls=calls, reached_assertion=reached, status=status)
    return dict(calls=calls, status=status)


if __name__ == "__main__":
    for line in sys.stdin:
        program = json.loads(line)
        check = divergence if "actions" in program else replay
        if program.get("program", {}).get("kind") == "dependent":
            check = dependent
        elif program.get("program", {}).get("kind") in ("integer", "affine"):
            check = affine
        elif program.get("program", {}).get("kind") == "tuple":
            check = tuple_calls
        elif program.get("program", {}).get("kind") == "list":
            check = list_sum
        print(json.dumps(check(program)), flush=True)
