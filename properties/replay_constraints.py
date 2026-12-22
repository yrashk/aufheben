"""Change one constraint per replay while preserving the program's choice types."""
import argparse
from contextlib import ExitStack
import json
from pathlib import Path
import shlex
import subprocess

from conformance import difference, request
from mixed_campaign import payload, programs, reference


def changes(part):
    """A superset of the original domain and a disjoint domain."""
    kind = part["kind"]
    if kind == "integer":
        hi = part["hi"]
        return dict(hi=hi+1), dict(lo=hi+1, hi=hi+2)
    if kind == "float":
        return dict(lo=-16., hi=16.), dict(lo=32., hi=64.)
    if kind == "binary":
        n = part["maximum"] + 1
        return dict(maximum=n), dict(minimum=n, maximum=n)
    if kind == "text":
        return dict(alphabet=part["alphabet"]+"Ж"), dict(alphabet="Ж", minimum=1,
                                                           maximum=max(1, part["maximum"]))
    raise ValueError(kind)


def generate(seed, count):
    import reference as ref
    from hegel.errors import DidNotReproduce
    versions = ref.corpus(seeds=())
    cases = []
    for item in programs(seed, count):
        event, blob = reference(item)
        variants = []
        parts = item["program"]["parts"]
        for index, part in enumerate(parts):
            if part["kind"] == "boolean":
                continue
            for accepts, patch in zip((True, False), changes(part)):
                updated = parts.copy()
                updated[index] = dict(part, **patch)
                changed = dict(item, program=dict(kind="tuple", parts=updated))
                try:
                    result, _ = reference(changed, blob)
                except DidNotReproduce:
                    if accepts:
                        raise
                else:
                    if not accepts or difference(event["draws"], result["draws"]):
                        raise ValueError(("unexpected reference replay", changed, result))
                variant = dict(index=index, patch=ref.encode(patch), accepts=accepts)
                if accepts:
                    # Rust replay omits nodes. Get the new constraints from
                    # an independent Rust generation under the changed bounds.
                    fresh, _ = reference(changed)
                    variant["constraints"] = fresh["choice_nodes"][index]["constraints"]
                variants.append(variant)
        cases.append(dict(ref.encode(item), blob=blob, event=event, variants=variants))
    return dict(seed=seed, hegeltest=versions["hegeltest"], libhegel=versions["libhegel"],
                cases=cases)


def verify(worker, case):
    parts = case["program"]["parts"]
    # A worker which rejects the whole program cannot pass the rejection tests.
    original = request(worker, dict(op="replay", program=case["program"], blob=case["blob"]))
    diff = difference(case["event"], original.get("event"))
    if diff:
        raise ValueError(("original", case["seed"], diff))
    for variant in case["variants"]:
        i = variant["index"]
        updated = parts.copy()
        updated[i] = dict(parts[i], **variant["patch"])
        program = dict(kind="tuple", parts=updated)
        response = request(worker, dict(op="replay", program=program, blob=case["blob"]))
        where = (case["seed"], parts[i], variant)
        if not variant["accepts"]:
            if not response.get("error") or "event" in response:
                raise ValueError(("accepted incompatible choices", where, response))
            continue
        event = response.get("event")
        if not event:
            raise ValueError(("rejected compatible choices", where, response))
        constraints = variant["constraints"]
        nodes = case["event"]["choice_nodes"].copy()
        if not difference(nodes[i]["constraints"], constraints):
            raise ValueError(("ignored constraint change", where))
        nodes[i] = dict(nodes[i], constraints=constraints)
        diff = difference(dict(case["event"], choice_nodes=nodes), event)
        if diff or payload(response["blob"]) != payload(case["blob"]):
            raise ValueError(("changed choices", where, diff))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--offline", type=Path)
    mode.add_argument("--seed", type=int)
    parser.add_argument("--cases", type=int, default=16)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--worker", action="append", required=True)
    args = parser.parse_args()
    if args.offline and args.out:
        parser.error("offline runs cannot overwrite the oracle")
    data = json.loads(args.offline.read_text()) if args.offline else generate(args.seed, args.cases)
    if not data["cases"]:
        parser.error("no inputs")
    if args.out:
        args.out.write_text(json.dumps(data, indent=2, ensure_ascii=False)+"\n")
    with ExitStack() as stack:
        workers = [stack.enter_context(subprocess.Popen(shlex.split(cmd), stdin=-1, stdout=-1,
                                                         text=True)) for cmd in args.worker]
        for case in data["cases"]:
            for cmd, worker in zip(args.worker, workers):
                try:
                    verify(worker, case)
                except Exception as error:
                    error.add_note(cmd)
                    raise
        for worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError("worker exited unsuccessfully")
    print(len(data["cases"]), "programs,", sum(len(c["variants"]) for c in data["cases"]),
          "changed constraints,", len(workers), "workers")


if __name__ == "__main__":
    main()
