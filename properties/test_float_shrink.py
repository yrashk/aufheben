import copy
import json
import math
from pathlib import Path
import unittest

from conformance import compare
from check_float_verdict import prior
from affine_history import measure
import float_shrink as law
from reference import h, g

STEPS = 'inclusive interior negative collision relax threshold zeros replay repair'.split()


class ScalarFloat(unittest.TestCase):
    def test_reports(self):
        ignored = {'racket','typescript','cpp-adapted'}
        unsupported = {'ada','c','cobol','fortran','pascal','kotlin','cpp','lua'}
        replay = ignored | {'java','go','python','python-frontend'}
        seen = set()
        for suffix, seed in [('',1586101),('-fresh',1586259)]:
            rows, cases, digest = law.campaign(seed)
            seen.update(json.dumps(row,sort_keys=True) for row in rows)
            report = json.loads(Path(f'reports/float-shrink{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            report = prior(self, 'float-shrink', suffix, report, cases)
            previous = json.loads(Path(f'reports/python-shrink-before/float-shrink{suffix}.json').read_text())
            for field in ('seed','examples','sha256','hegeltest','libhegel'):
                self.assertEqual(previous[field], report[field])
            workers = previous['workers'].copy()
            for name, script in [('python','worker'),('python-frontend','frontend_worker')]:
                workers[name] = {step:{'counts':{'exact':12}} for step in STEPS}
                live = measure(f'python -S ../implementations/python/{script}.py', cases)
                self.assertEqual(live, workers[name])
            self.assertEqual(report['workers'], workers)
            report = previous
            before = json.loads(Path(f'reports/float-shrink-before{suffix}.json').read_text())
            for field in ('seed','examples','sha256','hegeltest','libhegel'):
                self.assertEqual(before[field],report[field])
            self.assertEqual(report['workers'],dict(before['workers'],
                             lua={step:{'counts':{'exact':12}} for step in STEPS}))
            self.assertEqual(set(report['workers']), unsupported | replay)
            passes = sum(h[5][2]['result']['status']=='pass' for h in cases)
            self.assertTrue(0 < passes < len(rows))
            for worker, groups in before['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = 'generate:.verdict' if worker in ignored else 'worker'
                    if step in ('replay','repair'):
                        category = 'replay:error' if worker in unsupported else (
                            'exact' if step=='replay' else 'replay:event')
                    expected = {category:12}
                    if step == 'threshold' and worker in ignored | {'python','python-frontend'}:
                        expected = {'exact':passes,category:12-passes}
                    self.assertEqual(group['counts'], expected, (worker,step))
        self.assertEqual(len(seen),23)

    def test_window_coverage(self):
        seen = set()
        for suffix, seed, count, fails, improved, probes, accepted in [
                ('',1586501,128,69,41,838,305),
                ('-fresh',1586699,128,63,40,856,269),
                ('-expanded',1586981,1024,574,345,7015,2294)]:
            data = json.loads(Path(f'reports/lua-float-windows{suffix}.json').read_text())
            self.assertEqual((data['seed'],data['cases'],len(data['inputs'])),(seed,count,count))
            self.assertEqual((data['failures'],data['findings']),(0,[]))
            results = []
            for case in data['inputs']:
                seen.add(json.dumps(case,sort_keys=True))
                run = law.oracle.record(case['program'],case['seed'],case['budget'])
                decisions = [e['accepted'] for e in run['trace'] if 'accepted' in e]
                results.append((run['result']['status']=='fail',any(decisions),len(decisions),sum(decisions)))
            self.assertEqual(tuple(map(sum,zip(*results))), (fails,improved,probes,accepted))
        self.assertEqual(len(seen),1278)

    def test_python_windows(self):
        from float_windows import campaign
        data = json.loads(Path('reports/python-float-windows.json').read_text())
        self.assertEqual((data['failures'], data['findings']), (0, []))
        for script in ('worker','frontend_worker'):
            self.assertEqual(campaign(f'python -S ../implementations/python/{script}.py', 1587761, 256), data)

    def test_raw_decisions(self):
        steps = {name:run for name,_,run in law.probes(32,24,0.875,1,0,1)}
        narrow = steps['collision']
        self.assertEqual(narrow['result']['blob'],'AAEAAAACAAAAAAAAcEE=')
        self.assertEqual([e['verdict'] for e in narrow['trace'][6:-1]], ['fail','fail','pass'])
        self.assertEqual(steps['relax']['trace'][-2]['verdict'],'fail')
        for index, field in [(7,'accepted'),(8,'verdict')]:
            mutant = copy.deepcopy(narrow)
            mutant['trace'][index][field] = True if field=='accepted' else 'fail'
            self.assertEqual(compare(narrow,mutant)['field'],'.'+field)
        mutant = copy.deepcopy(narrow)
        del mutant['trace'][7]
        self.assertIsNotNone(compare(narrow,mutant))
        self.assertEqual(steps['interior']['result']['blob'],'AAEAAAACAAAAAAAA4D8=')

    def test_oracle_rejects_changed_history(self):
        p = dict(kind='float',width=32,lo=0.,hi=1.,fail_at=2.**-149,fail_through=1.)
        original = law.ref.record(p,0,budget=1,generator=law.oracle.generator(p))
        for index, edit, error in [
                (2,dict(draws=[0.5]),'unstable float confirmation'),
                (6,dict(accepted=True),'accepted passing candidate'),
                (7,dict(accepted=False),'final float differs'),
                (7,dict(verdict='pass'),'wrong float predicate')]:
            run = copy.deepcopy(original)
            run['trace'][index].update(edit)
            with self.assertRaisesRegex(ValueError,error):
                law.oracle.float_history(p,run,1)
        original['result']['blob'] = 'AAEAAAACAAAAAAAA4D8='
        with self.assertRaisesRegex(ValueError,'tape disagrees'):
            law.oracle.float_history(p,original,1)

    def test_negative_zero(self):
        for signed, blob in [(True,'AAEAAAACAAAAAAAAAIA='),(False,'AAEAAAACAAAAAAAA8L8=')]:
            seen = []
            def body(tc):
                x = tc.draw(g.floats(width=32,min_value=-1.,max_value=0.))
                seen.append(x)
                if x < 0 or signed and math.copysign(1,x)<0:
                    raise ValueError('negative')
            with self.assertRaises(ValueError):
                h.run(body, seed=0, database=None, test_cases=2)
            self.assertEqual(math.copysign(1,seen[-1]),-1)
            self.assertEqual(seen[-1], 0 if signed else -1)
            signed = False
            seen.clear()
            with self.assertRaises(h.DidNotReproduce if blob.endswith('AIA=') else ValueError):
                h.run(body, seed=0, database=None, test_cases=2, reproduce_blob=blob)
            self.assertEqual(len(seen), 4 if blob.endswith('AIA=') else 1)


class SignedCeiling(unittest.TestCase):
    def test_signed_schedules(self):
        import float_zero_search as law
        from test_float_shape import SUPPORTED, ERRORS
        for suffix,seed in [('',1594101),('-fresh',1594259)]:
            saved = json.loads(Path(f'reports/float-zero-search{suffix}.json').read_text())
            rows,cases,digest = law.campaign(seed)
            self.assertEqual((seed,rows,digest),(saved['seed'],saved['examples'],saved['sha256']))
            self.assertEqual(set(saved['workers']),SUPPORTED | ERRORS)
            self.assertEqual({r['width'] for r in rows},{32,64})
            self.assertEqual({r['eighths'] >= 12 for r in rows},{False,True})
            for name,groups in saved['workers'].items():
                self.assertEqual(list(groups),[k for k,_,_ in cases[0]])
                for step,group in groups.items():
                    if '-' in step:
                        category = 'exact' if name in SUPPORTED | {'kotlin'} else 'replay:error'
                    elif name in {'lua','python','python-frontend'}:
                        category = 'exact'
                    elif name in {'cpp-adapted','typescript','racket'}:
                        category = 'generate:.verdict'
                    else:
                        category = 'worker'
                    self.assertEqual(group['counts'],{category:12},(name,step))

    def test_cache_identity(self):
        import float_zero_search as law
        steps = {name:e for name,_,e in law.probes(32,1,12,2,0)}
        self.assertEqual(steps['positive']['result'],steps['negative']['result'])
        self.assertEqual(steps['positive']['result']['blob'],'AAEAAAACAAAAAAAA4L8=')
        for name,count in [('positive',5),('negative',4)]:
            attempts = [e for e in steps[name]['trace'] if e['phase']=='shrink']
            self.assertEqual(len(attempts),count)
            self.assertEqual([i for i,e in enumerate(attempts) if e['accepted']],[1])
            self.assertEqual(steps[name+'-exclude']['trace'][0]['verdict'],'pass')


class InfinitySearch(unittest.TestCase):
    def test_cohorts(self):
        import float_infinity as law
        errors = {'ada','c','cobol','fortran','pascal'}
        divergent = {'racket','typescript','cpp-adapted'}
        workers = errors | divergent | {'java','go','python','python-frontend','kotlin','cpp','lua'}
        for suffix,seed in [('',1594601),('-fresh',1594759)]:
            report = json.loads(Path(f'reports/float-infinity{suffix}.json').read_text())
            rows,cases,digest = law.campaign(seed)
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(len(cases),12)
            self.assertEqual(set(report['workers']),workers)
            for path,groups in report['workers'].items():
                search = 'generate:.verdict' if path in divergent else 'worker'
                replay = 'replay:error' if path in errors else 'exact'
                self.assertEqual({k:g['counts'] for k,g in groups.items()},
                                 {k:{search if i<4 else replay:12} for i,k in enumerate(law.STEPS)})

    def test_python_infinity(self):
        import float_infinity as law
        for suffix,seed in [('',1594601),('-fresh',1594759),('-extra',1594907)]:
            report = json.loads(Path(f'reports/python-float-infinity{suffix}.json').read_text())
            rows,cases,digest = law.campaign(seed)
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            expected = {k:{'counts':{'exact':12}} for k in law.STEPS}
            self.assertEqual(report['workers'],{'python':expected,'python-frontend':expected})
            if suffix == '-extra':
                for script in ('worker','frontend_worker'):
                    self.assertEqual(measure(f'python -S ../implementations/python/{script}.py',cases),expected)

    def test_raw_max_probe(self):
        import float_infinity as law
        cases = {k:v for k,_,v in law.probes(25,1,1)}
        expected = cases['narrow']
        self.assertEqual(expected['result']['blob'],'AAEAAAAC/P//+///D0g=')
        self.assertEqual(cases['above-narrow']['result']['blob'],'AAEAAAACAAAAAAAA8H8=')
        self.assertEqual([cases[k]['trace'][0]['verdict'] for k in law.STEPS[4:]],
                         ['pass','fail','pass'])
        mutant = copy.deepcopy(expected)
        mutant['trace'][8]['choice_nodes'][0]['value'] = law.MAX
        self.assertEqual(compare(expected,mutant)['category'],'shrink:.choice_nodes')
        with self.assertRaisesRegex(ValueError,'wrong finite probe'):
            law.verify(mutant,32,law.MAX)

    def test_large_search_boundaries(self):
        """F521 exploratory sweep. Retain separate 64-bit growth and u128 regressions."""
        import float_infinity as law
        powers = (0,12,52,53,54,55,56,57,63,64,80,100,120,125,126,127,128,130,250,500,1023)
        cases = []
        for power in powers:
            for width in (32,64):
                for scale in (1.,1.25):
                    p = dict(kind='float',width=width,fail_at=scale*2.**power)
                    run = law.oracle.record(p,25,1)
                    self.assertEqual(run['trace'][0]['draws'],[law.oracle.portable(math.inf)])
                    name = f'w{width}-e{power}-m{scale}'
                    cases.append([(name,dict(program=p,seed=25,budget=1),law.ref.encode(run))])
        for script in ('worker','frontend_worker'):
            groups = measure(f'python -S ../implementations/python/{script}.py',cases)
            self.assertEqual(len(groups),84)
            for name,group in groups.items():
                with self.subTest(script=script,step=name):
                    self.assertEqual(group,{'counts':{'exact':1}})


class InfinitySign(unittest.TestCase):
    def test_reports(self):
        import float_sign as law
        for suffix,seed in [('',1595101),('-fresh',1595259)]:
            rows,cases,digest = law.campaign(seed)
            report = json.loads(Path(f'reports/float-sign{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual({r['width'] for r in rows},{32,64})
            self.assertEqual(len(report['workers']),15)
            for path,groups in report['workers'].items():
                self.assertEqual(set(groups),set(law.STEPS))
                for k,g in groups.items():
                    self.assertEqual(sum(g['counts'].values()),12)
                    matched = path == 'python-frontend' and k in law.STEPS[:4]
                    self.assertEqual(g['counts'].get('exact',0),12 if matched else 0)

    def test_python_sign(self):
        import float_sign as law
        for suffix,seed in [('',1595101),('-fresh',1595259),('-extra',1595407)]:
            report = json.loads(Path(f'reports/python-float-sign{suffix}.json').read_text())
            rows,cases,digest = law.campaign(seed)
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            expected = {k:{'counts':{'exact':12}} for k in law.STEPS}
            self.assertEqual(report['workers'],{'python':expected,'python-frontend':expected})
            if suffix == '-extra':
                for script in ('worker','frontend_worker'):
                    self.assertEqual(measure(f'python -S ../implementations/python/{script}.py',cases),expected)

    def test_stale_sign(self):
        import float_sign as law
        for width in (32,64):
            runs = {k:v for k,_,v in law.probes(width,203,1,0)}
            expected = runs['either']
            mutant = copy.deepcopy(expected)
            # Use the pre-flip sign. At width 32 both raw maxima map to M.
            trial = mutant['trace'][9]
            trial['choice_nodes'][0]['value'] *= -1
            self.assertEqual(compare(expected,mutant)['category'],'shrink:.choice_nodes')
            with self.assertRaisesRegex(ValueError,'wrong finite sign'):
                law.verify(mutant,width,law.MAX,'abs',None)
            self.assertEqual(runs['negative']['result']['blob'],
                             'AAEAAAACAAAAAAAA8P8=' if width == 32 else 'AAEAAAACAAAA4P//78c=')
            self.assertEqual([runs[k]['trace'][0]['verdict'] for k in law.STEPS[-2:]],['pass','fail'])


class NaNTie(unittest.TestCase):
    def test_reports(self):
        import float_nan_tie as law
        misses = {'go','java','lua','kotlin','cpp-adapted','racket','typescript'}
        for suffix,seed in [('',1595601),('-fresh',1595759)]:
            rows,cases,digest = law.campaign(seed)
            report = json.loads(Path(f'reports/float-nan-tie{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual({r['width'] for r in rows},{32,64})
            self.assertEqual({r['flip'] for r in rows},{True,False})
            self.assertEqual(len(report['workers']),15)
            for path,groups in report['workers'].items():
                self.assertEqual(set(groups),set(law.STEPS))
                for k,g in groups.items():
                    self.assertEqual(sum(g['counts'].values()),12)
                    expected = 12 if path in misses and k=='tighten' else 0
                    self.assertEqual(g['counts'].get('exact',0),expected)

    def test_historical_nan_seeds(self):
        import float_nan
        import float_nan_tie as law
        saved = json.loads(Path('reports/float-nan-payloads.json').read_text())
        self.assertEqual(float_nan.generate(saved['stop']),saved)
        cases = []
        for row in saved['examples']:
            case = row['case']
            width = case['program']['width']
            run = law.oracle.record(law.window(width),case['seed'],1)
            original = int(row['bits'],16)
            self.assertEqual(law.verify(run,width,False),original)
            strict = law.window(width,original)
            keep = law.oracle.record(strict,case['seed'],1)
            # The payload predicate ignores sign. A negative canonical
            # NaN therefore still reproduces when the sign is cleared.
            winner = law.CANON if original == (law.SIGN | law.CANON) else original
            self.assertEqual(law.pattern(keep['trace'][-1]),winner)
            self.assertFalse(any(e.get('accepted') for e in keep['trace']))
            infinity = dict(law.window(width),fail_at=law.INF)
            improve = law.oracle.record(infinity,case['seed'],1)
            self.assertEqual([law.pattern(e) for e in improve['trace'] if e.get('accepted')],[law.INF])
            cases.append([(name,dict(case,program=p),law.ref.encode(result)) for name,p,result in
                          [('any',law.window(width),run),('payload',strict,keep),('infinity',infinity,improve)]])
        for script in ('worker','frontend_worker'):
            groups = measure(f'python -S ../implementations/python/{script}.py',cases)
            self.assertEqual(groups,{k:{'counts':{'exact':78}} for k in ('any','payload','infinity')})

    def test_python_nan_ties(self):
        import float_nan_tie as law
        for suffix,seed in [('',1595601),('-fresh',1595759),('-extra',1595907)]:
            report = json.loads(Path(f'reports/python-float-nan-tie{suffix}.json').read_text())
            rows,cases,digest = law.campaign(seed)
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            expected = {k:{'counts':{'exact':12}} for k in law.STEPS}
            self.assertEqual(report['workers'],{'python':expected,'python-frontend':expected})
            if suffix == '-extra':
                for script in ('worker','frontend_worker'):
                    self.assertEqual(measure(f'python -S ../implementations/python/{script}.py',cases),expected)

    def test_tied_winner(self):
        import float_nan_tie as law
        for seed,blob in [(84,'AAEAAAACT5rBi0my/X8='),(324,'AAEAAAACFpFhVODo9/8=')]:
            runs = {k:v for k,_,v in law.probes(32,seed,1,True)}
            self.assertEqual(runs['payload']['result']['blob'],blob)
            self.assertEqual(runs['any']['result']['blob'],'AAEAAAACAAAAAAAA+H8=')
            mutant = copy.deepcopy(runs['any'])
            mutant['trace'][10]['accepted'] = True
            self.assertEqual(compare(runs['any'],mutant)['category'],'shrink:.accepted')
            with self.assertRaisesRegex(ValueError,'counted as an improvement'):
                law.verify(mutant,32,False)
            p = law.window(32)
            raw = law.ref.record(p,seed,budget=1,generator=law.oracle.generator(p))
            raw['trace'][10]['accepted'] = True
            with self.assertRaisesRegex(ValueError,'accepted equal-ranked'):
                law.oracle.float_history(p,raw,1)


class FloatSuffix(unittest.TestCase):
    def test_python_suffix(self):
        import float_suffix as law
        for suffix,seed in [('',1596101),('-fresh',1596259),('-extra',1596407)]:
            report = json.loads(Path(f'reports/python-float-suffix{suffix}.json').read_text())
            rows,cases,digest = law.campaign(seed)
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            expected = {k:{'counts':{'exact':12}} for k in law.STEPS}
            self.assertEqual(report['workers'],{'python':expected,'python-frontend':expected})
            if suffix == '-extra':
                for script in ('worker','frontend_worker'):
                    self.assertEqual(measure(f'python -S ../implementations/python/{script}.py',cases),expected)

    def test_before(self):
        import float_suffix as law
        shapes = set()
        for suffix,seed in [('',1596101),('-fresh',1596259)]:
            rows,cases,digest = law.campaign(seed)
            shapes.update((r['nested'],r['count']) for r in rows)
            report = json.loads(Path(f'reports/float-suffix{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(len(report['workers']),15)
            for groups in report['workers'].values():
                self.assertEqual(set(groups),set(law.STEPS))
                for g in groups.values():
                    self.assertEqual(sum(g['counts'].values()),12)
                    self.assertNotIn('exact',g['counts'])
                self.assertEqual(groups['exhaust']['counts'],{'control:replay:error':12})
        self.assertEqual(len(shapes),6)

    def test_shorter_is_not_a_tie(self):
        import float_suffix as law
        for seed in (84,324):
            cases = {k:(q,r) for k,q,r in law.probes(32,seed,1,1,False,True)}
            q,expected = cases['shorten']
            self.assertEqual(expected['result']['blob'],'AAEAAAACAAAAAAAA+H8=')
            self.assertEqual(cases['fixed'][1]['result']['blob'],'AAIAAAACAAAAAAAA+H8BAA==')
            mutant = copy.deepcopy(expected)
            probe = next(e for e in mutant['trace'] if e['phase']=='shrink' and law.pattern(e)==law.CANON)
            self.assertTrue(probe['accepted'])
            probe['accepted'] = False
            self.assertEqual(compare(expected,mutant)['category'],'shrink:.accepted')
            with self.assertRaisesRegex(ValueError,'canonical decision'):
                law.verify(q['program'],mutant,law.pattern(mutant['trace'][0]),True,False)
            self.assertEqual(cases['trim'][1]['result'],dict(blob=expected['result']['blob']))
            self.assertTrue(cases['forced'][1]['trace'][0]['choice_nodes'][1]['was_forced'])
            self.assertTrue(cases['exhaust'][1]['retry'])
