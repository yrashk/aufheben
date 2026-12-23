"""Check scalar replay against V1 tape variants and the original Rust core."""
import argparse
import base64
from collections import Counter
from contextlib import redirect_stderr
from io import StringIO
import json
import shlex
import subprocess
import zlib

from conformance import request
from mixed_campaign import payload
from recheck import replay_difference
import reference as ref


def variants(raw, p):
    """A canonical scalar tape has one signed integer record."""
    if raw[:6] != b"\1\0\0\0\0\x0a" or len(raw) != 10 + int.from_bytes(raw[6:10], "little"):
        raise ValueError("expected one V1 integer")
    two = b"\2\0\0\0" + raw[4:]
    sign = b"\xff" if raw[-1] >= 128 else b"\0"
    yield "original", raw, None
    value = int.from_bytes(raw[10:], "little", signed=True)
    if value == 0:
        yield "empty-magnitude", raw[:6] + bytes(4), None
    for tag in range(10):
        try:
            data = value.to_bytes(1 << (tag % 5), "little", signed=tag < 5)
        except OverflowError:
            continue
        yield f"legacy-{tag}", raw[:5] + bytes([tag]) + data, None
    yield "empty-clone", two + bytes([5, 0, 0, 0, 0]), None
    if value == 0:
        yield "short-non-ascii", raw[:6] + bytes([2, 0, 0, 0, 252]), ref.h.InvalidArgument
    yield "unused-clone", two + bytes([5]) + raw, None
    yield "requested-clone", bytes([1,0,0,0,5]) + raw, ref.h.DidNotReproduce
    if value == 0:
        for depth in (100, 101):
            nested = two + bytes([5]) + bytes([1,0,0,0,5]) * (depth-1) + raw
            yield f"depth-{depth}", nested, None if depth == 100 else ref.h.InvalidArgument
    yield "truncated-clone", two + bytes([5]) + raw[:-1], ref.h.InvalidArgument
    yield "sign-extension", raw[:6] + (len(raw)-9).to_bytes(4, "little") + raw[10:] + sign, None
    yield "unused", two + b"\1\1", None
    yield "undeclared", raw + b"\xff", None
    if value == 0:
        # The callback reads one integer. The decoder must still validate
        # every declared length. The oracle leaves unused text as raw u32s.
        yield "unused-float", two + b"\x02" + bytes(8), None
        yield "unused-bytes", two + b"\x03" + (2).to_bytes(4, "little") + b"ab", None
        text = two + b"\x04" + (1).to_bytes(4, "little")
        yield "unused-scalar", text + (0x10ffff).to_bytes(4, "little"), None
        for label, cp in (("surrogate", 0xd800), ("past-unicode", 0x110000)):
            yield label, text + cp.to_bytes(4, "little"), None
        yield "short-text", text + bytes(3), ref.h.InvalidArgument
        yield "short-bytes", two + b"\x03" + (2).to_bytes(4, "little") + b"a", ref.h.InvalidArgument
        yield "short-float", two + b"\x02" + bytes(7), ref.h.InvalidArgument
        # Truncation to the low 64 bits would turn either value into zero.
        for label, n in (("positive-overflow", 2**64), ("negative-overflow", -2**64)):
            body = raw[:5] + b"\x04" + n.to_bytes(16, "little", signed=True)
            yield label, body, ref.h.DidNotReproduce
    yield "empty", bytes(4), ref.h.DidNotReproduce
    yield "boolean", b"\1\0\0\0\1\1", ref.h.DidNotReproduce
    for name, x in (("below", p["lo"]-1), ("above", p["hi"]+1)):
        n = (x if x >= 0 else ~x).bit_length()//8 + 1
        yield name, raw[:6] + n.to_bytes(4, "little") + x.to_bytes(n, "little", signed=True), ref.h.DidNotReproduce
    yield "truncated", raw[:-1], ref.h.InvalidArgument
    yield "unknown", two + b"\xff\1", ref.h.InvalidArgument


def probes(p, seed):
    run = ref.record(p, seed, budget=1)
    actual = run["result"]
    if actual["status"] != "fail":
        raise ValueError("expected a failure")
    for name, body, error in variants(payload(actual["blob"]), p):
        for suffix, envelope in (("raw", b"\0" + body), ("zlib", b"\1" + zlib.compress(body))):
            blob = base64.b64encode(envelope).decode()
            try:
                with redirect_stderr(StringIO()):
                    result = ref.record(p, seed, blob)["result"]
            except (ref.h.InvalidArgument, ref.h.DidNotReproduce) as exc:
                if error is None or not isinstance(exc, error):
                    raise
            else:
                if error or result.get("draws") != actual["draws"]:
                    raise ValueError((name, p, blob, result))
            req = dict(op="replay", program=ref.encode(p), blob=blob)
            yield name + "/" + suffix, req, None if error else ref.encode(run)


def programs(seed, count):
    items = [(dict(kind="integer", lo=0, hi=0, fail_at=0), 0)]

    def body(tc):
        edge = tc.draw(ref.g.sampled_from([0, 127, 128, 255, 32768, 65535, 1 << 31]))
        lo = edge * tc.draw(ref.g.sampled_from([-1, 1])) - tc.draw(ref.g.integers(0, 5))
        hi = lo + tc.draw(ref.g.integers(0, 40))
        p = dict(kind="integer", lo=lo, hi=hi, fail_at=lo)
        if tc.draw(ref.g.booleans()):
            scale = tc.draw(ref.g.integers(-3, 3))
            offset = tc.draw(ref.g.integers(-20, 20))
            p.update(kind="affine", scale=scale, offset=offset,
                     fail_at=min(lo*scale, hi*scale) + offset)
        items.append((p, tc.draw(ref.g.integers(0, 2**64-1))))

    ref.h.run(body, seed=seed, test_cases=count, database=None)
    if len(items) != count+1:
        raise RuntimeError("incomplete generation")
    return items


def signed_boundaries():
    edge = 1 << 127
    return [(dict(kind="integer", lo=edge-1, hi=edge, fail_at=edge), 4054718678240620815),
            (dict(kind="integer", lo=-edge-1, hi=-edge, fail_at=-edge-1, fail_through=-edge-1), 1)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", action="append", required=True)
    parser.add_argument("--seed", type=int, default=328826904109)
    parser.add_argument("--cases", type=int, default=32)
    parser.add_argument("--signed-boundary", action="store_true",
                        help="use the two signed 128-bit boundary intervals instead of random cases")
    args = parser.parse_args()
    ref.corpus(seeds=())
    inputs = signed_boundaries() if args.signed_boundary else programs(args.seed, args.cases)
    cases = [case for p, seed in inputs for case in probes(p, seed)]
    failures = Counter()
    for command in args.worker:
        with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as worker:
            for name, req, expected in cases:
                response = request(worker, req)
                diff = replay_difference(expected, response) if expected else "error" not in response
                if diff:
                    failures[command, name] += 1
                    if failures[command, name] == 1:
                        print(json.dumps(dict(worker=command, variant=name, case=req,
                                              response=response, difference=diff)), flush=True)
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(command)
    print(f"{len(cases)} cases per worker, {len(args.worker)} workers, {sum(failures.values())} differences")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
