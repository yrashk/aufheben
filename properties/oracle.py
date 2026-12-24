"""Portable value and choice traces for additional generator families."""
import argparse
import base64
import json
import ipaddress
import math
import uuid
from pathlib import Path
import struct

import reference as ref
from conformance import difference
from reference import g, h

FILE = Path(__file__).resolve().parents[1] / "fixtures" / "oracle" / "values.json"
PROGRAMS = [
    *(dict(kind="weighted", p=p) for p in (0.0, 0.125, 0.7, 1.0)),
    dict(kind="weighted", p=2.0**-65),
    dict(kind="weighted", p=1.0 - 2.0**-53),
    dict(kind="text", minimum=0, maximum=20),
    dict(kind="text", alphabet="", minimum=0, maximum=5),
    dict(kind="text", alphabet="α", minimum=0, maximum=0),
    dict(kind="text", alphabet="🙂🙂AZ0\x00\U0010ffff", minimum=1, maximum=5),
    dict(kind="binary", minimum=0, maximum=0),
    dict(kind="binary", minimum=0, maximum=12),
    dict(kind="binary", minimum=3, maximum=3),
    dict(kind="text", alphabet="aβ🙂\u0301\x00", minimum=1, maximum=8),
    dict(kind="text", alphabet="01", minimum=0, maximum=12),
    dict(kind="float", width=64),
    dict(kind="float", width=32),
    dict(kind="float", width=64, lo=-100, hi=100),
    dict(kind="float", width=32, lo=1, hi=100),
    dict(kind="float", width=64, lo=-100, hi=-1),
    dict(kind="float", width=32, lo=0.5),
    dict(kind="float", width=64, hi=-1.75),
    dict(kind="float", width=32, lo=-1.25, hi=3.75),
    dict(kind="tree", depth=3, leaves=5, lo=-2, hi=2),
    dict(kind="tree", depth=4, leaves=1, lo=-8, hi=8),
    dict(kind="permutation", values=list(range(7))),
    dict(kind="subsequence", values=list(range(9)), minimum=1, maximum=6),
    dict(kind="unique", lo=-8, hi=8, minimum=2, maximum=7),
    dict(kind="set", lo=-9, hi=8, minimum=1, maximum=6),
    dict(kind="dict", values=["a", "b", "c", "d"], minimum=1, maximum=4),
    dict(kind="flatmap", lo=0, hi=5),
    dict(kind="filter", lo=-50, hi=50, divisor=3),
    dict(kind="ipv6", mixed=False),
    dict(kind="ipv6", mixed=True),
    *(dict(kind="uuid", version=v, allow_nil=False) for v in range(6)),
    dict(kind="uuid", version=0, allow_nil=True),
    dict(kind="ipv4"),
    dict(kind="ipv4", base=0xfffffffe, prefix=31),
    dict(kind="ipv4", base=0xc0000201, prefix=32),
]


# Campaign-only kinds stay separate from the versioned frozen corpus.
VALUE_KINDS = {q["kind"] for q in PROGRAMS} | {"characters"}


def generator(p):
    kind = p["kind"]
    sizes = dict(min_size=p.get("minimum", 0), max_size=p.get("maximum"))
    if kind == "characters":
        return g.characters(**{key: value for key, value in p.items() if key != "kind"})
    if kind == "uuid":
        return g.uuids(version=p["version"] or None, allow_nil=p["allow_nil"])
    if kind == "ipv6":
        return g.ip_addresses(v=None if p["mixed"] else 6)
    if kind == "ipv4":
        network = ipaddress.IPv4Network((p["base"], p["prefix"])) if "base" in p else None
        return g.ip_addresses(v=4, network=network)
    if kind == "weighted":
        return g.weighted_booleans(p["p"])
    if kind == "binary":
        return g.binary(**sizes)
    if kind == "text":
        return g.text(p.get("alphabet"), **sizes)
    if kind == "float":
        bounds = {}
        for key, name in (("lo", "min_value"), ("hi", "max_value")):
            if p.get(key + "_open"):
                name += "_exclusive"
            if key in p:
                bounds[name] = p[key]
        return g.floats(width=p["width"], **bounds)
    if kind == "permutation":
        return g.permutations(p["values"])
    if kind == "subsequence":
        return g.subsequences(p["values"], **sizes)
    if kind == "dict":
        return g.dicts(g.sampled_from(p["values"]), g.booleans(), **sizes)
    ints = g.integers(p["lo"], p["hi"])
    if kind == "tree":
        return g.recursive(ints, lambda t: g.tuples(t, t), max_depth=p["depth"], max_leaves=p["leaves"])
    if kind == "unique":
        return g.lists(ints, unique=True, **sizes)
    if kind == "set":
        return g.sets(ints, **sizes)
    if kind == "filter":
        return ints.filter(lambda x: x % p["divisor"] != 0)
    if kind == "flatmap":
        return ints.flat_map(lambda n: g.lists(g.booleans(), min_size=n, max_size=n)
                            .map(lambda flags: (n, flags)))
    raise ValueError(p)


def portable(x):
    if isinstance(x, uuid.UUID):
        return x.hex
    if isinstance(x, ipaddress.IPv6Address):
        return x.packed.hex()
    if isinstance(x, ipaddress.IPv4Address):
        return str(x)
    if isinstance(x, float):
        return ["f64", struct.pack(">d", x).hex()]
    if isinstance(x, bytes):
        return ["bytes", base64.b64encode(x).decode("ascii")]
    if isinstance(x, set):
        return ["set", sorted(x)]
    if isinstance(x, (tuple, list)):
        return [portable(v) for v in x]
    if isinstance(x, dict):
        return {k: portable(v) for k, v in x.items()}
    return x


