"""Self-hosted checks using only the local frontend and the standard library."""
import unittest
import hegel
from hegel import generators as g
from hegel.wire import blob


class NativeProperties(unittest.TestCase):
    def test_observation_append_recovery(self):
        import json
        from pathlib import Path
        from tempfile import TemporaryDirectory

        visits, delivered, days = [], [], []
        repair = False

        def prop(tc):
            x = tc.draw(g.integers(0, 9))
            visits.append(x)
            tc.event("saved")
            if not repair:
                raise ValueError(x)

        with TemporaryDirectory() as work:
            folder = Path(work) / "observed"
            folder.write_text("occupied")

            def observe(obs):
                delivered.append(obs.type)
                days.append(int(obs.run_start // 86400))
                if isinstance(obs, hegel.TestCaseObservation) and obs.metadata.phase is None:
                    # Repairing the directory must not restart a disabled writer.
                    folder.unlink()
                    folder.mkdir()

            settings = hegel.Settings.from_profile("base", observability=folder, database=None,
                                                   phases=[hegel.Phase.generate], seed=0, test_cases=1)
            with hegel.observe(observe), self.assertRaises(ValueError) as failed:
                hegel.run(prop, settings)
            self.assertEqual(delivered, ["test_case", "test_case", "info"])
            self.assertEqual(list(folder.iterdir()), [])
            tape = failed.exception.__notes__[-1].split('"')[1]
            self.assertEqual(tape, "AAEAAAAACgEAAAAH")

            old = folder / "2000-01-01_testcases.jsonl"
            unrelated = folder / "2000-01-01_more_info.jsonl"
            old.touch()
            unrelated.touch()
            with self.assertRaises(ValueError):
                hegel.run(prop, settings)
            # A failed scan still counts for this directory and UTC day.
            import time
            if int(time.time() // 86400) == days[0]:
                self.assertTrue(old.exists())
            self.assertTrue(unrelated.exists())
            repair = True
            with self.assertRaises(hegel.DidNotReproduce):
                hegel.run(prop, settings, reproduce_blob=tape)
            self.assertEqual(visits, [7] * 16)

            def records(kind):
                return [json.loads(line) for path in folder.glob("*_"+kind+".jsonl")
                        for line in path.read_text(encoding="utf-8").splitlines()]

            cases = records("testcases")
            self.assertEqual([row["metadata"]["phase"] for row in cases], ["generate", None])
            self.assertEqual([row["features"] for row in cases], [{"saved": ""}] * 2)
            self.assertEqual([row["title"] for row in records("info")], ["Hegel Statistics"] * 2)

            # Changing the directory invalidates the last-scan cache.
            for target in (Path(work) / "other", folder):
                with self.assertRaises(hegel.DidNotReproduce):
                    hegel.run(prop, settings.replace(observability=target), reproduce_blob=tape)
            self.assertFalse(old.exists())
            self.assertTrue(unrelated.exists())

    def test_observer_failure_preserves_recording(self):
        from unittest.mock import patch
        from hegel.observability import add_observability_callback as add
        from hegel.observability import remove_observability_callback as remove

        visits, messages, errors = [], [], []
        repair = False

        def prop(tc):
            x = tc.draw(g.integers(0, 9))
            visits.append(x)
            tc.event_value('ordinal', len(visits))
            if not repair:
                raise ValueError(x)

        def first(obs):
            messages.append(obs.features['ordinal'])
            remove(first)
            add(second)
            raise RuntimeError('observer')

        def second(obs):
            messages.append(obs.content.splitlines()[0])

        with patch('sys.unraisablehook', errors.append):
            add(first)
            try:
                with self.assertRaises(ValueError) as failed:
                    hegel.run(prop, seed=0, database=None, test_cases=1,
                              phases=[hegel.Phase.generate], observability_phases=[])
                saved = failed.exception.__notes__[-1].split('"')[1]
                repair = True
                with self.assertRaises(hegel.DidNotReproduce):
                    hegel.run(prop, database=None, reproduce_blob=saved)
            finally:
                remove(first)
                remove(second)
        self.assertEqual(visits, [7] * 10)
        self.assertEqual(saved, 'AAEAAAAACgEAAAAH')
        self.assertEqual([(e.exc_type, str(e.exc_value)) for e in errors], [(RuntimeError, 'observer')])
        self.assertEqual(messages[:2], [6, 'Statistics (over 1 test cases):'])
        self.assertTrue(messages[2].startswith('Statistics (over 0 test cases):'))

    def test_final_observation_delivery(self):
        visits, events = [], []
        change = False

        def prop(tc):
            visits.append(tc.draw(g.integers(0, 9)))
            tc.event('visit-' + str(len(visits)))
            if change and len(visits) >= 6:
                tc.reject()
            raise ValueError(visits[-1])

        def collect(obs):
            if isinstance(obs, hegel.TestCaseObservation):
                events.append((len(visits), obs.metadata.phase, obs.features))

        options = dict(database=None, seed=0, test_cases=1,
                       phases=[hegel.Phase.generate], nondeterminism_strictness='error')
        with hegel.observe(collect):
            with self.assertRaises(ValueError) as failed:
                hegel.run(prop, observability_phases=[], **options)
            self.assertEqual(visits, [7] * 6)
            self.assertEqual(events, [(6, None, {'visit-6': ''})])
            saved = failed.exception.__notes__[-1].split('"')[1]
            self.assertEqual(saved, 'AAEAAAAACgEAAAAH')
            visits.clear()
            events.clear()
            change = True
            with self.assertRaises(hegel.Flaky):
                hegel.run(prop, observability_phases=[hegel.Phase.generate], **options)
            self.assertEqual(visits, [7] * 6)
            with self.assertRaises(hegel.DidNotReproduce):
                hegel.run(prop, database=None, reproduce_blob=saved)
            self.assertEqual(visits, [7] * 10)
            self.assertEqual(events, [(1, 'generate', {'visit-1': ''})])

    def test_pool_exception_replay(self):
        rows = []
        accept = repair = False

        def prop(tc):
            pool = hegel.Pool(tc)
            a, b, c = [], [], []
            pool.add(a)
            pool.add(b)
            seen = []

            def inspect(item):
                seen.append(item)
                if len(seen) == 1:
                    pool.add(c)
                    self.assertIs(tc.draw(pool.values_reusable()), c)
                    return False
                if accept:
                    return True
                raise LookupError

            try:
                self.assertIs(tc.draw(pool.values_consumed().filter(inspect)), c)
            except LookupError:
                self.assertFalse(accept)
            self.assertIs(seen[0], b)
            self.assertIs(seen[1], c)
            for item in ([a, b] if accept else [a, b, c]):
                self.assertIs(tc.draw(pool.values_consumed()), item)
            self.assertEqual(len(pool), 0)
            rows.append(tc.draw(g.integers(0, 10)))
            if not repair:
                raise ValueError(rows[-1])

        with self.assertRaises(ValueError) as failed:
            hegel.run(prop, database=None, seed=0, test_cases=1, phases=[hegel.Phase.generate])
        saved = failed.exception.__notes__[-1].split('"')[1]
        self.assertEqual(saved, 'AXicbcoxCgAACMPA1EXo/x+skyA0yy0xm8WhRyVISw8UqgCL')
        self.assertEqual(rows, [7] * 6)
        accept = True
        with self.assertRaises(ValueError):
            hegel.run(prop, database=None, reproduce_blob=saved)
        self.assertEqual(rows[6:], [2])
        accept, repair = False, True
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, database=None, reproduce_blob=saved)
        self.assertEqual(rows[7:], [7] * 4)

    def test_boolean_target_plateau(self):
        events = []

        def prop(tc):
            x = tc.draw(g.booleans())
            tc.target(int(x))
            with self.assertRaises(hegel.InvalidArgument) as invalid:
                tc.event_value("caught", float("-inf"))
            self.assertEqual(str(invalid.exception),
                             'tc.event_value("caught", -inf) requires a finite value; got non-finite value')

        def collect(obs):
            if isinstance(obs, hegel.TestCaseObservation):
                events.append((obs.metadata.phase, obs.features))

        with hegel.observe(collect):
            hegel.run(prop, database=None, seed=0, test_cases=18,
                      phases=[hegel.Phase.generate, hegel.Phase.target])
        self.assertEqual([phase for phase,_ in events],
                         ["generate"]*10 + ["target"]*3 + ["generate"]*5)
        self.assertEqual([data for _,data in events[10:13]],
                         [{"target": 1.}, {"target": 1.}, {"target": 0.}])

    def test_masked_target_search(self):
        seen, observations = [], []

        def prop(tc):
            x = tc.draw(g.integers(0, 1_000_000))
            seen.append(x)
            tc.event_value("target:size", -x)
            tc.target(x if x else 1e10, "size")
            tc.assume(x != 0)

        def collect(obs):
            if isinstance(obs, hegel.TestCaseObservation):
                observations.append((obs.metadata.phase, obs.status, obs.features))

        with hegel.observe(collect):
            hegel.run(prop, database=None, seed=0, test_cases=13,
                      phases=[hegel.Phase.generate, hegel.Phase.target])
        self.assertEqual(observations[0], ("generate", "gave_up", {"target:size": 0.}))
        self.assertEqual(len(seen), 14)
        best = max(seen[:11])
        self.assertEqual(seen[11:], [best, best+1, best+3])
        self.assertEqual(observations[11:], [
            ("target", "passed", {"target:size": -x}) for x in seen[11:]])

    def test_target_suffix_restart(self):
        rows = []
        repair = False

        def prop(tc):
            x = tc.draw(g.integers(0, 1_000_000))
            y = tc.draw(g.integers(0, 9)) if x > 220065 else None
            rows.append((x, y))
            tc.target(x)
            tc.assume(x != 220068)
            if (x, y) == (220066, 6) and not repair:
                raise ValueError(x, y)

        with self.assertRaises(ValueError) as failed:
            hegel.run(prop, database=None, seed=0, test_cases=14,
                      phases=[hegel.Phase.generate, hegel.Phase.target])
        self.assertEqual(rows[10:15], [(220065, None), (220066, 5), (220068, 5),
                                       (220066, 5), (220066, 6)])
        self.assertEqual(rows[15:], [(220066, 6)] * 5)
        saved = failed.exception.__notes__[-1].split('"')[1]
        repair = True
        rows.clear()
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, database=None, reproduce_blob=saved)
        self.assertEqual(rows, [(220066, 6)] * 4)

    def test_nan_suffix_recording(self):
        import math
        import struct
        skip, probability = True, 0.5
        calls = []

        def prop(tc):
            x = tc.draw(g.floats(width=32))
            pattern = struct.pack(">d", x).hex()
            calls.append(pattern)
            flag = None
            if not skip or pattern != "7ff8000000000000":
                flag = tc.draw(g.weighted_booleans(probability))
            if math.isnan(x):
                raise ValueError(pattern, flag)

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, database=None, seed=84, test_cases=1)
        short = "AAEAAAACAAAAAAAA+H8="
        self.assertIn(short, failure.exception.__notes__[-1])
        self.assertEqual(failure.exception.args, ("7ff8000000000000", None))
        skip, probability = False, math.nextafter(1., 0.)
        calls.clear()
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, database=None, reproduce_blob=short)
        self.assertEqual(calls, ["7ff8000000000000"] * 4)
        probability = 1.
        with self.assertRaises(ValueError) as forced:
            hegel.run(prop, database=None, reproduce_blob=short)
        self.assertEqual(forced.exception.args, ("7ff8000000000000", True))

    def test_nan_payload_recording(self):
        import math
        import struct
        calls = []
        width, exact = 32, False

        def prop(tc):
            x = tc.draw(g.floats(width=width))
            pattern = struct.pack(">d", x).hex()
            calls.append(pattern)
            if math.isnan(x) and (not exact or pattern == "fff7e8e054619116"):
                raise ValueError(pattern)

        with self.assertRaises(ValueError) as loose:
            hegel.run(prop, database=None, seed=324, test_cases=1)
        canonical = "AAEAAAACAAAAAAAA+H8="
        self.assertIn(canonical, loose.exception.__notes__[-1])
        self.assertEqual(loose.exception.args, ("7ff8000000000000",))
        width, exact = 64, True
        calls.clear()
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, database=None, reproduce_blob=canonical)
        self.assertEqual(calls, ["7ff8000000000000"] * 4)
        with self.assertRaises(ValueError) as strict:
            hegel.run(prop, database=None, seed=324, test_cases=1)
        original = "AAEAAAACFpFhVODo9/8="
        self.assertIn(original, strict.exception.__notes__[-1])
        width, exact = 32, False
        with self.assertRaises(ValueError) as repeated:
            hegel.run(prop, database=None, reproduce_blob=original)
        self.assertEqual(repeated.exception.args, ("fff7e8e054619116",))

    def test_negative_infinity_recording(self):
        import math
        floor = float.fromhex("0x1.fffffep127")
        transform = abs

        def prop(tc):
            x = tc.draw(g.floats(width=32))
            if transform(x) >= floor:
                raise ValueError(x)

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, database=None, seed=203, test_cases=1)
        recording = "AAEAAAAC/P//+///D0g="
        self.assertIn(recording, failure.exception.__notes__[-1])
        self.assertEqual(failure.exception.args, (floor,))
        transform = lambda x: -x
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, database=None, reproduce_blob=recording)
        with self.assertRaises(ValueError) as negative:
            hegel.run(prop, database=None, seed=203, test_cases=1)
        self.assertEqual(negative.exception.args, (-math.inf,))
        self.assertIn(blob([-math.inf]), negative.exception.__notes__[-1])
        transform = abs
        with self.assertRaises(ValueError) as folded:
            hegel.run(prop, database=None, reproduce_blob=blob([-math.inf]))
        self.assertEqual(folded.exception.args, (-math.inf,))

    def test_infinity_recording(self):
        import math
        width = 32
        floor = float.fromhex("0x1.fffffep127")
        calls = []

        def prop(tc):
            x = tc.draw(g.floats(width=width))
            calls.append(x)
            if x >= floor:
                raise ValueError(x)

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, database=None, seed=25, test_cases=1)
        recording = "AAEAAAAC/P//+///D0g="
        self.assertIn(recording, failure.exception.__notes__[-1])
        self.assertEqual(calls[:6], [math.inf]*6)
        self.assertEqual(calls[-1], floor)
        floor = math.nextafter(floor, math.inf)
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, database=None, reproduce_blob=recording)
        width = 64
        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, database=None, reproduce_blob=recording)
        self.assertGreater(failure.exception.args[0], floor)

    def test_float_midpoint_recording(self):
        calls = []

        def prop(tc):
            x = tc.draw(g.floats(16777218., 16777220., width=width))
            calls.append(x)
            if x >= floor:
                raise ValueError(x)

        width, floor = 32, 16777220.
        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, database=None, seed=0, test_cases=3)
        recording = blob([16777219.])
        self.assertIn(recording, failure.exception.__notes__[-1])
        self.assertEqual(calls[-1], floor)
        width = 64
        for floor, error, count in [(16777220., hegel.DidNotReproduce, 4), (16777219., ValueError, 1)]:
            calls.clear()
            with self.assertRaises(error):
                hegel.run(prop, database=None, reproduce_blob=recording)
            self.assertEqual(calls, [16777219.]*count)

    def test_open_float_replay_and_predicate(self):
        recording = "AAIAAAACAAAAAAAA8EcBAQ=="
        gen = g.tuples(g.floats(width=32, min_value_exclusive=0., allow_subnormal=False),
                       g.booleans())
        for below, error, count in [(False, KeyError, 1), (True, hegel.DidNotReproduce, 4)]:
            calls = []

            def prop(tc):
                value, bit = tc.draw(gen)
                calls.append((value, bit))
                if (value < 2.0**-126) == below:
                    raise KeyError(value)

            with self.assertRaises(error):
                hegel.run(prop, database=None, reproduce_blob=recording)
            self.assertEqual(calls, [(2.0**-126, True)]*count)

    def test_replay_forced_flag_occupies_one_slot(self):
        calls = []

        def prop(tc):
            flag = tc.draw(g.weighted_booleans(1.0))
            value = tc.draw(g.integers(1, 9))
            calls.append((flag, value))
            raise KeyError(value)

        with self.assertRaises(KeyError):
            hegel.run(prop, database=None, reproduce_blob=blob([5, 6]))
        self.assertEqual(calls, [(True, 6)])
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, database=None, reproduce_blob=blob([5]))
        self.assertEqual(calls, [(True, 6)])

        def extended(tc):
            value = tc.draw(g.integers(1, 9))
            if tc.draw(g.weighted_booleans(0.0)) is False:
                raise KeyError(value)

        with self.assertRaises(KeyError):
            hegel.run(extended, database=None, reproduce_blob=blob([5]))

    def test_replay_reports_first_divergence_only_after_exhaustion(self):
        from hegel.runner import with_output_override
        saved = blob([4, (), (3,)])
        for quiet, recover in [(False, False), (True, False), (False, True)]:
            calls, lines = [], []

            def check(tc):
                calls.append(tc.draw(g.integers(0, 4)))
                tc.clone()
                child = tc.clone()
                value = child.draw(g.integers(0, 4))
                if len(calls) == 1:
                    child.draw(g.booleans())
                elif recover:
                    raise KeyError(value)
                else:
                    tc.draw(g.integers(0, 4))

            with with_output_override(lines.append):
                with self.assertRaises(KeyError if recover else hegel.DidNotReproduce):
                    hegel.run(check, database=None, reproduce_blob=saved, test_cases=1,
                              verbosity=hegel.Verbosity.quiet if quiet else hegel.Verbosity.normal)
            self.assertEqual(calls, [4] * (2 if recover else 4))
            if quiet or recover:
                self.assertEqual(lines, [])
            else:
                self.assertEqual(len(lines), 1)
                self.assertIn("position 1 of stream [1]", lines[0])

    def test_clone_mismatch_leaves_user_exception_visible(self):
        def check(tc):
            tc.clone()
            raise KeyError("after clone")

        with self.assertRaisesRegex(KeyError, "after clone"):
            hegel.run(check, database=None, reproduce_blob=blob([0]))

    def test_only_new_failures_call_the_reproducer(self):
        hints = []

        def hint(encoded):
            hints.append(encoded)
            return "new recording"

        def prop(tc):
            reading = tc.draw(g.integers(0, 0))
            raise KeyError(reading)

        for saved in (None, blob([0])):
            hints.clear()
            with self.assertRaises(KeyError) as failure:
                hegel.run(prop, database=None, seed=0, test_cases=1, print_blob=True,
                          reproduce_blob=saved, reproducer=hint)
            self.assertEqual(hints, [] if saved else [blob([0])])
            self.assertEqual(failure.exception.__notes__,
                             ["reading = 0"] + ([] if saved else ["new recording"]))

    def test_replay_stops_on_first_reproduced_failure(self):
        for fail_on in (1, 3, 4, 5):
            seen = []

            def check(tc):
                a = g.integers(-9, 9).map(lambda x: 2 - 2*x)
                seen.append(tc.draw(g.tuples(a, a)))
                if len(seen) == fail_on:
                    raise ValueError(seen[-1])

            with self.assertRaises(ValueError if fail_on <= 4 else hegel.DidNotReproduce):
                hegel.run(check, test_cases=1, database=None, reproduce_blob=blob([2, 1]))
            self.assertEqual(seen, [(-2, 0)] * min(4, fail_on))


    def test_keep_first_failing_total(self):
        seen = []

        def alarm(tc):
            n = tc.draw(g.integers(0, 10))
            readings = [tc.draw(g.integers(0, 10)) for _ in range(n)]
            seen.append(readings)
            if sum(readings) >= 13:
                raise ValueError(readings)

        with self.assertRaises(ValueError) as failure:
            hegel.run(alarm, seed=275, test_cases=1, database=None, phases=[hegel.Phase.generate])
        self.assertEqual(failure.exception.args, ([7, 3, 3],))
        self.assertEqual(seen, [[7, 3, 3]] * 6)

    def test_counted_shrink_uses_fresh_continuations(self):
        attempts = []

        def prop(tc):
            xs = []
            attempts.append(xs)
            gen = g.integers(0, 11)
            xs.append(tc.draw(gen))
            for _ in range(xs[0]):
                xs.append(tc.draw(gen))
            raise ValueError(xs)

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=3662056935109227436, test_cases=1, database=None)
        self.assertEqual(failure.exception.args, ([0],))
        self.assertEqual(len(attempts), 69)
        self.assertEqual([xs for xs in attempts if xs[0] == 1], [[1, 3], [1, 8]])

    def test_counted_changed_bounds(self):
        for sized in (True, False):
            attempts = []

            def prop(tc):
                xs = []
                attempts.append(xs)
                n = tc.draw(g.integers(0, 2))
                xs.append(n)
                for _ in range(n):
                    xs.append(tc.draw(g.integers(0, 2 // n if sized else 2)))
                if n:
                    raise ValueError(xs)

            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, seed=510982787, test_cases=32, database=None)
            self.assertEqual(failure.exception.args, ([1, 0],))
            self.assertEqual(len(attempts), 73 if sized else 13)
            self.assertEqual(sum(len(xs) <= xs[0] for xs in attempts), 60 if sized else 0)

    def test_counted_passing_continuations(self):
        attempts = []

        def prop(tc):
            gen = g.integers(0, 4)
            n = tc.draw(gen)
            xs = [tc.draw(gen) for _ in range(n)]
            attempts.append([n] + xs)
            if n >= 2:
                raise ValueError(xs)

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=0, test_cases=32, database=None)
        self.assertEqual(failure.exception.args, ([0, 0],))
        self.assertEqual(len(attempts), 29)
        self.assertEqual(attempts[8:13], [[1, 1], [1, 1], [1, 3], [1, 3], [2, 1, 0]])

    def test_counted_filtered_fallback_blob(self):
        for hi, divisor, seed, expected in ((3, 3, 0, 31), (4, 3, 0, 42), (6, 6, 16, 102), (7, 7, 16, 119), (8, 8, 16, 140),
                                             (9, 9, 16, 162), (10, 10, 16, 179), (11, 11, 16, None)):
            with self.subTest(hi=hi, divisor=divisor):
                self.check_filtered_blob(hi, divisor, seed, expected)

    def check_filtered_blob(self, hi, divisor, seed, expected):
        events = []
        attempts = []

        def prop(tc):
            attempts.append(None)
            gen = g.integers(0, hi)
            n = tc.draw(gen)
            xs = [tc.draw(gen) for _ in range(n)]
            tc.assume(n % divisor == 0)
            if n >= 2:
                raise ValueError(xs)

        with hegel.observe(events.append), self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=seed, test_cases=1, database=None,
                      observability_phases=[hegel.Phase.generate, hegel.Phase.shrink])
        self.assertEqual(failure.exception.args, ([0]*divisor,))
        if expected is not None:
            self.assertEqual(len(attempts), expected)
        final = [e for e in events if e.type == "test_case"][-1].metadata
        self.assertIsNone(final.phase)
        self.assertEqual(final.reproduction_blob, blob([divisor] + [0]*divisor))
        with self.assertRaises(ValueError) as replayed:
            hegel.run(prop, database=None, reproduce_blob=final.reproduction_blob)
        self.assertEqual(replayed.exception.args, failure.exception.args)

    def test_counted_pass_at_two(self):
        def prop(tc):
            gen = g.integers(0, 3)
            xs = [tc.draw(gen) for _ in range(tc.draw(gen))]
            if len(xs) >= 3:
                raise ValueError(xs)

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=510982787, test_cases=32, database=None)
        self.assertEqual(failure.exception.args, ([0, 0, 0],))

    def test_replay_target_scope(self):
        calls = []
        repair = False

        def prop(tc):
            child = tc.clone()
            with self.assertRaisesRegex(hegel.InvalidArgument, "finite score"):
                tc.target(float("nan"), "é")
            child.target(2, "é")
            with self.assertRaisesRegex(hegel.InvalidArgument, "finite score"):
                child.target(float("-inf"), "é")
            for handle in (tc, child):
                with self.assertRaises(hegel.InvalidArgument) as collision:
                    handle.target(-0., "é")
                self.assertIn('tc.target(-0, label="é") would overwrite', str(collision.exception))
            tc.target(3, "e\u0301")
            flag = tc.draw(g.booleans())
            calls.append(flag)
            if flag != repair:
                raise ValueError(flag)

        tape = "AAIAAAAFAAAAAAEB"
        with self.assertRaises(ValueError) as first:
            hegel.run(prop, database=None, reproduce_blob=tape)
        self.assertEqual(first.exception.args, (True,))
        self.assertEqual(calls, [True])
        repair = True
        calls.clear()
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, database=None, reproduce_blob=tape)
        self.assertEqual(calls, [True] * 4)

    def test_clone_threads_and_reproduction(self):
        from concurrent.futures import ThreadPoolExecutor
        with ThreadPoolExecutor(max_workers=2) as pool:
            seen = []

            def prop(tc):
                a, b = tc.clone(), tc.clone()
                gen = g.integers(0, 10)
                left = pool.submit(a.draw, gen)
                right = pool.submit(b.draw, gen)
                seen.append([tc.draw(gen), right.result(), left.result()])
                if seen[-1][0]:
                    raise ValueError(seen[-1])

            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, database=None, phases=(hegel.Phase.generate,),
                          seed=1, test_cases=2)
            self.assertEqual(failure.exception.args, ([1, 1, 10],))
            tape = blob([(10,), (1,), 1])
            self.assertIn(tape, failure.exception.__notes__[-1])
            with self.assertRaises(ValueError) as replayed:
                hegel.run(prop, database=None, reproduce_blob=tape)
            self.assertEqual(replayed.exception.args, failure.exception.args)

    def test_interrupted_child_spans(self):
        import os
        from unittest.mock import patch

        for depth, count in enumerate((38, 10, 10, 98), 1):
            empty = []
            calls = []
            threshold = 0

            def prop(tc):
                for _ in range(depth):
                    tc = tc.clone()
                value = tc.draw(g.integers(0, 1))
                calls.append(value)
                if value >= threshold:
                    raise ValueError(value)

            def collect(obs):
                if not isinstance(obs, hegel.TestCaseObservation):
                    return
                nodes = obs.metadata.choice_nodes
                for _ in range(depth):
                    if not nodes:
                        return
                    child, = nodes
                    nodes = child['value']
                if not nodes:
                    empty.append((obs.metadata.phase, obs.status, child['constraints']['spans']))

            with patch.dict(os.environ, HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES='1'):
                with hegel.observe(collect), self.assertRaises(ValueError) as failed:
                    hegel.run(prop, database=None, test_cases=1, seed=5718060553728106714,
                              observability_phases=[hegel.Phase.shrink])
            spans = [['12151622342271564127', 0, 0, False],
                     ['4292566895643532246', 0, 0, False]]
            self.assertEqual(empty, [('shrink', 'gave_up', spans)] * count)
            self.assertEqual(failed.exception.args, (0,))
            saved = failed.exception.__notes__[-1].split('"')[1]
            calls.clear()
            threshold = 1
            with self.assertRaises(hegel.DidNotReproduce):
                hegel.run(prop, database=None, reproduce_blob=saved)
            self.assertEqual(calls, [0] * 4)

    def test_shrink_clone_chain(self):
        for depth, count in [(1, 59), (2, 118)]:
            attempts = []

            def prop(tc):
                attempts.append(None)
                for _ in range(depth):
                    tc = tc.clone()
                x = tc.draw(g.integers(0, 100))
                if x >= 4:
                    raise ValueError(x)

            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, seed=1, test_cases=20, database=None)
            self.assertEqual(len(attempts), count)
            self.assertEqual(failure.exception.args, (4,))
            tape = 4
            for _ in range(depth):
                tape = (tape,)
            with self.assertRaises(ValueError) as replayed:
                hegel.run(prop, database=None, reproduce_blob=blob([tape]))
            self.assertEqual(replayed.exception.args, (4,))

    def test_sibling_tape_is_in_creation_order(self):
        tape = blob([(0,), (4,)])
        for reverse in (True, False):
            def prop(tc):
                children = [tc.clone(), tc.clone()]
                if reverse:
                    children.reverse()
                pair = [child.draw(g.integers(0, 100)) for child in children]
                if sum(pair) >= 4:
                    raise ValueError(pair)

            for options in (dict(test_cases=1, seed=1), dict(reproduce_blob=tape)):
                with self.assertRaises(ValueError) as failure:
                    hegel.run(prop, database=None, **options)
                self.assertEqual(failure.exception.args[0], [4, 0] if reverse else [0, 4])
                if "seed" in options:
                    self.assertIn(tape, failure.exception.__notes__[-1])

    def test_partial_child_callback(self):
        calls = []

        def prop(tc):
            child = tc.clone()
            calls.append([])
            for _ in range(2):
                calls[-1].append(child.draw(g.integers(0, 11)))
            if sum(calls[-1]) >= 11:
                raise ValueError(calls[-1])

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, database=None, seed=1787, test_cases=12)
        self.assertEqual(len(calls), 82)
        self.assertIn([9], calls)
        self.assertEqual(calls[32:34], [[1, 8], [0, 11]])
        self.assertEqual(failure.exception.args[0], [0, 11])
        with self.assertRaises(ValueError):
            hegel.run(prop, database=None, reproduce_blob=blob([(0, 11)]))
        self.assertEqual(calls[-1], [0, 11])

    def test_signed_pair_thresholds(self):
        def check(tc):
            target = tc.draw(g.integers(-6, 6))
            seed = 17 if target < 0 else 3

            def prop(case):
                child = case.clone()
                xs = [child.draw(g.integers(-3, 3)) for _ in range(2)]
                if (sum(xs) <= target if target < 0 else sum(xs) >= target):
                    raise ValueError(xs)

            last = max(-3, min(3, target))
            expected = [target - last, last]
            for options in (dict(seed=seed, test_cases=1),
                            dict(reproduce_blob=blob([tuple(expected)]))):
                with self.assertRaises(ValueError) as failure:
                    hegel.run(prop, database=None, **options)
                self.assertEqual(failure.exception.args[0], expected)

        hegel.run(check, database=None, seed=68, test_cases=32)

    def test_shifted_child_pair(self):
        for seed, sign in [(5, 1), (0, -1)]:
            center = sign * 2**63
            expected = [center-sign, center+sign]

            def prop(tc):
                child = tc.clone()
                pair = [child.draw(g.integers(center-1, center+1)) for _ in range(2)]
                if sign * (sum(pair) - 2*center) >= 0:
                    raise ValueError(pair)

            for options in (dict(seed=seed, test_cases=1),
                            dict(reproduce_blob=blob([tuple(expected)]))):
                with self.assertRaises(ValueError) as failure:
                    hegel.run(prop, database=None, **options)
                self.assertEqual(failure.exception.args[0], expected)

    def test_unequal_child_limits(self):
        def check(tc):
            limit = tc.draw(g.integers(0, 10))

            def prop(parent):
                child = parent.clone()
                a = child.draw(g.integers(0, 10))
                b = child.draw(g.integers(0, limit))
                if a + b >= 7:
                    raise ValueError(a, b)

            expected = (max(0, 7-limit), min(7, limit))
            for options in (dict(seed=1, test_cases=1), dict(reproduce_blob=blob([expected]))):
                with self.assertRaises(ValueError) as failure:
                    hegel.run(prop, database=None, **options)
                self.assertEqual(failure.exception.args, expected)

        hegel.run(check, database=None, seed=11, test_cases=32)

    def test_short_deflate(self):
        import zlib
        from hegel.short_deflate import compress
        from random import Random
        rng = Random(19)
        for size in range(130):
            for data in (bytes(size), rng.randbytes(size),
                         bytes(rng.randrange(6) for _ in range(size))):
                self.assertEqual(zlib.decompress(compress(data)), data)
        self.assertEqual(blob([(0,), 0, ()]), "AXicY2ZgYGBlBBIMXGASSrGCCAACVQAl")

    def test_required_list_deletion_callbacks(self):
        for threshold in (1, 2):
            calls = []

            def prop(tc):
                calls.append(None)
                xs = tc.draw(g.lists(g.integers(0, 2), min_size=3, max_size=4))
                calls[-1] = xs
                if sum(xs) >= threshold:
                    raise ValueError(xs)

            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, database=None, seed=1451875, test_cases=1)
            self.assertEqual(failure.exception.args, ([0, 0, threshold],))
            self.assertEqual(calls[36:40], [None, None, None, [0, 0, 1]])
            with self.assertRaises(ValueError) as replayed:
                hegel.run(prop, database=None,
                          reproduce_blob=blob([True, 0, True, 0, True, threshold, False]))
            self.assertEqual(replayed.exception.args, failure.exception.args)

    def test_signed_list_redistribution(self):
        calls = []
        target = -6
        def prop(tc):
            xs = tc.draw(g.lists(g.integers(-9, 9), min_size=2, max_size=2))
            calls.append(xs)
            tc.assume(sum(xs) % 2 == 0)
            if target-1 <= sum(xs) <= target+1:
                raise ValueError(xs)

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=0, test_cases=5, database=None)
        self.assertEqual(calls[6:12], [[-3,-3]]*6)
        self.assertEqual(failure.exception.args, ([0,-6],))
        saved = blob([0,-6])
        with self.assertRaises(ValueError):
            hegel.run(prop, reproduce_blob=saved, database=None)
        target = -4
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(prop, reproduce_blob=saved, database=None)

    def test_fixed_pair_and_early_failure(self):
        pair = "AXicY2IAAi5GICEPpQACHABX"
        def prop(tc):
            xs = tc.draw(g.lists(g.integers(0, 31), min_size=2, max_size=2))
            if sum(xs) >= 62:
                raise ValueError(xs)

        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, database=None, seed=5877597224025530516, test_cases=33)
        self.assertEqual(failure.exception.args, ([31, 31],))
        self.assertIn(pair, failure.exception.__notes__[-1])

        def early(tc):
            raise ValueError(tc.draw(g.integers(0, 31)))
        with self.assertRaises(ValueError) as replayed:
            hegel.run(early, reproduce_blob=pair, database=None)
        self.assertEqual(replayed.exception.args, (31,))

    def test_mapped_zero_failure(self):
        draws = []
        def prop(tc):
            x = tc.draw(g.integers(-85, 85).map(lambda n: n + 30))
            draws.append(x)
            tc.assume(x % 5 == 0)
            if 26 <= x <= 57:
                raise ValueError(x)
        with self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=1, test_cases=33, database=None)
        self.assertEqual(failure.exception.args, (30,))
        self.assertEqual(draws, [30]*6 + [31, -55, 29, 32, 28, 33, 30])
        self.assertIn(blob([0]), failure.exception.__notes__[-1])

    def test_character_intervals(self):
        def prop(tc):
            value = tc.draw(g.characters(codec="ascii", min_codepoint=48, max_codepoint=57,
                                         include_characters="a", exclude_characters="3"))
            self.assertIn(value, "012456789a")
            s = tc.draw(g.text(min_codepoint=0xd7ff, max_codepoint=0xe000,
                               min_size=3, max_size=3))
            self.assertEqual(len(s), 3)
            self.assertTrue(set(s) <= {"\ud7ff", "\ue000"})
        hegel.run(prop, seed=42, database=None, test_cases=50)

    def test_nested(self):
        calls = []

        @hegel.test(seed=42, test_cases=100, database=None)
        def prop(tc):
            a, b = tc.draw(g.tuples(g.integers(-20, 0), g.integers(0, 20)))
            x = tc.draw(g.integers(a, b))
            flags = tc.draw(g.lists(g.booleans(), min_size=abs(x), max_size=abs(x)))
            self.assertLessEqual(a, x)
            self.assertLessEqual(x, b)
            self.assertEqual(len(flags), abs(x))
            calls.append(x)

        prop()
        self.assertEqual(len(calls), 100)
        self.assertGreater(len(set(calls)), 1)

    def test_shrink_and_reproduce(self):
        def false_property(tc):
            x = tc.draw(g.integers(-100, 100))
            self.assertLess(x, 10)

        with self.assertRaisesRegex(AssertionError, "10 not less than 10") as failure:
            hegel.run(false_property, seed=0, database=None)
        self.assertIn(blob([10]), failure.exception.__notes__[-1])
        with self.assertRaisesRegex(AssertionError, "10 not less than 10"):
            hegel.run(false_property, reproduce_blob=blob([10]), database=None)
        with self.assertRaises(hegel.DidNotReproduce):
            hegel.run(false_property, reproduce_blob=blob([9]), database=None)

    def test_float_shrink_from_multiple_seeds(self):
        def prop(tc):
            x = tc.draw(g.floats())
            if x > 1.5:
                raise ValueError(x)

        for seed in range(40):
            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, seed=seed, database=None, test_cases=100)
            self.assertEqual(failure.exception.args, (2.0,))

    def test_smaller_unique_sample(self):
        def prop(tc):
            xs = tc.draw(g.sets(g.sampled_from([3, 2, 1]), min_size=2))
            if 1 in xs:
                raise ValueError(xs)

        for seed in range(50):
            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, seed=seed, database=None)
            self.assertEqual(failure.exception.args, ({1, 3},))

    def test_shrink_pair_before_applying_prices(self):
        observations = []
        price = g.integers(-9, 9).map(lambda n: 2*n + 1)

        def check(tc):
            pair = tc.draw(g.tuples(price, price))
            if pair >= (5, 3):
                raise ValueError(pair)

        with hegel.observe(observations.append), self.assertRaises(ValueError) as failure:
            hegel.run(check, database=None, seed=42, test_cases=20,
                      observability_phases=[hegel.Phase.generate, hegel.Phase.shrink])
        self.assertEqual(failure.exception.args, ((5, 3),))
        events = [o.metadata for o in observations if o.type == "test_case"]
        steps = [e.shrink["accepted"] for e in events if e.shrink]
        self.assertEqual((len(steps), sum(steps)), (45, 3))
        self.assertEqual(events[-1].reproduction_blob, blob([2, 1]))

    def test_scalar_shrink_steps(self):
        def prop(tc):
            x = tc.draw(g.integers(-100, 100))
            if abs(x) >= 7:
                raise ValueError(x)

        def run(seed):
            observations = []
            with hegel.observe(observations.append), self.assertRaises(ValueError) as failure:
                hegel.run(prop, database=None, seed=seed, test_cases=4,
                          observability_phases=[hegel.Phase.shrink])
            self.assertEqual(failure.exception.args, (7,))
            cases = [o.metadata for o in observations if o.type == "test_case"]
            self.assertIsNone(cases[-1].shrink)
            return [(m.shrink, m.reproduction_blob) for m in cases[:-1]]

        visible = run(0)
        cached = run(30)
        self.assertEqual(run(0), visible)
        for steps in (visible, cached):
            positions = [(s["invocation"], s["candidate"]) for s, _ in steps]
            self.assertEqual(positions, sorted(set(positions)))
            self.assertTrue(all(not s["misaligned"] and s["sweep"] == "fast" for s, _ in steps))
        probes = [(s["candidate"], s["accepted"], value)
                  for s, value in visible if s["kind"] == "probe"]
        self.assertEqual(probes, [(1, False, blob([-7])), (2, False, blob([-100]))])
        self.assertEqual([(s["candidate"], value) for s, value in cached if s["kind"] == "probe"],
                         [(2, blob([-100]))])
        self.assertEqual([(s["pass"], s["candidate"]) for s, _ in cached if s["accepted"]],
                         [("swap_integer_sign", 2)])

    def test_public_shrink_observations(self):
        observations = []
        def prop(tc):
            xs = tc.draw(g.lists(g.integers(0, 9), min_size=0, max_size=6))
            if sum(xs) >= 7:
                raise ValueError(xs)

        with hegel.observe(observations.append), self.assertRaises(ValueError) as failure:
            hegel.run(prop, seed=42, database=None, test_cases=32,
                      observability_phases=[hegel.Phase.generate, hegel.Phase.shrink])
        self.assertEqual(failure.exception.args, ([7],))
        cases = [x for x in observations if x.type == "test_case"]
        accepted = [o.metadata.shrink["accepted"] for o in cases if o.metadata.shrink]
        self.assertIn(True, accepted)
        self.assertIn(False, accepted)
        self.assertEqual(cases[-1].metadata.reproduction_blob, blob([True, 7, False]))
        self.assertIsNone(cases[-1].metadata.phase)

    def test_recursive_tree_budget(self):
        def leaves(x, depth):
            self.assertLessEqual(depth, 5)
            if isinstance(x, tuple):
                self.assertEqual(len(x), 2)
                return sum(leaves(child, depth+1) for child in x)
            self.assertTrue(-12 <= x <= 12)
            return 1

        def prop(tc):
            tree = g.recursive(g.integers(-12, 12), lambda t: g.tuples(t, t),
                               max_depth=5, max_leaves=7)
            self.assertLessEqual(leaves(tc.draw(tree), 0), 7)

        hegel.run(prop, seed=42, test_cases=100, database=None)

    def test_reproduce_mixed_minimized_tuples(self):
        for n, tape in [(1, "AAMAAAACAAAAAAAA8D8DAQAAAAAEAQAAAEL2AQA="),
                        (32, "AXicxcoxDQAwCADBb6mQOiHBvxgmZgIGGLnktxfg0lzlM3s1WZzVEvEfKJw=")]:
            def prop(tc):
                raise ValueError(tc.draw(g.tuples(g.floats(0.5, 1.5, width=32),
                                                  g.binary(min_size=n, max_size=n),
                                                  g.text("🙂", min_size=n, max_size=n))))
            with self.assertRaises(ValueError) as failure:
                hegel.run(prop, database=None, reproduce_blob=tape)
            self.assertEqual(failure.exception.args, ((1., bytes(n), "🙂"*n),))

    def test_mixed_replay_does_not_substitute_a_value(self):
        visited = []
        def prop(tc):
            visited.append(tc.draw(g.tuples(g.binary(min_size=1, max_size=3),
                                            g.text("β", min_size=1, max_size=2),
                                            g.floats(0., 1.))))
            raise ValueError("observed")
        for tape in ([b"", "β", .5], [b"x", "🙂", .5], [b"x", "β", -0.],
                     [b"x", "β", 2.], [b"x", "β"], [b"x", "β", 1]):
            with self.assertRaises(hegel.DidNotReproduce):
                hegel.run(prop, database=None, reproduce_blob=blob(tape))
        self.assertEqual(visited, [])

    def test_mixed_failure_observation_and_reverse_replay(self):
        events = []
        def prop(tc):
            value = tc.draw(g.tuples(g.floats(-1., 1., width=32), g.text("🙂β", min_size=3),
                                     g.binary(min_size=2), g.integers(-(2**129), 2**129)))
            raise ValueError(value)

        with hegel.observe(events.append), self.assertRaises(ValueError) as original:
            hegel.run(prop, database=None, seed=84, test_cases=1, phases=[hegel.Phase.generate],
                      observability_phases=[hegel.Phase.generate])
        observed = [e for e in events if e.type == "test_case"]
        encoded = observed[-1].metadata.reproduction_blob
        self.assertTrue(encoded)
        with self.assertRaises(ValueError) as replayed:
            hegel.run(prop, database=None, reproduce_blob=encoded)
        self.assertEqual(original.exception.args, replayed.exception.args)
