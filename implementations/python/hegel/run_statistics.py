"""Run-level observation accounting, following native/run_statistics.rs (LICENSE.hegel)."""
from collections import Counter, defaultdict
import json
from math import ceil
from statistics import median

from ._protocol import STATUS_VALID, STATUS_INTERESTING


def number(value):
    return str(value).removesuffix(".0")


def runtime(samples):
    times = sorted(samples)
    trim = (len(times) - 1) // 20
    low, high = int(times[trim] * 1000), int(times[-1-trim] * 1000)
    if not high:
        return "< 1ms"
    return f"~ {low}ms" if low == high else f"~ {low}-{high} ms"


class Statistics:
    def __init__(self):
        self.counts = Counter()
        self.values = defaultdict(list)
        self.targets = {}
        self.origins = set()
        self.discoveries = Counter()
        self.statuses = defaultdict(Counter)
        self.times = defaultdict(list)
        self.cases = self.shrinks = 0
        self.reason = None

    def record(self, case, seconds):
        phase = "generate" if case.phase == "target" else case.phase
        self.times[phase].append(seconds)
        self.statuses[phase][case.status] += 1
        if case.origin is not None and case.origin not in self.origins:
            self.origins.add(case.origin)
            self.discoveries[phase] += 1
        if case.status not in (STATUS_VALID, STATUS_INTERESTING):
            return
        with case.scores.lock:
            for label, score in case.scores.targets.items():
                self.targets[label] = max(self.targets.get(label, score), score)
            if phase == "generate":
                self.cases += 1
                self.counts.update(case.scores.events)
                for label, value in case.scores.readings:
                    self.values[label].append(value)

    def describe(self):
        lines = [f"Statistics (over {self.cases} test cases):"]
        if not self.counts and not self.values:
            lines[0] += " no events were recorded; record them with tc.event(..) or tc.event_value(..)"
        for label, count in sorted(self.counts.items()):
            lines.append(f"  * {label}: {100 * count / self.cases:.1f}% of test cases")
        for label, values in sorted(self.values.items()):
            xs = sorted(values)
            n = len(xs)
            lines.append(f"  * {label}: count {n}, min {number(xs[0])}, median {number(median(xs))}, "
                         f"mean {sum(xs)/n:.2f}, p90 {number(xs[ceil(.9*n)-1])}, max {number(xs[-1])}")
        previous = False
        for phase, times in self.times.items():
            counts = self.statuses[phase]
            passed, failed = counts[STATUS_VALID], counts[STATUS_INTERESTING]
            invalid = len(times) - passed - failed
            lines.extend([f"  - during {phase} phase ({sum(times):.4f} seconds):",
                          f"    - Typical runtimes: {runtime(times)}",
                          f"    - {passed} passing, {failed} failing, and {invalid} invalid test cases"])
            if found := self.discoveries[phase]:
                lines.append(f"    - Found {found}{' more' if previous else ''} distinct "
                             f"error{'' if found == 1 else 's'} in this phase")
                previous = True
            if phase == "shrink":
                lines.append(f"    - Tried {len(times)} shrinks of which {self.shrinks} were successful")
            lines.append("")
        if len(self.targets) > 1:
            lines.append("  - Highest target scores:")
        for label, score in sorted(self.targets.items(), key=lambda pair: pair[1]):
            value = number(score)
            prefix = f"  - Highest target score: {value}" if len(self.targets) == 1 else f"    {value:>16}"
            lines.append(f"{prefix}  (label={json.dumps(label, ensure_ascii=False)})")
        lines.append("  - Stopped because " + (self.reason or "nothing left to do"))
        return "\n".join(lines)
