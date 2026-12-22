import base64
import unittest
from unittest.mock import patch

import pair_replay
import reference as ref
from mixed_campaign import payload


class PairReplay(unittest.TestCase):
    tape = "AXicY2IAAi5GICEPpQACHABX"
    program = dict(kind="list", minimum=2, maximum=2, lo=0, hi=31, fail_at=62)

    def test_original_accepts_a_failing_prefix(self):
        self.assertEqual(payload(self.tape), pair_replay.body([31, 31]))
        for n in range(3):
            p = dict(self.program, minimum=n, maximum=n, fail_at=31*n)
            result = ref.record(p, 0, self.tape)["result"]
            self.assertEqual(result["status"], "fail")
            self.assertEqual(result["draws"], [[31]*n])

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
