"""Expose the difference between reported acceptances and final pairs (F157)."""
import json

import oracle


def campaign():
    examples = []
    for limit in range(1, 11):
        p = dict(kind="list", minimum=2, maximum=2, lo=0, hi=5, fail_at=limit)
        case = dict(program=p, seed=0, budget=32)
        run = oracle.record(p, case["seed"], case["budget"])
        trace = run["trace"]
        initial = next(e for e in trace if e["verdict"] == "fail")
        final, = run["result"]["draws"]
        if final != [max(0, limit-5), min(5, limit)]:
            raise ValueError("unexpected minimum for the 0 through 5 interval")
        appearances = [i+1 for i, e in enumerate(trace[:-1]) if e["draws"] == [final]]
        accepted = [i+1 for i, e in enumerate(trace) if e.get("accepted")]
        examples.append(dict(case=case, callbacks=len(trace), initial=initial["draws"][0],
                             accepted_callbacks=accepted, final=final,
                             prior_callbacks_with_final_pair=appearances))
    return dict(hegeltest=oracle.h.__version__, libhegel=oracle.h._native.version(), examples=examples)


if __name__ == "__main__":
    print(json.dumps(campaign(), indent=2))
