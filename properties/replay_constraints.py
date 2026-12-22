"""Change one constraint per replay while preserving the program's choice types."""
import argparse
import base64
from contextlib import ExitStack
import json
from pathlib import Path
import shlex
import struct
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


def overlap_changes(part, value):
    """Move each interval past one endpoint. Both edits retain some original values."""
    kind = part["kind"]
    if kind == "integer":
        lo, hi = part["lo"], part["hi"]
        x = int(value[1]) if isinstance(value, list) else value
        low, high = "lo", "hi"
    elif kind in ("binary", "text"):
        lo, hi = part["minimum"], part["maximum"]
        x = len(base64.b64decode(value[1], validate=True)) if kind == "binary" else len(value)
        low, high = "minimum", "maximum"
    else:
        return ()
    if lo == hi:
        return ()
    mid = (lo+hi)//2
    left = {high: mid}
    right = {low: mid+1, high: hi+1}
    return (left, right) if x <= mid else (right, left)


def float_changes(part, value):
    """Partition [-1, 1] between the two IEEE zeros using the stored choice sign."""
    if part["kind"] != "float":
        return ()
    negative = value < 0 if isinstance(value, float) else value == ["float", ["integer", str(2**63)]]
    left = dict(lo=-1., hi=-0.)
    right = dict(lo=0., hi=1.)
    return (left, right) if negative else (right, left)


def width_edit(part, raw):
    """A narrower draw disallows nonzero magnitudes below its least subnormal."""
    target = 96 - part["width"]
    too_small = target == 32 and isinstance(raw, float) and 0 < abs(raw) < 2.0**-149
    return not too_small, dict(width=target)


def project_unbounded(raw, width):
    """Calculate callback bits from an unbounded raw choice without invoking a worker."""
    if isinstance(raw, list):
        # Infinity, NaN payloads and negative zero are already bit-tagged.
        tag, bits = raw
        if tag != "float":
            raise ValueError("expected float tag")
        n = int(bits[1]) if isinstance(bits, list) else bits
        return ["f64", f"{n:016x}"]
    if width == 32:
        try:
            packed = struct.pack(">f", raw)
        except OverflowError:
            # The core maps the significand fraction into the finite f32 interval.
            mask = (1 << 52) - 1
            mantissa = int.from_bytes(struct.pack(">d", raw), "big") & mask
            limit = float.fromhex("0x1.fffffep127")
            packed = struct.pack(">f", -limit + 2 * limit * (mantissa / mask))
        raw, = struct.unpack(">f", packed)
    return ["f64", struct.pack(">d", raw).hex()]


def generate(seed, count, overlap=False, float_split=False, width_change=False):
    import reference as ref
    from hegel.errors import DidNotReproduce
    versions = ref.corpus(seeds=())
    cases = []
    items = programs(seed, count, unbounded=width_change, repeated=width_change)
    if width_change:
        # Keep the generated pairs and replace the mixed campaign's controls.
        items = items[:count]
        for width in (32, 64):
            for child_seed in (0, 1, 2, 25, 77, 84, 203):
                parts = [dict(kind="float", width=width), dict(kind="boolean")]
                items.append(dict(program=dict(kind="tuple", parts=parts), seed=child_seed))
    if float_split:
        for item in items:
            for part in item["program"]["parts"]:
                if part["kind"] == "float":
                    part.update(lo=-1., hi=1.)
        # Force both signs independently of the random draw distribution.
        for width in (32, 64):
            for zero in (-0., 0.):
                parts = [dict(kind="float", width=width, lo=zero, hi=zero), dict(kind="boolean")]
                items.append(dict(program=dict(kind="tuple", parts=parts), seed=0))
    for item in items:
        event, blob = reference(item)
        variants = []
        parts = item["program"]["parts"]
        for index, part in enumerate(parts):
            if part["kind"] == "boolean":
                continue
            raw = event["choice_nodes"][index]["value"]
            if width_change:
                if part["kind"] != "float":
                    continue
                variants_to_check = [width_edit(part, raw)]
            elif float_split:
                variants_to_check = zip((True, False), float_changes(part, raw))
            elif overlap:
                edits = overlap_changes(part, event["draws"][0][index])
                variants_to_check = zip((True, False), edits)
            else:
                variants_to_check = zip((True, False), changes(part), strict=True)
            for accepts, patch in variants_to_check:
                updated = parts.copy()
                updated[index] = dict(part, **patch)
                changed = dict(item, program=dict(kind="tuple", parts=updated))
                try:
                    result, _ = reference(changed, blob)
                except DidNotReproduce:
                    if accepts:
                        raise
                else:
                    projected = event["draws"][0].copy()
                    if width_change:
                        projected[index] = project_unbounded(raw, patch["width"])
                    if not accepts or difference([projected], result["draws"]):
                        raise ValueError(("unexpected reference replay", changed, result))
                variant = dict(index=index, patch=ref.encode(patch), accepts=accepts)
                if accepts:
                    # Rust replay omits nodes. Get the new constraints from
                    # an independent Rust generation under the changed bounds.
                    fresh, _ = reference(changed)
                    if width_change:
                        variant["projection"] = projected[index]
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
        draws = case["event"]["draws"][0].copy()
        if "projection" in variant:
            draws[i] = variant["projection"]
        diff = difference(dict(case["event"], choice_nodes=nodes, draws=[draws]), event)
        if diff or payload(response["blob"]) != payload(case["blob"]):
            raise ValueError(("changed choices", where, diff))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--offline", type=Path)
    mode.add_argument("--seed", type=int)
    parser.add_argument("--cases", type=int, default=16)
    edits = parser.add_mutually_exclusive_group()
    edits.add_argument("--width-change", action="store_true", help="switch one float width on each replay")
    edits.add_argument("--float-split", action="store_true", help="split float bounds by the sign of zero")
    edits.add_argument("--overlap", action="store_true", help="split integer and size ranges at their midpoints")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--worker", action="append", required=True)
    args = parser.parse_args()
    if args.offline and (args.out or args.overlap or args.float_split or args.width_change):
        parser.error("offline runs use only the saved variants")
    data = json.loads(args.offline.read_text()) if args.offline else generate(args.seed, args.cases, args.overlap, args.float_split, args.width_change)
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
