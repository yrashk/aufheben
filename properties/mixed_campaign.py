"""Generate mixed primitive failure tapes and verify independent replay both ways."""
import argparse
import base64
from collections import Counter
from contextlib import ExitStack
import json
from pathlib import Path
import shlex
import subprocess
import zlib

from conformance import difference, request


def generator(program):
    import oracle
    import reference as ref
    from reference import g
    return g.tuples(*(oracle.generator(part) if part["kind"] in oracle.VALUE_KINDS
                      else ref.compile_generator(part) for part in program["parts"]))


def integer_tapes(seed, cases):
    """Exercise signed and unsigned machine integers sharing one random stream."""
    from reference import g, h
    items = []

    def body(tc):
        bit = tc.draw(g.sampled_from([7, 15, 31, 52, 53, 55, 62, 63]))
        edge = 1 << bit
        width = tc.draw(g.sampled_from([0, 1, 2, 127, 128, 255, 256, 257, 4096]))
        pivot = tc.draw(g.integers(0, width))
        lo, hi = edge - pivot, edge - pivot + width
        parts = [dict(kind="integer", lo=lo, hi=hi),
                 dict(kind="integer", lo=max(-hi, -2**63), hi=-lo),
                 dict(kind="integer", lo=0, hi=2**64-1),
                 dict(kind="integer", lo=-2**63, hi=2**63-1)]
        order = tc.draw(g.permutations(list(range(len(parts)))))
        fields = [parts[i] for i in order]
        # A single Boolean at one end makes reversal observably incompatible.
        fields.insert(tc.draw(g.sampled_from([0, len(fields)])), dict(kind="boolean"))
        items.append(dict(program=dict(kind="tuple", parts=fields),
                          seed=tc.draw(g.integers(0, 2**64-1))))

    h.run(body, seed=seed, database=None, test_cases=cases)
    if len(items) != cases:
        raise RuntimeError("incomplete integer campaign")
    return items


def programs(seed, cases, unbounded=False, repeated=False, seams=False):
    from reference import g, h
    items = []

    def body(tc):
        n = tc.draw(g.sampled_from([0, 1, 2, 7, 32, 64]))
        width = tc.draw(g.sampled_from([32, 64]))
        floating = dict(kind="float", width=width)
        if not unbounded:
            lo, hi = tc.draw(g.sampled_from([(-1., 1.), (0.5, 1.5), (-0., -0.), (-8., -1.)]))
            floating.update(lo=lo, hi=hi)
        alphabet = tc.draw(g.sampled_from(["🙂", "β🙂", "A\0Z", "𝄞\U0010ffff", "0\u0301"]))
        limit = 1 << tc.draw(g.sampled_from([7, 31, 63, 64, 129]))
        parts = [dict(kind="boolean"), dict(kind="integer", lo=-limit, hi=limit),
                 floating,
                 dict(kind="binary", minimum=n, maximum=n+tc.draw(g.integers(0, 8))),
                 dict(kind="text", alphabet=alphabet, minimum=n, maximum=n+tc.draw(g.integers(0, 8)))]
        if repeated:
            size = tc.draw(g.integers(0, 4))
            parts.extend([dict(kind="float", width=96-width),
                          dict(kind="binary", minimum=size, maximum=size),
                          dict(kind="text", alphabet="🙂a", minimum=size, maximum=size)])
        if seams:
            # Force boundaries that random wide draws rarely reach. Include
            # a neighboring interval so one tape mixes constant and sampled integers.
            exponent = tc.draw(g.sampled_from([7, 15, 31, 53, 63, 64, 127, 128, 255, 511]))
            edge = (1 << exponent) * tc.draw(g.sampled_from([-1, 1]))
            delta = tc.draw(g.integers(-1, 1))
            parts.extend([dict(kind="integer", lo=edge+delta, hi=edge+delta),
                          dict(kind="integer", lo=edge-1, hi=edge+1)])
        order = tc.draw(g.permutations(list(range(len(parts)))))
        items.append(dict(program=dict(kind="tuple", parts=[parts[i] for i in order]),
                          seed=tc.draw(g.integers(0, 2**64-1))))

    h.run(body, seed=seed, database=None, test_cases=cases)
    if len(items)!=cases:
        raise RuntimeError("incomplete campaign")
    if repeated:
        parts = [dict(kind="binary", minimum=1, maximum=1), dict(kind="boolean")]
        items.append(dict(program=dict(kind="tuple", parts=parts), seed=0))
    if unbounded:
        # Canonical NaNs alone do not expose precision loss in a typed tuple.
        for seed in (25, 77, 84, 203):
            parts = [dict(kind="float", width=32), dict(kind="boolean")]
            items.append(dict(program=dict(kind="tuple", parts=parts), seed=seed))
    return items


