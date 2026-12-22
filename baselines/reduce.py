"""Reduce a same-core list discrepancy without modifying the frozen oracle."""

import argparse
from contextlib import ExitStack
import json
from pathlib import Path
import subprocess

from run import peer_case, SHARED_CORE, version, DEFAULT, HERE, PEERS, command, difference, request


def candidates(case):
    p = case["program"]
    if "fail_at" in p:
        yield dict(case, program={k: v for k, v in p.items() if k != "fail_at"})
    for k, start in (("budget", 1), ("seed", 0)):
        for n in range(start, min(case[k], 64)):
            yield dict(case, **{k: n})
    for k in ("minimum", "maximum", "lo", "hi", "fail_at"):
        if k not in p:
            continue
        sign = 1 if p[k] > 0 else -1
        for n in range(abs(p[k])):
            q = dict(p, **{k: sign * n})
            if q["minimum"] <= q["maximum"] and q["lo"] <= q["hi"]:
                yield dict(case, program=q)


def reduce_case(initial, compare):
    case = initial
    while True:
        for candidate in candidates(case):
            if compare(candidate):
                case = candidate
                break
        else:
            return case


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("name", choices=sorted(PEERS))
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    args = parser.parse_args()
    cache = args.cache.resolve()
    names = [args.name, PEERS[args.name]]
    stem = "-vs-".join(names)
    directory = HERE / "reports"
    report = json.loads((directory / (stem + ".json")).read_text())
    element = args.name == "ocaml"
    key = "run/list/.trace[].draws[]" + ("[]" if element else ".length")
    source = report["witnesses"][key]["request"]
    with ExitStack() as stack:
        processes = []
        for name in names:
            worker = stack.enter_context(
                subprocess.Popen(command(name, cache), cwd=cache, text=True, stdin=-1, stdout=-1)
            )
            identity = json.loads(worker.stdout.readline())
            if name in SHARED_CORE:
                identity.setdefault("core", version(name))
            if identity["core"] != report["identity"]["core"]:
                raise ValueError(identity)
            processes.append(worker)

        def compare(case):
            left = request(processes[0], case)
            right = request(processes[1], peer_case(args.name, case))
            if "error" in left or "error" in right:
                raise RuntimeError((case, left, right))
            diff = difference(left, right)
            if not diff or left["status"] != right["status"]:
                return None
            if element:
                if ".draws[0][" not in diff[0]:
                    return None
            elif not diff[0].endswith(".draws[0].length"):
                return None
            index = int(diff[0].split("[")[1].split("]")[0])
            return dict(
                field=diff[0],
                **{"values" if element else "lengths": dict(zip(names, diff[1:]))},
                events={name: run["trace"][index] for name, run in zip(names, (left, right))},
                status=left["status"],
                calls=dict(zip(names, (len(left["trace"]), len(right["trace"])))),
            )

        if not compare(source):
            raise RuntimeError("original difference did not reproduce")
        case = reduce_case(source, compare)
        finding = compare(case)
        if not finding or finding != compare(case) or any(map(compare, candidates(case))):
            raise RuntimeError("unstable or reducible discrepancy")
        for worker in processes:
            worker.stdin.close()
            if worker.wait(timeout=30):
                raise RuntimeError("worker failed")
        result = dict(core=identity["core"], original=source, reduced=case, **finding)
        (directory / (stem + "-reduced.json")).write_text(json.dumps(result, indent=2) + "\n")
        print(result)


if __name__ == "__main__":
    main()
