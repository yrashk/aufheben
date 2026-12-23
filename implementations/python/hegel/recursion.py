"""Depth-first branching probabilities and the per-draw leaf budget."""
from .engine import int_node, bool_node
from ._native import RetrySignal, AssumeFailed


def profile(target, arity, tail, depth):
    grow = 0.95
    if depth == 0:
        return 0, tail, 1.0

    def level(x):
        return (1.0-grow) + grow * arity * x

    lo = (1.0-tail) / (1.0-tail*arity)
    hi = level(lo)
    boundary = 0
    while hi < target and boundary < min(depth, 4096):
        nxt = level(hi)
        if nxt-hi < 1e-9:
            break
        lo, hi = hi, nxt
        boundary += 1
    if hi <= target:
        return boundary, grow, hi
    if lo >= target:
        return boundary, tail, lo
    return boundary, tail + (grow-tail)*((target-lo)/(hi-lo)), target


def uniform_target(tc, maximum):
    with tc.span("int"):
        if len(tc.nodes) < len(tc.prefix):
            x = tc.prefix[len(tc.nodes)]
            if type(x) is not int or not 2 <= x <= maximum:
                x = min(3, maximum)
        elif tc.r is None:
            x = 2
        else:
            size = maximum - 1
            high, low = divmod(tc.r.word() * size, 1 << 64)
            if low > (1 << 64) - size:
                high += (low + ((tc.r.word() * size) >> 64)) >> 64
            x = 2 + high
        tc.record_node(int_node(2, maximum, x))
        return x


class Recursion:
    def __init__(self, tc, depth, leaves):
        self.depth = depth
        self.maximum = leaves
        self.base = len(getattr(tc, "stack", ()))
        self.attempt = self.reprices = self.leaves = 0
        self.branches = self.children = 0
        self.open = []
        self.target = 1
        if leaves >= 2:
            with tc.span("bool"):
                large = tc.boolean(0.75)
            if large:
                self.target = uniform_target(tc, leaves)
        self.initial = self.price()

    @property
    def effective(self):
        return max(1, self.target >> self.attempt)

    @property
    def arity(self):
        return (0.5 + self.children) / (0.25 + self.branches)

    def price(self, tail=False):
        k = max(1.0, self.arity + self.attempt)
        budget = 2 if tail else max(2, min(self.effective, 1 << 32))
        return min(0.95, (budget-1.0)/(budget*k-1.0))

    def close(self, depth):
        while self.open and self.open[-1][0] >= depth:
            self.children += self.open.pop()[1]
            self.branches += 1

    def branch(self, tc, depth):
        self.close(depth)
        if depth and self.open:
            self.open[-1][1] += 1
        if depth >= self.depth:
            q = 0.0
        elif self.effective == 1:
            q = self.price()
        else:
            tail = self.price(True)
            boundary, middle, _ = profile(self.effective, self.arity, tail, self.depth)
            q = 0.95 if depth < boundary else middle if depth == boundary else tail
        with tc.span("bool"):
            if q == 0:
                tc.forced_slots.add(len(tc.nodes))
            branch = tc.boolean(q, False if q == 0 else None)
        if branch:
            self.open.append([depth, 0])
        return branch

    def leaf(self, tc):
        if self.leaves >= self.maximum:
            raise RetrySignal
        self.leaves += 1

    def retry(self, tc):
        while len(getattr(tc, "stack", ())) > self.base:
            tc.stop_span(True)
        self.open.clear()
        self.leaves = 0
        self.attempt += 1
        if self.attempt >= 9:
            raise AssumeFailed
        self.initial = self.price()

    def finish(self, tc):
        self.close(0)
        target = self.effective
        if target == 1:
            retry = self.price() - self.initial > 0.05
        else:
            reachable = profile(target, self.arity, 0.0, self.depth)[2]
            retry = self.leaves * 2 < target <= 2 * reachable
        with tc.span("bool"):
            forced = self.reprices >= 2
            if forced:
                tc.forced_slots.add(len(tc.nodes))
                retry = False
            elif len(tc.nodes) < len(tc.prefix):
                retry = tc.prefix[len(tc.nodes)] is not False
            elif tc.r is None:
                retry = False
            tc.record_node(bool_node(retry, 0.5, forced))
        if retry:
            self.reprices += 1
            raise RetrySignal


def tree(tc, p):
    from .engine import Interrupted
    state = Recursion(tc, p["depth"], p["leaves"])
    ints = dict(kind="integer", lo=p["lo"], hi=p["hi"])

    def subtree(depth):
        if not state.branch(tc, depth):
            state.leaf(tc)
            return tc.draw(ints)
        with tc.span("pair"):
            with tc.span("tree"):
                left = subtree(depth+1)
            with tc.span("tree"):
                right = subtree(depth+1)
            return left, right

    while True:
        try:
            result = subtree(0)
            state.finish(tc)
            return result
        except RetrySignal:
            try:
                state.retry(tc)
            except AssumeFailed:
                raise Interrupted
