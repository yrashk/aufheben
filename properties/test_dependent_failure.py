"""Filtered triple search, replay and independent checks on the callback log."""
import unittest

from dependent_failure import campaign, examples, history
from oracle import validate_dependent_run
from recheck import changed_predicate


class Oracle(unittest.TestCase):
    def test_confirmation_and_repair(self):
        _, q, run = campaign(0, wire=False)[1][0][1]
        t = run['trace']
        self.assertEqual(len(t), 814)
        observed = next(e for e in t if e['verdict']=='fail')
        self.assertEqual(observed['draws'], [-1,0,0])
        from list_prefix import canonical
        result = dict(draws=observed['draws'], blob=canonical(tuple(observed['draws'])))
        self.assertEqual(changed_predicate(q,result)['program']['fail_at'],1)
        for phase,changes in [('generate',dict(verdict='pass')),
                              ('generate',dict(choice_nodes=None)),
                              ('unreported',dict(draws=[0,0,0])),
                              ('final',dict(verdict='pass'))]:
            i = next(i for i,e in enumerate(t) if e['phase']==phase)
            altered = t[:i]+[dict(t[i],**changes)]+t[i+1:]
            with self.subTest(phase=phase,changes=changes), self.assertRaises(ValueError):
                validate_dependent_run(q['program'],dict(run,trace=altered))
        i = next(i for i,e in enumerate(t) if e.get('accepted'))
        with self.assertRaisesRegex(ValueError,'non-decreasing'):
            validate_dependent_run(q['program'],dict(run,trace=t[:i+1]+t[i:]))

    def test_short_probes(self):
        _, q, run = list(history(**examples(1515101)[0]))[1]
        t = run['trace']
        i = next(i for i,e in enumerate(t) if e['verdict']=='interrupted')
        for changes in (dict(accepted=True), dict(choice_nodes=None)):
            with self.assertRaises(ValueError):
                validate_dependent_run(q['program'],dict(run,trace=t[:i]+[dict(t[i],**changes)]+t[i+1:]))
