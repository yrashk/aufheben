"""Deterministic shrink passes for integer draws, pairs and list sums."""
from .engine import Case, bool_node, int_node, label, probability, verdict
from .wire import blob, node_values


# Pass order and observer protocol adapted from libhegel d5c3c738,
# native/shrinker/{mod,scheduling}.rs and observability/shrinking.rs.
# MIT, copyright 2026 Antithesis, LLC. See LICENSE.hegel.
_SCALAR_SCHEDULE = """
remove_discarded delete_spans shrink_duplicates try_trivial_spans
pass_to_descendant reorder_spans node_program_5 node_program_4 node_program_3
node_program_2 node_program_1 delete_chunks delete_between_repeats zero_choices
swap_integer_sign binary_search_integer_towards_zero bind_deletion
minimize_individual_choices lower_common_node_offset redistribute_integers
lower_integers_together sort_values swap_adjacent_blocks shrink_floats
redistribute_numeric_pairs scale_numeric_pairs shrink_bytes redistribute_bytes_pairs
shrink_timezones shrink_grammar_strings shrink_strings lower_duplicated_characters
normalize_unicode_chars redistribute_string_pairs lower_and_bump
try_shortening_via_increment shrink_clone_streams mutate_and_shrink
""".split()


class _ScalarSteps:
    """One deterministic sweep sequence for a single integer choice."""

    def __init__(self):
        self.invocation = 0

    def enter(self, name):
        self.invocation += 1
        self.name = name
        self.candidate = 0

    def metadata(self):
        return {"pass": self.name, "invocation": self.invocation, "candidate": self.candidate,
                "kind": "probe" if self.name == "try_shortening_via_increment" else "full",
                "sweep": "fast"}

    def run(self, actions, progress):
        passes = _SCALAR_SCHEDULE
        while True:
            promoted, idle = [], []
            self.enter("remove_discarded")
            for name in passes:
                # Even inapplicable passes and the cleanup between them
                # consume an invocation. A successful pass runs again.
                self.enter("remove_discarded")
                start = progress()
                action = actions.get(name)
                while True:
                    self.enter(name)
                    before = progress()
                    if action:
                        action()
                    if before == progress() or name == "mutate_and_shrink":
                        break
                (promoted if progress() > start else idle).append(name)
            if not promoted:
                return
            passes = promoted + idle


def repeat_cuts(ns):
    """Find consecutive occurrences of typed windows, then compare full nodes."""
    cuts = set()
    for width in (4, 3, 2, 1):
        previous = {}
        for i in range(len(ns) - width + 1):
            window = ns[i:i+width]
            # A True flag and integer 1 compare equal in Python. Include
            # the node type, then verify constraints and forced state too.
            key = tuple((n["type"], n["value"]) for n in window)
            j = previous.get(key)
            if j is not None and i-j >= 2 and ns[j:j+width] == window:
                cuts.add((j, i))
            previous[key] = i
    return sorted(cuts, reverse=True)


def search(attempt, *, limit=None):
    k = 1
    while attempt(k):
        if limit is not None and k > limit // 2:
            return
        k = k + 1 if k < 5 else k * 2
    if k > 5:
        a, b = k // 2, k
        while b - a > 1:
            mid = (a + b) // 2
            if attempt(mid):
                a = mid
            else:
                b = mid


def factors(n):
    d = 2
    while d <= 1000 and d*d <= n:
        if n % d == 0:
            yield d
            while n % d == 0:
                n //= d
        d += 1
    if n > 1:
        yield n


