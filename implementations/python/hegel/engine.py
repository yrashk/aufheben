"""Independent generation, mutation and choice replay."""
from contextlib import contextmanager
from math import log
import struct

from .constants import STRINGS
from .characters import intervals, ScalarOrder
from .floats import bits, draw_float
from .randomness import Stream
from .wire import choices, node_values


class Interrupted(Exception):
    pass


def probability(p):
    a, b = p["minimum"], p["maximum"]
    return 0.99 if a == b else 1 - 1 / (2 + min(max(a, 5), (b-a)/2))


def label(p):
    kind = p["kind"]
    # Both constructors use Booleans.label. Mutation chooses spans by
    # generator label before deciding whether their probabilities agree.
    if kind == "weighted":
        return "boolean"
    if kind in ("branch", "tuple"):
        return kind, tuple(map(label, p["parts"]))
    if kind == "sequence":
        return kind, label(p["element"])
    return kind


def tuple_thresholds(p):
    """Restore the nested tuple ordering of JSON predicate bounds."""
    def restore(x):
        return tuple(map(restore, x)) if isinstance(x, list) else x

    return {k: restore(v) if k in ("fail_at", "fail_through") else v for k, v in p.items()}


def verdict(p, draws):
    if p["kind"] == "tuple" and "fail_at" in p:
        p = tuple_thresholds(p)
    # A replay prefix may create children without drawing from any of them.
    value = sum(draws) if p["kind"] == "streams" else draws[0]
    if p["kind"] == "dependent":
        value = draws[2]
    if p["kind"] == "counted-sum":
        value = sum(draws[1:])
    elif p["kind"] == "list":
        value = sum(value)
    if p.get("even_only") and value % 2:
        return "reject"
    if "multiple_of" in p and value % p["multiple_of"]:
        return "reject"
    if "fail_transform" in p:
        if p["kind"] not in ("float", "float-prefix") or "fail_at" not in p:
            raise ValueError("expected a scalar float failure window")
        if p["fail_transform"] == "magnitude_bits":
            value = bits(value) & ((1 << 63) - 1)
        elif p["fail_transform"] == "abs":
            value = abs(value)
        elif p["fail_transform"] == "negate":
            value = -value
        else:
            raise ValueError("unknown float transform")
    if "fail_at" in p and p["fail_at"] <= value <= p.get("fail_through", value):
        return "fail"
    return "pass"


def int_node(lo, hi, x):
    return dict(type="integer", value=x, was_forced=False,
                constraints=dict(min_value=lo, max_value=hi, weights=None, shrink_towards=0))


def bool_node(x, q, forced):
    return dict(type="boolean", value=x, was_forced=forced, constraints=dict(p=q))


