"""Scalar intervals for text and character choices."""
from bisect import bisect_right


class ScalarOrder:
    def __init__(self, ranges):
        self.ranges = ranges
        self.ends = []
        self.size = self.start = self.stop = 0
        for lo, hi in ranges:
            self.size += hi-lo+1
            self.ends.append(self.size)
            self.start += max(0, min(hi+1, 48)-lo)
            self.stop += max(0, min(hi+1, 90)-lo)
        self.stop = min(self.size, self.stop+1)

    def __len__(self):
        return self.size

    def __getitem__(self, i):
        if not 0 <= i < self.size:
            raise IndexError(i)
        if i < self.stop-self.start:
            i += self.start
        elif i < self.stop:
            i = self.stop-1-i
        index = bisect_right(self.ends, i)
        return chr(self.ranges[index][1]+1+i-self.ends[index])

    def __contains__(self, char):
        return any(lo <= ord(char) <= hi for lo, hi in self.ranges)


def intervals(codec=None, lo=0, hi=None, include="", exclude=""):
    limit = {None: 0x10ffff, "utf-8": 0x10ffff, "ascii": 127,
             "latin-1": 255, "iso-8859-1": 255}[codec]
    hi = min(hi if hi is not None else limit, limit)
    add = set(map(ord, include or ""))
    remove = set(map(ord, exclude or ""))
    if add & remove:
        raise ValueError("character included and excluded")
    if any(c > limit or 0xd800 <= c < 0xe000 for c in add):
        raise ValueError("included character is not encodable")
    # Split at exclusions and surrogate boundaries without enumerating Unicode.
    spans = [(c,c) for c in add]
    for a, b in [(lo, min(hi, 0xd7ff)), (max(lo, 0xe000), hi)]:
        for c in sorted(remove):
            if a <= c <= b:
                if a < c:
                    spans.append((a,c-1))
                a = c+1
        if a <= b:
            spans.append((a,b))
    result = []
    for a, b in sorted(spans):
        if result and a <= result[-1][1]+1:
            result[-1][1] = max(result[-1][1], b)
        else:
            result.append([a,b])
    return result
