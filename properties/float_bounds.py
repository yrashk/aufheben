"""Replay IEEE edge patterns, then change the domain to exclude the choice."""
import base64
from contextlib import redirect_stderr
import io
import math
import struct

from conformance import difference, request
from mixed_campaign import payload, reference
from oracle import validate_float
from reference import encode, h


def probes():
    for width in (32, 64):
        normal = 2.**(-126 if width == 32 else -1022)
        tiny = 2.**(-149 if width == 32 else -1074)
        patterns = [0, 1 << 63, 0x7ff0000000000000, 0xfff0000000000000,
                    0x7ff8000000000123, 0xfff8000000000123,
                    0x7ff0000000000123, 0xfff0000000000123,
                    0x7fefffffffffffff, 0xffefffffffffffff]
        for x in (tiny, normal-tiny, normal, math.nextafter(1., 2.)):
            patterns.extend(int.from_bytes(struct.pack(">d", y), "big") for y in (x, -x))
        yield from pattern_probes(width, patterns)


def pattern_probes(width, patterns):
    tiny = 2.**(-149 if width == 32 else -1074)
    for bits in patterns:
        x, = struct.unpack(">d", bits.to_bytes(8, "big"))
        blob = base64.b64encode(struct.pack("<BIBQ", 0, 1, 2, bits)).decode()
        p = dict(kind="float", width=width)
        replayed, _ = reference(dict(program=p, seed=0), blob)
        # Direct reproduction exposes the public value but no observation.
        # Reconstruct the node from the injected bits and requested domain.
        value = ["float", bits] if not math.isfinite(x) or bits == 1 << 63 else x
        constraints = dict(min_value=["float", 0xfff0000000000000],
                           max_value=["float", 0x7ff0000000000000],
                           allow_nan=True, allow_infinity=True, smallest_nonzero_magnitude=tiny)
        node = dict(type="float", value=value, was_forced=False, constraints=constraints)
        event = dict(replayed, phase="final", choice_nodes=encode([node]))
        validate_float(p, dict(event, phase="generate", verdict="pass"), payload(blob))
        excluded = dict(p, lo=0.) if bits >> 63 else dict(p, hi=-0.)
        with redirect_stderr(io.StringIO()):
            try:
                reference(dict(program=excluded, seed=0), blob)
            except h.errors.DidNotReproduce:
                pass
            else:
                raise ValueError(("reference accepted excluded choice", bits, excluded))
        yield dict(name=f"{width}/{bits:016x}", program=p, blob=blob, excluded=excluded, event=event)


def verify(worker, item):
    def replay(p):
        return request(worker, dict(op="replay", program=p, blob=item["blob"]))

    result = replay(item["program"])
    diff = difference(item["event"], result.get("event"))
    if diff or payload(result["blob"]) != payload(item["blob"]):
        return dict(stage="replay", difference=diff, response=result)
    invalid = replay(item["excluded"])
    if "error" not in invalid or "event" in invalid:
        return dict(stage="changed bounds", response=invalid)


if __name__ == "__main__":
    from boundary_campaign import run
    run(__doc__, probes, verify, "name")
