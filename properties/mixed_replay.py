"""Produce deterministic mixed-type failure tapes for independent replay."""
import base64
import json
from pathlib import Path

import oracle
import reference as ref


def corpus():
    versions = ref.corpus(seeds=())
    runs = []
    for n in (1, 32):
        g = ref.g
        generator = g.tuples(g.floats(0.5, 1.5, width=32),
                             g.binary(min_size=n, max_size=n),
                             g.text("🙂", min_size=n, max_size=n))
        # Every tuple compares >= the empty tuple. Let Hegel shrink it.
        predicate = dict(kind="tuple", fail_at=())
        result = ref.record(predicate, 42, generator=generator, budget=1)["result"]
        blob = result["blob"]
        replay = ref.record(predicate, 42, blob, generator=generator, budget=1)
        if replay["result"]["draws"] != result["draws"] or len(replay["trace"]) != 1:
            raise ValueError("inconsistent reference replay")
        prefix = base64.b64decode(blob, validate=True)[0]
        runs.append(dict(length=n, blob=blob, prefix=prefix, draws=oracle.portable(result["draws"][0])))
    if [r["prefix"] for r in runs] != [0, 1]:
        raise ValueError("expected raw and zlib failure tapes")
    return dict(hegeltest=versions["hegeltest"], libhegel=versions["libhegel"], runs=runs)


if __name__ == "__main__":
    path = Path(__file__).parent / "reports/mixed-replay.json"
    path.write_text(json.dumps(corpus(), ensure_ascii=False, indent=2) + "\n")
