"""Choice-level pool identity and rule scheduling for the Python frontend."""
from .engine import int_node
from ._native import AssumeFailed, InvalidArgument, label_from_name


def integer(tc, hi, sample, *, forced=None, allowed=lambda value: True, fallback=0, resolve=None):
    i = len(tc.nodes)
    if forced is not None:
        value = forced
        tc.forced_slots.add(i)
    elif i < len(tc.prefix):
        value = tc.prefix[i]
        if type(value) is not int or not 0 <= value <= hi or not allowed(value):
            if tc.replaying:
                tc._miss()
            value = fallback
        elif resolve is not None:
            value = resolve(value)
            # A valid recorded set choice can refer to a now absent member.
            tc.forced_slots.add(i)
    elif tc.strict_prefix:
        tc._miss()
    else:
        value = sample(tc.r) if tc.r else fallback
    node = int_node(0, hi, value)
    node['was_forced'] = forced is not None
    tc.record_node(node)
    return value


class Pool:
    def __init__(self):
        self.active = set()
        self.consumed = set()

    def add(self, tc):
        family = tc.scores
        with family.lock:
            value = integer(tc, family.highest + 2, lambda rng: family.unused,
                            allowed=lambda v: v not in family.ids, fallback=family.unused)
            family.ids.add(value)
            family.highest = max(family.highest, value)
            while family.unused in family.ids:
                family.unused += 1
            self.active.add(value)
        tc.primitive_span("fresh_id")
        return value

    def generate(self, tc, consume):
        if not self.active:
            raise AssumeFailed
        available = sorted(self.active)
        def floor(raw):
            return max((v for v in available if v <= raw), default=available[0])
        value = integer(tc, tc.scores.highest + 1, lambda rng: rng.pick(available),
                        fallback=available[0], resolve=floor)
        tc.primitive_span("set_choice")
        if consume:
            self.active.remove(value)
            self.consumed.add(value)
        return value

    def restore(self, tc, variable_id):
        if variable_id not in self.consumed:
            raise InvalidArgument(f"pool_restore called with variable {variable_id}, "
                                  "which is not a consumed variable of the pool")
        self.consumed.remove(variable_id)
        self.active.add(variable_id)


def coin(tc, p, forced=None, *, precise=False):
    if forced is None and p in (0, 1):
        forced = bool(p)
    return tc.boolean(p, forced, collection=not precise)


def weighted(tc, weights):
    nonzero = [i for i,w in enumerate(weights) if w > 0]
    def sample(rng):
        target = rng.unit() * sum(weights)
        for i in nonzero:
            if target < weights[i]:
                return i
            target -= weights[i]
        return nonzero[-1]
    return integer(tc, len(weights)-1, sample, forced=nonzero[0] if len(nonzero)==1 else None)


class Worker:
    def __init__(self, tc, groups, active):
        self.active = active
        self.p = tc.raw_integer(0, 254)/255
        self.disabled = {}
        self.remaining = {key:set(members) for key,members in groups.items()}

    def enabled(self, tc, rule, groups):
        last = any(self.remaining[g] == {rule} for g in groups)
        disabled = coin(tc, self.p, False if last else self.disabled.get(rule))
        tc.primitive_span("feature_flag")
        self.disabled[rule] = disabled
        for group in groups:
            if disabled:
                self.remaining[group].discard(rule)
            else:
                self.remaining[group].clear()
        return not disabled


class Machine:
    def __init__(self, minimum, maximum, steps):
        self.minimum, self.maximum, self.steps = minimum, maximum, steps
        self.groups = {}
        self.rules = []
        self.always = []
        self.rounds = self.rejected = 0

    def add_rule(self, tc, name, weight, groups):
        if not groups:
            raise InvalidArgument(f"a rule must belong to at least one group, but rule {len(self.rules)} ({name}) has none")
        for i, group in enumerate(groups):
            if group in groups[:i]:
                raise InvalidArgument(f"a rule's groups must be distinct, but rule {len(self.rules)} ({name}) lists group {group} twice")
            self.groups.setdefault(group, []).append(len(self.rules))
        self.rules.append((weight, groups))

    def add_invariant(self, tc, name, always):
        self.always.append(always)

    def start(self, tc):
        level = self.maximum
        if level != self.minimum and not coin(tc, .75):
            level = tc.raw_integer(self.minimum, self.maximum)
        self.level = level
        indices = list(range(self.maximum))
        active = set(indices) if level == self.maximum else {
            indices.pop(tc.raw_integer(0,len(indices)-1)) for _ in range(level)}
        self.workers = [Worker(tc,self.groups,i in active) for i in range(self.maximum)]
        return self.maximum

    def next_group(self, tc):
        tc.round_boundaries.append(len(tc.nodes))
        done = self.rounds - self.rejected
        limit = max(0 if done else 1000, 10*self.steps)
        stop = done >= self.steps or self.rounds >= limit
        forced = False if stop else True if self.rounds == 0 else None
        if not coin(tc, 1-2**-32, forced, precise=True):
            return None
        with tc.observed_span(label_from_name("hegel.rerandomize")):
            if coin(tc,.02):
                self.start(tc)
                if tc.r:
                    tc.r.parameters()
        keys = list(self.groups)
        group = keys[tc.raw_integer(0,len(keys)-1)] if len(keys)>1 else keys[0]
        self.members = self.groups[group]
        self.rounds += 1
        for worker in self.workers:
            worker.drawn = worker.rejected = 0
            worker.retry = False
        return group, self.level

    def next_rule(self, tc, index):
        worker = self.workers[index]
        if not worker.active:
            return None
        if self.level == 1:
            if worker.drawn:
                return None
        else:
            left = 5 - worker.drawn + worker.rejected
            p = 0. if worker.drawn >= 50 or not left else 1. if worker.retry else left/(left+1)
            if not coin(tc,p):
                return None
        worker.drawn += 1
        worker.retry = False
        def enabled(i):
            rule = self.members[i]
            return worker.enabled(tc,rule,self.rules[rule][1])
        weights = [self.rules[i][0] for i in self.members]
        for _ in range(3):
            i = weighted(tc,weights)
            if weights[i] and enabled(i):
                return self.members[i]
            weights[i] = 0.
        remaining = [i for i,w in enumerate(weights) if w and enabled(i)]
        index = remaining[weighted(tc,[weights[i] for i in remaining])]
        integer(tc,len(weights)-1,None,forced=index)
        return self.members[index]

    def rule_rejected(self, tc, index):
        worker = self.workers[index]
        worker.rejected += 1
        worker.retry = True
        if self.level == 1:
            self.rejected += 1

    def should_check_invariant(self, tc, index):
        return self.always[index] or coin(tc,max(.01,1/self.steps),precise=True)
