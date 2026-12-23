"""Replay the last valid host and its out-of-range neighbor for each network."""
import argparse
import base64
from contextlib import redirect_stderr
import io
import json
from pathlib import Path
import shlex
import subprocess

from conformance import difference, request
from mixed_campaign import payload, reference
from oracle import V4_NETWORKS, V6_NETWORKS, validate_address
from pair_replay import body
from reference import encode, h


def tape(xs):
    return base64.b64encode(bytes([0]) + body(xs)).decode()


def probes():
    for family, networks in (("ipv4", V4_NETWORKS), ("ipv6", V6_NETWORKS)):
        p = dict(kind=family)
        if family == "ipv6":
            p["mixed"] = False
        for index, network in enumerate(networks):
            limit = network.num_addresses - 1
            values = [1, index, limit]
            blob = tape(values)
            bad = tape([1, index, limit + 1])
            case = dict(program=p, seed=0)
            replayed, _ = reference(case, blob)
            nodes = [dict(type="integer", value=x, was_forced=False,
                          constraints=dict(min_value=0, max_value=hi, shrink_towards=0, weights=None))
                     for x, hi in zip(values, (1, len(networks)-1, limit))]
            event = dict(replayed, phase="final", choice_nodes=encode(nodes))
            validate_address(p, dict(event, phase="generate", verdict="pass"))
            with redirect_stderr(io.StringIO()):
                try:
                    reference(case, bad)
                except h.errors.DidNotReproduce:
                    pass
                else:
                    raise ValueError(("reference accepted invalid offset", network))
            yield dict(network=str(network), program=p, blob=blob, invalid=bad, event=event)


def verify(worker, item):
    def replay(blob):
        return request(worker, dict(op="replay", program=item["program"], blob=blob))

    valid = replay(item["blob"])
    diff = difference(item["event"], valid.get("event"))
    if diff or payload(valid["blob"]) != payload(item["blob"]):
        return dict(check="last host", difference=diff, error=valid.get("error"))
    invalid = replay(item["invalid"])
    if not invalid.get("error") or "event" in invalid:
        return dict(check="past last host", actual=invalid)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", action="append", nargs=2, required=True, metavar=("ID", "CMD"))
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error("duplicate worker")
    items = list(probes())
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(), revision=revision,
                  examples=items, workers={})
    for key, cmd in args.worker:
        failures = {}
        with subprocess.Popen(shlex.split(cmd), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              text=True) as worker:
            for item in items:
                failure = verify(worker, item)
                if failure:
                    failures[item["network"]] = failure
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(cmd)
        report["workers"][key] = failures
        print(key, len(items)-len(failures), "/", len(items), list(failures)[:2], flush=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    if any(report["workers"].values()):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