def reference(case, blob=None):
    import oracle
    import reference as ref
    from reference import h
    # Retain nontrivial payloads by failing immediately without shrinking.
    p = case["program"]
    gen = oracle.generator(p) if p["kind"] in ("tree", "ipv4", "ipv6", "uuid", "binary", "text", "characters", "float") else generator(p)
    run = ref.record(p, case["seed"], blob, generator=gen, budget=1,
                     phases=(h.Phase.generate,), fail_always=True)
    if run["result"]["status"]!="fail" or (blob is not None and len(run["trace"])!=1):
        raise ValueError("expected a single replayed failure")
    event = run["trace"][-1]
    event["draws"] = oracle.portable(event["draws"])
    if blob is None:
        oracle.normalize_floats(event)
    return ref.encode(event), run["result"]["blob"]


def payload(encoded):
    raw = base64.b64decode(encoded, validate=True)
    if not raw or raw[0] not in (0, 1):
        raise ValueError("unexpected envelope")
    if not raw[0]:
        return raw[1:]
    decoder = zlib.decompressobj()
    body = decoder.decompress(raw[1:])
    if not decoder.eof or decoder.unused_data:
        raise ValueError("truncated or trailing compressed data")
    return body


def check(worker, case, expected, blob, original=None):
    fresh = request(worker, dict(case, budget=1))
    target = dict(trace=[dict(expected, phase="generate", verdict="pass")], result=dict(status="pass"))
    diff = difference(target, fresh)
    if diff:
        raise ValueError(("generation", case, diff))
    response = request(worker, dict(op="replay", program=case["program"], blob=blob))
    diff = difference(expected, response.get("event"))
    if diff:
        raise ValueError((case, response.get("error"), diff))
    # Compression is not canonical. Ask the original core to decode the candidate tape.
    if original is not None:
        replayed, _ = reference(original, response["blob"])
        if difference(expected["draws"], replayed["draws"]):
            raise ValueError(("reverse replay", case, replayed))
    # Check the exact raw choices as well as their public projections.
    if payload(blob)!=payload(response["blob"]):
        raise ValueError(("changed choice bits", case))


def check_envelopes(worker, case):
    """Replay identical choices in both legal envelopes, even if compression grows them."""
    body = payload(case["blob"])
    for raw in (bytes([0]) + body, bytes([1]) + zlib.compress(body, level=0)):
        alternate = base64.b64encode(raw).decode("ascii")
        response = request(worker, dict(op="replay", program=case["program"], blob=alternate))
        diff = difference(case["event"], response.get("event"))
        if diff or payload(response["blob"]) != body:
            raise ValueError(("alternate envelope", raw[0], response.get("error"), diff))


def prefix_payload(raw, count):
    """Read the first count v1 records without rounding or re-encoding values."""
    if len(raw) < 4 or not 0 <= count <= int.from_bytes(raw[:4], "little"):
        raise ValueError("invalid prefix length")
    pos = 4
    for _ in range(count):
        kind = raw[pos]
        pos += 1
        if kind == 1:
            pos += 1
        elif kind == 2:
            pos += 8
        elif kind in (0, 3, 4):
            if kind == 0:
                if raw[pos] != 10:
                    raise ValueError("unknown integer format")
                pos += 1
            size = int.from_bytes(raw[pos:pos+4], "little")
            pos += 4 + size * (4 if kind == 4 else 1)
        else:
            raise ValueError("unknown choice kind")
        if pos > len(raw):
            raise ValueError("truncated choice")
    return count.to_bytes(4, "little") + raw[4:pos]


def check_prefixes(workers, case, original=None):
    """Each primitive tuple element consumes exactly one recorded choice."""
    event = case["event"]
    raw = payload(case["blob"])
    parts = case["program"]["parts"]
    if len(parts) != len(event["choice_nodes"]) or prefix_payload(raw, len(parts)) != raw:
        raise ValueError("expected one primitive choice per tuple element")
    for n in range(len(parts)):
        p = dict(kind="tuple", parts=parts[:n])
        expected = dict(event, choice_nodes=event["choice_nodes"][:n], draws=[event["draws"][0][:n]])
        if original is not None:
            spec = dict(original, program=dict(kind="tuple", parts=original["program"]["parts"][:n]))
            replayed, _ = reference(spec, case["blob"])
            if difference(expected["draws"], replayed["draws"]):
                raise ValueError(("oracle prefix", n, spec, replayed))
        for worker in workers:
            response = request(worker, dict(op="replay", program=p, blob=case["blob"]))
            diff = difference(expected, response.get("event"))
            if diff or payload(response["blob"]) != prefix_payload(raw, n):
                raise ValueError(("prefix replay", worker.args, n, case["seed"], response.get("error"), diff))


