"""Find improving sorts on either side of the fixed-pair carry (F218)."""
import json

import oracle


def example(hi, threshold, seed, budget):
    p = dict(kind="list", lo=0, hi=hi, minimum=2, maximum=2, fail_at=threshold)
    run = oracle.record(p, seed, budget)
    trace = run["trace"]
    initial = next((e["draws"][0] for e in trace if e["verdict"] == "fail"), None)
    if not initial or not initial[0] > initial[1] > 0:
        return
    accepted = [i for i, e in enumerate(trace) if e.get("accepted")]
    if not accepted or trace[accepted[0]]["draws"] != [initial[::-1]]:
        return
    # No smaller first element can reach threshold, even with a maximal tail.
    minimum = [max(0, threshold - hi), min(hi, threshold)]
    if run["result"]["draws"] != [minimum]:
        raise ValueError((p, seed, run["result"]))
    return dict(case=dict(program=p, seed=seed, budget=budget),
                initial=initial, sorted_at=accepted[0], final=minimum,
                interrupted=[i for i, e in enumerate(trace) if e["verdict"] == "interrupted"],
                callbacks=len(trace))


def campaign():
    examples = []
    for hi in (5, 9, 10, 11, 16, 31, 127, 128, 255, 256):
        for offset in (-2, 0, 1, 3):
            start = 1452692 + hi * 4096 + offset * 512
            for seed in range(start, start + 256):
                found = example(hi, hi + offset, seed, (1, 3, 8, 16)[seed % 4])
                if found:
                    examples.append(found)
                    break
            else:
                raise ValueError(f"No improving sort for {hi=} {offset=}")
    return dict(hegeltest=oracle.h.__version__, libhegel=oracle.h._native.version(), examples=examples)


if __name__ == "__main__":
    print(json.dumps(campaign(), indent=2))