def minimize(current, attempt, prefix):
    attempt(0)
    attempt(1)
    initial = current()
    size = initial.bit_length()
    search(lambda k: k < size and attempt(initial % (1 << (size-k))))
    base = current()
    if base > 255:
        attempt(base >> (base.bit_length() - 8))
        attempt(base & 255)
    while current() > 0:
        before = current()
        search(lambda k: attempt(before >> k))
        for d in (3, 5, 7, 10):
            if current() >= d:
                attempt(current() // d)
        for d in factors(current()):
            if d > 7:
                attempt(current() // d)
        for radix in (10, 2):
            n, power = current(), radix
            while power < n and n % power == 0:
                if n % (power * radix):
                    attempt(power)
                    break
                power *= radix
        for step in (2, 1):
            base = current()
            search(lambda k: base >= k*step and attempt(base - k*step))
        if before == current():
            break
    distance = current()
    bits = distance.bit_length()
    keep, step = 2, 1
    while bits > 8 and keep < bits:
        if prefix(distance >> (bits - keep)):
            break
        if keep >= 8 and keep & (keep - 1) == 0:
            step = keep // 2
        keep += step


def rank(x):
    return 2*abs(x) - (x > 0)


def order(xs):
    return len(xs), tuple(map(rank, xs))


def chain(nodes):
    depth = 0
    while len(nodes) == 1 and nodes[0]["type"] == "clone":
        nodes = nodes[0]["value"]
        depth += 1
    return depth, nodes


def sibling_integers(nodes):
    return len(nodes) == 2 and all(
        n["type"] == "clone" and len(n["value"]) == 1
        and n["value"][0]["type"] == "integer" for n in nodes)


def integer_pair(leaf):
    return (len(leaf) == 2 and all(n["type"] == "integer" for n in leaf)
            and (leaf[0]["constraints"] == leaf[1]["constraints"]
                 or all(n["constraints"]["min_value"] == 0 for n in leaf)))


def shrink(p, trace, rng, evaluate=None, report=None, *, child=False):
    if p["kind"] == "float-prefix":
        from .float_shrink import shrink_prefix
        return shrink_prefix(p, trace, rng, evaluate, report)
    if p["kind"] == "float":
        from .float_shrink import shrink_float
        return shrink_float(p, trace, evaluate, report)
    if p["kind"] in ("counted", "counted-sum"):
        from .counted import shrink_counted
        return shrink_counted(p, trace, rng)
    # A fixed singleton has one integer choice and no continuation flags.
    singleton = p["kind"] == "list" and p["minimum"] == p["maximum"] == 1
    lists = p["kind"] == "list" and not singleton
    minimum = p["minimum"] if lists else 0
    fixed_pair = lists and p["minimum"] == p["maximum"] == 2
    # A signed fixed pair has the same two primitive spans as a tuple.
    # Keep list-shaped draws and their sum predicate in the direct engine.
    signed_list = fixed_pair and p["lo"] < 0 <= p["hi"]
    product = p["kind"] == "tuple" or signed_list
    if product:
        if signed_list:
            reorder_fields = True
        elif evaluate:
            reorder_fields = p["reorder"]
        else:
            parts = p["parts"]
            reorder_fields = len(parts) == 2 and label(parts[0]) == label(parts[1])
        fields = trace[-1]["choice_nodes"]
        if not integer_pair(fields):
            raise ValueError("expected compatible integer domains")
        bounds = fields[0]["constraints"]
        lo, hi = bounds["min_value"], bounds["max_value"]
    else:
        lo, hi = p["lo"], p["hi"]
    if sibling_integers(trace[-1]["choice_nodes"]):
        from .siblings import reduce_pair
        return reduce_pair(p, trace, rng, evaluate, report)
    depth, leaf = chain(trace[-1]["choice_nodes"])
    if depth and leaf and leaf[0].get("constraints") and leaf[0]["type"] == "integer":
        c = leaf[0]["constraints"]
        lo, hi = c["min_value"], c["max_value"]
        p = dict(p, lo=lo, hi=hi)
    pair = product or (depth > 0 and integer_pair(leaf))
    if pair:
        fixed_pair = True
        minimum = 2
        p = dict(p, minimum=2, maximum=2)
    if p["kind"] == "streams" and not (pair or (depth and len(leaf) == 1 and leaf[0]["type"] == "integer")):
        raise ValueError("unsupported clone shrink schedule")
    best = tuple(n["value"] for n in leaf if n["type"] == "integer")
    # A branch-shape probe caches zero before the ordinary pass adopts it.
    coarse = not product and not depth and not lists and lo == 0 and best[0] <= 10
    # Reduce distances from the closest allowed value to zero.
    reflected = not lists and hi < 0
    origin = hi if reflected else max(lo, 0) if not lists else 0
    def restore(x):
        return origin - x if reflected else origin + x
    lo, hi = (0, hi - lo) if reflected else (lo - origin, hi - origin)
    best = tuple(origin - x if reflected else x - origin for x in best)
    second_hi = leaf[1]["constraints"]["max_value"] if pair and not origin else hi

    def upper(i):
        return second_hi if i == 1 else hi

    checkpoint = best
    changed = set()
    seen = {best}
    q = probability(p) if lists else None

    def nested(level, node=None):
        root = child = Case(None)
        for _ in range(level):
            child = child.clone()
        if node:
            child.record_node(node)
        elif level == depth:
            child.record_spans("integer", 0)
        return root.nodes

    def pair_nodes(xs):
        root = current = Case(None)
        for _ in range(depth):
            current = current.clone()
        for i, x in enumerate(xs):
            c = leaf[i]["constraints"]
            current.record_node(int_node(c["min_value"], c["max_value"], restore(x)))
        if len(xs) < 2:
            current.record_spans("integer", 0)
        return root.nodes

    def nodes(xs):
        if pair:
            return pair_nodes(xs)
        if not lists:
            node = int_node(p["lo"], p["hi"], restore(xs[0]))
            return nested(depth, node) if depth else [node]
        if fixed_pair:
            return [int_node(lo, hi, x) for x in xs]
        out = []
        for i, x in enumerate(xs):
            out.extend((bool_node(True, q, i < minimum), int_node(lo, hi, x)))
        return out + [bool_node(False, q, len(xs) == p["maximum"])]

    def event(xs, phase, cached=None):
        if signed_list:
            draws = [list(xs)]
        elif product and not evaluate:
            draws = [Case(None, tuple(map(restore, xs))).draw(p)]
        elif pair:
            draws = list(map(restore, xs))
        elif singleton:
            draws = [[restore(xs[0])]]
        elif lists:
            draws = [list(xs)]
        elif p["kind"] == "affine":
            draws = [p["offset"] + p["scale"] * restore(xs[0])]
        else:
            draws = [restore(xs[0])]
        status = cached or (evaluate(nodes(xs), phase) if evaluate else verdict(p, draws))
        return dict(phase=phase, draws=draws, verdict=status,
                    choice_nodes=None if phase == "unreported" else nodes(xs))

    if not child:
        trace.extend(event(best, "unreported") for _ in range(5))

    steps = _ScalarSteps() if report and p["kind"] == "integer" and not (depth or child or pair) else None
    outcomes = {best: "fail"}
    improvements = 0  # MAX_SHRINKS counts adoptions, including cached ones.

    def attempt(xs, mode="reduce"):
        nonlocal best, improvements
        if improvements >= 500:
            return False
        if len(xs) < minimum or (fixed_pair and len(xs) != 2):
            return False
        if pair and not all(lo <= x <= upper(i) for i, x in enumerate(xs)):
            return False
        better = order(xs) < order(best)
        if not better and mode == "reduce":
            return False
        if steps:
            # Number attempts before consulting the execution cache.
            steps.candidate += 1
        e = event(xs, "shrink", outcomes.get(xs) if mode != "continuation" else None)
        outcomes[xs] = e["verdict"]
        ok = better and mode != "inspect" and e["verdict"] == "fail"
        if xs not in seen or mode == "continuation":
            if mode == "probe":
                rng.spawn()
            seen.add(xs)
            accepted = ok and not (coarse and xs[0] == 0)
            trace.append(dict(e, accepted=accepted))
            if steps:
                report(accepted, steps.metadata())
            elif report:
                report(accepted)
        if ok:
            improvements += 1
            best = xs
            if len(best) == len(checkpoint):
                changed.update(i for i, x in enumerate(best) if x != checkpoint[i])
            else:
                changed.clear()
        return ok

    def replace(i, x, mode="reduce"):
        return best[i] == x or (lo <= x <= upper(i) and attempt(best[:i]+(x,)+best[i+1:], mode))

    # Interleave signs to the shorter endpoint, then use the longer tail.
    paired = min(-lo, hi)

    def position(x):
        return rank(x) if abs(x) <= paired else abs(x) + paired

    def at(j):
        if j <= 2*paired:
            return (j+1)//2 if j % 2 else -(j//2)
        return j-paired if lo == 0 or hi > -lo else paired-j

    def by_index(i, delta, mode="inspect", anchor=None):
        j = position(best[i] if anchor is None else anchor) + delta
        if 0 <= j <= upper(i) - lo:
            replace(i, at(j), mode)

    def lower_offset():
        nonlocal checkpoint
        active = {i for i, v in enumerate(best) if v and i in changed}
        if len(active) > 1:
            base = best
            offset = min(abs(base[i]) for i in active)
            for sign in ((1, -1) if pair and lo < 0 else (1,)):
                search(lambda k: k <= offset and attempt(tuple(
                    sign * (x-k if x > 0 else x+k) if i in active else x
                    for i, x in enumerate(base))))
            changed.clear()
            checkpoint = best

    def binary():
        while True:
            old = best
            for i in range(len(best)):
                def lower(v):
                    if replace(i, v) or (v > 0 and replace(i, -v)):
                        lower_offset()
                        return True
                    return False
                minimize(lambda: abs(best[i]), lower, lambda v: replace(i, -v if best[i] < 0 else v))
            if steps or old == best:
                break

    def reduce_group(places):
        def group(v):
            return (pair or v >= 0) and attempt(tuple(v if i in places else x for i, x in enumerate(best)))
        group(0)
        v = best[places[0]]
        direction = -1 if v < 0 else 1
        search(lambda k: group(direction * (abs(v) >> k)))
        for step in (2, 1):
            if best[places[0]]:
                search(lambda k: group(best[places[0]] - direction*k*step))

    def delete_spans():
        while True:
            old, k, previous = best, 0, None
            while k < 2 * len(best):
                i = k // 2
                shorter = best[:i] + best[i+1:]
                if len(best) == minimum and previous != (best, i):
                    previous = best, i
                    raw(tape(shorter))
                else:
                    attempt(shorter)
                k += 1
            if old == best:
                break

    def duplicates():
        if len(best) > 1:
            if not minimum:
                attempt(())
            while True:
                snapshot = best
                for value in dict.fromkeys(snapshot):
                    places = [i for i, x in enumerate(snapshot) if x == value]
                    if value and len(places) > 1:
                        reduce_group(places)
                        if 3 <= len(places) <= 8:
                            for skip in places:
                                if any(best[i] != value for i in places):
                                    break
                                reduce_group([i for i in places if i != skip])
                if best == snapshot:
                    break

    def tape(xs):
        return node_values(nodes(xs))

    def raw(ts):
        # A cut can turn an integer into a continuation flag or vice versa.
        xs = ()
        for i, x in enumerate(ts):
            if i % 2:
                xs += (int(x),)
            elif not x and len(xs) >= minimum:
                attempt(xs)
                return
        ns = nodes(xs)
        partial = ns[:-1] + ([bool_node(True, q, len(xs) < minimum)] if len(ts) % 2 else [])
        interrupted(partial)

    # A longer interrupted path predicts strict prefixes. Repeating the
    # exact exhausted tape still invokes the callback.
    partial_paths = set()

    def interrupted(partial, *, probe=False):
        if improvements >= 500:
            return
        prefix = tuple(n["value"] for n in partial)
        if not probe and any(len(path) > len(prefix) and path[:len(prefix)] == prefix for path in partial_paths):
            return
        partial_paths.add(prefix)
        if probe or not any(nodes(v)[:len(partial)] == partial for v in seen):
            if evaluate:
                evaluate(partial, "interrupted")
                report(False)
            trace.append(dict(phase="shrink", draws=[], choice_nodes=partial,
                              verdict="interrupted", accepted=False))

    def chunks():
        ts = tape(best)
        n = len(ts)
        for k in range(min(5,n-1),0,-1):
            for i in range(n-k+1):
                raw(ts[:i]+ts[i+k:])
        for k in range(min(8, n-1), 0, -1):
            for i in reversed(range(n-k)):
                shorter = ts[:i]+ts[i+k:]
                raw(shorter)
                if i and ts[i-1]:
                    shorter[i-1] = False if ts[i-1] is True else ts[i-1]-1
                    raw(shorter)
        for start, end in repeat_cuts(nodes(best)):
            ts = tape(best)
            if end <= len(ts):
                raw(ts[:start] + ts[end:])
        ts = tape(best)
        k = len(ts)
        while k:
            i = 0
            while i+k <= len(ts):
                if not ts[i]:
                    i += 1
                else:
                    # A replacement touching any forced node is refused
                    # as a whole. The scan still advances by the block width.
                    if (not any(i <= 2*j < i+k for j in range(minimum))
                            and (i+k < len(ts) or len(best) < p["maximum"])):
                        raw(ts[:i] + [type(x)() for x in ts[i:i+k]] + ts[i+k:])
                    i += k
            k //= 2

    def two(i, x, j, y):
        return best[:i]+(x,)+best[i+1:j]+(y,)+best[j+1:]

    def transfer_values():
        # Preserve the sum. This pass can move ahead of joint lowering
        # on the next sweep even if the latter made no progress.
        n = len(best)
        while True:
            start = best
            for gap in range(1, min(n, 8)):
                for i in reversed(range(n-gap)):
                    j = i+gap
                    total = best[i]+best[j]
                    left, right = 0, best[i]
                    if total <= hi and attempt(two(i, 0, j, total)):
                        continue
                    while right-left > 1:
                        mid = (left+right)//2
                        if total-mid <= hi and attempt(two(i, mid, j, total-mid)):
                            right = mid
                        else:
                            left = mid
            if start == best:
                break

    def coordinated():
        # Integer passes count values, while lower-and-bump counts tape slots.
        n = len(best)
        for i in range(n):
            for j in range(i+1,min(n,i+4)):
                a,b = best[i],best[j]
                search(lambda k:k<=min(a,b) and attempt(two(i,a-k,j,b-k)))
        if n < p["maximum"]:
            if attempt(best[:-1]):
                return
        for i in range(0 if fixed_pair else n):
            if attempt(best[:i]):
                return
            a = best[i]
            for v in dict.fromkeys((0,a-1)):
                if 0 <= v < a:
                    attempt(best[:i]+(v,)+best[i+1:])
                    if attempt(best[:i]+(v,)) and len(best) < n:
                        return
                    if i == n-1 and n < p["maximum"]:
                        for _ in range(3):
                            raw(tape(best[:i]+(v,))[:-1]+[True])
        # The next integer is adjacent on a fixed tape. Otherwise a flag separates them.
        for i in range(n-1):
            a,b = best[i:i+2]
            for v in dict.fromkeys((0,a-1)):
                if not 0 <= v < a:
                    continue
                if fixed_pair:
                    replace(i, v)
                for bump in (1,2,4):
                    if b+bump <= hi and attempt(two(i,v,i+1,b+bump)):
                        break
                else:
                    power = 1
                    while power <= min(128, hi):
                        attempt(two(i,v,i+1,power-1))
                        attempt(two(i,v,i+1,power))
                        power *= 2
                    attempt(two(i,v,i+1,hi))
        # Gap three probes the next continuation bit after that integer.
        for i in range(n-2):
            for v in dict.fromkeys((0,best[i]-1)):
                if 0 <= v < best[i]:
                    if attempt(best[:i]+(v,best[i+1])):
                        return
        if n < p["maximum"]:
            for v in dict.fromkeys((0,best[-2]-1)):
                if v >= 0:
                    for _ in range(3):
                        raw(tape(best[:-2]+(v,best[-1]))[:-1]+[True])

    def lower_together():
        if not best:
            return
        if len(best) >= 2 and sum(best) > hi:
            coordinated()
            return
        if len(best) > 1:
            if fixed_pair:
                return
            # Sorting booleans swaps the stop flag left once, unless forced.
            if len(best) < p["maximum"]:
                attempt(best[:-1])
        # Lower-and-bump then tries prefixes in increasing tape order.
        for k in range(1, len(best)):
            attempt(best[:k])
        for target in dict.fromkeys((0, best[-1]-1)):
            if target >= 0:
                lowered = best[:-1] + (target,)
                attempt(lowered)
                if len(best) < p["maximum"]:
                    for _ in range(3):
                        raw(tape(lowered)[:-1]+[True])

    def bisect(inspect=False):
        while True:
            old = best
            for i in range(len(best)):
                original = best[i]
                if signed_list:
                    replace(i, 0)
                binding = steps and steps.name == "bind_deletion"
                if binding and original and not replace(i, 0):
                    # BinSearchDownBig checks the lower endpoint first.
                    replace(i, 0, "inspect")
                a, b = 0, 0 if reflected else best[i]
                while b-a > 1:
                    mid = (a+b)//2
                    if replace(i, mid):
                        b = mid
                    else:
                        if binding:
                            # try_replace_with_deletion also inspects the
                            # failed replay for a change in draw length.
                            replace(i, mid, "inspect")
                        a = mid
                if inspect and original and best[i] == original:
                    # Check for shape changes without adopting this trial.
                    replace(i, original + (1 if original < 0 else -1), "inspect")
            if steps or old == best:
                break

    def individual():
        bisect()
        # A stalled bisection inspects the next value toward the origin
        # for shape changes, caching the outcome without adopting it.
        x = best[0]
        if x:
            replace(0, x - (1 if x > 0 else -1), "inspect")

    def mutate_scalar():
        anchor = best[0]
        for delta in range(1, 6):
            by_index(0, delta, "probe", anchor)
            by_index(0, -delta, "probe", anchor)

    def shorten_scalar():
        by_index(0, 1, "probe")
        replace(0, lo if -lo >= hi else hi, "probe")

    def empty(level):
        # Interrupted child replays escape the completed-candidate cache.
        partial = nested(level)
        if evaluate:
            evaluate(partial, "interrupted")
            report(False)
        trace.append(dict(phase="shrink", draws=[], choice_nodes=partial,
                          verdict="interrupted", accepted=False))

    def delete(level):
        if level:
            # One node deletion, then chunk widths 8 down to 1. Each
            # width consumes the sole slot of this child stream.
            empty(level)
            for _ in range(8, 0, -1):
                empty(level)

    def scalar_passes():
        if steps:
            def zero():
                replace(0, 0)

            def swap():
                zero()
                if best[0] < 0:
                    replace(0, -best[0])

            steps.enter("reduce_each_alternative")
            if coarse:
                # The shape probe only observes. A later trivial-span
                # replacement may adopt the cached result.
                replace(0, 0, "inspect")
            steps.run({
                "try_trivial_spans": zero,
                "zero_choices": zero,
                "swap_integer_sign": swap,
                "binary_search_integer_towards_zero": binary,
                "bind_deletion": bisect,
                "minimize_individual_choices": individual,
                "try_shortening_via_increment": shorten_scalar,
                "mutate_and_shrink": mutate_scalar,
            }, lambda: improvements)
            return
        # Bind deletion and individual minimization both bisect. The cache
        # hides repeated candidates until another pass comes between them.
        passes = [lambda: replace(0, 0), lambda: best[0] < 0 and replace(0, -best[0]),
                  binary, bisect, individual, shorten_scalar, mutate_scalar]
        if depth:
            passes.insert(1, lambda: delete(depth))
        schedule(passes)

    def pair_passes():
        def trivial():
            while True:
                before = best
                for i in range(2):
                    replace(i, 0)
                if before == best:
                    break

        def reorder(*, spans=False):
            x, y = best
            if rank(y) >= rank(x):
                return
            # A moved span can realize a legal replacement at the target.
            # Numeric swaps instead require both original values to fit.
            if product and spans and x > second_hi:
                attempt((y, min(1, second_hi)))
            elif x <= second_hi or product:
                attempt((y, x))
            else:
                # Reordering visits both draw and primitive spans. If x
                # cannot be reused, the child realizes the next legal index.
                for _ in range(2):
                    if attempt((y, min(1, second_hi)), "continuation"):
                        break

        def cut(xs):
            if xs and xs[0] > hi:
                xs = (min(1, hi),)
            partial = pair_nodes(xs)
            if evaluate:
                evaluate(partial, "interrupted")
                report(False)
            trace.append(dict(phase="shrink", draws=[] if product else list(map(restore, xs)), choice_nodes=partial,
                              verdict="interrupted", accepted=False))

        def deletions():
            if product:
                # Removing the first field leaves the second as a prefix.
                # Both deletion passes can exhaust this prefix. The cache
                # suppresses it only when a completed probe started there.
                prefix = best[1] if best[1] <= hi else min(1, hi)
                if all(candidate[0] != prefix for candidate in seen):
                    cut(best[1:])
                    cut(best[1:])
                return
            # Node programs delete two, then one at either position.
            cut(())
            cut(best[1:])
            cut(best[:1])
            for width in range(8, 0, -1):
                cut(best[width:])

        def zero():
            attempt((0, 0))
            trivial()

        def signs():
            for i in range(2):
                replace(i, 0)
                if best[i] < 0 and replace(i, -best[i]) and signed_list:
                    lower_offset()

        def transfer():
            # Preserve the sum while minimizing the first magnitude.
            while True:
                x, y = best
                if not x or attempt((0, x+y)):
                    return
                a, b = 0, abs(x)
                while b-a > 1:
                    mid = (a+b)//2
                    v = -mid if x < 0 else mid
                    if attempt((v, x+y-v)):
                        b = mid
                    else:
                        a = mid
                if best == (x, y):
                    return

        def together():
            x, y = best
            d = 1 if x < 0 else -1
            search(lambda k: k <= abs(x) and attempt((x+d*k, y+d*k)))

        def scale():
            # Trade the first distance for a larger second distance. Try
            # the two adjacent integers around the exact product ratio.
            while True:
                x, y = best
                if not x or not y:
                    return
                if x < 0 and attempt((-x, -y)):
                    continue
                sign = 1 if x > 0 else -1
                for target in (second_hi if y > 0 else lo, y*2, y*10):
                    if abs(target) <= abs(y) or not lo <= target <= second_hi:
                        continue
                    q = abs(x*y) // abs(target)
                    if any(i < abs(x) and attempt((sign*i, target)) for i in (q, q+1)):
                        break
                else:
                    return

        def bump():
            x, y = best
            j = position(x)
            if not j:
                return
            if x < 0:
                attempt((-x, -y))
            for a in dict.fromkeys((0, at(j-1))):
                attempt((a, y))
                attempt((a, 0))
                if any(b <= second_hi-lo and attempt((a, at(b)))
                       for b in (position(y)+k for k in (1, 2, 4))):
                    continue
                for k in (1, 2, 4, 8, 16, 32, 64, 128):
                    if k > second_hi-lo:
                        break
                    attempt((a, at(k-1)))
                    attempt((a, at(k)))
                attempt((a, at(second_hi-lo)))

        def shorten():
            for i in range(2):
                by_index(i, 1, "probe")
                replace(i, at(upper(i)-lo), "probe")

        def mutate():
            for i, anchor in enumerate(best):
                for delta in range(1, 6):
                    by_index(i, delta, "probe", anchor)
                    by_index(i, -delta, "probe", anchor)

        if product:
            # The initial branch-selector probes inspect zero without
            # adopting it. Later passes can adopt that cached outcome.
            for i, node in enumerate(leaf):
                if node["constraints"]["min_value"] == 0 and best[i] <= 10:
                    replace(i, 0, "inspect")
            attempt((0, 0))
        passes = [duplicates, trivial]
        # The early span swap requires matching sibling labels. The later
        # numeric swap operates directly on the two primitive choices.
        if not product or reorder_fields:
            passes.append(lambda: reorder(spans=True))
        passes.extend([deletions, zero, signs, binary, bisect])
        if signed_list:
            passes.append(lambda: bisect(inspect=True))
        passes.extend([lower_offset, transfer, together])
        if product:
            passes.extend([reorder, scale])
        schedule(passes + [bump, shorten, mutate])

    def children(level):
        if level == depth:
            return pair_passes() if pair else scalar_passes()

        def descend():
            while True:
                before = best
                children(level + 1)
                if best == before:
                    return

        schedule([lambda: delete(level), lambda: empty(level + 1), descend])

    def schedule(passes):
        # Stable within each class, including ties from earlier sweeps.
        while True:
            shorter, improved, idle = [], [], []
            for step in passes:
                previous = best
                step()
                if len(best) < len(previous):
                    shorter.append(step)
                elif previous != best:
                    improved.append(step)
                else:
                    idle.append(step)
            if not shorter and not improved:
                return
            passes = shorter + improved + idle

    def simplify_list():
        if minimum and not fixed_pair:
            attempt((0,)*minimum)
        while True:
            before = best
            for i in range(len(best)):
                replace(i, 0)
                if best[i] < 0 and replace(i, -best[i]) and signed_list:
                    lower_offset()
            if fixed_pair or before == best:
                break

    def reorder_list():
        if len(best) > 1:
            attempt(tuple(sorted(best)))

    def fixed_probes():
        # An improving sort must not promote these probes on the next sweep.
        if fixed_pair:
            for i in range(2):
                replace(i, 0)
            for _ in range(2):
                interrupted(nodes(best[1:]))

    def delete_blocks():
        if not fixed_pair and len(best) > 1:
            chunks()

    def neighbors():
        for i in range(len(best)):
            by_index(i, 1, "probe")
            replace(i, lo if -lo >= hi else hi, "probe")
        if best and len(best) < p["maximum"]:
            r = rng.spawn()
            r.parameters()
            extended = best
            while True:
                extended += (r.integer(lo, hi),)
                if len(extended) == p["maximum"] or not r.coin(q):
                    attempt(extended, "continuation")
                    break
                # The 16 extra slots include the eighth continuation.
                if len(extended) == len(best)+8:
                    interrupted(nodes(extended)[:-1]+[bool_node(True, q, False)], probe=True)
                    break
        for i in range(len(best)):
            for delta in range(1, 6):
                by_index(i, delta)
                by_index(i, -delta)

    if child:
        scalar_passes()
        return restore(best[0])
    if not lists or signed_list:
        children(0)
    else:
        for i in range(len(best)):
            if best[i] <= 10:
                replace(i, 0, "inspect")
        if fixed_pair:
            attempt((0, 0))
        structural = [] if fixed_pair else [delete_spans]
        schedule(structural + [duplicates, simplify_list, reorder_list, fixed_probes, delete_blocks,
                               binary, bisect, lower_offset, transfer_values,
                               lower_together, neighbors])
    final = event(best, "final")
    trace.append(final)
    return trace, dict(status="fail", draws=final["draws"], blob=blob(tape(best)))