def check_decoder_variants(workers, case, original=None):
    """Move a noncanonical Boolean through a tuple without shifting later fields."""
    event = case["event"]
    nodes = event["choice_nodes"]
    i = next(j for j, n in enumerate(nodes) if n["type"] == "boolean")
    body = bytearray(payload(case["blob"]))
    offset = len(prefix_payload(body, i))
    if body[offset] != 1:
        raise ValueError("expected Boolean tag")
    body[offset+1] = 255
    # Keep the original count. A tag outside that count is never parsed.
    alternate = b"\1" + zlib.compress(body + b"\xff") + zlib.compress(b"unused")
    encoded = base64.b64encode(alternate).decode()
    body[offset+1] = 1
    draws = event["draws"][0].copy()
    draws[i] = True
    expected_nodes = nodes.copy()
    expected_nodes[i] = dict(nodes[i], value=True)
    expected = dict(event, draws=[draws], choice_nodes=expected_nodes)
    if original is not None:
        replayed, _ = reference(original, encoded)
        if difference([draws], replayed["draws"]):
            raise ValueError(("oracle decoder", original, replayed))
    for worker in workers:
        response = request(worker, dict(op="replay", program=case["program"], blob=encoded))
        diff = difference(expected, response.get("event"))
        if diff or payload(response["blob"]) != body:
            raise ValueError(("decoder replay", worker.args, case["seed"], response.get("error"), diff))


def reject_bad_tapes(worker, case):
    parts = case["program"]["parts"]
    # The unique Boolean is off-center, so reversal changes the type sequence.
    # Shorter programs can legitimately fail on a prefix (F61).
    for wrong in (parts + parts[:1], list(reversed(parts))):
        response = request(worker, dict(op="replay", program=dict(kind="tuple", parts=wrong),
                                        blob=case["blob"]))
        if "error" not in response:
            raise ValueError(("incompatible replay accepted", wrong, response))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", action="append", required=True)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--seed", type=int)
    mode.add_argument("--offline", type=Path)
    parser.add_argument("--unbounded", action="store_true", help="allow all IEEE float patterns")
    parser.add_argument("--repeated", action="store_true", help="mix two float widths and repeated bytes and text")
    parser.add_argument("--integer-tapes", action="store_true", help="mix signed and unsigned machine integers")
    parser.add_argument("--seams", action="store_true", help="force signed integer byte and precision boundaries")
    parser.add_argument("--cases", type=int, default=64)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    if args.offline:
        if args.integer_tapes or args.unbounded or args.repeated or args.seams:
            parser.error("--offline uses stored programs")
        if args.out:
            parser.error("--offline cannot write an oracle")
        items = json.loads(args.offline.read_text())["cases"]
    else:
        import reference as ref
        versions = ref.corpus(seeds=())
        if args.integer_tapes:
            if args.unbounded or args.repeated or args.seams:
                parser.error("--integer-tapes cannot take float or repeated-field options")
            items = integer_tapes(args.seed, args.cases)
        else:
            items = programs(args.seed, args.cases, args.unbounded, args.repeated, args.seams)
    if not items:
        parser.error("no inputs")
    counts = Counter()
    with ExitStack() as stack:
        workers = [stack.enter_context(subprocess.Popen(shlex.split(cmd), stdin=-1, stdout=-1,
                                                         text=True)) for cmd in args.worker]
        for i, item in enumerate(items):
            if args.offline:
                case = dict(program=item["program"], seed=item["seed"])
                event, blob = item["event"], item["blob"]
            else:
                case = ref.encode(item)
                event, blob = reference(item)
                control, _ = reference(item, blob)
                if difference(event["draws"], control["draws"]):
                    raise ValueError(("oracle replay", item))
            counts[base64.b64decode(blob)[0]] += 1
            for worker in workers:
                check(worker, case, event, blob, None if args.offline else item)
            items[i] = dict(case, blob=blob, event=event)
            check_prefixes(workers, items[i], None if args.offline else item)
            check_decoder_variants(workers, items[i], None if args.offline else item)
        for worker in workers:
            check_envelopes(worker, items[0])
            reject_bad_tapes(worker, items[0])
        for worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError("worker exited unsuccessfully")
    print(f"{len(items)} programs, {counts[0]} raw and {counts[1]} compressed, {len(workers)} workers")
    if args.out:
        data = dict(hegeltest=versions["hegeltest"], libhegel=versions["libhegel"],
                    seed=args.seed, cases=items)
        args.out.write_text(json.dumps(data, indent=2, ensure_ascii=False)+"\n")


if __name__=="__main__":
    main()