def validate_dependent(p, event):
    draws = event["draws"]
    if len(draws) != 3 or any(type(x) is not int for x in draws):
        raise ValueError("expected three integer draws")
    a, b, x = draws
    lo, hi = sorted((a, b))
    if not p["lo"] <= lo <= x <= hi <= p["hi"]:
        raise ValueError("dependent draw outside its bounds")
    nodes = event["choice_nodes"]
    if not isinstance(nodes, list):
        raise ValueError("missing dependent choice nodes")
    # The core already encoded the nodes. Re-encoding them would hide a
    # bare number where the wire format requires a tagged decimal.
    if difference(ref.encode(draws), [n["value"] for n in nodes]):
        raise ValueError("draw and choice tape disagree")
    intervals = [(p["lo"], p["hi"])] * 2 + [(lo, hi)]
    expected = [dict(type="integer", value=value, was_forced=False,
                     constraints=dict(min_value=low, max_value=high, shrink_towards=0, weights=None))
                for value, (low, high) in zip(draws, intervals)]
    mismatch = difference(ref.encode(expected), nodes)
    if mismatch:
        raise ValueError(("incorrect dynamic constraints", mismatch))


def validate_dependent_run(p, run):
    """Check callback prefixes separately from full triples and silent confirmations."""
    initial = None
    confirmations = 0
    failures = set()
    best = None
    trace = run["trace"]
    for i, event in enumerate(trace):
        phase, verdict = event["phase"], event["verdict"]
        draws = event["draws"]
        expected = ("generate" if initial is None else "unreported" if confirmations < 5
                    else "final" if i == len(trace)-1 else "shrink")
        if phase != expected:
            raise ValueError("wrong dependent phase")
        if phase == "unreported":
            if draws != initial or event["choice_nodes"] is not None or verdict != "fail":
                raise ValueError("changed dependent confirmation")
            confirmations += 1
            continue
        if phase == "shrink" and type(event.get("accepted")) is not bool:
            raise ValueError("missing dependent adoption decision")
        if verdict == "interrupted":
            if (phase != "shrink" or event["accepted"] or len(draws) >= 3
                    or any(type(x) is not int or not p["lo"] <= x <= p["hi"] for x in draws)):
                raise ValueError("bad interrupted dependent prefix")
            nodes = [dict(type="integer", value=x, was_forced=False,
                          constraints=dict(min_value=p["lo"], max_value=p["hi"],
                                           shrink_towards=0, weights=None)) for x in draws]
            if difference(ref.encode(nodes), event["choice_nodes"]):
                raise ValueError("wrong interrupted choice nodes")
            continue
        validate_dependent(p, event)
        x = draws[2]
        reject = (p.get("even_only") and x % 2) or x % p.get("multiple_of", 1)
        fails = "fail_at" in p and p["fail_at"] <= x <= p.get("fail_through", x)
        if verdict != ("reject" if reject else "fail" if fails else "pass"):
            raise ValueError("wrong dependent verdict")
        # At the first unequal position both triples have the same bounds.
        rank = tuple((abs(x), x < 0) for x in draws)
        if phase == "final":
            if rank > best:
                raise ValueError("regressed from adopted dependent failure")
            if verdict != "fail" or tuple(draws) not in failures or run["result"].get("draws") != draws:
                raise ValueError("unseen or mismatched dependent failure")
        elif verdict == "fail":
            failures.add(tuple(draws))
            if phase == "generate":
                initial = draws
                best = rank
            elif event["accepted"]:
                if rank >= best:
                    raise ValueError("non-decreasing dependent adoption")
                best = rank
        elif event.get("accepted"):
            raise ValueError("adopted a nonfailing triple")
    if initial is not None or run["result"]["status"] == "fail":
        if confirmations != 5 or trace[-1]["phase"] != "final" or run["result"]["status"] != "fail":
            raise ValueError("incomplete dependent failure history")


def validate_composition(p, run, budget):
    """Read only the selected branches and require every choice to be consumed."""
    if not run["trace"] or run["result"] != {"status": "pass"}:
        raise ValueError("incorrect composition termination")
    for event in run["trace"]:
        if event["phase"] != "generate" or event["verdict"] != "pass":
            raise ValueError("incorrect composition callback")
        validate_composed_draw(p, event)
    empty = any(not event["choice_nodes"] for event in run["trace"])
    if len(run["trace"]) != (1 if empty else budget):
        raise ValueError("incorrect composition termination")


def validate_composed_draw(p, event):
    def read(part, nodes):
        kind = part["kind"]
        if kind == "tuple":
            return [read(child, nodes) for child in part["parts"]]
        if kind == "branch":
            children = part["parts"]
            index, = scalar_fields([dict(kind="integer", lo=0, hi=len(children)-1)], nodes)
            return read(children[index], nodes)
        if kind == "sequence":
            low, high = part["minimum"], part["maximum"]
            probability = 1 - 1 / (2 + min(max(low, 5), (high-low)/2))
            values = []
            for i in range(high+1):
                if low == high:
                    if i == high:
                        break
                else:
                    marker = next(nodes)
                    forced = i < low or i == high
                    more = i < low if forced else marker["value"]
                    expected = dict(type="boolean", value=more, was_forced=forced,
                                    constraints=dict(p=probability))
                    if type(more) is not bool or difference(expected, marker):
                        raise ValueError("incorrect nested continuation")
                    if not more:
                        break
                values.append(read(part["element"], nodes))
            return values
        return scalar_fields([part], nodes)[0]

    nodes = iter(event["choice_nodes"])
    try:
        value = read(p, nodes)
    except StopIteration:
        raise ValueError("incomplete composition choices") from None
    if list(nodes) or difference(ref.encode([value]), ref.encode(event["draws"])):
        raise ValueError("composition fields disagree with choices")


