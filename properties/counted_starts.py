"""Find independent seeds covering every possible three-element starting tape."""
import argparse
from itertools import product
import json
from pathlib import Path

import reference as ref


def generate(seed):
    versions = ref.corpus(seeds=())
    inputs = []
    for sized in (False, True):
        p = dict(kind="counted", lo=0, hi=3, sized=sized, multiple_of=3,
                 fail_at=2, fail_through=3)
        missing = set(product(range(2 if sized else 4), repeat=3))
        # Only inspect generation. No shrink result or candidate participates
        # in selecting a seed. A single-case budget starts with a random draw.
        for offset in range(10000):
            inner = (seed + offset) % 2**64
            run = ref.record(p, inner, budget=1, phases=[ref.h.Phase.generate])
            n, *xs = run["trace"][0]["draws"]
            if n == 3 and tuple(xs) in missing:
                missing.remove(tuple(xs))
                inputs.append(dict(program=p, seed=inner, budget=1))
                if not missing:
                    break
        if missing:
            raise ValueError(("missing starts", sized, sorted(missing)))
    return dict(hegeltest=versions["hegeltest"], libhegel=versions["libhegel"],
                seed=seed, batches=[dict(family="counted-three", inputs=inputs, findings=[])])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.write_text(json.dumps(generate(args.seed), indent=2)+"\n")
