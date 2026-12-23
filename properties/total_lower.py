"""Lower a positive first reading after shortening the packet."""
from total_unit import cycle, main, programs as unit_programs


def programs(seed):
    # Equal count and reading, an existing singleton, both choices of
    # suffix bounds, and a first failure after several generated packets.
    yield from [(275, 10, 1, False), (12, 2, 1, False), (1, 2, 1, True),
                (8, 5, 1, True), (6, 10, 1, True), (1, 5, 16, False)]
    for start, hi, budget, sized in unit_programs(seed)[6:]:
        yield start, max(2, hi), budget, sized


def examples(seed):
    return [case for row in programs(seed) for case in cycle(*row, lower=True)]


if __name__ == '__main__':
    main(examples, 8423331)
