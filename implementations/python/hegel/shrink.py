"""Deterministic passes over scalar integers and nonnegative list sums."""
from .engine import bool_node, int_node, probability, verdict
from .wire import blob


def search(attempt):
    k = 1
    while attempt(k):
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


def shrink(p, trace, rng, evaluate=None, report=None):
    lists = p["kind"] == "list"
    lo, hi = p["lo"], p["hi"]
    best = tuple(n["value"] for n in trace[-1]["choice_nodes"] if n["type"] == "integer")
    # Reduce distances from the closest allowed value to zero.
    reflected = not lists and hi < 0
    origin = hi if reflected else max(lo, 0) if not lists else 0
    def restore(x):
        return origin - x if reflected else origin + x
    lo, hi = (0, hi - lo) if reflected else (lo - origin, hi - origin)
    best = tuple(origin - x if reflected else x - origin for x in best)
    checkpoint = best
    changed = set()
    seen = {best}
    q = probability(p) if lists else None

    def nodes(xs):
        if not lists:
            return [int_node(p["lo"], p["hi"], restore(xs[0]))]
        out = []
        for x in xs:
            out.extend((bool_node(True, q, False), int_node(lo, hi, x)))
        return out + [bool_node(False, q, len(xs) == p["maximum"])]

    def event(xs, phase, cached=None):
        if lists:
            draws = [list(xs)]
        elif p["kind"] == "affine":
            draws = [p["offset"] + p["scale"] * restore(xs[0])]
        else:
            draws = [restore(xs[0])]
        status = cached or (evaluate(nodes(xs), phase) if evaluate else verdict(p, draws))
        return dict(phase=phase, draws=draws, verdict=status,
                    choice_nodes=None if phase == "unreported" else nodes(xs))

    trace.extend(event(best, "unreported") for _ in range(5))

    outcomes = {best: "fail"}

    def attempt(xs, mode="reduce"):
        nonlocal best
        better = order(xs) < order(best)
        if not better and mode == "reduce":
            return False
        e = event(xs, "shrink", outcomes.get(xs) if mode != "continuation" else None)
        outcomes[xs] = e["verdict"]
        ok = better and mode != "inspect" and e["verdict"] == "fail"
        if xs not in seen or mode == "continuation":
            if mode == "probe":
                rng.spawn()
            seen.add(xs)
            trace.append(dict(e, accepted=ok))
            if report:
                report(ok)
        if ok:
            best = xs
            if len(best) == len(checkpoint):
                changed.update(i for i, x in enumerate(best) if x != checkpoint[i])
            else:
                changed.clear()
        return ok

    def replace(i, x, mode="reduce"):
        return best[i] == x or (lo <= x <= hi and attempt(best[:i]+(x,)+best[i+1:], mode))

    def by_index(i, delta, mode="inspect"):
        # Interleave signs to the shorter endpoint, then use the longer tail.
        paired = min(-lo, hi)
        x = best[i]
        j = (rank(x) if abs(x) <= paired else abs(x) + paired) + delta
        if 0 <= j <= hi - lo:
            if j <= 2*paired:
                x = (j+1)//2 if j % 2 else -(j//2)
            else:
                x = j-paired if hi > -lo else paired-j
            replace(i, x, mode)

    def lower_offset():
        nonlocal checkpoint
        active = {i for i, v in enumerate(best) if v > 0 and i in changed}
        if len(active) > 1:
            base = best
            offset = min(base[i] for i in active)
            search(lambda k: k <= offset and attempt(tuple(
                x-k if i in active else x for i, x in enumerate(base))))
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
            if old == best:
                break

    def reduce_group(places):
        def group(v):
            return v >= 0 and attempt(tuple(v if i in places else x for i, x in enumerate(best)))
        group(0)
        while True:
            v = best[places[0]]
            group(v//2)
            for step in (2, 1):
                search(lambda k: group(best[places[0]] - k*step))
            if best[places[0]] == v:
                break

    def delete_and_group():
        while True:
            old, k = best, 0
            while k < 2 * len(best):
                i = k // 2
                attempt(best[:i] + best[i+1:])
                k += 1
            if old == best:
                break
        if len(best) > 1:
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
        return [n["value"] for n in nodes(xs)]

    def raw(ts):
        # A cut can turn an integer into a continuation flag or vice versa.
        xs = ()
        for i, x in enumerate(ts):
            if i % 2:
                xs += (int(x),)
            elif not x:
                attempt(xs)
                return
        ns = nodes(xs)
        partial = ns[:-1] + (ns[:1] if len(ts) % 2 else [])
        if not any(nodes(v)[:len(partial)] == partial for v in seen):
            if evaluate:
                evaluate(partial, "interrupted")
                report(False)
            trace.append(dict(phase="shrink", draws=[], choice_nodes=partial,
                              verdict="interrupted", accepted=False))

    def chunks():
        ts = tape(best)
        n = len(ts)
        for k in (4, 3, 2, 1):
            for i in range(n-k+1):
                raw(ts[:i]+ts[i+k:])
        for k in range(n-1, 0, -1):
            for i in reversed(range(n-k)):
                shorter = ts[:i]+ts[i+k:]
                raw(shorter)
                if i and ts[i-1]:
                    shorter[i-1] = False if ts[i-1] is True else ts[i-1]-1
                    raw(shorter)
        ts = tape(best)
        k = len(ts)
        while k:
            i = 0
            while i+k <= len(ts):
                if not ts[i]:
                    i += 1
                else:
                    raw(ts[:i] + [type(x)() for x in ts[i:i+k]] + ts[i+k:])
                    i += k
            k //= 2

    def pair_passes():
        # Rebalance a sum while keeping both components within bounds.
        while True:
            a, b = best
            left, right = 0, a
            if a and a+b <= hi and attempt((0, a+b)):
                continue
            while right-left > 1:
                mid = (left+right)//2
                if a+b-mid <= hi and attempt((mid, a+b-mid)):
                    right = mid
                else:
                    left = mid
            if best == (a, b):
                break
        a,b = best
        search(lambda k: k <= min(a,b) and attempt((a-k,b-k)))
        # Lower one position and reset the suffix or raise its neighbor.
        a,b = best
        for v in dict.fromkeys((0, a-1)):
            if v >= 0:
                attempt((v,b))
                attempt((v,))
        attempt((a,))
        for v in dict.fromkeys((0,b-1)):
            if v >= 0:
                attempt((a,v))
        for v in dict.fromkeys((0,a-1)):
            if v < 0:
                continue
            for bump in (1,2,4):
                if b+bump <= hi and attempt((v,b+bump)):
                    break
            else:
                power = 1
                while power <= min(128, hi):
                    attempt((v,power-1))
                    attempt((v,power))
                    power *= 2
                attempt((v,hi))

    def redistribute():
        if len(best) == p["maximum"] == 2 and sum(best) > hi:
            pair_passes()
            return
        if len(best) > 1:
            while True:
                old = best
                for i in reversed(range(len(best)-1)):
                    total = best[i] + best[i+1]
                    if total <= hi:
                        attempt(best[:i]+(0,total)+best[i+2:])
                if old == best:
                    break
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

    if lists:
        for i in range(len(best)):
            if best[i] <= 10:
                replace(i, 0, "inspect")
    early = False
    while True:
        original = best
        if early:
            binary()
        if lists:
            delete_and_group()
        for i in range(len(best)):
            replace(i, 0)
            if best[i] < 0:
                replace(i, -best[i])
        if lists and len(best) > 1:
            attempt(tuple(sorted(best)))
            chunks()
        before = best
        if not early:
            binary()
        early = len(original) == len(best) > 1 and before != best
        while True:
            old = best
            for i in range(len(best)):
                a, b = 0, 0 if reflected else best[i]
                while b-a > 1:
                    mid = (a+b)//2
                    if replace(i, mid):
                        b = mid
                    else:
                        a = mid
            if old == best:
                break
        lower_offset()
        if lists and best:
            redistribute()
        for i in range(len(best)):
            by_index(i, 1, "probe")
            replace(i, lo if -lo >= hi else hi, "probe")
        if lists and best and len(best) < p["maximum"]:
            r = rng.spawn()
            r.parameters()
            extended = best
            while True:
                extended += (r.integer(lo, hi),)
                if len(extended) == p["maximum"] or not r.coin(q):
                    attempt(extended, "continuation")
                    break
        for i in range(len(best)):
            for delta in range(1, 6):
                by_index(i, delta)
                by_index(i, -delta)
        if original == best:
            break
    final = event(best, "final")
    trace.append(final)
    return trace, dict(status="fail", draws=final["draws"], blob=blob(tape(best)))
