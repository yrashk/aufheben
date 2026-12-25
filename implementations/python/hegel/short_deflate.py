"""Single-block DEFLATE for short V1 tapes, following miniz_oxide 0.8.9.

The block threshold, lazy parsing, tie order and length runs affect the
observable failure string. See LICENSE.miniz and RFC 1951 sections 3.2-3.3.
"""
from bisect import bisect_right
from collections import Counter
from heapq import heapify, heappop, heappush
from itertools import groupby
import zlib

LENGTH = (3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258)
DISTANCE = (1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145)
ORDER = (16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15)


def lengths(symbols, minimum, limit=15):
    # Order equal weights by symbol, with leaves before internal nodes.
    frequency = Counter(symbols)
    heap = [(n, i, [i]) for i, n in frequency.items()]
    widths = [0] * max(minimum, max((i+1 for _, i, _ in heap), default=0))
    if len(heap) == 1:
        widths[heap[0][1]] = 1
    heapify(heap)
    serial = len(widths)
    while len(heap) > 1:
        a, _, left = heappop(heap)
        b, _, right = heappop(heap)
        for i in left + right:
            widths[i] += 1
        heappush(heap, (a+b, serial, left+right))
        serial += 1
    if max(widths) > limit:
        # miniz_oxide enforce_max_code_size. Count occupied slots at the
        # deepest allowed level. Each split replaces one shorter code by
        # two children, allowing us to remove one excess deepest slot.
        counts = Counter(min(w, limit) for w in widths if w)
        occupied = sum(n << (limit - w) for w, n in counts.items())
        for _ in range(occupied - (1 << limit)):
            counts[limit] -= 1
            w = max(k for k, n in counts.items() if k < limit and n)
            counts[w] -= 1
            counts[w+1] += 2
        ranked = sorted(frequency, key=lambda i: (frequency[i], i))
        for w in range(1, limit+1):
            for _ in range(counts[w]):
                widths[ranked.pop()] = w
    return widths


def codes(widths):
    code = prev = 0
    result = {}
    for width, i in sorted((w, i) for i, w in enumerate(widths) if w):
        code <<= width-prev
        result[i] = int(f"{code:0{width}b}"[::-1], 2), width
        code += 1
        prev = width
    return result


def runs(widths):
    for w, items in groupby(widths):
        n = sum(1 for _ in items)
        if w:
            yield w, 0, 0
            n -= 1
        while n >= 3:
            k = min(n, 6 if w else 138)
            yield (16, k-3, 2) if w else (17, k-3, 3) if k <= 10 else (18, k-11, 7)
            n -= k
        for _ in range(n):
            yield w, 0, 0


def tokens(data):
    # miniz_oxide level six visits the chain in groups of three. A
    # matching two-byte suffix consumes the rest of that probe group.
    prior = [0] * len(data)
    heads = {}
    for i in range(1, len(data)-2):
        key = (data[i]<<10 ^ data[i+1]<<5 ^ data[i+2]) & 32767
        prior[i] = heads.get(key, 0)
        heads[key] = i

    def match(i, length=2):
        limit = min(258, len(data)-i)
        distance = 0
        j = i
        if limit > length:
            for _ in range(43 if length < 32 else 11):
                for _ in range(3):
                    j = prior[j]
                    if not j:
                        return length, distance
                    if data[i+length-1:i+length+1] == data[j+length-1:j+length+1]:
                        break
                else:
                    continue
                n = 0
                while n < limit and data[i+n] == data[j+n]:
                    n += 1
                if n > length:
                    length, distance = n, i-j
                    if n == limit:
                        break
        return length, distance

    i = 0
    while i < len(data):
        n, d = match(i)
        while d and n < 128:
            longer, offset = match(i+1, n)
            if not offset:
                break
            yield data[i], 0, 0
            i += 1
            n, d = longer, offset
        if not d:
            yield data[i], 0, 0
            i += 1
        else:
            yield 256+bisect_right(LENGTH, n), n, d
            i += n
    yield 256, 0, 0


def compress(data):
    if len(data) > 32768:
        return zlib.compress(data)
    bits = size = 0

    def emit(value, width):
        nonlocal bits, size
        bits |= value << size
        size += width

    items = list(tokens(data))
    if len(data) < 48:
        emit(3, 3)
        lit = [8]*144 + [9]*112 + [7]*24 + [8]*8
        dist = [5]*32
    else:
        lit = lengths((v for v, _, _ in items), 257)
        dist = lengths((bisect_right(DISTANCE, d)-1 for _, _, d in items if d), 1)
        packed = list(runs(lit+dist))
        widths = lengths((v for v, _, _ in packed), 19, limit=7)
        table = codes(widths)
        count = max(4, max(i+1 for i, v in enumerate(ORDER) if widths[v]))
        emit(5, 3)
        emit(len(lit)-257, 5)
        emit(len(dist)-1, 5)
        emit(count-4, 4)
        for v in ORDER[:count]:
            emit(widths[v], 3)
        for v, value, width in packed:
            emit(*table[v])
            emit(value, width)
    literals, distances = codes(lit), codes(dist)
    for v, n, d in items:
        emit(*literals[v])
        if d:
            j = v-257
            emit(n-LENGTH[j], 0 if j == 28 else max(0, j//4-1))
            j = bisect_right(DISTANCE, d)-1
            emit(*distances[j])
            emit(d-DISTANCE[j], max(0, j//2-1))
    return b"\x78\x9c" + bits.to_bytes((size+7)//8, "little") + zlib.adler32(data).to_bytes(4, "big")
