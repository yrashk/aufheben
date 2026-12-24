"""Filtered triple search, replay and independent checks on the callback log."""
import hashlib
import json
import os
import unittest
from unittest.mock import patch

import dependent_history
import dependent_health
import dependent_public
import dependent_switch
import test_dependent_health
from affine_history import measure, ref
from dependent_failure_evidence import BATCHES, evidence
from recheck import cases, restore_seed
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report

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


STEPS = 'filtered search replay repair suffix below'.split()


def counts(path, step, n):
    if step == 'search':
        return {'length' if path in ('cpp','racket') else 'worker': n}
    errors = 0
    if path == 'cobol':
        errors = n
    elif path == 'lua':
        errors = n-1
    elif path in ('ada','pascal','fortran') and step=='filtered' and n==4:
        errors = 1
    result = {'exact':n-errors} if errors<n else {}
    if errors:
        result['worker' if step=='filtered' else 'replay:error'] = errors
    return result


class Evidence(unittest.TestCase):
    def check_live(self, groups, histories):
        cmd = os.getenv('FORTRAN_WORKER')
        if cmd:
            self.assertEqual(measure(cmd,histories),groups)

    def test_histories(self):
        saved, inputs = [], set()
        for seed,suffix in BATCHES:
            raw = campaign(seed,wire=False)
            rows,histories,_ = raw
            n = 4 if seed else 1
            self.assertEqual(len(rows),n)
            saved.extend(evidence(histories))
            # Reuse the generated requests. Both public APIs still execute in isolation.
            with patch('dependent_failure.campaign',return_value=raw):
                public = dependent_public.run(seed,failure=True)
            self.assertEqual(public,report('dependent-failure-public'+suffix))
            self.assertEqual({s:g['exact'] for s,g in public['subsets'].items()},
                             {s:0 if s=='search' else n for s in STEPS})
            wire = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in h] for h in histories]
            inputs.update(key(q) for h in wire for _,q,_ in h)
            digest = hashlib.sha256(json.dumps(wire,sort_keys=True).encode()).hexdigest()
            for stage in ('-before',''):
                data = report('dependent-failure'+stage+suffix)
                self.assertEqual((data['seed'],data['examples'],data['sha256']),(seed,rows,digest))
                self.assertEqual(set(data['workers']),PATHS)
                for path,groups in data['workers'].items():
                    expected = 'cobol' if stage and path=='fortran' else path
                    self.assertEqual({s:g['counts'] for s,g in groups.items()},
                                     {s:counts(expected,s,n) for s in STEPS},(seed,path,stage))
            self.check_live(data['workers']['fortran'],wire)
            if seed==1515101:
                control = report('dependent-failure-control')
                self.assertEqual(control['sha256'],digest)
                endpoint = control['workers']['endpoint']
                self.assertEqual(endpoint['replay']['counts'],{'replay:event':1,'replay:error':3})
                suffix_mutant = control['workers']['suffix']
                self.assertEqual(suffix_mutant['suffix']['counts'],{'replay:tape':4})
                self.assertEqual(suffix_mutant['replay'],data['workers']['fortran']['replay'])
        self.assertEqual(len(inputs),54)
        self.assertEqual(saved,report('dependent-failure-history')['examples'])
        replay = report('dependent-failure-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'],{'fortran':dict(replays=9,changed=9,skipped=0)})
        name = 'dependent-failure-history.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})

    def test_retained(self):
        for module,seeds in [(dependent_history,[1479001,1479137]),
                             (dependent_switch,[1513101,1513257,0]),
                             (dependent_health,[1514101,1514257,0])]:
            for seed,suffix in zip(seeds,['','-fresh','-edge']):
                name = module.__name__.replace('_','-')+suffix
                update = report('fortran-'+name)
                previous = report(name)
                for k in ('examples','sha256','seed','libhegel','hegeltest'):
                    self.assertEqual(update[k],previous[k])
                groups = update['workers']['fortran']
                self.assertEqual(set(groups),set(next(iter(previous['workers'].values()))))
                for step,g in groups.items():
                    missing = 0
                    if module==dependent_switch and step in ('before_copy','copy','filtered'):
                        missing = 4 if seed else 1
                    expected = {'exact':len(update['examples'])-missing}
                    if missing:
                        expected['worker'] = missing
                    self.assertEqual(g['counts'],expected)
                if os.getenv('FORTRAN_WORKER'):
                    _,histories,digest = module.campaign(seed)
                    self.assertEqual(update['sha256'],digest)
                    self.check_live(groups,histories)

    def test_stale(self):
        test_dependent_health.DependentHealth.check_stale(self,'FORTRAN_WORKER')

    def test_streams(self):
        data = report('dependent-failure-same')
        self.assertEqual(set(data['sources']),set(report('dependent-health-same')['sources'])
                         | {'dependent-failure-streams.json'})
        inputs = set()
        for name,source in data['sources'].items():
            raw = (DIRECTORY/name).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(),source['sha256'])
            batch = json.loads(raw)
            if name.startswith('dependent-failure'):
                self.assertEqual(batch['seed'],1515423)
                self.assertEqual(len(batch['batches']),6)
                for family in batch['batches']:
                    self.assertEqual((family['failures'],len(family['inputs'])),(0,32))
                    self.assertGreater(len({q['budget'] for q in family['inputs']}),1)
            qs = [dict(restore_seed(q),budget=q.get('budget',ref.OPTIONS['test_cases']))
                  for _,q in cases(batch,None)]
            self.assertEqual(len(qs),source['count'])
            inputs.update(map(key,qs))
            self.assertEqual(data['workers']['fortran'][name],dict(matched=len(qs),errors=0,differences=0))
        self.assertEqual(len(inputs),1046)