def validate_tuple_predicate(run):
    """Check the callback independently of the worker and the shrink schedule."""
    p = run["program"]
    for event in run["trace"]:
        if event["verdict"] == "interrupted":
            if event["draws"] or event.get("accepted"):
                raise ValueError("incomplete tuple returned a value")
            continue
        value, = event["draws"]
        fails = p["fail_at"] <= value <= p.get("fail_through", value)
        if event["verdict"] != ("fail" if fails else "pass") or (event.get("accepted") and not fails):
            raise ValueError("incorrect tuple predicate")
        if event["phase"] != "unreported":
            validate_composed_draw(p, event)


def validate_product(parts, run, budget):
    validate_composition(dict(kind="tuple", parts=parts), run, budget)


def scalar_fields(parts, nodes):
    """Reconstruct scalar values from a tape without invoking the generator."""
    choices = iter(nodes)
    fields = []
    for p in parts:
        kind = p["kind"]
        if kind == "constant":
            fields.append(p["value"])
            continue
        node = next(choices)
        x = node["value"]
        if kind in ("boolean", "weighted"):
            q = p["p"] if kind == "weighted" else 0.5
            forced = q in (0., 1.)
            if type(x) is not bool or (forced and x != bool(q)):
                raise ValueError("incorrect scalar boolean")
            expected = dict(type="boolean", value=x, was_forced=forced, constraints=dict(p=q))
        else:
            if isinstance(x, list) and len(x) == 2 and x[0] == "integer":
                x = int(x[1])
            lo, hi = (0, len(p["values"])-1) if kind == "sample" else (p["lo"], p["hi"])
            if type(x) is not int or not lo <= x <= hi:
                raise ValueError("scalar choice outside bounds")
            expected = dict(type="integer", value=x, was_forced=False,
                            constraints=dict(min_value=lo, max_value=hi, weights=None, shrink_towards=0))
            if kind == "affine":
                x = p["scale"] * x + p["offset"]
            elif kind == "sample":
                x = p["values"][x]
        if difference(ref.encode(expected), node):
            raise ValueError("incorrect scalar choice encoding or constraints")
        fields.append(x)
    return fields


def tree_probabilities(limit, target, attempt):
    """Expected branch probabilities for a binary tree, indexed by depth."""
    # Every completed pair has two children, so the smoothed arity is
    # exactly two. Each retry adds one to the cost of branching.
    tail = 1.0 / (3 + 2 * attempt)
    if target == 1:
        return [tail] * limit + [0.0]
    grow = 0.95
    # With constant probability p, expected leaves L satisfy
    # L = (1-p) + 2*p*L. Add high-growth levels until the target fits.
    leaves = (1.0 - tail) / (1.0 - 2 * tail)
    probabilities = [tail] * limit
    for level in range(min(limit, 4096)):
        larger = (1.0 - grow) + 2 * grow * leaves
        if larger > target:
            if leaves < target:
                fraction = (target - leaves) / (larger - leaves)
                probabilities[level] = tail + (grow - tail) * fraction
            break
        probabilities[level] = grow
        leaves = larger
    return probabilities + [0.0]


def tree_needs_retry(depth, goal, leaves):
    """Binary branching has fixed arity, so only a missed size target triggers retry."""
    if 2 * leaves >= goal or depth == 0:
        return False
    # Propagate the expected leaf count at maximum branch probability.
    # Include the transition level after the high-growth levels.
    reachable = 1.0
    for _ in range(min(depth, 4096) + 1):
        reachable = (1.0 - 0.95) + 1.9 * reachable
        if goal <= 2 * reachable:
            return True
    return False


def validate_tree(p, event, *, fresh=False, encoded=False):
    """Read every depth-first attempt, including prefixes abandoned at the leaf cap."""
    nodes = iter(event["choice_nodes"])

    def take():
        node = next(nodes, None)
        if node is None:
            raise ValueError("incomplete tree attempt")
        return node

    def flag(probability, forced=False):
        node = take()
        value = node["value"]
        expected = dict(type="boolean", value=value, was_forced=forced,
                        constraints=dict(p=probability))
        if type(value) is not bool or (forced and value) or difference(expected, node):
            raise ValueError("invalid tree decision")
        return value

    target = 1
    if p["leaves"] >= 2 and flag(0.75):
        target, = scalar_fields([dict(kind="integer", lo=2, hi=p["leaves"])], [take()])

    class LeafLimit(Exception):
        pass

    def subtree(depth):
        nonlocal leaves
        split = flag(probabilities[depth], depth == p["depth"])
        if split:
            return [subtree(depth+1), subtree(depth+1)]
        if leaves == p["leaves"]:
            raise LeafLimit
        leaves += 1
        return scalar_fields([p], [take()])[0]

    retries = 0
    for attempt in range(9):
        goal = max(1, target >> attempt)
        probabilities = tree_probabilities(p["depth"], goal, attempt)
        leaves = 0
        try:
            tree = subtree(0)
        except LeafLimit:
            # The failed leaf has a branch decision but no integer or retry marker.
            continue
        retry = flag(0.5, retries == 2)
        if fresh and retries < 2 and retry != tree_needs_retry(p["depth"], goal, leaves):
            raise ValueError("incorrect fresh tree retry")
        if retry:
            retries += 1
            continue
        expected, verdict = [tree], "pass"
        break
    else:
        expected, verdict = [], "interrupted"
    if encoded:
        expected = ref.encode(expected)
    if list(nodes) or event["verdict"] != verdict or difference(expected, event["draws"]):
        raise ValueError("tree choices disagree with result")