class Case:
    def __init__(self, r, prefix=()):
        self.r = r
        self.prefix = prefix
        self.forced_slots = set()
        self.replaying = False
        self.strict_prefix = False
        self.nodes = []
        self.spans = {}
        self.depth = 0
        self.child_spans = []
        if r:
            r.parameters()

    def clone(self):
        if self.depth >= 100:
            raise Interrupted
        i = len(self.nodes)
        prefix = self.prefix[i] if i < len(self.prefix) else ()
        if type(prefix) is not tuple:
            raise Interrupted
        return self._clone_with_prefix(prefix)

    def _clone_with_prefix(self, prefix):
        child = type(self)(None, prefix)
        if self.r:
            child.r = self.r.spawn()
            child.r.ints, child.r.floats = self.r.ints, self.r.floats
        child.depth = self.depth+1
        self.nodes.append(dict(type="clone", value=child.nodes, was_forced=False,
                               constraints=dict(spans=child.child_spans)))
        return child

    @contextmanager
    def span(self, key):
        group = self.spans.setdefault(key, [])
        slot = len(group)
        group.append(None)
        start = len(self.nodes)
        try:
            yield
        finally:
            group[slot] = (start, len(self.nodes))

    def integer(self, lo, hi, dependent=False):
        with self.span("int"):
            return self.raw_integer(lo, hi, dependent)

    def uuid_bytes(self, version):
        hi = self.raw_integer(0, 2**64 - 1)
        lo = self.raw_integer(0, 2**64 - 1)
        if version is not None:
            hi = (hi & ~0xf000) | version << 12
            lo = (lo & ((1 << 62) - 1)) | 1 << 63
        elif hi == lo == 0:
            lo = 1
        return hi.to_bytes(8) + lo.to_bytes(8)

    def record_spans(self, kind, length):
        if self.depth:
            # Direct draw and primitive span IDs in the pinned Python API.
            labels = {"integer": ("12151622342271564127", "4292566895643532246"),
                      "boolean": ("11831254163728645249", "14264759746430117512")}
            i = len(self.nodes)
            self.child_spans.extend([label, i, i+length, False] for label in labels.get(kind, ()))

    def record_node(self, node):
        self.record_spans(node["type"], 1)
        self.nodes.append(node)

    def raw_integer(self, lo, hi, dependent=False):
        """Internal choices have nodes but no standalone mutation span."""
        center = max(lo, min(hi, 0))
        if len(self.nodes) < len(self.prefix):
            v = self.prefix[len(self.nodes)]
            if type(v) is not int or not lo <= v <= hi:
                v = center if dependent else center + (center < hi) - (center == hi > lo)
        else:
            v = self.r.integer(lo, hi) if self.r else center
        self.record_node(int_node(lo, hi, v))
        return v

    def boolean(self, q, forced=None, collection=False):
        if self.strict_prefix and not self.replaying and len(self.nodes) >= len(self.prefix):
            raise Interrupted
        if forced is not None:
            if self.replaying:
                self.forced_slots.add(len(self.nodes))
            v = forced
        elif len(self.nodes) < len(self.prefix):
            v = self.prefix[len(self.nodes)] is not False
        elif not self.r:
            v = False
        else:
            v = self.r.coin(q) if collection else self.r.word() < int(q * (1 << 64))
        self.record_node(bool_node(v, q, forced is not None))
        return v

    def more(self, p, i, stop=False):
        a, b = p["minimum"], p["maximum"]
        if a == b:
            return i < a
        forced = False if stop or i >= b else True if i < a else None
        return self.boolean(probability(p), forced, True)

    def sized(self, p):
        a, b, r = p["minimum"], p["maximum"], self.r
        constraints = dict(min_size=a, max_size=b)

        def length():
            if a == b:
                return a
            u = r.unit()
            return min(b, a + int(log(u) / log(probability(p)))) if u else b

        if p["kind"] == "binary":
            kind = "bytes"
            pool = [bytes(a)]
            if a == 0 < b:
                pool.append(b"\x00")
            if a <= 1 <= b:
                pool.append(b"\xff")

            def sample():
                return bytes((r.word() >> 32) & 255 for _ in range(length()))
        else:
            kind = "string"
            chars = None
            if "alphabet" not in p:
                ranges = p.get("intervals", [[0, 0xd7ff], [0xe000, 0x10ffff]])
                if not ranges:
                    if a:
                        raise ValueError("empty character domain")
                    return ""
                constraints["intervals"] = ranges
                order = ScalarOrder(ranges)
                if "intervals" in p:
                    chars = order
            else:
                chars = sorted(set(p["alphabet"]))
                if not chars:
                    if a:
                        raise ValueError("empty alphabet requires a zero minimum")
                    return ""
                intervals = constraints["intervals"] = []
                for n in map(ord, chars):
                    if intervals and intervals[-1][1] == n - 1:
                        intervals[-1][1] = n
                    else:
                        intervals.append([n, n])
                start = sum(c < "0" for c in chars)
                end = sum(c < "Z" for c in chars) + 1
                order = chars[start:end] + chars[:start][::-1] + chars[end:]
            pool = [order[0] * a]
            if a == 0 < b:
                pool.append("")
            pool.extend(order[0] * n for n in (1, 2) if a <= n <= b)
            pool.extend(s for s in STRINGS if a <= len(s) <= b and (chars is None or all(c in chars for c in s)))

            def sample():
                n = len(order)
                def position():
                    if n <= 256:
                        return r.index(n)
                    return 256 + r.index(n-256) if r.unit() < 0.2 else r.index(256)
                subset = [order[position()] for _ in range(1 + r.index(min(10, n)))]
                return "".join(r.pick(subset) for _ in range(length()))
        if len(self.nodes) < len(self.prefix):
            v = self.prefix[len(self.nodes)]
            if kind == "bytes":
                compatible = type(v) is bytes and a <= len(v) <= b
            else:
                compatible = (type(v) is str and a <= len(v) <= b
                              and all(c in order for c in v))
            if not compatible:
                v = pool[0]
        elif not r:
            v = pool[0]
        elif r.unit() < min(0.5, len(pool)*0.01):
            v = r.pick(pool)
        else:
            v = sample()
        self.record_node(dict(type=kind, value=v, was_forced=False, constraints=constraints))
        return v

    def draw(self, p):
        with self.span(label(p)):
            return self._draw(p)

    def _draw(self, p):
        if p["kind"] == "uuid":
            if p["allow_nil"] and self.boolean(0.1):
                return "0" * 32
            return self.uuid_bytes(p["version"] or None).hex()
        if p["kind"] == "ipv6":
            if p["mixed"] and self.integer(0, 1) == 0:
                return self._draw(dict(kind="ipv4"))
            from .ipv6 import address
            return address(self).packed.hex()
        if p["kind"] == "ipv4":
            from .ipv4 import address
            return str(address(self, p))
        kind = p["kind"]
        if kind == "float":
            return draw_float(self, p)
        if kind == "tree":
            from .recursion import tree
            return tree(self, p)
        if kind == "constant":
            return p["value"]
        if kind == "integer":
            return self.integer(p["lo"], p["hi"])
        if kind in ("boolean", "weighted"):
            q = p.get("p", 0.5)
            with self.span("bool"):
                return self.boolean(q, bool(q) if q in (0, 1) else None)
        if kind == "characters":
            ranges = intervals(p["codec"], p["min_codepoint"], p["max_codepoint"],
                               p["include_characters"], p["exclude_characters"])
            return self.sized(dict(kind="text", minimum=1, maximum=1, intervals=ranges))
        if kind in ("binary", "text"):
            return self.sized(p)
        if kind == "sample":
            return p["values"][self.integer(0, len(p["values"])-1)]
        if kind == "tuple":
            return tuple(map(self.draw, p["parts"]))
        if kind == "branch":
            return self.draw(p["parts"][self.integer(0, len(p["parts"])-1)])
        ints = dict(p, kind="integer")
        if kind == "affine":
            return p["offset"] + p["scale"] * self.draw(ints)
        if kind in ("list", "sequence", "set", "unique"):
            xs, rejected = [], 0
            while True:
                stop = rejected > max(3, 2 * len(xs))
                if stop and len(xs) < p["minimum"]:
                    raise Interrupted
                if not self.more(p, len(xs), stop):
                    return set(xs) if kind == "set" else xs
                x = self.draw(p.get("element", ints))
                if kind in ("set", "unique") and x in xs:
                    rejected += 1
                else:
                    xs.append(x)
        if kind == "filter":
            for _ in range(3):
                with self.span("attempt"):
                    x = self.draw(ints)
                if x % p["divisor"]:
                    return x
            raise Interrupted
        if kind == "flatmap":
            n = self.draw(ints)
            return n, [self.draw(dict(kind="boolean")) for _ in range(n)]
        if kind in ("permutation", "subsequence", "dict"):
            values = p["values"]
            left, picked = list(range(len(values))), []
            while left and (kind == "permutation" or self.more(p, len(picked))):
                i = left.pop(self.integer(0, len(left)-1))
                if kind == "dict":
                    picked.append((values[i], self.draw(dict(kind="boolean"))))
                else:
                    picked.append(i)
            if kind == "dict":
                return dict(picked)
            if kind == "subsequence":
                picked.sort()
            return [values[i] for i in picked]
        raise ValueError(f"unsupported generator {kind}")

    def event(self, p, phase="generate", *, fail_always=False):
        try:
            if p["kind"] == "streams":
                streams, draws = [self], []
                for op, source, *bounds in p["steps"]:
                    stream = streams[source]
                    if op == "clone":
                        streams.append(stream.clone())
                    elif op == "int":
                        lo, hi = bounds or (p["lo"], p["hi"])
                        draws.append(stream.draw(dict(kind="integer", lo=lo, hi=hi)))
                    elif op == "boolean":
                        draws.append(stream.draw(dict(kind="boolean")))
                    else:
                        raise ValueError(op)
            elif p["kind"] == "float-prefix":
                x = self.draw(dict(kind="float", width=p["width"]))
                draws = [x]
                if struct.pack(">d", x).hex() != p.get("skip_bits"):
                    draws.extend(self.draw(part) for part in p["suffix"])
            elif p["kind"] in ("counted", "counted-sum"):
                ints = dict(p, kind="integer")
                n = self.draw(ints)
                if p.get("sized"):
                    ints["hi"] //= max(n, 1)
                draws = [n] + [self.draw(ints) for _ in range(n)]
            elif p["kind"] == "dependent":
                a, b = (self.draw(dict(p, kind="integer")) for _ in range(2))
                with self.span("integer"):
                    c = self.integer(min(a,b), max(a,b), dependent=True)
                draws = [a, b, c]
            else:
                draws = [self.draw(p)]
            status = "fail" if fail_always else verdict(p, draws)
            draws = portable_draws(draws)
        except Interrupted:
            draws = portable_draws(draws) if p["kind"] == "float-prefix" else []
            status = "interrupted"
        return dict(phase=phase, draws=draws, verdict=status, choice_nodes=self.nodes)


