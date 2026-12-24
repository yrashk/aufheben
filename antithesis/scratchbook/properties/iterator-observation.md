# iterator-observation — A consumed iterator still reports its original elements

Safety and reachability · high confidence · Python original at d347243f.

Use hegeltest 0.6.1, libhegel 0.53.8, seed 0, five cases, database disabled,
generate and shrink phases, `observe` and `print_blob=True`. Log the iterator
representation before and after mutation, the remainder and the suffix.

```python
def prop(tc):
    nested = g.lists(g.integers(0, 5), min_size=1, max_size=1)
    it = tc.draw(g.iterables(nested, min_size=2, max_size=2), name="stream")
    next(iter(it)).append(99)
    rest = list(it)
    suffix = tc.draw(g.integers(0, 7), name="suffix")
    if len(rest) == 1 and suffix >= 1:
        raise ValueError(suffix)
```

The first case passed with suffix 0. The next failed on [[4], [1]] with
suffix 1. After 31 callbacks the final case had remainder [[0]], suffix 1
and live representation `iter([[0, 99], [0]])`. Both the final observation
argument and exception note showed `stream_1` as `iter([[0], [0]])`.
Omitting the append preserved all three reported cases and the blob but
changed the live representation. Verify both views to detect this mutation.

Replay `AXicY2YAAi5GBnSKEQACDwAm`. The original raises ValueError(1) once.
Changing only the outer generator to `lists` leaves suffix 1 and returns
[[0, 99], [0]] as the remainder on each of four callbacks, followed by
DidNotReproduce. Raising the threshold to 2 with `iterables` also misses
after four callbacks, each with remainder [[0]].

The [iterator](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/collections.py#L359-L393)
keeps references to mutable elements. The [observer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/_observability.py#L134-L135)
records the argument at draw time. The retained tests in
`implementations/python/tests/test_generators_collections.py:87–97`
and `test_printing.py:76` cover exhaustion and printing separately.
Native parity remains open.