def validate_selection_history(p, run, budget):
    """A nonempty population with even one singleton index still spends the budget."""
    empty = not p["values"] or p.get("maximum", len(p["values"])) == 0
    if len(run["trace"]) != (1 if empty else budget) or run["result"]["status"] != "pass":
        raise ValueError("incorrect selection budget or result")
    for event in run["trace"]:
        if event["phase"] != "generate":
            raise ValueError("unexpected selection phase")
        validate_selection(p, event)


def validate_selection(p, event):
    """Reconstruct picks from decreasing index ranges, preserving repeated positions."""
    kind, population = p["kind"], p["values"]
    remaining = list(range(len(population)))
    low = p.get("minimum", len(population))
    high = min(p.get("maximum", len(population)), len(population))
    probability = 1 - 1 / (2 + min(max(low, 5), (high-low)/2))
    nodes = iter(event["choice_nodes"])
    picked, mapping = [], {}

    def take():
        node = next(nodes, None)
        if node is None:
            raise ValueError("missing position choice")
        return node

    while remaining:
        if low != high:
            marker = take()
            required = len(picked) < low
            forced = required or len(picked) == high
            more = required if forced else marker["value"]
            expected = dict(type="boolean", value=more, was_forced=forced,
                            constraints=dict(p=probability))
            if type(more) is not bool or difference(expected, marker):
                raise ValueError("invalid position continuation")
            if not more:
                break
        elif len(picked) == high:
            break
        index, = scalar_fields([dict(kind="integer", lo=0, hi=len(remaining)-1)], [take()])
        position = remaining.pop(index)
        picked.append(position)
        if kind == "dict":
            value, = scalar_fields([dict(kind="boolean")], [take()])
            mapping[population[position]] = value
    if kind == "subsequence":
        picked.sort()
    result = mapping if kind == "dict" else [population[i] for i in picked]
    if list(nodes) or event["verdict"] != "pass" or difference([result], event["draws"]):
        raise ValueError("position choices disagree with drawn values")


def validate_filter(p, run, budget):
    """Each callback either returns its first nonmultiple or exhausts three attempts."""
    valid = invalid = 0
    result = None
    for event in run["trace"]:
        if result is not None or event["phase"] != "generate":
            raise ValueError("unexpected filter callback")
        nodes = event["choice_nodes"]
        if not 1 <= len(nodes) <= 3:
            raise ValueError("incorrect filter attempt count")
        attempts = scalar_fields([p] * len(nodes), nodes)
        if any(x % p["divisor"] for x in attempts[:-1]):
            raise ValueError("filter retried a matching value")
        if attempts[-1] % p["divisor"]:
            if event["verdict"] != "pass" or difference([attempts[-1]], event["draws"]):
                raise ValueError("incorrect filtered draw")
            valid += 1
            if valid == budget:
                result = dict(status="pass")
        else:
            if len(nodes) != 3 or event["verdict"] != "interrupted" or event["draws"] != []:
                raise ValueError("incorrect filter interruption")
            invalid += 1
            if valid < 10 and invalid == 50 and not p.get("suppress_filter"):
                result = dict(status="health_check", check="filter_too_much")
            elif invalid > 458 + 100 * valid:
                result = dict(status="pass" if valid else "unsatisfiable")
    if result is None or difference(result, run["result"]):
        raise ValueError("incorrect filter termination")


def validate_unique(p, event):
    """Reconstruct distinct integers, counting rejected attempts separately."""
    low, high = p["minimum"], p["maximum"]
    probability = 1 - 1 / (2 + min(max(low, 5), (high-low)/2))
    nodes = iter(event["choice_nodes"])
    distinct = {}
    retries = 0
    while True:
        size = len(distinct)
        exhausted = retries > max(3, 2*size)
        if exhausted and size < low:
            if list(nodes) or event["verdict"] != "interrupted" or event["draws"]:
                raise ValueError("invalid interruption before distinct minimum")
            return
        if low != high:
            marker = next(nodes, None)
            if not marker or type(marker.get("value")) is not bool:
                raise ValueError("missing continuation for distinct integers")
            stop = exhausted or size == high
            required = size < low
            value = required or (not stop and marker["value"])
            expected_marker = dict(type="boolean", value=value, was_forced=required or stop,
                                   constraints=dict(p=probability))
            if difference(expected_marker, marker):
                raise ValueError("incorrect continuation for distinct integers")
            if not value:
                break
        elif size == high:
            break
        node = next(nodes, None)
        if node is None:
            raise ValueError("missing distinct integer attempt")
        x, = scalar_fields([dict(p, kind="integer")], [node])
        if x in distinct:
            retries += 1
        distinct[x] = None
    expected = [["set", sorted(distinct)]] if p["kind"] == "set" else [list(distinct)]
    if list(nodes) or event["verdict"] != "pass" or difference(expected, event["draws"]):
        raise ValueError("distinct integer choices disagree with result")


