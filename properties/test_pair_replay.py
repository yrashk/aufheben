import base64
import unittest
from unittest.mock import patch

import pair_replay
import reference as ref
from mixed_campaign import payload, prefix_payload, reference


class PairReplay(unittest.TestCase):
    tape = "AXicY2IAAi5GICEPpQACHABX"
    program = dict(kind="list", minimum=2, maximum=2, lo=0, hi=31, fail_at=62)

    def test_original_boolean_bytes_and_declared_count(self):
        case = dict(seed=0, program=dict(kind="tuple", parts=[dict(kind="boolean")]))
        for blob, value in [("AAEAAAABAA==", False), ("AAEAAAABAQ==", True),
                            ("AAEAAAABAg==", True), ("AAEAAAAB/w==", True),
                            ("AAEAAAABAQEA", True)]:
            with self.subTest(blob=blob):
                event, _ = reference(case, blob)
                self.assertIs(event["draws"][0][0], value)
        # Unknown tag in a declared but unused second record fails decoding.
        with self.assertRaises(ref.h.InvalidArgument):
            reference(case, "AAIAAAABAf8B")

    def test_prefix_preserves_signed_integer_choice_bytes(self):
        raw = payload(self.tape)
        self.assertEqual(prefix_payload(raw, 0), bytes(4))
        self.assertEqual(prefix_payload(raw, 1), pair_replay.body([31]))
        self.assertEqual(prefix_payload(raw, 2), raw)
        with self.assertRaises(ValueError):
            prefix_payload(raw[:-1], 2)

    def test_original_accepts_a_failing_prefix(self):
        self.assertEqual(payload(self.tape), pair_replay.body([31, 31]))
        for n in range(3):
            p = dict(self.program, minimum=n, maximum=n, fail_at=31*n)
            result = ref.record(p, 0, self.tape)["result"]
            self.assertEqual(result["status"], "fail")
            self.assertEqual(result["draws"], [[31]*n])

    def test_changed_predicate_requires_full_passing_callback(self):
        p = dict(self.program, fail_at=63)
        node = dict(type="integer", value=31, was_forced=False,
                    constraints=dict(min_value=0, max_value=31, weights=None, shrink_towards=0))
        event = dict(draws=[[31, 31]], verdict="pass", choice_nodes=[node, node], phase="final")
        with patch("pair_replay.request", return_value=dict(event=event, blob=self.tape)):
            pair_replay.check(None, p, self.tape, None, passing=[31, 31])
            with self.assertRaisesRegex(ValueError, "incompatible"):
                pair_replay.check(None, p, self.tape, None)
            event["verdict"] = "fail"
            with self.assertRaisesRegex(ValueError, "wrong consumed"):
                pair_replay.check(None, p, self.tape, None, passing=[31, 31])

    def test_worker_cannot_echo_unconsumed_suffix(self):
        p = dict(self.program, minimum=1, maximum=1, fail_at=31)
        node = dict(type="integer", value=31, was_forced=False,
                    constraints=dict(min_value=0, max_value=31, weights=None, shrink_towards=0))
        event = dict(draws=[[31]], verdict="fail", choice_nodes=[node], phase="final")
        with patch("pair_replay.request", return_value=dict(event=event, blob=self.tape)):
            with self.assertRaisesRegex(ValueError, "wrong consumed"):
                pair_replay.check(None, p, self.tape, [31])
        prefix = base64.b64encode(b"\0"+pair_replay.body([31])).decode()
        with patch("pair_replay.request", return_value=dict(event=event, blob=prefix)):
            pair_replay.check(None, p, self.tape, [31])
            with self.assertRaisesRegex(ValueError, "incompatible"):
                pair_replay.check(None, p, self.tape, None)
