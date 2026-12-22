import unittest

from run import decode, difference, expected, final_replay, fits_i64_stream, fits_stream


class Comparator(unittest.TestCase):
    def test_generated_list_accumulator(self):
        from sample import sample_skip
        for name, bits in (("rust", 63), ("semantical", 63), ("nassersala", 63), ("ocaml", 62)):
            bound = 1 << (bits - 1)
            p = dict(kind="list", lo=-bound, hi=bound-1, maximum=2)
            self.assertIsNone(sample_skip(name, p))
            for bad in (dict(p, lo=-bound-1), dict(p, hi=bound)):
                self.assertEqual(sample_skip(name, bad), "outside_adapter_sum")
                self.assertIsNone(sample_skip("python", bad))

    def test_clone_adapter_width(self):
        top = 2**63 - 1
        p = dict(lo=-2**63, hi=top, steps=[["clone", 0], ["int", 1]])
        self.assertTrue(fits_i64_stream(p))
        pair = p["steps"] + [["int", 1]]
        for n in (2**62 - 1, 2**62):
            self.assertEqual(fits_i64_stream(dict(p, steps=pair, lo=n, hi=n)), n < 2**62)
        self.assertFalse(fits_i64_stream(dict(p, fail_through=top+1)))
        self.assertFalse(fits_i64_stream(dict(p, lo=-2**63-1)))
        for step in (["boolean", 0], ["int", 1, -1, 0]):
            self.assertFalse(fits_i64_stream(dict(p, steps=p["steps"] + [step])))
        self.assertTrue(fits_i64_stream(dict(p, steps=p["steps"] + [["int", 1, 0, 0]])))

    def test_generator_width_is_per_draw(self):
        p = dict(steps=[["clone", 0], ["int", 1], ["int", 1, 0, 2**128-1]],
                 lo=-2**127, hi=2**127-1, fail_at=-2**130, fail_through=2**130)
        self.assertTrue(fits_stream(p))
        self.assertFalse(fits_stream(dict(p, lo=-2**127-1)))
        self.assertFalse(fits_stream(dict(p, hi=2**127)))
        self.assertTrue(fits_stream(dict(p, lo=0, hi=2**128-1)))
        self.assertFalse(fits_stream(dict(p, lo=0, hi=2**128)))
        self.assertFalse(fits_stream(dict(p, steps=[["int", 0, -1, 2**127]])))

    def test_integer_wire(self):
        self.assertEqual(decode(["integer", str(2**64 - 1)]), 2**64 - 1)
        for bad in ("13", "+9223372036854775808"):
            with self.assertRaises(ValueError):
                decode(["integer", bad])
        self.assertIsNotNone(difference(True, 1))
        self.assertIsNotNone(difference(1, 1.0))

    def test_final_callback(self):
        event = dict(draws=[1], verdict="fail")
        target = dict(trace=[event], status="fail")
        actual = dict(target, trace=[event, event])
        self.assertTrue(final_replay("go", "run", target, actual))
        self.assertFalse(final_replay("typescript", "run", target, actual))
        self.assertFalse(final_replay("go", "replay", target, actual))
        self.assertTrue(final_replay("elixir", "replay", target, actual))
        self.assertFalse(final_replay("elixir", "run", target, actual))
        for changed in (dict(event, draws=[True]), dict(event, verdict="pass")):
            for trace in ([event, changed], [changed, event], [event, event, event]):
                self.assertFalse(final_replay("go", "run", target, dict(actual, trace=trace)))
        self.assertFalse(final_replay("go", "run", target, dict(actual, status="pass")))

    def test_replay_is_a_single_failure(self):
        run = dict(result=dict(draws=[7], status="fail", blob="example"))
        self.assertEqual(expected(run, False, True),
                         dict(status="fail", trace=[dict(draws=[7], verdict="fail")]))
        self.assertIsNone(expected(run, True, True)["trace"][0]["choice_nodes"])


if __name__ == "__main__":
    unittest.main()