def validate_sequence(p, run):
    """Check continuation decisions separately from the choices inside each element."""
    element = dict(p, kind="integer") if p["kind"] == "list" else p["element"]
    if element["kind"] not in ("boolean", "integer", "sample"):
        return
    low, high = p["minimum"], p["maximum"]
    probability = 1 - 1 / (2 + min(max(low, 5), (high-low)/2))
    for event in run["trace"]:
        if event["phase"] == "unreported":
            continue
        if event["verdict"] == "interrupted":
            # An interrupted shrink consumes a proper prefix without returning
            # a list. Every continuation on that prefix must request an element.
            if event["phase"] != "shrink" or event["accepted"] is not False or event["draws"] != []:
                raise ValueError("invalid interrupted sequence event")
            nodes = event["choice_nodes"]
            if low == high:
                if len(nodes) >= high:
                    raise ValueError("complete fixed sequence marked interrupted")
            else:
                if len(nodes) > 2*high:
                    raise ValueError("interrupted sequence exceeds maximum length")
                for i, flag in enumerate(nodes[::2]):
                    expected = dict(type="boolean", value=True, was_forced=i<low,
                                    constraints=dict(p=probability))
                    if difference(expected, flag):
                        raise ValueError("incorrect interrupted continuation")
                nodes = nodes[1::2]
            scalar_fields([element]*len(nodes), nodes)
            continue
        xs, = event["draws"]
        n = len(xs)
        if not low <= n <= high:
            raise ValueError("sequence outside length bounds")
        nodes = event["choice_nodes"]
        if low == high:
            if len(nodes) != n:
                raise ValueError("fixed sequence must omit continuation choices")
        else:
            if len(nodes) != 2*n+1:
                raise ValueError("missing or extra sequence choices")
            for i, flag in enumerate(nodes[::2]):
                expected = dict(type="boolean", value=i<n, was_forced=i<low or i==high,
                                constraints=dict(p=probability))
                if difference(expected, flag):
                    raise ValueError("incorrect continuation choice")
            nodes = nodes[1::2]
        fields = scalar_fields([element]*n, nodes)
        if difference(ref.encode(fields), ref.encode(xs)):
            raise ValueError("sequence fields disagree with choices")


def validate_singleton(p, seed, budget, run):
    """A fixed list of one integer must preserve every scalar observation."""
    scalar = dict(p, kind="integer")
    del scalar["minimum"], scalar["maximum"]
    raw = ref.record(scalar, seed, budget=budget)
    expected = [dict(event, draws=[event["draws"]]) for event in raw["trace"]]
    result = raw["result"]
    if "draws" in result:
        result = dict(result, draws=[result["draws"]])
    if difference(expected, run["trace"]) or difference(result, run["result"]):
        raise ValueError("fixed singleton changed scalar choices or result")


def validate_sum_history(p, run):
    """Check list sum failure history, allowing silent adoption of cached probes."""
    if not (p["kind"] == "list" and (p["minimum"] < p["maximum"] or p["minimum"] == p["maximum"] == 2)
            and p["lo"] == 0 and "fail_at" in p
            and not p.get("even_only") and "multiple_of" not in p):
        return
    trace, result = run["trace"], run["result"]
    # Continuation tapes sort by length first, then by the nonnegative values.
    best = None
    failures = set()
    confirmations = accepted = 0
    for i, event in enumerate(trace):
        phase, verdict = event["phase"], event["verdict"]
        if best is None:
            expected = "generate"
        elif confirmations < 5:
            expected = "unreported"
        else:
            expected = "final" if i == len(trace)-1 else "shrink"
        if phase != expected:
            raise ValueError("incorrect list sum phase")
        if verdict == "interrupted":
            if phase != "shrink" or event.get("accepted") is not False:
                raise ValueError("invalid interrupted candidate attempt")
            continue
        candidate = tuple(event["draws"][0])
        fails = p["fail_at"] <= sum(candidate) <= p.get("fail_through", sum(candidate))
        if verdict != ("fail" if fails else "pass"):
            raise ValueError("list sum verdict disagrees with sum")
        if phase == "unreported":
            if candidate != best or event["choice_nodes"] is not None:
                raise ValueError("list sum confirmation changed")
            confirmations += 1
        elif phase == "generate" and fails:
            best = candidate
        elif phase == "shrink":
            if type(event.get("accepted")) is not bool:
                raise ValueError("missing candidate acceptance decision")
            if event["accepted"]:
                if not fails or (len(candidate), candidate) >= (len(best), best):
                    raise ValueError("accepted candidate did not improve")
                accepted += 1
                best = candidate
        elif phase == "final":
            # An earlier failing probe may have been reused from cache
            # without a second callback reporting its acceptance (F157).
            if candidate not in failures or (len(candidate), candidate) > (len(best), best):
                raise ValueError("final candidate is unseen or worse")
        if fails:
            failures.add(candidate)
    if best is None:
        if result["status"] != "pass":
            raise ValueError("unexpected list sum result")
    elif (trace[-1]["phase"] != "final" or result["status"] != "fail"
          or result["draws"] != trace[-1]["draws"] or accepted > 500):
        raise ValueError("invalid list sum result or improvement count")


