"""Run from implementations/lua with PYTHONPATH=../../properties in the oracle environment."""
import json
import subprocess
import oracle
from list_prefix import canonical, oracle_check
import reference as ref

integer = dict(kind="integer", lo=-128, hi=256)
programs = [
    integer, dict(integer, lo=-1000000, hi=1000000), dict(integer, even_only=True),
    dict(integer, lo=1, hi=1, multiple_of=2),
    dict(integer, lo=1, hi=1, multiple_of=2, suppress_filter=True),
    dict(kind="boolean"), dict(kind="weighted", p=0.25), dict(kind="weighted", p=1.0),
    dict(kind="constant", value=False), dict(kind="sample", values=[-4, 0, 7]),
    dict(integer, kind="affine", scale=-1, offset=10),
    dict(integer, kind="dependent"),
    dict(kind="branch", parts=[integer, dict(kind="boolean")]),
    dict(kind="tuple", parts=[integer, dict(kind="boolean")]),
    dict(kind="counted", lo=0, hi=10, sized=True),
]

def main():
    proc = subprocess.Popen(["lua", "worker.lua"], text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    def send(**request):
        print(json.dumps(request), file=proc.stdin, flush=True)
        return json.loads(proc.stdout.readline())
    tests = 0
    try:
        for seed, budget in [(7, 1), (42, 2), (220039, 9), (4151323, 10)]:
            for p in programs:
                reference = oracle.record(p, seed, budget)
                actual = send(program=p, seed=seed, budget=budget)
                expected = {k: reference[k] for k in ("result", "trace")}
                assert json.dumps(actual, sort_keys=True) == json.dumps(expected, sort_keys=True), (p, seed, budget, str(actual)[:300], str(expected)[:300])
                tests += 1
        # A single observation catches dkjson rounding even when the verdict
        # is unchanged. The eleventh case exercises the repeated-choice pass.
        for p, seed, budget in [
            *((dict(kind="list", minimum=2, maximum=2, lo=x, hi=x, multiple_of=3), 0, 1)
              for x in [2**62+2, -(2**62+2)]),
            (dict(kind="weighted", p=1 - 2**-35), 0, 1),
            (dict(kind="sequence", minimum=0, maximum=2, element=dict(kind="constant", value=1)), 0, 11),
            (dict(kind="dependent", lo=-41, hi=-6), 15755411201416475423, 11),
        ]:
            run = oracle.record(p, seed, budget)
            actual = send(program=p, seed=ref.encode(seed), budget=budget)
            expected = {k: run[k] for k in ("result", "trace")}
            assert len(run["trace"]) == budget
            assert json.dumps(actual, sort_keys=True) == json.dumps(expected, sort_keys=True)
            tests += 1
        # F281 and F282 isolate reduction and narrow sampling respectively.
        for p in [dict(kind="integer", lo=1, hi=3, fail_at=2),
                  dict(kind="integer", lo=2**53, hi=2**53+1)]:
            run = oracle.record(p, 0, 1)
            actual = send(program=p, seed=0, budget=1)
            expected = {k: run[k] for k in ("result", "trace")}
            assert json.dumps(actual, sort_keys=True) == json.dumps(expected, sort_keys=True)
            tests += 1
        for threshold in (0, 1, 7, 37):
            p = dict(integer, fail_at=threshold)
            result = oracle.record(p, 23, 60)["result"]
            assert result["draws"] == [threshold]
            for change in (0, 1):
                r = send(op="replay", program=dict(p, fail_at=threshold+change), blob=result["blob"])
                assert r["event"]["draws"] == [threshold]
                assert r["event"]["verdict"] == ("pass" if change else "fail")
                assert r["blob"] == result["blob"]
        for x in [2**62+2, -(2**62+2)]:
            blob = canonical((x, x))
            p = dict(kind="list", minimum=2, maximum=2, lo=x, hi=x, multiple_of=3, fail_at=0)
            for program in (p, dict(p, fail_through=1)):
                fails = x > 0 and "fail_through" not in program
                oracle_check(program, 0, blob, [[x, x]] if fails else None)
                replay = send(op="replay", program=program, blob=blob)
                assert replay["event"]["draws"] == [[x, x]] and replay["blob"] == blob
                assert replay["event"]["verdict"] == ("fail" if fails else "pass")
        print(tests, "matching searches and 12 replay verdicts")
    finally:
        proc.stdin.close()
        proc.wait()

if __name__ == "__main__":
    main()
