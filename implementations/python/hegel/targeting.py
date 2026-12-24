"""Deterministic target scheduling and hill climbing on typed choice tapes."""
from math import inf

from .floats import domain, real
from .shrink import search
from .wire import node_values


def step(node, delta):
    value, = node_values([node])
    bounds = node["constraints"]
    kind = node["type"]
    if kind == "integer":
        candidate = value + delta
        lo, hi = bounds["min_value"], bounds["max_value"]
        if (lo is None or lo <= candidate) and (hi is None or candidate <= hi):
            return candidate
    elif kind == "boolean" and abs(delta) == 1:
        return delta > 0
    elif kind == "float":
        def unpack(x):
            return real(x[1]) if isinstance(x, list) else x
        _, valid = domain(unpack(bounds["min_value"]), unpack(bounds["max_value"]),
                          bounds["smallest_nonzero_magnitude"], bounds["allow_nan"],
                          bounds["allow_infinity"])
        if valid(value + delta):
            return value + delta
    elif kind == "bytes":
        n = int.from_bytes(value, "big") + delta
        if n >= 0:
            width = max(1, len(value), (n.bit_length()+7)//8)
            if bounds["min_size"] <= width <= bounds["max_size"]:
                return n.to_bytes(width, "big")
    return None


class Targets:
    """Keep the earliest winner of each tie, including during another label's probes."""

    def __init__(self, budget):
        self.best = {}
        self.budget = budget
        self.interleave = budget >= 1000
        self.next_at = 200 if self.interleave else max(10, budget//2)
        self.spent = 0
        self.version = self.previous = 0

    def record(self, case):
        for label, score in case.scores.targets.items():
            if label not in self.best or score > self.best[label][0]:
                self.best[label] = score, node_values(case.nodes)
                self.version += 1

    def due(self, valid):
        changed = self.interleave and 0 < self.spent < self.budget//2 and self.version != self.previous
        return self.best and (valid >= self.next_at or changed)

    def optimise(self, start, calls, run):
        remaining = self.budget//2 - self.spent
        cap = self.budget - start
        if self.interleave:
            cap = min(cap, remaining, max(200, remaining//4))
        used = 0
        stopped = False

        def probe(tape):
            nonlocal calls, used, stopped
            if stopped or used >= cap or calls >= 10*self.budget:
                return None
            calls += 1
            case, stopped = run(tape)
            if case is not None:
                self.record(case)
                used += 1
            return case

        labels = sorted(self.best)
        limit = 10
        improved = False
        while not stopped and used < cap:
            gains = 0
            for label in labels:
                gains += self.climb(label, limit, probe)
            if not gains:
                break
            improved = True
            limit *= 2
        self.previous = self.version
        self.spent += used
        self.next_at = inf
        if not used:
            self.next_at = start + self.budget//2
        elif self.interleave and improved and used < remaining:
            self.next_at = start + 2*used

    def climb(self, label, limit, probe):
        current = probe(self.best[label][1])
        if current is None:
            return 0
        score = current.scores.targets.get(label, -inf)
        gains = 0
        visited = set()

        def attempt(delta):
            nonlocal current, score, gains
            if abs(delta) > 1 << 20:
                return False
            value = step(current.nodes[index], delta)
            if value is None:
                return False
            tape = node_values(current.nodes)
            tape[index] = value
            trial = probe(tape)
            if trial is None:
                return False
            new = trial.scores.targets.get(label, -inf)
            if new < score or (new == score and len(trial.nodes) > len(current.nodes)):
                return False
            gains += int(new > score)
            current, score = trial, new
            return True

        # Restart on a length change only if the reverse scan still has work.
        # Growth at slot zero is handled by the next pass from the new best.
        index = len(current.nodes) - 1
        while index >= 0 and gains <= limit:
            length = len(current.nodes)
            if index not in visited and not current.nodes[index]["was_forced"]:
                visited.add(index)
                search(attempt)
                if len(current.nodes) == length:
                    search(lambda distance: attempt(-distance))
            index -= 1
            if index >= 0 and len(current.nodes) != length:
                index = len(current.nodes) - 1
        return gains