# Network indices follow the pinned special.rs tables (MIT, see
# implementations/rust/LICENSE.hegel). Use CIDR arithmetic for the bounds.
V4_NETWORKS = tuple(map(ipaddress.IPv4Network, (
    "0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8",
    "169.254.0.0/16", "172.16.0.0/12", "192.0.0.0/24", "192.0.0.0/29",
    "192.0.0.8/32", "192.0.0.9/32", "192.0.0.10/32", "192.0.0.170/32",
    "192.0.0.171/32", "192.0.2.0/24", "192.31.196.0/24", "192.52.193.0/24",
    "192.88.99.0/24", "192.168.0.0/16", "192.175.48.0/24", "198.18.0.0/15",
    "198.51.100.0/24", "203.0.113.0/24", "240.0.0.0/4", "255.255.255.255/32",
)))
V6_NETWORKS = tuple(map(ipaddress.IPv6Network, (
    "::1/128", "::/128", "::ffff:0:0/96", "64:ff9b::/96", "64:ff9b:1::/48",
    "100::/64", "2001::/23", "2001::/32", "2001:1::1/128", "2001:1::2/128",
    "2001:2::/48", "2001:3::/32", "2001:4:112::/48", "2001:10::/28",
    "2001:20::/28", "2001:db8::/32", "2002::/16", "2620:4f:8000::/48",
    "fc00::/7", "fe80::/10",
)))


def validate_address(p, event):
    """Rebuild one IP address or UUID from the exact sequence of raw fields."""
    nodes = iter(event["choice_nodes"])

    def field(hi=None, lo=0):
        node = next(nodes, None)
        if node is None:
            raise ValueError("missing address field")
        value = node["value"]
        if hi is None:
            if type(value) is not bool:
                raise ValueError("invalid nil flag")
            kind, constraints = "boolean", dict(p=0.1)
        else:
            if isinstance(value, list) and len(value) == 2 and value[0] == "integer":
                value = int(value[1])
            if type(value) is not int or not lo <= value <= hi:
                raise ValueError("address field outside bounds")
            kind = "integer"
            constraints = dict(min_value=lo, max_value=hi, shrink_towards=0, weights=None)
        expected = dict(type=kind, constraints=constraints, value=value, was_forced=False)
        mismatch = difference(ref.encode(expected), node)
        if mismatch:
            raise ValueError(f"invalid address choice {mismatch}")
        return value

    def words():
        return (field(2**64 - 1) << 64) | field(2**64 - 1)

    if p["kind"] == "uuid":
        if p["allow_nil"] and field():
            value = uuid.UUID(int=0)
        else:
            version = p["version"] or None
            bits = words()
            value = uuid.UUID(int=bits if version else bits or 1, version=version)
        draw = value.hex
    elif "base" in p:
        net = ipaddress.IPv4Network((p["base"], p["prefix"]))
        draw = str(ipaddress.IPv4Address(field(int(net.broadcast_address), int(net.network_address))))
    else:
        v4 = p["kind"] == "ipv4" or (p["mixed"] and field(1) == 0)
        if field(1):
            networks = V4_NETWORKS if v4 else V6_NETWORKS
            network = networks[field(len(networks) - 1)]
            address = network[field(network.num_addresses - 1)]
        elif v4:
            address = ipaddress.IPv4Address(bytes(field(255) for _ in range(4)))
        else:
            address = ipaddress.IPv6Address(words())
        draw = str(address) if v4 else address.packed.hex()
    if list(nodes) or event["draws"] != [draw] or event["verdict"] != "pass" or event["phase"] != "generate":
        raise ValueError(f"expected one complete address draw of {draw}")


def scalar_ranges(p):
    """Resolve an alphabet by sweeping boundaries of constant membership."""
    if p["kind"] == "characters":
        limit = {None: 0x10ffff, "utf-8": 0x10ffff, "ascii": 127,
                 "latin-1": 255, "iso-8859-1": 255}[p.get("codec")]
        lo, hi = p["min_codepoint"], min(p["max_codepoint"], limit)
        extra = set(map(ord, p["include_characters"]))
        omit = set(map(ord, p["exclude_characters"]))
    elif p.get("alphabet") is not None:
        lo, hi, extra, omit = 1, 0, set(map(ord, p["alphabet"])), set()
    else:
        return [[0, 0xd7ff], [0xe000, 0x10ffff]]

    bounds = {lo, hi+1, 0xd800, 0xe000}
    for n in extra | omit:
        bounds.update((n, n+1))
    cuts = sorted(bounds)
    spans = []
    for a, b in zip(cuts, cuts[1:]):
        if 0xd800 <= a < 0xe000 or a in omit or not (lo <= a <= hi or a in extra):
            continue
        if spans and spans[-1][1] + 1 == a:
            spans[-1][1] = b-1
        else:
            spans.append([a, b-1])
    return spans


