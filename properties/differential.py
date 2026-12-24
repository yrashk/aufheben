"""Hegel-generated program and seed differential test, with an isolated worker."""
import argparse
import json
import math
from pathlib import Path
import secrets
import subprocess

from conformance import DEFAULT_WORKER, compare, difference, request
import reference as ref
import oracle
from reference import g, h

ROOT = Path(__file__).resolve().parent
ORIGINAL = ("boolean", "integer", "wide", "dependent", "list", "threshold", "even", "sum")


EXTENDED = ("flags", "palette", "product", "branch", "records", "nested", "mapped", "mapped-even")
VALUES = ("weighted", "binary", "text", "permutation", "subsequence", "dict",
          "unique", "set", "flatmap", "filter")
FAMILIES = ORIGINAL + EXTENDED + VALUES + ("float32", "float64", "sparse", "exhausted", "discard",
                                         "window", "divisible", "alphabet", "probability-edges", "float-bounds", "unicode", "tree", "integer-edges", "dependent-edges", "unsigned64", "ipv4", "ipv6", "uuid")


# Opt-in numeric bounds and non-monotone failure predicates.
EXPERIMENTAL = ("bigint", "integer-seam", "fixed-pair-window", "sum-window")
# Salt indices must remain stable when a family graduates to the default suite.
ADDITIONAL = ("unsigned-threshold", "list-boundaries", "alias-branches", "string-boundaries", "float-adjacent",
              "integer-tails", "sum-triplets", "tree-budgets", "sparse-threshold", "unicode-seams", "probability-neighbors",
              "dependent-unsigned", "ipv4-boundaries", "float-subnormal", "float-fraction", "probability-mantissa", "integer-landmarks", "divisible-window", "offset-threshold", "negative-window", "crossing-window", "descending-map", "dependent-span", "unique-pressure",
              "sum-pairs", "sum-wide-pairs", "sum-required-triples", "byte-lengths", "character-filters", "float-extremes", "float-zero", "repeated-populations", "mixed-records", "tree-limits", "probability-half")
MORE = ("integer-upper-seam", "list-precision", "mapped-window", "sum-byte-boundaries", "filter-boundaries", "nested-limits", "dict-capacity", "tree-capacity", "byte-plateau", "alphabet-order", "float-normal-seam", "shifted-window", "fixed-pair-sum", "fixed-pair-bytes", "integer-int63", "shifted-divisible", "fixed-pair-wide", "sum-span", "list-saturation", "sum-required-four", "sum-nonempty", "sum-min-two", "sum-continuation", "int32-window", "fixed-vector-copies", "integer-tag-window", "integer-byte-window", "bounded-integral", "signed-wide-tail", "affine-copies", "integer-i128-seam", "i128-failure", "counted-draws", "sized-draws", "clone-streams", "clone-failures", "clone-shrink", "clone-window", "clone-siblings", "clone-sibling-window", "clone-pair", "clone-pair-nested", "clone-pair-positive", "clone-pair-negative", "clone-pair-window", "clone-pair-above", "clone-pair-below", "clone-pair-wide", "clone-pair-limits", "clone-sibling-bounds", "clone-pair-primitive", "counted-filter", "counted-zero", "counted-one", "counted-two", "counted-filter-window", "counted-three", "counted-three-wide", "counted-four", "counted-five", "counted-six", "counted-seven", "counted-eight", "counted-nine", "counted-ten", "tuple-copies", "clone-cancellation", "wide-offset-failure", "replay-block-width", "replay-block-pattern", "wide-residue", "clone-interleaved", "clone-offset-window", "clone-sibling-offsets", "clone-pair-limit-window", "counted-continuation", "counted-exact-length", "clone-idle-chain", "clone-unsigned-seam", "clone-sibling-seams", "clone-pair-transfer", "unique-precision", "nested-alias-paths", "signed-endpoints", "dependent-compact", "dependent-pool")
SALT_ORDER = FAMILIES + ("bigint",) + ADDITIONAL + ("integer-seam",) + MORE + ("signed-cardinality", "fixed-pair-window", "sum-window")
FAMILIES += ADDITIONAL + MORE + ("signed-cardinality",)