def portable_draws(x):
    if type(x) is float:
        return ["f64", struct.pack(">d", x).hex()]
    if isinstance(x, (tuple, list)):
        return [portable_draws(v) for v in x]
    return x


def key(values):
    # bool and int must stay distinct in the prefix cache.
    return tuple((type(x), struct.pack(">d", x) if type(x) is float else key(x) if type(x) is tuple else x) for x in values)


def mutate(case, rng, seen):
    groups = [sorted(set(g) - {None}) for g in case.spans.values()]
    groups = [g for g in groups if len(g) > 1]
    if not groups:
        return
    values = node_values(case.nodes)
    for _ in range(5):
        group = rng.pick(groups)
        i, j = rng.index(len(group)), rng.index(len(group)-1)
        j += j >= i
        (a,b), (c,d) = group[min(i,j)], group[max(i,j)]
        if a == b or c == d or case.nodes[a]["constraints"] != case.nodes[c]["constraints"]:
            continue
        if d <= b:
            prefix = values[:c] + values[a:]
        else:
            src = values[a:b] if rng.word() >> 63 else values[c:d]
            prefix = values[:a] + src + values[b:c] + src + values[d:]
        if key(prefix) not in seen:
            yield prefix


def matches(tape, consumed, forced_slots=()):
    for i, y in enumerate(consumed):
        if i in forced_slots:
            continue
        if i >= len(tape):
            return False
        x = tape[i]
        if type(x) is not type(y):
            return False
        if type(x) is tuple:
            if not matches(x, y):
                return False
        elif key([x]) != key([y]):
            return False
    return True