def validate_float(p, event, tape=None):
    """Validate binary64 choices independently of their public projection."""
    if event["verdict"] != "pass" or event["phase"] != "generate" or len(event["choice_nodes"]) != 1:
        raise ValueError("incomplete floating-point draw")
    node, = event["choice_nodes"]
    lo, hi = float(p.get("lo", -math.inf)), float(p.get("hi", math.inf))
    normal, tiny = {32: (2.**-126, 2.**-149), 64: (2.**-1022, 2.**-1074)}[p["width"]]
    def next_up(x):
        if p["width"] == 64:
            return math.nextafter(x, math.inf)
        if x == 0:
            return tiny
        pattern, = struct.unpack(">I", struct.pack(">f", x))
        return struct.unpack(">f", struct.pack(">I", pattern + (1 if x > 0 else -1)))[0]

    if p.get("lo_open"):
        lo = next_up(lo)
    if p.get("hi_open"):
        hi = -next_up(-hi)
    minimum = tiny if lo < normal and hi > -normal else normal

    def bits(x):
        return int.from_bytes(struct.pack(">d", x), "big")

    def wire(x):
        return ["float", bits(x)] if not math.isfinite(x) or bits(x) == 1 << 63 else x

    def ordered(x):
        return x, math.copysign(1., x)

    value = node["value"]
    if isinstance(value, list):
        tag, number = value
        if isinstance(number, list) and number[0] == "integer":
            number = int(number[1])
        if tag != "float" or type(number) is not int or not 0 <= number < 2**64:
            raise ValueError("invalid float tag")
        raw, = struct.unpack(">d", number.to_bytes(8, "big"))
    else:
        raw = float(value)
    unbounded = lo == -math.inf and hi == math.inf
    constraints = dict(min_value=wire(lo), max_value=wire(hi), allow_nan=unbounded,
                       allow_infinity=lo == -math.inf or hi == math.inf,
                       smallest_nonzero_magnitude=minimum)
    expected = dict(type="float", constraints=constraints, value=wire(raw), was_forced=False)
    mismatch = difference(ref.encode(expected), ref.encode(node))
    if mismatch:
        raise ValueError(("invalid float choice", mismatch))
    if math.isnan(raw):
        if not unbounded:
            raise ValueError("NaN outside domain")
    elif not ordered(lo) <= ordered(raw) <= ordered(hi) or 0 < abs(raw) < minimum:
        raise ValueError("float outside domain")
    if tape is not None and tape != struct.pack("<IBd", 1, 2, raw):
        raise ValueError("float tape disagrees with choice bits")
    public = raw
    if p["width"] == 32 and math.isfinite(raw):
        try:
            public, = struct.unpack(">f", struct.pack(">f", raw))
        except OverflowError:
            # A finite choice may exceed binary32. Its mantissa selects a
            # position between the clipped endpoints before rounding.
            largest = float.fromhex("0x1.fffffep127")
            a, b = max(lo, -largest), min(hi, largest)
            mask = (1 << 52) - 1
            mapped = a + (b - a) * ((bits(raw) & mask) / mask)
            # Cancellation can lose a one-sided bound altogether.
            # Preserve the ceiling's zero sign on equality.
            if 0 < abs(mapped) < minimum:
                mapped = -minimum if minimum > b else minimum
            mapped = min(b, max(a, mapped))
            public, = struct.unpack(">f", struct.pack(">f", mapped))
    if event["draws"] != [portable(public)]:
        raise ValueError(("wrong float projection", event["draws"], portable(public)))


def validate_sized(p, event):
    """Require a single typed choice and its exact public projection."""
    if event["verdict"] != "pass" or event["phase"] != "generate" or len(event["draws"]) != 1:
        raise ValueError("incomplete byte or text draw")
    value, = event["draws"]
    lo, hi = (1, 1) if p["kind"] == "characters" else (p["minimum"], p["maximum"])
    constraints = dict(min_size=lo, max_size=hi)
    if p["kind"] == "binary":
        kind = "bytes"
        if not (isinstance(value, list) and len(value) == 2 and value[0] == "bytes"
                and isinstance(value[1], str)):
            raise ValueError("expected tagged bytes")
        data = base64.b64decode(value[1], validate=True)
        if value != portable(data):
            raise ValueError("noncanonical base64")
        size = len(data)
    else:
        kind = "string"
        ranges = constraints["intervals"] = scalar_ranges(p)
        if not isinstance(value, str) or any(
                not any(a <= ord(c) <= b for a, b in ranges) for c in value):
            raise ValueError("outside scalar domain")
        size = len(value)
    if not lo <= size <= hi:
        raise ValueError("invalid scalar or byte count")
    nodes = [dict(type=kind, value=value, constraints=constraints, was_forced=False)]
    if kind == "string" and not ranges:
        nodes = []
    mismatch = difference(nodes, event["choice_nodes"])
    if mismatch:
        raise ValueError(("invalid sized choice", mismatch))


def float_history(p, run, budget):
    """Check callback windows, confirmation calls, accepted nodes and the final raw tape."""
    from mixed_campaign import payload
    trace = run['trace']
    first = None
    for i, event in enumerate(trace):
        x, = event['draws']
        lo, hi = p['fail_at'], p.get('fail_through', math.inf)
        transform = p.get('fail_transform')
        failed = lo <= x <= hi
        if transform == 'negate':
            failed = -hi <= x <= -lo
        elif transform == 'abs':
            failed = (x >= 0 and failed) or (x < 0 and -hi <= x <= -lo)
        elif transform == 'magnitude_bits':
            magnitude, = struct.unpack('>Q',struct.pack('>d',abs(x)))
            failed = lo <= magnitude <= hi
        elif 'fail_transform' in p:
            raise ValueError('unknown float transform')
        if failed != (event['verdict'] == 'fail') or event['verdict'] not in ('pass','fail'):
            raise ValueError('wrong float predicate')
        event['draws'] = portable(event['draws'])
        normalize_floats(event)
        if first is None:
            if event['phase'] != 'generate' or i >= budget:
                raise ValueError('wrong generation budget')
            if failed:
                first, best = i, event
        elif i <= first+5:
            if event != dict(trace[first], phase='unreported', choice_nodes=None):
                raise ValueError('unstable float confirmation')
            continue
        elif i == len(trace)-1:
            if event != dict(best, phase='final'):
                raise ValueError('final float differs from accepted choice')
        elif event['phase'] != 'shrink' or type(event.get('accepted')) is not bool:
            raise ValueError('missing shrink decision')
        elif (math.isnan(x) and int(best['draws'][0][1],16) & ((1<<63)-1) > 0x7ff0000000000000):
            # NaNs tie for a single choice. Only the canonical probe
            # replaces the tape, and only if it still reproduces.
            if event['accepted']:
                raise ValueError('accepted equal-ranked NaN')
            if failed and event['draws'] == [['f64','7ff8000000000000']]:
                best = {k:v for k,v in event.items() if k != 'accepted'}
        elif event['accepted']:
            if not failed:
                raise ValueError('accepted passing candidate')
            best = {k:v for k,v in event.items() if k != 'accepted'}
        validate_float(p, dict(event,phase='generate',verdict='pass'))
    if first is None:
        if len(trace) != budget or run['result'] != {'status':'pass'}:
            raise ValueError('incomplete passing float search')
    else:
        result = run['result']
        result['draws'] = portable(result['draws'])
        if len(trace) < first+7 or result['status'] != 'fail' or result['draws'] != best['draws']:
            raise ValueError('incomplete failing float search')
        validate_float(p, dict(best,phase='generate',verdict='pass'), payload(result['blob']))
    return run