def program(tc, family):
    def num(lo, hi):
        return tc.draw(g.integers(lo, hi))

    if family in ("integer-seam", "integer-upper-seam"):
        width = tc.draw(g.sampled_from([1, 2, 127, 128, 254, 255, 256, 257, 512, 4096]))
        lo = 2**63 - num(1, width)
        hi = lo + width
        if family == "integer-seam" and tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        return dict(kind="integer", lo=lo, hi=hi)
    if family == "integer-landmarks":
        # Probe non-binary landmarks on both sides of the small-range cutoff.
        pivot = tc.draw(g.sampled_from([10**num(5, 18), math.factorial(num(9, 20)),
                                        510510, 6469693230, 304250263527210]))
        width = tc.draw(g.sampled_from([1, 2, 3, 254, 255, 256, 257, 258, 4096]))
        lo = pivot - num(0, width)
        hi = lo + width
        if tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        return dict(kind="integer", lo=lo, hi=hi)
    if family == "clone-cancellation":
        # A grandchild and its uncle draw values on opposite sides of
        # zero. Their sum is small even when neither fits a native word.
        anchor = 1 << tc.draw(g.sampled_from([53, 63, 64, 127, 128, 255, 256]))
        width = tc.draw(g.sampled_from([0, 1, 2, 127, 255, 256, 257]))
        steps = [["clone", 0], ["clone", 0], ["boolean", 1], ["clone", 1]]
        pair = [["int", 3, anchor, anchor+width], ["int", 2, -anchor-width, -anchor]]
        if tc.draw(g.booleans()):
            pair.reverse()
        steps.extend([pair[0], ["boolean", 1], pair[1], ["int", 3, 0, 1]])
        return dict(kind="streams", steps=steps, lo=0, hi=1, fail_at=num(-width, width+3))
    if family == "clone-sibling-seams":
        # Both children straddle a representation boundary. The sum
        # remains small, even when neither choice fits a signed word.
        edge = 1 << tc.draw(g.sampled_from([63, 64]))
        a, b, c, d = (num(1, 129) for _ in range(4))
        bounds = [[edge-a, edge+b], [-edge-c, -edge+d]]
        if tc.draw(g.booleans()):
            bounds.reverse()
        order = [1, 2] if tc.draw(g.booleans()) else [2, 1]
        steps = [["clone", 0], ["clone", 0]] + [["int", i, *bounds[i-1]] for i in order]
        start = num(-a-c, b+d)
        return dict(kind="streams", steps=steps, lo=0, hi=1, shrink=True,
                    fail_at=start, fail_through=num(start, b+d))
    if family == "clone-sibling-offsets":
        # Independently vary which sibling is negative and which draws first.
        edge = 1 << tc.draw(g.sampled_from([53, 63, 64, 127, 128, 255, 256]))
        a, b = num(0, 127), num(0, 127)
        bounds = [[edge, edge+a], [-edge-b, -edge]]
        if tc.draw(g.booleans()):
            bounds.reverse()
        order = [1, 2] if tc.draw(g.booleans()) else [2, 1]
        steps = [["clone", 0], ["clone", 0]] + [["int", i, *bounds[i-1]] for i in order]
        start = num(-b, a)
        return dict(kind="streams", steps=steps, lo=0, hi=1, shrink=True,
                    fail_at=start, fail_through=num(start, a))
    if family == "clone-sibling-bounds":
        a, b = num(-64, 64), num(-64, 64)
        x, y = a + num(0, 128), b + num(0, 128)
        order = [1, 2] if tc.draw(g.booleans()) else [2, 1]
        steps = [["clone", 0], ["clone", 0], ["int", order[0], a, x], ["int", order[1], b, y]]
        start = num(a+b, x+y)
        return dict(kind="streams", steps=steps, lo=0, hi=1, shrink=True,
                    fail_at=start, fail_through=num(start, x+y))
    if family == "clone-pair-transfer":
        # A zero first choice can never fail. Moving as much as possible
        # to the second coordinate leaves the excess in the first.
        depth = num(1, 4)
        a = tc.draw(g.sampled_from([129, 255, 256, 257, 511, 512, 1024]))
        b = tc.draw(g.sampled_from([0, 1, 2, 9, 10, 11, 31, 63, 127]))
        excess = num(1, min(33, a))
        steps = [["clone", i] for i in range(depth)] + [["int", depth], ["int", depth, 0, b]]
        return dict(kind="streams", steps=steps, lo=0, hi=a, shrink=True,
                    fail_at=b+excess)
    if family == "clone-pair-limit-window":
        # Force one draw close to a boundary while the other can be much
        # larger. Moving a value to a different position can invalidate it.
        depth = num(2, 3)
        a = tc.draw(g.sampled_from([0, 1, 2, 9, 10, 11, 31]))
        b = tc.draw(g.sampled_from([32, 63, 64, 127, 128, 255, 256, 257]))
        if tc.draw(g.booleans()):
            a, b = b, a
        steps = [["clone", i] for i in range(depth)] + [["int", depth], ["int", depth, 0, b]]
        start = num(0, a+b)
        return dict(kind="streams", steps=steps, lo=0, hi=a, shrink=True,
                    fail_at=start, fail_through=num(start, a+b))
    if family == "clone-pair-limits":
        a = num(0, 64)
        b = num(a+1, 128)
        if tc.draw(g.booleans()):
            a, b = b, a
        steps = [["clone", 0], ["int", 1], ["int", 1, 0, b]]
        return dict(kind="streams", steps=steps, lo=0, hi=a,
                    shrink=True, fail_at=num(0, a+b))
    if family == "clone-pair-primitive":
        # Draws fit Rust primitive generators even when the sum does not.
        anchor = tc.draw(g.sampled_from([
            -2**127, -2**63, -2**62, 2**62, 2**63, 2**127-1, 2**127, 2**128-1,
        ]))
        lo = max(-2**127, anchor-num(0, 64))
        hi = min(2**128-1, anchor+num(0, 64))
        start = num(0, 2*(hi-lo))
        return dict(kind="streams", steps=[["clone", 0], ["int", 1], ["int", 1]],
                    lo=lo, hi=hi, shrink=True, fail_at=2*lo+start,
                    fail_through=2*lo+num(start, 2*(hi-lo)))
    if family == "clone-pair-wide":
        pivot = 1 << tc.draw(g.sampled_from([53, 63, 64, 127, 128, 255, 256]))
        lo, hi = pivot - num(0, 64), pivot + num(0, 64)
        if tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        depth = num(1, 2)
        steps = [["clone", i] for i in range(depth)] + [["int", depth], ["int", depth]]
        start = num(0, 2*(hi-lo))
        return dict(kind="streams", steps=steps, lo=lo, hi=hi, shrink=True,
                    fail_at=2*lo+start, fail_through=2*lo+num(start, 2*(hi-lo)))
    if family in ("clone-pair-above", "clone-pair-below"):
        lo = num(1, 256)
        hi = lo + num(0, 256)
        if family == "clone-pair-below":
            lo, hi = -hi, -lo
        steps = [["clone", 0], ["int", 1], ["int", 1]]
        start = num(2*lo, 2*hi)
        return dict(kind="streams", steps=steps, lo=lo, hi=hi, shrink=True,
                    fail_at=start, fail_through=num(start, 2*hi))
    if family in ("clone-pair-positive", "clone-pair-negative", "clone-pair-window"):
        lo = -num(1, 128)
        hi = -lo if tc.draw(g.booleans()) else num(1, 128)
        steps = [["clone", 0], ["int", 1], ["int", 1]]
        p = dict(kind="streams", steps=steps, lo=lo, hi=hi, shrink=True)
        if family == "clone-pair-window":
            start = num(2*lo, 2*hi)
            return dict(p, fail_at=start, fail_through=num(start, 2*hi))
        if family == "clone-pair-positive":
            return dict(p, fail_at=num(1, 2*hi))
        return dict(p, fail_at=2*lo, fail_through=num(2*lo, -1))
    if family == "clone-pair-nested":
        depth = num(2, 4)
        hi = tc.draw(g.sampled_from([0, 1, 2, 9, 10, 11, 127, 255, 256, 257, 1024]))
        steps = [["clone", i] for i in range(depth)] + [["int", depth], ["int", depth]]
        return dict(kind="streams", steps=steps, lo=0, hi=hi, fail_at=num(0, 2*hi), shrink=True)
    if family == "clone-pair":
        hi = num(0, 128)
        steps = [["clone", 0], ["int", 1], ["int", 1]]
        return dict(kind="streams", steps=steps, lo=0, hi=hi, fail_at=num(0, 2*hi), shrink=True)
    if family in ("clone-siblings", "clone-sibling-window"):
        order = [1, 2] if tc.draw(g.booleans()) else [2, 1]
        steps = [["clone", 0], ["clone", 0]] + [["int", i] for i in order]
        if family == "clone-sibling-window":
            lo = num(-256, 128)
            hi = lo + num(0, 512)
            start = num(2*lo, 2*hi)
            return dict(kind="streams", steps=steps, lo=lo, hi=hi, fail_at=start,
                        fail_through=num(start, 2*hi), shrink=True)
        hi = num(0, 128)
        return dict(kind="streams", steps=steps, lo=0, hi=hi, fail_at=num(0, 2*hi), shrink=True)
    if family == "clone-unsigned-seam":
        # A single draw can cross from signed to unsigned or arbitrary
        # precision. Force every failure onto the high side of the seam.
        edge = 1 << tc.draw(g.sampled_from([63, 64]))
        depth = num(1, 4)
        steps = [["clone", i] for i in range(depth)] + [["int", depth]]
        lo, hi = edge - num(1, 129), edge + num(1, 129)
        start = num(edge, hi)
        return dict(kind="streams", steps=steps, lo=lo, hi=hi, shrink=True,
                    fail_at=start, fail_through=num(start, hi))
    if family == "clone-offset-window":
        # The closest eligible value is displaced from a wide endpoint.
        depth = num(1, 3)
        edge = 1 << tc.draw(g.sampled_from([63, 64, 127, 128, 255, 511]))
        lo = edge + num(0, 31)
        hi = lo + num(2, 127)
        start = num(lo+1, hi-1)
        stop = num(start, hi)
        if tc.draw(g.booleans()):
            lo, hi, start, stop = -hi, -lo, -stop, -start
        steps = [["clone", i] for i in range(depth)] + [["int", depth]]
        return dict(kind="streams", steps=steps, lo=lo, hi=hi, fail_at=start,
                    fail_through=stop, shrink=True)
    if family == "clone-window":
        depth = num(1, 4)
        steps = [["clone", i] for i in range(depth)] + [["int", depth]]
        lo = num(-1024, 512)
        hi = lo + num(0, 1024)
        start = num(lo, hi)
        return dict(kind="streams", steps=steps, lo=lo, hi=hi, fail_at=start,
                    fail_through=num(start, hi), shrink=True)
    if family == "clone-shrink":
        depth = num(1, 4)
        hi = num(1, 512)
        steps = [["clone", i] for i in range(depth)] + [["int", depth]]
        return dict(kind="streams", steps=steps, lo=0, hi=hi, fail_at=num(0, hi), shrink=True)
    if family == "clone-idle-chain":
        # A sibling is allocated before the chain grows. Advancing a
        # descendant must not perturb that earlier sibling's next choice.
        depth = num(2, 12)
        width = num(1, 257)
        steps = [["clone", 0], ["clone", 0], ["int", 1]]
        steps.extend(["clone", i] for i in range(2, depth+1))
        leaf = depth + 1
        steps.append(["clone", num(2, leaf)])
        steps.extend([["boolean", leaf], ["int", 1], ["int", leaf, 0, width]])
        return dict(kind="streams", lo=-width, hi=width, steps=steps,
                    fail_at=num(-2*width, 3*width+1))
    if family == "clone-interleaved":
        # Creation order differs from callback order. An optional empty child
        # still occupies a tape slot and advances the stream that created it.
        width = num(1, 255)
        left, right = (1, 2) if tc.draw(g.booleans()) else (2, 1)
        steps = [["clone", 0], ["int", 0], ["clone", 0], ["clone", left],
                 ["int", right, -width, -1], ["boolean", 3]]
        if tc.draw(g.booleans()):
            steps.append(["clone", num(0, 3)])
        steps.extend([["int", left, 1, width], ["int", 3], ["boolean", right],
                      ["int", 0], ["int", left, 1, width]])
        return dict(kind="streams", lo=-width, hi=width, steps=steps,
                    fail_at=num(-width, 4*width))
    if family in ("clone-streams", "clone-failures"):
        # A clone is registered in creation order. Draws can revisit any
        # stream and do not have to follow that order.
        lo, hi = num(-100, 0), num(1, 256)
        steps = [["clone", 0]]
        last = 1
        for _ in range(num(0, 9)):
            op = tc.draw(g.sampled_from(["int", "boolean", "clone"]))
            steps.append([op, num(0, last)])
            last += op == "clone"
        steps.append(["int", num(1, last)])
        p = dict(kind="streams", lo=lo, hi=hi, steps=steps)
        if family == "clone-failures":
            p["fail_at"] = num(0, hi)
        return p
    if family in ("counted-three-wide", "counted-four", "counted-five", "counted-six",
                  "counted-seven", "counted-eight", "counted-nine", "counted-ten"):
        minimum = {
            "counted-three-wide": 3, "counted-four": 4, "counted-five": 5, "counted-six": 6,
            "counted-seven": 7, "counted-eight": 8, "counted-nine": 9, "counted-ten": 10,
        }[family]
        hi = num(max(4, minimum), 10)
        filtered = tc.draw(g.booleans())
        return dict(kind="counted", lo=0, hi=hi, sized=tc.draw(g.booleans()),
                    multiple_of=minimum if filtered else 1,
                    fail_at=num(1, minimum) if filtered else minimum, fail_through=num(minimum, hi))
    if family == "counted-three":
        start = num(1, 3)
        return dict(kind="counted", lo=0, hi=3, sized=tc.draw(g.booleans()),
                    multiple_of=3 if start < 3 or tc.draw(g.booleans()) else 1,
                    fail_at=start, fail_through=3)
    if family == "counted-filter-window":
        hi = num(2, 10)
        start = num(0, 2)
        # Cover zero, a rejected lower endpoint, and windows with no
        # reachable failure. Larger divisors can still reject every count
        # inside the window without suppressing the filter health check.
        divisor = 2 if start == 2 else num(2, hi+1)
        end = hi if start == 0 or divisor == 2 else divisor-1
        return dict(kind="counted", lo=0, hi=hi, sized=tc.draw(g.booleans()),
                    multiple_of=divisor, fail_at=start, fail_through=num(start, end))
    if family in ("counted-one", "counted-two"):
        threshold = 2 if family == "counted-two" else 1
        # Keep the first count in the core's coarse alternative pass.
        hi = num(threshold, 10)
        return dict(kind="counted", lo=0, hi=hi, sized=tc.draw(g.booleans()),
                    fail_at=threshold, fail_through=num(threshold, hi))
    if family == "counted-exact-length":
        # Keep the count eligible as an element. An exact failure window
        # forces shortened probes to pass or be rejected by a divisor.
        count = num(3, 10)
        factors = [i for i in range(1, count+1) if count % i == 0]
        return dict(kind="counted", lo=0, hi=num(count, 10), sized=False,
                    multiple_of=tc.draw(g.sampled_from(factors)),
                    fail_at=count, fail_through=count)
    if family == "counted-continuation":
        # A longer neighbor can draw sixteen fresh values before it overruns.
        # Rejections also consume randomness, even when zero always fails.
        hi = tc.draw(g.sampled_from([15, 16, 17, 31, 32, 33, 63, 64, 65]))
        return dict(kind="counted", lo=0, hi=hi, sized=tc.draw(g.booleans()),
                    multiple_of=num(1, 5), fail_at=0, fail_through=num(0, hi))
    if family == "counted-zero":
        hi = num(0, 32)
        return dict(kind="counted", lo=0, hi=hi, sized=tc.draw(g.booleans()),
                    fail_at=0, fail_through=num(0, hi))
    if family == "counted-filter":
        hi = num(2, 32)
        return dict(kind="counted", lo=0, hi=hi, sized=tc.draw(g.booleans()),
                    multiple_of=num(2, hi+1))
    if family == "sized-draws":
        return dict(kind="counted", lo=0, hi=num(2, 32), sized=True)
    if family == "counted-draws":
        # A copied value can shorten the next callback or demand fresh choices.
        return dict(kind="counted", lo=0, hi=num(1, 10))
    if family == "replay-block-pattern":
        # Keep the sign byte fixed while varying repetition, overlap and
        # literal density. The closest failing integer preserves the pattern.
        width = tc.draw(g.sampled_from([38, 37, 39, 54, 55, 65, 117, 118]))
        period = tc.draw(g.sampled_from([3, 1, 2, 7, 13, 19, 31, 49, 97, 127]))
        start, stride = num(0, 255), num(1, 255)
        data = bytes((start + (i % period)*stride) % 256 for i in range(width-1))
        lo = int.from_bytes(data + b"\x01", "little")
        hi = lo + num(0, 257)
        if tc.draw(g.booleans()):
            lo, hi = -hi-1, -lo-1
        return dict(kind="integer", lo=lo, hi=hi, fail_at=lo)
    if family == "replay-block-width":
        # One signed integer plus the ten-byte record header. All choices
        # fail, so even a one-callback budget exercises the replay writer.
        width = tc.draw(g.sampled_from([38, 37, 39, 54, 55, 65, 117, 118]))
        lo = (1 << (8 * (width - 1))) + num(0, 255)
        hi = lo + num(0, 257)
        if tc.draw(g.booleans()):
            lo, hi = -hi-1, -lo-1
        return dict(kind="integer", lo=lo, hi=hi, fail_at=lo)
    if family == "wide-residue":
        # Start off the residue class so the smallest draw is rejected.
        # Both endpoints and the failure threshold must stay lossless.
        bits = tc.draw(g.sampled_from([63, 64, 127, 128, 191, 255, 511]))
        divisor = tc.draw(g.sampled_from([2, 3, 5, 7, 11]))
        edge = 1 << bits
        lo = edge + (-edge % divisor) + num(1, divisor-1)
        target = lo + num(1, 64)
        hi = target + num(divisor, 257)
        if tc.draw(g.booleans()):
            return dict(kind="integer", lo=-hi, hi=-lo, multiple_of=divisor,
                        fail_at=-hi, fail_through=-target)
        return dict(kind="integer", lo=lo, hi=hi, multiple_of=divisor, fail_at=target)
    if family == "wide-offset-failure":
        # The first failing value is displaced from a byte boundary, so
        # reproducing a single power of two cannot satisfy this property.
        edge = 1 << tc.draw(g.sampled_from([63, 64, 127, 128, 191, 255, 256, 511]))
        width = tc.draw(g.sampled_from([2, 7, 127, 255, 256, 257, 511, 4096]))
        lo = edge + num(1, 31)
        target = lo + num(1, width)
        if tc.draw(g.booleans()):
            return dict(kind="integer", lo=-lo-width-1, hi=-lo-1,
                        fail_at=-lo-width-1, fail_through=-target-1)
        return dict(kind="integer", lo=lo, hi=lo+width, fail_at=target)
    if family == "i128-failure":
        # Put the minimum counterexample at the first 17-byte integer.
        edge = 1 << 127
        lo = edge - num(1, 3)
        hi = edge + tc.draw(g.sampled_from([0, 1, 2, 127, 255, 256, 257]))
        if tc.draw(g.booleans()):
            return dict(kind="integer", lo=-hi-1, hi=-lo-1,
                        fail_at=-hi-1, fail_through=-edge-1)
        return dict(kind="integer", lo=lo, hi=hi, fail_at=edge)
    if family == "signed-cardinality":
        # Crossing i128 changes the sampler. Independently vary the number
        # of legal choices around a power of two and the split at the seam.
        edge = 1 << 127
        bits = tc.draw(g.sampled_from([1, 7, 8, 16, 32, 63, 64, 65, 126, 127, 128, 129]))
        count = max(2, (1 << bits) + num(-1, 1))
        below = tc.draw(g.sampled_from([1, count // 2, count - 1]))
        lo = edge - below
        hi = lo + count - 1
        if tc.draw(g.booleans()):
            lo, hi = -hi-1, -lo-1
        return dict(kind="integer", lo=lo, hi=hi)
    if family == "integer-i128-seam":
        # Mirroring with -x-1 preserves signed two's-complement width.
        # Include the last in-range endpoint and the first wider choice.
        edge = 1 << 127
        span = tc.draw(g.sampled_from([1, 2, 3, 127, 255, 256, 257, 1 << 64, edge]))
        hi = edge + num(-1, min(span, 3))
        lo = hi - span
        if tc.draw(g.booleans()):
            lo, hi = -hi-1, -lo-1
        return dict(kind="integer", lo=lo, hi=hi)
    if family == "tuple-copies":
        # Narrow domains exhaust seen prefixes. Wider domains leave several
        # distinct proposals available from the same original tuple.
        lo = num(-8, 8)
        hi = lo + tc.draw(g.sampled_from([0, 1, 2, 3, 7, 255, 256]))
        return dict(kind="tuple", parts=[dict(kind="integer", lo=lo, hi=hi)
                                         for _ in range(num(3, 9))])
    if family == "affine-copies":
        # Distinct transformations over compatible scalar spans. Duplicate
        # the underlying choice, then evaluate each map separately.
        lo = num(-32, 0)
        hi = lo + tc.draw(g.sampled_from([1, 2, 3, 8, 18, 255, 256, 257]))
        parts = [dict(kind="affine", lo=lo, hi=hi, scale=num(-5, 5), offset=num(-10, 10))
                 for _ in range(num(2, 5))]
        return dict(kind="tuple", parts=parts)
    if family == "signed-wide-tail":
        # Exercise the inverse CDF above the 64-bit cast boundary, and
        # the uniform fallback where adjacent CDF endpoints coincide.
        bits = tc.draw(g.sampled_from([64, 65, 80, 96, 112, 127]))
        top = (1 << bits) - 1
        span = tc.draw(g.sampled_from([255, 256, 257, (1 << (bits-16)), top//2]))
        lo, hi = top - span, top
        if tc.draw(g.booleans()):
            lo, hi = -hi-1, -lo-1
        return dict(kind="integer", lo=lo, hi=hi)
    if family == "bounded-integral":
        # Keep the failure interval inside a bounded builder's domain.
        # Flipping the interval exercises unsigned and signed lower limits.
        bits = tc.draw(g.sampled_from([8, 16, 32]))
        unsigned = tc.draw(g.booleans())
        top = (1 << (bits if unsigned else bits-1)) - 1
        bottom = 0 if unsigned else -top-1
        span = min(top-bottom, tc.draw(g.sampled_from([2, 3, 7, 127, 254, 255, 256, 257])))
        offset = num(0, min(span-1, 3))
        if tc.draw(g.booleans()):
            lo, hi = bottom, bottom + span
            first, last = lo, lo + offset
        else:
            lo, hi = top - span, top
            first, last = hi - offset, hi
        return dict(kind="integer", lo=lo, hi=hi, fail_at=first, fail_through=last)
    if family == "integer-byte-window":
        # The first value needing another signed little-endian byte is
        # +2^(8n-1) on the positive side and -2^(8n-1)-1 on the negative.
        edge = 1 << (8 * num(1, 7) - 1)
        span = tc.draw(g.sampled_from([2, 3, 15, 64, 127, 255, 256, 257]))
        left = num(1, min(edge - 1, span - 1))
        lo, hi = edge - left, edge + span - left
        start, stop = edge - num(0, 1), edge + num(0, 1)
        if tc.draw(g.booleans()):
            lo, hi, start, stop = -hi-1, -lo-1, -stop-1, -start-1
        return dict(kind="integer", lo=lo, hi=hi, fail_at=start, fail_through=stop)
    if family == "integer-tag-window":
        # On a 64-bit BEAM, small signed integers use a 60-bit payload.
        # Put both passing and failing values near the transition to bignums.
        pivot = tc.draw(g.sampled_from([-(1 << 59), 1 << 59]))
        span = tc.draw(g.sampled_from([3, 63, 64, 65, 127, 128, 255, 256, 257, 65537]))
        lo = pivot - num(1, span - 1)
        hi = lo + span
        return dict(kind="integer", lo=lo, hi=hi,
                    fail_at=num(lo + 1, pivot), fail_through=num(pivot, hi - 1),
                    even_only=tc.draw(g.booleans()))
    if family == "signed-endpoints":
        # Reach the first or last signed value without overflowing a host long.
        edge = 1 << (tc.draw(g.sampled_from([8, 16, 32, 64])) - 1)
        width = tc.draw(g.sampled_from([1, 2, 3, 7, 15, 63, 127, 128, 129]))
        target = -edge if tc.draw(g.booleans()) else edge - 1
        lo, hi = (target, target + width) if target < 0 else (target - width, target)
        return dict(kind="integer", lo=lo, hi=hi, fail_at=target, fail_through=target)
    if family == "int32-window":
        # Force a change of host representation when a draw crosses the
        # signed int boundary. Include windows straddling both endpoints.
        pivot = 2**31
        span = tc.draw(g.sampled_from([2, 7, 127, 128, 255, 256, 257, 4096, 65537]))
        lo = pivot - num(1, span - 1)
        hi = lo + span
        left, right = num(lo + 1, pivot), num(pivot, hi - 1)
        if tc.draw(g.booleans()):
            lo, hi, left, right = -hi, -lo, -right, -left
        return dict(kind="integer", lo=lo, hi=hi, fail_at=left, fail_through=right,
                    even_only=tc.draw(g.booleans()))
    if family == "integer-int63":
        # OCaml int and Yojson Intlit change representation at these seams.
        # Cross either boundary and probe both sides of the small-pool cutoff.
        pivot = tc.draw(g.sampled_from([-2**62, 2**62]))
        span = tc.draw(g.sampled_from([1, 2, 127, 255, 256, 257, 1023, 1024, 2**59]))
        lo = pivot - num(1, span)
        return dict(kind="integer", lo=lo, hi=lo+span)
    if family == "integer-tails":
        # Concentrate inverse-CDF samples around the transition from unit
        # spacing to coarser binary64 steps. Stay inside the signed i64 API.
        a = 2**num(51, 56) + num(-3, 3)
        b = 2**num(57, 62) + num(-3, 3)
        lo, hi = (a, b) if tc.draw(g.booleans()) else (-b, -a)
        return dict(kind="integer", lo=lo, hi=hi)
    if family in ("float-subnormal", "float-fraction"):
        width = tc.draw(g.sampled_from([32, 64]))
        if family == "float-subnormal":
            step = 2.0 ** (-149 if width == 32 else -1074)
            base = 0
        else:
            step = 2.0 ** num(-16, -6)
            base = num(0, 127)
        a = num(1, 16)
        lo, hi = base + a * step, base + num(a + 1, 32) * step
        if tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        return dict(kind="float", width=width, lo=lo, hi=hi)
    if family == "float-normal-seam":
        width = tc.draw(g.sampled_from([32, 64]))
        exponent, precision = (-126, 23) if width==32 else (-1022, 52)
        normal, step = 2.0**exponent, 2.0**(exponent-precision)
        lo = normal - num(0, 32)*step
        hi = normal + num(0, 32)*step
        if tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        return dict(kind="float", width=width, lo=lo, hi=hi)
    if family == "float-zero":
        width = tc.draw(g.sampled_from([32, 64]))
        step = 2.0 ** (-149 if width == 32 else -1074)
        d = num(1, 32) * step
        lo, hi = tc.draw(g.sampled_from([(None, -0.0), (-0.0, -0.0), (-0.0, 0.0),
                                         (-d, -0.0), (-0.0, d), (0.0, d), (-d, 0.0)]))
        p = dict(kind="float", width=width, hi=hi)
        if lo is not None:
            p["lo"] = lo
        return p
    if family == "float-extremes":
        # A thin interval below the largest finite magnitude. Leaving the
        # outer endpoint open admits infinity and exercises width-32 remapping.
        width = tc.draw(g.sampled_from([32, 64]))
        exponent, precision = (128, 24) if width == 32 else (1024, 53)
        ulp = 2.0 ** (exponent - precision)
        extreme = ((1 << precision) - 1) * ulp
        sign = tc.draw(g.sampled_from([1, -1]))
        inner, outer = ("lo", "hi") if sign == 1 else ("hi", "lo")
        p = dict(kind="float", width=width)
        p[inner] = sign * (extreme - num(1, 64) * ulp)
        if tc.draw(g.booleans()):
            p[outer] = sign * extreme
        return p
    if family == "float-adjacent":
        # One to four ULPs above an exact power of two. Reflect the whole
        # interval to probe both rounding directions without rounding inputs.
        width = tc.draw(g.sampled_from([32, 64]))
        precision = 23 if width == 32 else 52
        exponent = tc.draw(g.sampled_from([-10, -1, 0, 1, 10, precision]))
        lo = 2.0 ** exponent
        hi = lo + num(1, 4) * 2.0 ** (exponent - precision)
        if tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        return dict(kind="float", width=width, lo=lo, hi=hi)
    if family == "alphabet-order":
        # Exercise both ordering pivots with holes and duplicate supplementary scalars.
        lower = tc.draw(g.sampled_from(["", "/", "0", "01", " !/0", "9A"]))
        upper = tc.draw(g.sampled_from(["", "Y", "Z", "[", "YZ[", "az"]))
        raw = lower + upper + tc.draw(g.sampled_from(["🙂", "\0", "β", "\U0010ffff"]))
        alphabet = raw[::-1] + raw
        minimum = num(0, 3)
        return dict(kind="text", alphabet=alphabet, minimum=minimum, maximum=num(minimum, 16))
    if family == "unicode-seams":
        pivot = tc.draw(g.sampled_from([0x80, 0x800, 0xd800, 0xe000, 0x10000, 0x10ffff]))
        values = [chr(x) for x in range(pivot - 2, pivot + 3)
                  if x <= 0x10ffff and not 0xd800 <= x <= 0xdfff]
        alphabet = "".join(reversed(values)) + "\0" + values[0] + "\u0301"
        a = num(0, 4)
        return dict(kind="text", alphabet=alphabet, minimum=a, maximum=num(a, 16))
    if family == "character-filters":
        codec = tc.draw(g.sampled_from(["ascii", "latin-1", "utf-8"]))
        limit = {"ascii": 127, "latin-1": 255, "utf-8": 0x10ffff}[codec]
        starts = [0, 1, 47, 48, 65, 90, 126, limit]
        if codec == "utf-8":
            starts.extend([0xd7fe, 0xe000, 0x1f642, 0x10fffe])
        lo = tc.draw(g.sampled_from(starts))
        hi = min(limit, lo+tc.draw(g.sampled_from([0, 1, 2, 10, 64, 255, 256, 0x805, limit])))
        if 0xd800 <= hi <= 0xdfff:
            hi = 0xe000
        include = tc.draw(g.sampled_from(["", "A", "09", chr(limit)]))
        exclude = tc.draw(g.sampled_from(["", "B", "Z", "!#"]))
        if lo == hi and chr(lo) in exclude and not include:
            exclude = ""
        return dict(kind="characters", codec=codec, min_codepoint=lo, max_codepoint=hi,
                    include_characters=include, exclude_characters=exclude)
    if family == "byte-plateau":
        # Width/2 stops affecting the length distribution at max(minimum, 5).
        a = tc.draw(g.sampled_from([0, 1, 4, 5, 6, 15, 31, 63, 127, 255, 341]))
        width = 2 * max(a, 5) + num(-1, 1)
        return dict(kind="binary", minimum=a, maximum=a+width)
    if family == "byte-lengths":
        # Cover size limits around the one-byte boundary, base64 padding,
        # and pool entries restricted to sizes zero and one.
        a = tc.draw(g.sampled_from([0, 1, 2, 3, 99, 100, 101, 127, 128, 129,
                                    254, 255, 256, 257, 511, 512, 513]))
        width = tc.draw(g.sampled_from([0, 1, 2, 3, 9, 10, 11, 255, 256, 257]))
        return dict(kind="binary", minimum=a, maximum=a+width)
    if family == "string-boundaries":
        # Exercise the switch to weighted character sampling at 257 scalars,
        # fixed lengths, multi-byte scalars and the default size boundary.
        a = tc.draw(g.sampled_from([0, 1, 2, 5, 99, 100, 101]))
        b = a + tc.draw(g.sampled_from([0, 1, 2, 10, 11]))
        if tc.draw(g.booleans()):
            return dict(kind="binary", minimum=a, maximum=b)
        n = tc.draw(g.sampled_from([1, 2, 255, 256, 257, 258]))
        start = tc.draw(g.sampled_from([0, 47, 90, 0x1f600]))
        alphabet = "".join(map(chr, range(start, start + n)))
        return dict(kind="text", alphabet=alphabet, minimum=a, maximum=b)
    if family == "fixed-vector-copies":
        # Fixed size removes continuation decisions. Stress duplicate copy
        # candidates and selection of two distinct indices near powers of two.
        size = tc.draw(g.sampled_from([2, 3, 4, 7, 8, 9, 15, 16, 17, 31, 32, 33]))
        base = tc.draw(g.sampled_from([0, -1, 2**31-1, 2**53, -2**53-1]))
        return dict(kind="list", minimum=size, maximum=size, lo=base,
                    hi=base+tc.draw(g.sampled_from([1, 2, 3, 7, 255, 256])))
    if family == "list-saturation":
        # Duplicate mutations still advance the root stream. Even a
        # constant element can reveal drift through the next list length.
        minimum = num(2, 5)
        lo = tc.draw(g.sampled_from([-1, 0, 1, 2**53]))
        return dict(kind="list", minimum=minimum, maximum=minimum+num(1, 3),
                    lo=lo, hi=lo+num(0, 1))
    if family == "list-precision":
        # Adjacent elements need distinct mutation keys even when binary64 rounds them together.
        pivot = tc.draw(g.sampled_from([2**53, 2**54, 2**62]))
        width = tc.draw(g.sampled_from([1, 2, 3, 255, 256, 257]))
        lo, hi = pivot, pivot + width
        if tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        minimum = num(2, 5)
        return dict(kind="list", minimum=minimum, maximum=minimum+num(0, 2), lo=lo, hi=hi)
    if family == "list-boundaries":
        minimum = tc.draw(g.sampled_from([0, 1, 4, 5, 6, 10, 16]))
        extra = tc.draw(g.sampled_from([0, 1, 2, 9, 10, 11, 32]))
        radius = tc.draw(g.sampled_from([0, 1, 127, 128, 2**31, 2**53 + 1]))
        return dict(kind="list", minimum=minimum, maximum=minimum + extra,
                    lo=-radius, hi=radius)
    if family == "fixed-pair-wide":
        # The sum stays in OCaml int range, but adjacent thresholds and
        # element bounds no longer round-trip through a binary64 value.
        edge = 1 << tc.draw(g.sampled_from([39, 47, 52, 53, 54, 55, 56, 60]))
        hi = edge + num(-3, 3)
        pivot = tc.draw(g.sampled_from([edge//2, hi, hi + edge//2, 2*hi]))
        return dict(kind="list", lo=0, hi=hi, minimum=2, maximum=2,
                    fail_at=min(2*hi, pivot + num(-3, 3)))
    if family == "fixed-pair-bytes":
        # Vary both signed byte widths and the carry into the first slot.
        edge = 1 << tc.draw(g.sampled_from([7, 8, 15, 16, 23, 24, 31]))
        hi = edge + num(-1, 1)
        pivot = tc.draw(g.sampled_from([edge, hi, hi + edge, 2 * hi]))
        return dict(kind="list", lo=0, hi=hi, minimum=2, maximum=2,
                    fail_at=min(2*hi, pivot + num(-2, 2)))
    if family == "fixed-pair-window":
        # Both undershooting and overshooting the interval must pass.
        hi = tc.draw(g.sampled_from([2, 5, 7, 9, 10, 11, 16, 31, 127, 128, 255, 256]))
        start = num(1, 2*hi - 1)
        end = num(start, min(start + hi//2, 2*hi - 1))
        return dict(kind="list", lo=0, hi=hi, minimum=2, maximum=2,
                    fail_at=start, fail_through=end)
    if family == "fixed-pair-sum":
        hi = tc.draw(g.sampled_from([1, 2, 5, 9, 10, 11, 16, 31, 127, 128, 255, 256]))
        return dict(kind="list", lo=0, hi=hi, minimum=2, maximum=2,
                    fail_at=num(1, 2*hi))
    if family == "shifted-divisible":
        # A nonzero origin changes the residue class of eligible distances.
        # Preserve an exactly divisible target even for reflected intervals.
        pivot = 1 << tc.draw(g.sampled_from([15, 31, 52, 53, 55, 62]))
        divisor = tc.draw(g.sampled_from([2, 3, 5, 7, 11, 16]))
        target = (pivot // divisor) * divisor
        span = tc.draw(g.sampled_from([31, 127, 255, 256, 257, 4095]))
        lo = target - num(1, span - 1)
        hi = lo + span
        left, right = num(lo, target), num(target, hi)
        if tc.draw(g.booleans()):
            lo, hi, left, right = -hi, -lo, -right, -left
        return dict(kind="integer", lo=lo, hi=hi, multiple_of=divisor,
                    fail_at=left, fail_through=right, suppress_filter=True)
    if family == "shifted-window":
        # Shrink in a narrow interval far from zero. Both the passing and
        # failing regions can straddle a binary64 or signed-byte boundary.
        pivot = 1 << tc.draw(g.sampled_from([7, 15, 31, 47, 52, 53, 55, 62]))
        if tc.draw(g.booleans()):
            pivot = -pivot
        width = tc.draw(g.sampled_from([1, 7, 127, 255, 256, 257, 1023, 65535]))
        lo = pivot - num(0, width)
        hi = lo + width
        return dict(kind="integer", lo=lo, hi=hi, fail_at=num(lo, pivot),
                    fail_through=num(pivot, hi))
    if family == "crossing-window":
        width = tc.draw(g.sampled_from([2, 7, 31, 127, 255, 256, 257, 1024]))
        high = tc.draw(g.sampled_from([0, 1, width // 2, width - 1, width, width + 1, width * 2]))
        near = num(1, width // 2)
        return dict(kind="integer", lo=-width, hi=high, fail_at=-num(near, width),
                    fail_through=-near)
    if family == "negative-window":
        base = num(1, 100)
        width = tc.draw(g.sampled_from([1, 7, 31, 127, 255, 256, 257, 1024]))
        distance = num(0, width // 2)
        return dict(kind="integer", lo=-base-width, hi=-base, fail_at=-base-num(distance, width),
                    fail_through=-base-distance)
    if family == "offset-threshold":
        base = num(1, 200)
        width = tc.draw(g.sampled_from([1, 2, 7, 31, 127, 255, 256, 257, 1024]))
        return dict(kind="integer", lo=base, hi=base+width, fail_at=base+num(0, width))
    if family == "unsigned-threshold":
        width = tc.draw(g.sampled_from([1, 2, 7, 255, 256, 257, 1023, 4096, 65535]))
        return dict(kind="integer", lo=0, hi=width, fail_at=num(1, width))
    if family == "bigint":
        bits = tc.draw(g.sampled_from([128, 129, 160, 200, 256, 512, 1024]))
        anchor = (1 << bits) + num(-1, 1)
        width = tc.draw(g.sampled_from([0, 1, 2, 255, 256, 257, 2**64 - 1,
                                        2**127 - 1, anchor // 2, anchor, 2 * anchor]))
        lo, hi = anchor - width, anchor
        if tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        return dict(kind="integer", lo=lo, hi=hi)
    if family == "uuid":
        version = num(0, 5)
        return dict(kind="uuid", version=version, allow_nil=not version and tc.draw(g.booleans()))
    if family == "ipv6":
        return dict(kind="ipv6", mixed=tc.draw(g.booleans()))
    if family == "ipv4-boundaries":
        # Bracket sign, octet and sampler transitions, including /31 and /32.
        prefix = tc.draw(g.sampled_from([0, 1, 7, 8, 9, 15, 16, 17, 23, 24, 25, 30, 31, 32]))
        anchor = tc.draw(g.sampled_from([0, 1, 0x7fffffff, 0x80000000, 0xfffffffe, 0xffffffff]))
        base = anchor & (2**32 - (1 << (32 - prefix)))
        return dict(kind="ipv4", base=base, prefix=prefix)
    if family == "ipv4":
        if tc.draw(g.booleans()):
            prefix = num(0, 32)
            mask = 2**32 - (1 << (32 - prefix))
            return dict(kind="ipv4", base=num(0, 2**32 - 1) & mask, prefix=prefix)
        return dict(kind="ipv4")
    if family == "dependent-pool":
        # Start just beyond the small-pool cutoff. The derived draw may
        # cross back below it even though both parents used the larger pool.
        width = tc.draw(g.sampled_from([256, 257, 258, 260, 264]))
        pivot = tc.draw(g.sampled_from([-(2**63), -(2**53), -256, 0, 256,
                                        2**53, 2**63 - 1, 2**64 - 1]))
        lo = min(2**64 - 1 - width, max(-(2**63), pivot - num(0, width)))
        return dict(kind="dependent", lo=lo, hi=lo + width)
    if family == "dependent-compact":
        # A repeated endpoint collapses the last interval. A pair of
        # opposite endpoints instead makes all three spans compatible.
        pivot = tc.draw(g.sampled_from([0, -1, -(2**63), -(2**53), 2**53, 2**63 - 1]))
        width = num(1, 4)
        lo = min(2**63 - 1 - width, max(-(2**63), pivot - num(0, width)))
        return dict(kind="dependent", lo=lo, hi=lo + width)
    if family == "dependent-span":
        # Let a derived interval span most or all of a machine word.
        unsigned = tc.draw(g.booleans())
        lo = 0 if unsigned else -(2**63)
        hi = 2**64 - 1 if unsigned else 2**63 - 1
        return dict(kind="dependent", lo=lo + num(0, 3), hi=hi - num(0, 3))
    if family == "dependent-unsigned":
        # The derived bounds may switch between JSON integers and decimal tags.
        pivot = tc.draw(g.sampled_from([2**63, 10**19, 2**64 - 1]))
        width = tc.draw(g.sampled_from([1, 2, 255, 256, 257, 2**32, 2**63]))
        lo = min(pivot - num(0, width), 2**64 - 1 - width)
        return dict(kind="dependent", lo=lo, hi=lo + width)
    if family == "unsigned64":
        high = (1 << 64) - 1
        anchor = tc.draw(g.sampled_from([1 << 63, 10**19, high]))
        width = tc.draw(g.sampled_from([0, 1, 255, 256, 257, 1 << 16, 1 << 48, high]))
        lo = min(anchor - num(0, min(width, anchor)), high - width)
        return dict(kind="integer", lo=lo, hi=lo + width)
    if family in ("integer-edges", "dependent-edges"):
        power = tc.draw(g.sampled_from([8, 16, 31, 32, 52, 53, 54, 62, 63]))
        sign = tc.draw(g.sampled_from([-1, 1]))
        width = tc.draw(g.sampled_from([0, 1, 2, 127, 254, 255, 256, 257, 1023, 65536]))
        anchor = sign * (1 << power)
        lo = max(-(1 << 63), min(anchor - num(0, width), (1 << 63) - 1 - width))
        kind = "dependent" if family == "dependent-edges" else "integer"
        return dict(kind=kind, lo=lo, hi=lo + width)
    if family == "float-bounds":
        p = dict(kind="float", width=tc.draw(g.sampled_from([32, 64])))
        mode = num(0, 2)
        start = num(-256, 256) / 4
        if mode != 0:
            p["lo"] = start
        if mode != 1:
            p["hi"] = start + num(4, 512) / 4
        return p
    if family == "tree-capacity":
        depth = num(1, 6)
        leaves = 2**depth + num(-1, 1)
        lo = tc.draw(g.sampled_from([-129, -3, 0, 127]))
        return dict(kind="tree", depth=depth, leaves=leaves, lo=lo, hi=lo+num(0, 3))
    if family == "tree-limits":
        # Cross a shallow depth with unreachable leaf counts, or force
        # frequent retries in deep trees. The leaf interval excludes zero.
        depth, leaves = tc.draw(g.sampled_from([
            (0, 65), (1, 127), (2, 64), (3, 31), (10, 1), (12, 2), (16, 4), (12, 8)]))
        low = num(1, 100)
        high = low + num(0, 3)
        if tc.draw(g.booleans()):
            low, high = -high, -low
        return dict(kind="tree", depth=depth, leaves=leaves, lo=low, hi=high)
    if family == "tree-budgets":
        # Cross the leaf budget with deeper trees and narrow, collision-prone leaves.
        return dict(kind="tree", depth=num(6, 9), leaves=num(1, 32), lo=num(-2, 0), hi=num(0, 2))
    if family == "tree":
        return dict(kind="tree", depth=num(0, 5), leaves=num(1, 14), lo=num(-12, 0), hi=num(0, 12))
    if family == "unicode":
        minimum = num(0, 8)
        return dict(kind="text", minimum=minimum, maximum=num(minimum, 64))
    if family == "alphabet":
        alphabet = tc.draw(g.text("00AZa!β\x00🙂\u0301\U0010ffff", min_size=0, max_size=14))
        minimum = num(0, 3) if alphabet else 0
        return dict(kind="text", alphabet=alphabet, minimum=minimum, maximum=num(minimum, 16))
    if family == "probability-half":
        # At p = 1/2 the unsigned threshold crosses the signed 64-bit range.
        # The spacings immediately below and above 1/2 differ by a factor of two.
        offset = tc.draw(g.sampled_from([0, 1, 2, 3, 127, 128, 129, 1023, 1024, 1025]))
        step = tc.draw(g.sampled_from([-2.0**-54, 2.0**-53]))
        return dict(kind="weighted", p=0.5 + offset*step)
    if family == "probability-mantissa":
        # Force a nonzero low bit at each precision, including the last
        # representable step in [0.5, 1). Avoid decimal-grid probabilities.
        precision = num(2, 53)
        return dict(kind="weighted", p=(2*num(0, 2**(precision-1)-1)+1) * 2.0**-precision)
    if family == "probability-neighbors":
        # Distinguish an unreachable random branch from a forced choice.
        pivot = tc.draw(g.sampled_from([0.0, 2.0**-1022, 2.0**-64, 0.5, 1.0]))
        direction = tc.draw(g.sampled_from([0.0, pivot, 1.0]))
        return dict(kind="weighted", p=math.nextafter(pivot, direction))
    if family == "probability-edges":
        q = 2.0 ** -num(1, 70)
        return dict(kind="weighted", p=q if tc.draw(g.booleans()) else 1.0 - q)
    if family in ("window", "divisible"):
        width = num(10, 120)
        lower = num(1, width)
        p = dict(kind="integer", lo=-width, hi=width, fail_at=lower)
        if family == "window":
            p["fail_through"] = num(lower, width)
        else:
            p["multiple_of"] = num(2, 9)
        return p
    if family == "divisible-window":
        # Both rejected gaps and passing values above the failure window.
        divisor = num(2, 12)
        width = num(5, 35) * divisor
        start = num(1, width - divisor)
        return dict(kind="integer", lo=-width, hi=width, multiple_of=divisor,
                    fail_at=start, fail_through=num(start, width - 1), suppress_filter=True)
    if family == "sparse-threshold":
        # Larger divisors leave holes throughout bisection and neighbor probes.
        divisor = num(10, 32)
        width = divisor * num(2, 20)
        return dict(kind="integer", lo=-width, hi=width, multiple_of=divisor,
                    fail_at=num(1, width), suppress_filter=True)
    if family == "sparse":
        return dict(kind="integer", lo=num(-100, -5), hi=num(5, 100), multiple_of=num(2, 40))
    if family == "exhausted":
        return dict(kind="integer", lo=1, hi=num(1, 20), multiple_of=num(21, 100),
                    suppress_filter=tc.draw(g.booleans()))
    if family == "discard":
        return dict(kind="filter", lo=0, hi=0, divisor=num(2, 100),
                    suppress_filter=tc.draw(g.booleans()))
    if family in ("float32", "float64"):
        p = dict(kind="float", width=int(family[-2:]))
        mode = num(0, 3)
        if mode == 1:
            p.update(lo=num(-10000, 0), hi=num(0, 10000))
        elif mode == 2:
            p.update(lo=num(1, 100), hi=num(101, 10000))
        elif mode == 3:
            p.update(lo=num(-10000, -101), hi=num(-100, -1))
        return p
    if family == "weighted":
        return dict(kind=family, p=num(0, 1000) / 1000)
    if family in ("binary", "text"):
        a = num(0, 5)
        p = dict(kind=family, minimum=a, maximum=num(a, 32))
        if family == "text":
            p["alphabet"] = tc.draw(g.sampled_from([
                "abc", "0", "01", "β🔥a\x00", "012azAZβ🙂", " !#%", "abc123XYZ",
                "".join(map(chr, range(330))),
            ]))
        return p

    if family == "dict-capacity":
        n = tc.draw(g.sampled_from([1, 2, 3, 4, 7, 8, 9, 16]))
        return dict(kind="dict", values=[f"k{i}" for i in range(n)],
                    minimum=num(n-1, n), maximum=n)
    if family == "repeated-populations":
        # Without replacement refers to positions, even for equal values.
        n = tc.draw(g.sampled_from([0, 1, 2, 3, 7, 8, 12, 17]))
        period = num(1, 3)
        values = [f"v{i % period}" for i in range(n)]
        if tc.draw(g.booleans()):
            return dict(kind="permutation", values=values)
        low = num(0, n)
        return dict(kind="subsequence", values=values, minimum=low, maximum=num(low, n))
    if family in ("permutation", "subsequence", "dict"):
        n = num(1, 10)
        p = dict(kind=family, values=[f"v{i}" for i in range(n)])
        if family != "permutation":
            a = num(0, n)
            p.update(minimum=a, maximum=num(a, n))
        return p
    if family == "unique-precision":
        # The pool is exactly large enough. Adjacent values around a
        # binary64 boundary must remain distinct when checking duplicates.
        edge = 1 << tc.draw(g.sampled_from([53, 54, 60]))
        if tc.draw(g.booleans()):
            edge = -edge
        count = num(2, 5)
        lo = edge - num(0, count-1)
        return dict(kind=tc.draw(g.sampled_from(["unique", "set"])),
                    lo=lo, hi=lo+count-1, minimum=count, maximum=count)
    if family == "unique-pressure":
        # The minimum is attainable, but may require several duplicate retries.
        count = num(1, 6)
        start = num(-5, 5)
        minimum = tc.draw(g.sampled_from([0, count-1, count]))
        maximum = tc.draw(g.sampled_from([count, count+1, count+8]))
        return dict(kind=tc.draw(g.sampled_from(["unique", "set"])), lo=start,
                    hi=start+count-1, minimum=minimum, maximum=maximum)
    if family in ("unique", "set"):
        a = num(0, 3)
        return dict(kind=family, lo=num(-20, -4), hi=num(4, 20), minimum=a, maximum=num(a, 8))
    if family == "filter-boundaries":
        # Begin at a rejected multiple. Singletons exhaust all three attempts.
        divisor = tc.draw(g.sampled_from([2, 3, 7, 10, 127, 256]))
        anchor = tc.draw(g.sampled_from([0, 127, 256, 2**31, 2**53, 2**62]))
        lo = anchor - anchor % divisor
        hi = lo + num(0, 3)
        if tc.draw(g.booleans()):
            lo, hi = -hi, -lo
        return dict(kind="filter", lo=lo, hi=hi, divisor=divisor,
                    suppress_filter=tc.draw(g.booleans()))
    if family == "filter":
        return dict(kind=family, lo=num(-50, -5), hi=num(5, 50), divisor=num(2, 10))
    if family == "flatmap":
        return dict(kind=family, lo=0, hi=num(1, 10))

    def sample():
        size = num(1, 8)
        return dict(kind="sample", values=[f"v{i}" for i in range(size)])

    def leaf():
        tag = num(0, 4)
        if tag == 0:
            return dict(kind="boolean")
        if tag == 1:
            return dict(kind="integer", lo=num(-20, 0), hi=num(0, 20))
        if tag == 2:
            return sample()
        if tag == 3:
            return dict(kind="constant", value=num(-20, 20))
        return dict(kind="affine", lo=-9, hi=9, scale=num(1, 5), offset=num(-9, 9))

    def sequence(element):
        minimum = num(0, 2)
        return dict(kind="sequence", element=element, minimum=minimum, maximum=num(minimum, 6))

    def product():
        return dict(kind="tuple", parts=[leaf() for _ in range(num(2, 5))])

    if family == "nested-limits":
        # Siblings share a structural label, but have distinct length constraints.
        item = dict(kind="branch", parts=[dict(kind="boolean"), sample()])
        short = dict(kind="sequence", element=item, minimum=0, maximum=num(1, 2))
        long = dict(kind="sequence", element=item, minimum=2, maximum=num(2, 4))
        return dict(kind="sequence", element=dict(kind="tuple", parts=[short, long]),
                    minimum=1, maximum=num(2, 4))
    if family == "mixed-records":
        # Repeating this branch can copy a whole record of a different length.
        value = dict(kind="integer", lo=num(-4, 0), hi=num(1, 4))
        field = dict(kind="branch", parts=[
            dict(kind="constant", value=0), value,
            dict(kind="tuple", parts=[value, dict(kind="boolean")])])
        return sequence(dict(kind="tuple", parts=[field, field]))
    if family == "nested-alias-paths":
        # Both pair shapes serialize identically. Only the choices reveal the path.
        x = num(-3, 3)
        alias = dict(kind="branch", parts=[
            dict(kind="constant", value=x), dict(kind="integer", lo=x, hi=x),
            dict(kind="sample", values=[x] * num(1, 4))])
        pair = dict(kind="branch", parts=[
            dict(kind="tuple", parts=[alias, alias]),
            dict(kind="sequence", element=alias, minimum=2, maximum=2)])
        return dict(kind="sequence", element=pair, minimum=1, maximum=num(2, 4))
    if family == "alias-branches":
        # Several distinct choice paths must all return the same value.
        x = num(-5, 5)
        options = [dict(kind="constant", value=x), dict(kind="integer", lo=x, hi=x),
                   dict(kind="sample", values=[x] * num(1, 5))]
        return sequence(dict(kind="branch", parts=options))
    if family == "flags":
        return sequence(dict(kind="boolean"))
    if family == "palette":
        return sequence(sample())
    if family == "product":
        return product()
    if family == "branch":
        return dict(kind="branch", parts=[leaf(), product(), sequence(leaf())])
    if family == "records":
        return sequence(product())
    if family == "nested":
        return dict(kind="tuple", parts=[sequence(leaf()), product(), sequence(leaf())])
    if family == "mapped-window":
        # Force a reachable failing output even when scale and divisor share factors.
        width = num(4, 90)
        factor = tc.draw(g.sampled_from([-10, -7, -2, -1, 1, 2, 7, 10]))
        divisor = num(2, 9)
        pivot = num(1, width)
        offset = num(-8, 8)*divisor - pivot*factor
        target = offset + pivot*factor
        return dict(kind="affine", lo=-width, hi=width, scale=factor, offset=offset,
                    multiple_of=divisor, suppress_filter=True,
                    fail_at=target-num(0, width), fail_through=target+num(0, width))
    if family == "descending-map":
        # A positive output threshold requires a negative primitive choice.
        width = num(2, 160)
        factor = 2*num(0, 5) + 1
        offset = num(-50, 50)
        return dict(kind="affine", lo=-width, hi=num(1, 2*width), scale=-factor,
                    offset=offset, even_only=tc.draw(g.booleans()),
                    fail_at=offset + num(1, width * factor))
    if family in ("mapped", "mapped-even"):
        width = num(3, 110)
        scale, offset = 2 * num(0, 4) + 1, 2 * num(-20, 20)
        return dict(kind="affine", lo=-width, hi=width, scale=scale, offset=offset,
                    even_only=family == "mapped-even", fail_at=offset + num(1, width * scale))
    if family == "boolean":
        return dict(kind="boolean")
    if family == "wide":
        bits = num(9, 63)
        return dict(kind="integer", lo=-(1 << bits), hi=(1 << bits) - 1)
    if family in ("threshold", "even"):
        width = num(2, 120)
        return dict(kind="integer", lo=-width, hi=width, fail_at=num(1, width),
                    even_only=family == "even")
    if family == "sum-byte-boundaries":
        # The minimum requires both elements. Probe changes in the signed
        # byte width of the two encoded integers as well as the 256 cutoff.
        hi = tc.draw(g.sampled_from([127, 128, 129, 254, 255, 256, 257]))
        remainder = tc.draw(g.sampled_from([1, 2, 126, 127, min(128, hi), hi-1, hi]))
        return dict(kind="list", lo=0, hi=hi, minimum=0, maximum=2, fail_at=hi+remainder)
    if family == "sum-continuation":
        # Span widths straddling the five-element probability cap.
        minimum = num(1, 2)
        return dict(kind="list", lo=0, hi=1, minimum=minimum,
                    maximum=minimum+num(8, 12), fail_at=1)
    if family in ("sum-nonempty", "sum-min-two"):
        hi = num(1, 9)
        minimum = 1 if family == "sum-nonempty" else 2
        return dict(kind="list", lo=0, hi=hi, minimum=minimum, maximum=num(2, 4)+minimum-1,
                    fail_at=num(1, hi))
    if family == "sum-required-four":
        hi = num(1, 5)
        return dict(kind="list", lo=0, hi=hi, minimum=0, maximum=4,
                    fail_at=num(3*hi+1, 4*hi))
    if family == "sum-required-triples":
        hi = num(1, 6)
        return dict(kind="list", lo=0, hi=hi, minimum=0, maximum=num(3, 4),
                    fail_at=num(2*hi+1, 3*hi))
    if family in ("sum-pairs", "sum-wide-pairs"):
        hi = num(1, 6) if family == "sum-pairs" else num(7, 127)
        return dict(kind="list", lo=0, hi=hi, minimum=0, maximum=2,
                    fail_at=num(hi+1, 2*hi))
    if family == "sum-triplets":
        hi = num(2, 32)
        return dict(kind="list", lo=0, hi=hi, minimum=0, maximum=3,
                    fail_at=num((hi + 1) // 2, hi))
    if family == "sum-window":
        # A deletion can undershoot the interval. Extending a failing prefix
        # can overshoot it, even when all elements are nonnegative.
        minimum = num(0, 4)
        maximum = minimum + num(1, 4)
        hi = tc.draw(g.sampled_from([2, 3, 5, 7, 8, 9, 16]))
        start = num(1, min(hi * (minimum + 1), hi * maximum - 1))
        end = num(start, min(start + hi, hi * maximum - 1))
        return dict(kind="list", lo=0, hi=hi, minimum=minimum, maximum=maximum,
                    fail_at=start, fail_through=end)
    if family == "sum-span":
        # Repeated small integers expose the deletion cursor after a win.
        hi = num(1, 3)
        return dict(kind="list", lo=0, hi=hi, minimum=0, maximum=num(3, 8),
                    fail_at=num(1, hi))
    if family == "sum":
        hi = num(1, 10)
        return dict(kind="list", lo=0, hi=hi, minimum=0, maximum=num(1, 6),
                    fail_at=num(1, hi))
    if family in ("integer", "dependent", "list"):
        lo = num(-100, 50)
        hi = num(lo, 100)
        if family == "list":
            minimum = num(0, 3)
            return dict(kind="list", lo=lo, hi=hi, minimum=minimum, maximum=num(minimum, 7))
        return dict(kind=family, lo=lo, hi=hi)
    raise ValueError(f"unknown family {family}")


BUDGETS = (1, 2, 3, 8, 9, 10, 11, 12, 31, 32, 33, 64)


# Supplemental wrappers share their parent's Hegel stream, including the
# seed and budget. Keep existing family salts and ranking denominators.
SINGLETONS = {"singleton-"+name: name for name in
              ("crossing-window", "negative-window", "divisible-window", "shifted-window")}


SIGNED_PAIRS = {"pair-"+name: name for name in ("crossing-window", "divisible-window")}
WRAPPERS = SINGLETONS | SIGNED_PAIRS


def draw(tc, family, salt, vary_budget=False, budget=None):
    # Salt edge-biased draws to avoid repeatedly testing seed 0 across campaigns.
    p = program(tc, WRAPPERS.get(family, family))
    if family in WRAPPERS:
        size = 1 if family in SINGLETONS else 2
        p = dict(p, kind="list", minimum=size, maximum=size)
    case = dict(program=p, seed=tc.draw(g.integers(0, 2**64 - 1)) ^ salt)
    if budget is not None:
        case["budget"] = budget
    elif vary_budget:
        case["budget"] = tc.draw(g.sampled_from(BUDGETS))
    return case


def corrupt_selection(p, trace):
    """Change a position without changing the projected collection."""
    for event in trace:
        nodes = event["choice_nodes"]
        if p["kind"] == "dict":
            # Capacity ends the draw immediately. Add a plausible but
            # spurious forced stop to a full variable-sized dictionary.
            if (p["minimum"] < p["maximum"] and nodes
                    and len(event["draws"][0]) == len(p["values"])):
                nodes.append(dict(nodes[0], value=False, was_forced=True))
                return
            continue
        remaining = list(p["values"])
        for node in nodes:
            if node["type"] != "integer":
                continue
            i = node["value"]
            # Removing either adjacent equal item leaves the same suffix
            # population, even when we sort the picked positions later.
            for j in (i-1, i+1):
                if 0 <= j < len(remaining) and remaining[i] == remaining[j]:
                    node["value"] = j
                    return
            remaining.pop(i)


def shorten_counted_continuation(trace):
    """Simulate a 15-draw continuation limit, preserving the final failure."""
    for event in trace:
        if (event["verdict"] == "interrupted" and len(event["draws"]) == 17
                and event["draws"][0] > 16):
            event["draws"].pop()
            event["choice_nodes"].pop()
            return True
    return False


class Campaign:
    def __init__(self, worker, control=False):
        self.worker = worker
        self.control = control
        self.cache = {}

    def check(self, case):
        key = json.dumps(case, sort_keys=True)
        if key not in self.cache:
            p, seed = case["program"], case["seed"]
            budget = case.get("budget", ref.OPTIONS["test_cases"])
            run = oracle.record(p, seed, budget)
            expected = ref.encode(dict(trace=run["trace"], result=run["result"]))
            actual = request(self.worker, ref.encode(dict(case, budget=budget)))
            if self.control and p["kind"] == "counted":
                shorten_counted_continuation(actual.get("trace", []))
            if self.control and p["kind"] in ("permutation", "subsequence", "dict"):
                corrupt_selection(p, actual.get("trace", []))
            if self.control and p["kind"] == "sequence" and p["element"]["kind"] == "branch":
                # Change the first path selector, leaving the returned values untouched.
                arity = len(p["element"]["parts"])
                for event in actual.get("trace", []):
                    if event["draws"] and event["draws"][0] and arity > 1:
                        offset = int(p["minimum"] != p["maximum"])
                        selector = event["choice_nodes"][offset]
                        selector["value"] = (selector["value"] + 1) % arity
                        break
            if self.control and p["kind"] == "tree":
                # Only corrupt a discarded attempt, preserving the entire successful suffix.
                def width(tree):
                    # The wire format also uses pairs for lossless integer leaves.
                    if not isinstance(tree, list) or tree[0] == "integer":
                        return 2
                    return 1 + sum(map(width, tree))
                for event in actual.get("trace", []):
                    nodes = event["choice_nodes"]
                    offset = 0 if p["leaves"] == 1 else 1 + int(nodes[0]["value"])
                    suffix = 1 + width(event["draws"][0]) if event["draws"] else 0
                    if len(nodes) > offset + suffix:
                        nodes[offset]["was_forced"] = not nodes[offset]["was_forced"]
                        break
            if self.control and p["kind"] in ("unique", "set"):
                # Discard one duplicate attempt, including its continuation, keeping the output.
                width = 1 if p["minimum"] == p["maximum"] else 2
                for event in actual.get("trace", []):
                    nodes = event["choice_nodes"]
                    seen = set()
                    for end in range(width, len(nodes)+1, width):
                        key = str(nodes[end-1]["value"])
                        if key in seen:
                            del nodes[end-width:end]
                            break
                        seen.add(key)
                    else:
                        continue
                    break
            if self.control and p["kind"] == "filter":
                # Preserve the draw and verdict but hide a rejected retry.
                for event in actual.get("trace", []):
                    nodes = event.get("choice_nodes")
                    if nodes and len(nodes) > 1:
                        del nodes[0]
                        break
            if self.control and p["kind"] == "integer" and p["hi"] >= 5:
                actual["trace"][0]["choice_nodes"][0]["was_forced"] = True
            if self.control and p["kind"] == "list" and "fail_at" in p and p["minimum"] < p["maximum"]:
                # Drop one repeated interrupted callback, preserving every completed draw.
                trace = actual.get("trace", [])
                for i, event in enumerate(trace[1:], 1):
                    if event["verdict"] == "interrupted" and event == trace[i-1]:
                        del trace[i]
                        break
            elif self.control and p["kind"] == "list" and 0 < p["minimum"] < p["maximum"]:
                # Drop the required continuation marker without changing the draw.
                actual["trace"][0]["choice_nodes"][0]["was_forced"] = False
            if self.control and p["kind"] == "list" and p["minimum"] == p["maximum"] == 2:
                # Preserve the tape, values and final result. Only the search decision changes.
                for event in actual.get("trace", []):
                    if event["phase"] == "shrink":
                        event["accepted"] = not event["accepted"]
                        break
            if self.control and p["kind"] == "tuple" and len(actual.get("trace", [])) > 10:
                # Keep the reported tuple intact and corrupt only the mutation-era choice.
                nodes = actual["trace"][10]["choice_nodes"]
                if nodes:
                    nodes[0]["was_forced"] = not nodes[0]["was_forced"]
            self.cache[key] = compare(expected, actual)
        return self.cache[key]


class Divergence(Exception):
    pass


def exercise(campaign, family, salt, count, vary_budget=False, budget=None, *, make_case=None):
    if make_case is None:
        def make_case(tc):
            return draw(tc, family, salt, vary_budget, budget)
    cases = []
    groups = {}
    settings = dict(seed=salt, test_cases=count, database=None, print_blob=False,
                    suppress_health_check=[h.HealthCheck.too_slow])

    def collect(tc):
        case = make_case(tc)
        cases.append(case)
        mismatch = campaign.check(case)
        if mismatch:
            groups.setdefault(mismatch["category"], []).append(case)

    h.run(collect, **settings, phases=[h.Phase.generate])
    findings = []
    for category, failures in groups.items():
        # Recreate the outer stream. Only this kind of divergence is a
        # failure, so shrinking cannot trade it for a different failure.
        attempts = 0

        def prop(tc):
            nonlocal attempts
            attempts += 1
            case = make_case(tc)
            mismatch = campaign.check(case)
            if mismatch and mismatch["category"] == category:
                raise Divergence(case)

        try:
            h.run(prop, **settings, phases=ref.PHASES)
        except Divergence as exc:
            small = exc.args[0]
            findings.append(dict(first=failures[0], reduced=small, attempts=attempts,
                                 difference=campaign.check(small), occurrences=len(failures)))
        else:
            raise RuntimeError(f"could not reproduce {category}")
    return dict(family=family, cases=len(cases), failures=sum(map(len, groups.values())),
                findings=findings, inputs=cases)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seed", type=int, default=secrets.randbits(64))
    parser.add_argument("--cases", type=int, default=40)
    parser.add_argument("--family", choices=FAMILIES + EXPERIMENTAL + tuple(WRAPPERS), action="append")
    parser.add_argument("--extended", action="store_true", help="only new generator families")
    parser.add_argument("--out", type=Path, default=Path("campaign.json"))
    budgets = parser.add_mutually_exclusive_group()
    budgets.add_argument("--budget", type=int, help="fix the inner case budget, including during reduction")
    budgets.add_argument("--vary-budget", action="store_true",
                        help="generate an inner case count per program")
    parser.add_argument("--worker", nargs=argparse.REMAINDER, default=DEFAULT_WORKER,
                        help="worker command and arguments, must come last")
    parser.add_argument("--control", action="store_true")
    replay = parser.add_mutually_exclusive_group()
    replay.add_argument("--replay", type=Path, help="rerun minimized witnesses")
    replay.add_argument("--replay-all", type=Path, help="rerun every generated input")
    parser.add_argument("--export", type=Path, help="save a v2 reference corpus during replay")
    args = parser.parse_args()
    if (h.__version__, h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("wrong oracle versions")
    if not (0 <= args.seed < 2**64) or args.cases < 1:
        parser.error("expected u64 seed and positive case count")
    if args.budget is not None and (args.budget < 1 or args.replay or args.replay_all):
        parser.error("--budget requires a positive budget on a new campaign")
    if args.export and not (args.replay or args.replay_all):
        parser.error("--export requires replay")
    if not (args.replay or args.replay_all):
        print("Campaign seed", args.seed, flush=True)
    report = dict(seed=args.seed, cases=args.cases, control=args.control, batches=[],
                  hegeltest=h.__version__, libhegel=h._native.version())
    with subprocess.Popen(args.worker, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        campaign = Campaign(worker, args.control)
        if args.replay or args.replay_all:
            prior = json.loads((args.replay or args.replay_all).read_text())
            batches = prior["batches"]
            if args.replay_all:
                inputs = [x for b in batches for x in b["inputs"]]
            else:
                inputs = [f["reduced"] for b in batches for f in b["findings"]]
            if not inputs:
                parser.error("report contains no selected inputs")
            mismatches = 0
            for case in inputs:
                diff = campaign.check(case)
                if diff:
                    print(case, diff)
                    mismatches += 1
            print(len(inputs), "replays,", mismatches, "differences")
            if args.export:
                corpus = ref.corpus(seeds=())
                corpus["runs"] = []
                if all(x["program"]["kind"] == "streams" and not x["program"].get("shrink") for x in inputs):
                    corpus["settings"]["phases"] = ["generate"]
                for x in inputs:
                    budget = x.get("budget", ref.OPTIONS["test_cases"])
                    run = oracle.record(x["program"], x["seed"], budget)
                    if (x["program"]["kind"] == "streams" and not x["program"].get("shrink")
                            and "shrink" in corpus["settings"]["phases"]):
                        run["phases"] = ["generate"]
                    if "budget" in x:
                        run["budget"] = budget
                    if ("budget" in x or "multiple_of" in x["program"] or "fail_through" in x["program"]
                            or x["program"]["kind"] in oracle.VALUE_KINDS):
                        corpus["schema"] = "oracle-values-1"
                    corpus["runs"].append(run)
                args.export.write_text(json.dumps(ref.encode(corpus), sort_keys=True, indent=2) + "\n")
            return int(bool(mismatches))
        for family in args.family or (EXTENDED if args.extended else FAMILIES):
            salt = (args.seed + SALT_ORDER.index(WRAPPERS.get(family, family)) * 0x9e3779b97f4a7c15) % 2**64
            batch = exercise(campaign, family, salt, args.cases, args.vary_budget, args.budget)
            report["batches"].append(batch)
            args.out.write_text(json.dumps(report, indent=2) + "\n")
            print(family, batch["failures"], "/", batch["cases"], "mismatches", flush=True)
        return int(any(b["failures"] for b in report["batches"]))


if __name__ == "__main__":
    raise SystemExit(main())
