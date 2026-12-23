"""Check unshrunk failures, both tape envelopes and missing choices."""
import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stderr
import hashlib
import io
import json
from pathlib import Path
import shlex
import subprocess

from conformance import difference, request
from mixed_campaign import check, check_envelopes, payload, prefix_payload, reference
from oracle import validate_address, validate_float, validate_sized
from recheck import cases, h, ref


def probe(case):
    p = case["program"]
    if p["kind"] not in ("ipv4", "ipv6", "uuid", "binary", "text", "characters", "float"):
        raise ValueError("expected an address, UUID, byte, text or float program")
    original = dict(program=p, seed=case["seed"])
    event, blob = reference(original)
    validate = validate_sized if p["kind"] in ("binary", "text", "characters") else validate_address
    generated = dict(event, phase="generate", verdict="pass")
    if p["kind"] == "float":
        validate_float(p, generated, payload(blob))
    else:
        validate(p, generated)
    replayed, _ = reference(original, blob)
    if difference(event["draws"], replayed["draws"]):
        raise ValueError(("reference replay", original))
    n = len(event["choice_nodes"])
    if not n:
        return ref.encode(dict(original, event=event, blob=blob, short=None))
    raw = prefix_payload(payload(blob), n - 1)
    short = base64.b64encode(bytes([0]) + raw).decode()
    with redirect_stderr(io.StringIO()):
        try:
            reference(original, short)
        except h.errors.DidNotReproduce:
            pass
        else:
            raise ValueError(("reference accepted a short tape", original))
    return ref.encode(dict(original, event=event, blob=blob, short=short))


def verify(worker, item):
    case = dict(program=item["program"], seed=item["seed"])
    # check and check_envelopes require byte equality of decoded payloads.
    # The oracle already consumed these exact bytes in probe().
    check(worker, case, item["event"], item["blob"])
    check_envelopes(worker, item)
    if item["short"] is None:
        return
    reply = request(worker, dict(op="replay", program=item["program"], blob=item["short"]))
    if not reply.get("error") or "event" in reply:
        raise ValueError(("missing final choice", case, reply))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path, nargs="+")
    parser.add_argument("--worker", nargs=2, action="append", required=True, metavar=("ID", "CMD"))
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=1, help="maximum simultaneous worker processes")
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    workers = dict(args.worker)
    if len(workers) != len(args.worker):
        parser.error("repeated worker")
    results = dict(revision=subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
                   hegeltest=h.__version__, libhegel=h._native.version(), sources={}, workers={})
    items = []
    for path in args.reports:
        raw = path.read_bytes()
        data = json.loads(raw)
        if path.name in results["sources"] or any(data[k] != results[k] for k in ("hegeltest", "libhegel")):
            parser.error("duplicate source or different reference version")
        start = len(items)
        items.extend(probe(case) for _, case in cases(data, None))
        if len(items) == start:
            parser.error("empty campaign")
        results["sources"][path.name] = dict(start=start, count=len(items)-start,
                                             sha256=hashlib.sha256(raw).hexdigest())

    # Hegel and its stderr redirection stay on the main thread. Each
    # native process sees the complete sequence in the original order.
    def compare(key):
        command = workers[key]
        row = dict(matched=0)
        with subprocess.Popen(shlex.split(command), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              text=True) as worker:
            for index, item in enumerate(items):
                try:
                    verify(worker, item)
                except ValueError as e:
                    row.setdefault("first", dict(index=index, error=str(e)))
                else:
                    row["matched"] += 1
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(command)
        print(key, row["matched"], "/", len(items), str(row.get("first", ""))[:180], flush=True)
        return key, row

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results["workers"] = dict(pool.map(compare, workers))
    args.out.write_text(json.dumps(results, indent=2, sort_keys=True) + "\n")
    if any("first" in row for row in results["workers"].values()):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