def record(p, seed, budget=ref.OPTIONS["test_cases"]):
    if p["kind"] == "float-prefix":
        phases = ref.PHASES if p.get("shrink", True) else (h.Phase.generate,)
        run = ref.record(p, seed, budget=budget, phases=phases)
        for event in run["trace"]:
            event["draws"] = portable(event["draws"])
            normalize_floats(event)
        if "draws" in run["result"]:
            run["result"]["draws"] = portable(run["result"]["draws"])
        return run
    if p["kind"] == "counted-sum" and p.get("shrink") is False:
        return ref.record(p, seed, budget=budget, phases=(h.Phase.generate,))
    if p["kind"] == "streams" and not p.get("shrink"):
        return ref.record(p, seed, budget=budget, phases=(h.Phase.generate,))
    if p["kind"] not in VALUE_KINDS:
        run = ref.record(p, seed, budget=budget)
        if p["kind"] in ("list", "sequence"):
            validate_sequence(p, run)
            validate_sum_history(p, run)
            if p["kind"] == "list" and p["minimum"] == p["maximum"] == 1:
                validate_singleton(p, seed, budget, run)
        if p["kind"] == "tuple":
            if "fail_at" in p:
                validate_tuple_predicate(run)
            else:
                validate_product(p["parts"], run, budget)
        elif p["kind"] == "branch" or (p["kind"] == "sequence" and "fail_at" not in p):
            validate_composition(p, run, budget)
        if p["kind"] == "counted":
            from counted_replay import validate_history
            validate_history(p, run)
        if p["kind"] == "dependent":
            validate_dependent_run(p, run)
        return run
    run = ref.record(p, seed, budget=budget, generator=generator(p))
    if p["kind"] == "float" and "fail_at" in p:
        return float_history(p, run, budget)
    if p["kind"] == "filter":
        validate_filter(p, run, budget)
    for index, event in enumerate(run["trace"]):
        event["draws"] = portable(event["draws"])
        if p["kind"] in ("unique", "set"):
            validate_unique(p, event)
        if p["kind"] == "tree":
            # After ten valid cases a mutation can supply the retry choice.
            validate_tree(p, event, fresh=index < 10)
        if p["kind"] in ("ipv4", "ipv6", "uuid"):
            validate_address(p, event)
        if p["kind"] in ("text", "binary", "characters"):
            validate_sized(p, event)
        normalize_floats(event)
        if p["kind"] == "float":
            validate_float(p, event)
    if p["kind"] == "float" and (len(run["trace"]) != budget or run["result"] != {"status": "pass"}):
        raise ValueError("unexpected float generation count")
    if p["kind"] in ("text", "binary", "characters"):
        count = budget if run["trace"][0]["choice_nodes"] else 1
        if len(run["trace"]) != count or run["result"] != {"status": "pass"}:
            raise ValueError("unexpected sized generation count")
    if p["kind"] in ("permutation", "subsequence", "dict"):
        validate_selection_history(p, run, budget)
    return run


def normalize_floats(event):
    # Some JSON readers normalize -0.0. Use the exceptional float
    # tag so both the raw sign and the returned sign survive replay.
    for node in event["choice_nodes"] or []:
        if node["type"] == "float":
            for obj, key in ((node, "value"), (node["constraints"], "min_value"),
                             (node["constraints"], "max_value")):
                if obj[key] == 0.0 and struct.pack(">d", obj[key])[0]:
                    obj[key] = ["float", 1 << 63]


def corpus(*, floats=False):
    data = ref.corpus(seeds=())
    data["schema"] = "oracle-values-1"
    for p in PROGRAMS:
        if (p["kind"] == "float") != floats:
            continue
        # Seed 2 exercises +infinity and a noncanonical NaN payload.
        seeds = (0, 2, 42, 2**64 - 1) if floats else (0, 42, 2**64 - 1)
        for seed in seeds:
            data["runs"].append(record(p, seed))
    return ref.encode(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for floats, path in [(False, FILE), (True, FILE.with_name("floats.json"))]:
        data = corpus(floats=floats)
        encoded = (json.dumps(data, indent=2, sort_keys=True, allow_nan=False) + "\n").encode()
        if args.check:
            if path.read_bytes() != encoded:
                raise SystemExit("oracle fixture drift")
        else:
            path.parent.mkdir(exist_ok=True)
            path.write_bytes(encoded)
        print(len(data["runs"]), "runs,", sum(len(r["trace"]) for r in data["runs"]), "calls")