def replay(p, encoded, *, fail_always=False):
    tape = choices(encoded)
    case = Case(None, tape)
    case.replaying = True
    event = case.event(p, "final", fail_always=fail_always)
    if not matches(tape, node_values(case.nodes), case.forced_slots):
        raise ValueError("invalid choice shape or value")
    return event


def run_program(program, seed, budget=32):
    if program["kind"] == "counted-sum" and program.get("shrink") is not False and not (
            program.get("shrink") is True and (program.get("fail_at") == 0 or (program.get("fail_at") == 1 and program["hi"] <= 10))):
        raise ValueError("counted-sum requires shrink=false or shrink=true with an empty or unit minimum")
    if type(budget) is not int or budget < 1:
        raise ValueError("invalid test case budget")
    rng = Stream.seeded(seed)
    seen, trace = set(), []
    valid = invalid = 0
    proposals = iter(())
    while valid < budget:
        prefix = next(proposals, None)
        case = Case(None if not trace and budget > 1 else rng.spawn(), prefix or ())
        e = case.event(program)
        trace.append(e)
        vs = [n["value"] for n in case.nodes]
        if program["kind"] == "streams" or any(n["type"] == "float" for n in case.nodes):
            seen.add(key(node_values(case.nodes)))
        elif all(type(x) in (int, bool) for x in vs):
            seen.add(key(vs))
        if e["verdict"] == "fail":
            if program["kind"] == "float-prefix" and program.get("shrink", True):
                from .float_shrink import shrink_prefix
                return shrink_prefix(program, trace, rng)
            if program["kind"] in ("streams", "counted-sum", "float-prefix"):
                if program.get("shrink"):
                    from .shrink import shrink
                    return shrink(program, trace, rng)
                from .wire import blob
                encoded = blob(node_values(case.nodes))
                for _ in range(4):
                    trace.append(dict(replay(program, encoded), phase="unreported", choice_nodes=None))
                trace.append(replay(program, encoded))
                return trace, dict(status="fail", draws=e["draws"], blob=encoded)
            from .shrink import shrink
            return shrink(program, trace, rng)
        if e["verdict"] == "pass":
            valid += 1
            if prefix is None and valid >= 10:
                proposals = mutate(case, rng, seen)
        else:
            invalid += 1
            if valid < 10 and invalid >= 50 and not program.get("suppress_filter"):
                return trace, dict(status="health_check", check="filter_too_much")
            if invalid > 458 + 100 * valid:
                return trace, dict(status="pass" if valid else "unsatisfiable")
        if not vs:
            break
    return trace, dict(status="pass")
