"""Replay historical integer records and require minimal current output."""
import base64
import zlib

from conformance import difference, request
from decoder_campaign import main
from mixed_campaign import payload


def little(n):
    return n.to_bytes(4, "little")


def signed(x, padding=0):
    width = (x if x >= 0 else ~x).bit_length() // 8 + 1 + padding
    return b"\0\n" + little(width) + x.to_bytes(width, "little", signed=True)


def inputs(seed, count):
    from reference import g, h

    for sub in range(10):
        size = 1 << (sub % 5)
        edge = 1 << (8 * size - 1)
        head = bytes([0, sub])
        for raw in (0, 1, edge-1, edge, edge+1, 2*edge-1):
            x = raw - 2*edge if sub < 5 and raw >= edge else raw
            yield f"fixed-{sub}", head + raw.to_bytes(size, "little"), x
        yield "short-fixed", head + bytes(size-1), None
    yield "empty", b"\0\n"+little(0), 0
    for x in (0, 1, -1, 127, -128, 128, -129, 2**256, -2**256):
        yield "extended", signed(x, 19), x
    for bad in (b"\0", b"\0\x0b\0", b"\0\xff", b"\0\n\0\0\0", signed(-1, 2)[:-1]):
        yield "invalid", bad, None

    generated = []

    def draw(tc):
        sub = tc.draw(g.integers(0, 9))
        width = 1 << (sub % 5)
        limit = 1 << (8 * width - int(sub < 5))
        x = tc.draw(g.integers(-limit if sub < 5 else 0, limit-1))
        generated.append(("legacy", bytes([0, sub]) + x.to_bytes(width, "little", signed=sub < 5), x))
        generated.append(("padded", signed(x, tc.draw(g.integers(1, 32))), x))

    h.run(draw, seed=seed, test_cases=count, database=None)
    if len(generated) != count*2:
        raise RuntimeError("incomplete integer campaign")
    yield from generated


def program(x):
    parts = [dict(kind="boolean")]
    if x is not None:
        parts.insert(0, dict(kind="integer", lo=min(-1, x), hi=max(1, x)))
    return dict(kind="tuple", parts=parts)


def produce(seed, count):
    import reference as ref
    from mixed_campaign import reference
    versions = ref.corpus(seeds=())
    cases = []
    for kind, item, x in inputs(seed, count):
        # A following boolean detects misalignment. Invalid cases put the
        # broken record last so even unused declared choices must be decoded.
        flag = b"\1\1"
        body = little(2) + (flag+item if x is None else item+flag)
        for raw in (b"\0"+body, b"\1"+zlib.compress(body)):
            blob = base64.b64encode(raw).decode()
            try:
                event, _ = reference(dict(seed=0, program=program(x)), blob)
            except ref.h.InvalidArgument:
                if x is not None:
                    raise
            else:
                if x is None or difference(ref.encode([[x, True]]), ref.encode(event["draws"])):
                    raise ValueError((kind, blob, x, event))
            cases.append(dict(kind=kind, blob=blob, value=ref.encode(x)))
    return dict(hegeltest=versions["hegeltest"], libhegel=versions["libhegel"],
                seed=seed, cases=cases)


def check(worker, case):
    value = case["value"]
    x = int(value[1]) if isinstance(value, list) else value
    p = program(x)
    if isinstance(value, list):
        p["parts"][0]["lo" if x < 0 else "hi"] = value
    reply = request(worker, dict(op="replay", program=p, blob=case["blob"]))
    if x is None:
        if "error" not in reply or "event" in reply:
            return "accepted invalid data"
        return
    bounds = p["parts"][0]
    constraints = dict(min_value=bounds["lo"], max_value=bounds["hi"], weights=None, shrink_towards=0)
    nodes = [dict(type="integer", value=value, constraints=constraints, was_forced=False),
             dict(type="boolean", value=True, constraints=dict(p=0.5), was_forced=False)]
    event = dict(phase="final", verdict="fail", draws=[[value, True]], choice_nodes=nodes)
    if diff := difference(event, reply.get("event")):
        return reply.get("error", diff)
    if payload(reply["blob"]) != little(2)+signed(x)+b"\1\1":
        return "noncanonical output"


if __name__ == "__main__":
    raise SystemExit(main(produce, check, __doc__))
