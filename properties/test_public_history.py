"""Check public streams against an independent model before scoring the native frontend."""
import unittest

import public_history as law
from test_wide_replay import report


class Histories(unittest.TestCase):
    def test_streams(self):
        for campaign in (law.database,law.origins):
            distinct = set()
            for seed,suffix in [(1530101,''),(1530259,'-fresh')]:
                actual = law.run(campaign,seed)
                self.assertEqual(actual,report('public-'+campaign.__name__+suffix))
                distinct.update(tuple(sorted(row.items())) for row in actual['examples'])
                for name,r in actual['subsets'].items():
                    passed = (name in ('store','primary','recorded','repaired') or
                              name.endswith(('-generate','-collapse')))
                    self.assertEqual(r['total'],4)
                    self.assertEqual(r['exact'],4 if passed else 0)
                    if name in ('empty','isolate'):
                        self.assertEqual(r['unreached'],4)
                    elif not passed:
                        self.assertIn('first',r)
            self.assertEqual(len(distinct),7)

    def test_lost_secondary(self):
        steps = list(law.database(2,0,1))
        # Switch to the key which only ever held the primary.
        steps.insert(9,('missing',dict(steps[4][1],key='C'),None))
        result, = law.execute([steps],'-I')
        self.assertEqual(result[4]['calls'],[1,2,2])
        self.assertEqual(result[9]['calls'],[1])
        self.assertEqual(result[9]['failures'],[])

    def test_reporting_order(self):
        steps = list(law.origins(2))
        outputs, = law.execute([steps],'-I')
        runs = {name:r for (name,_,_),r in zip(steps,outputs,strict=True)}
        one = runs['positive-upper-single']
        both = runs['positive-upper-multiple']
        self.assertEqual(one['calls'],both['calls'])
        self.assertNotEqual(one['events'],both['events'])
        negative = runs['negative-lower-multiple']
        self.assertEqual(negative['calls'][-2:],[-1,-2])
        self.assertEqual([e[2]['x_1'] for e in negative['events'][-2:]],[-2,-1])
        self.assertEqual(len(runs['negative-lower-collapse']['failures']),1)

    def test_stateful_repair(self):
        for name in 'restoration pool workers dispatch rules attempts wire confirmation walks'.split():
            for suffix in ('', '-fresh'):
                old = report('before-stateful-'+name+suffix)
                version = 'before-delivery-' if name in ('confirmation','walks') else (
                    'before-summary-' if name=='wire' else 'public-')
                new = report(version+name+suffix)
                for key in ('law','seed','examples','hegeltest','libhegel'):
                    self.assertEqual(old[key],new[key])
                self.assertEqual(list(old['subsets']),list(new['subsets']))
                for step,r in new['subsets'].items():
                    if name == 'confirmation':
                        passed = step in ('initial','replacement','repair') or (
                            step.startswith(('type-','site-')) and step[-1] in '23457')
                    elif name == 'walks':
                        passed = step.startswith('flat-')
                    else:
                        passed = name != 'wire'
                    self.assertEqual((r['exact'],r['total']),(4 if passed else 0,4),(name,step))
                    self.assertGreaterEqual(r['exact'],old['subsets'][step]['exact'])

    def test_publication(self):
        for seed,suffix in [(1600101,''),(1600259,'-fresh')]:
            batch = law.run(law.publication,seed)
            self.assertEqual(batch,report('public-publication'+suffix))
            self.assertEqual(len(batch['subsets']),21)
            for r in batch['subsets'].values():
                self.assertEqual((r['total'],r['exact']),(4,4))
            batch = report('before-delivery-publication'+suffix)
            for name,r in batch['subsets'].items():
                missed = name=='hidden-stable-6' or (
                    name.startswith('generate-') and name.endswith('-6') and 'stable' not in name)
                self.assertEqual((r['total'],r['exact']),(4,0 if missed else 4))
                if missed:
                    self.assertEqual(r['first']['field'],'.events.length')

    def test_delivery_repair(self):
        for name in ('publication','listeners','confirmation','walks'):
            for suffix in ('','-fresh'):
                old = report('before-delivery-'+name+suffix)
                prefix = 'before-summary-' if name=='listeners' else 'public-'
                new = report(prefix+name+suffix)
                for key in ('law','seed','examples','hegeltest','libhegel'):
                    self.assertEqual(old[key],new[key])
                self.assertEqual(list(old['subsets']),list(new['subsets']))
                for step,r in new['subsets'].items():
                    before = old['subsets'][step]
                    gain = name=='confirmation' and step in ('type-6','site-6')
                    if name!='publication':
                        self.assertEqual(r['exact'],before['exact']+4*gain)
                    if name=='listeners':
                        self.assertEqual(r['without_statistics'],
                                         before['without_statistics']+4*(step=='delivery-fail'))

    def test_publication_mutations(self):
        steps = list(law.publication(2,0,1))
        results, = law.execute([steps],'-I')
        cases = {name:r for (name,_,_),r in zip(steps,results,strict=True)}
        stable = cases['hidden-stable-6']
        self.assertEqual(stable['hints'],['AAEAAAAACgEAAAAH'])
        self.assertEqual(stable['events'][0][-2:],[6,{'visit-6':''}])
        self.assertEqual(cases['replay-reject']['calls'],[7]*4)
        self.assertEqual(cases['replay-replace']['calls'],[7])
        for change in ('pass','reject','extra','replace'):
            failed = cases['generate-'+change+'-6']
            self.assertEqual(failed['calls'],[7]*6)
            self.assertEqual(failed['failures'],[['Flaky',[]]])
            self.assertEqual(failed['hints'],[])
            self.assertEqual(failed['events'],cases['generate-'+change+'-5']['events'])
            leaked = dict(failed,events=failed['events']+stable['events'])
            self.assertEqual(law.difference(failed,leaked)[0],'.events.length')

    def test_pool_restoration(self):
        for seed,suffix in [(1599101,''),(1599259,'-fresh')]:
            batch = law.run(law.restoration,seed)
            self.assertEqual(batch,report('public-restoration'+suffix))
            batch = report('before-stateful-restoration'+suffix)
            self.assertEqual(len(batch['subsets']),10)
            for r in batch['subsets'].values():
                self.assertEqual((r['total'],r['exact'],r['errors']),(4,0,4))
                self.assertIn('new_pool',r['first']['native']['failures'][0][1][0])

    def test_restored_identity(self):
        steps = list(law.restoration(2,0,1))
        results, = law.execute([steps],'-I')
        cases = {name:r for (name,_,_),r in zip(steps,results,strict=True)}
        row = cases['record']['calls'][0]
        self.assertEqual(row,dict(seen=[[1,2],[2,3]],peek=2,taken=None,size=3,
                                  drain=[0,1,2],tail=7))
        self.assertEqual(cases['record']['hints'],['AXicbcoxCgAACMPA1EXo/x+skyA0yy0xm8WhRyVISw8UqgCL'])
        self.assertEqual(cases['raise']['calls'],[row])
        self.assertEqual(cases['repair']['calls'],[row]*4)
        self.assertEqual(cases['accept']['calls'][0],dict(row,taken=2,size=2,drain=[0,1],tail=2))
        self.assertEqual(cases['predecessor']['calls'][0]['peek'],0)
        self.assertEqual(cases['swap']['calls'][0]['drain'],[1,0,2])
        self.assertEqual(cases['duplicate']['calls'],[dict(seen=[])]*4)
        self.assertEqual(cases['outside']['calls'],[dict(seen=[[1,2]])]*4)
        for mutation in (dict(peek=1),dict(drain=[0,2,1]),dict(size=1),dict(tail=2)):
            self.assertIsNotNone(law.difference(row,dict(row,**mutation)))

    def test_pool_and_target(self):
        import json
        for campaign,subsets,total,method in [(law.pool,3,21,'new_pool'),(law.search,6,42,'target')]:
            distinct = set()
            for seed,suffix in [(1531101,''),(1531259,'-fresh')]:
                actual = law.run(campaign,seed)
                self.assertEqual(actual,report('public-'+campaign.__name__+suffix))
                self.assertEqual(len(actual['subsets']),subsets)
                for row in actual['examples']:
                    distinct.update(json.dumps(p,sort_keys=True) for _,p,_ in campaign(**row))
                if campaign==law.search:
                    actual = report('before-search-search'+suffix)
                else:
                    actual = report('before-stateful-pool'+suffix)
                for r in actual['subsets'].values():
                    self.assertEqual((r['total'],r['exact'],r['errors']),(4,0,4))
                    failure, = r['first']['native']['failures']
                    self.assertEqual(failure[0],'AttributeError')
                    self.assertIn(method,failure[1][0])
            self.assertEqual(len(distinct),total)

    def test_reusable_is_not_consumed(self):
        history = list(law.pool(2,0,1))
        _,p,_ = history[1]
        history[1] = ('after',dict(p,mode='reuse'),None)
        actual, = law.execute([history],'-I')
        self.assertEqual(actual[1]['calls'][0]['sizes'],[2,2,0,0])
        with self.assertRaisesRegex(ValueError,'candidate'):
            law.verify_pool(history,actual)

    def test_rejected_winner(self):
        history = list(law.search(2,0,1))
        actual, = law.execute([history],'-I')
        self.assertEqual(actual[2]['calls'][10:],[64,129978,129979,129981])
        self.assertEqual(actual[3]['calls'][10:],[220065,220066,220064,3937])
        # Promote the rejected score while keeping the rest of the event consistent.
        stale = actual[2]
        stale['calls'][11] = 220065
        event = stale['events'][11]
        event[1] = 'gave_up'
        event[2]['x_1'] = event[3][0]['value'] = 220065
        event[4]['target:reading'] = 220065.0
        with self.assertRaisesRegex(ValueError,'budget'):
            law.verify_search(history,actual)

    def test_edited_recordings(self):
        import json
        distinct = set()
        for seed,suffix in [(1532101,''),(1532259,'-fresh')]:
            batch = law.run(law.edits,seed)
            self.assertEqual(batch,report('public-edits'+suffix))
            for row in batch['examples']:
                distinct.update(json.dumps(p,sort_keys=True) for _,p,_ in law.edits(**row))
            self.assertEqual(len(batch['subsets']),24)
            for name,r in batch['subsets'].items():
                self.assertEqual(r['total'],4)
                self.assertEqual(r['exact'],0 if name in ('tree-small','alphabet','category') else 4)
                self.assertEqual(r.get('errors',0),4 if name=='category' else 0)
        self.assertEqual(len(distinct),168)

    def test_pre_shrink_tape_control(self):
        history = list(law.edits(2,0,1))
        probes = {step:p for step,p,_ in history}
        for shape in ['sample','tree']:
            changed = []
            for step,p,expected in history:
                if step==shape+'-small-edit':
                    p = dict(p,blob=probes[shape+'-raw-edit']['blob'])
                changed.append((step,p,expected))
            observed, = law.execute([changed],'-I')
            with self.assertRaisesRegex(ValueError,shape+'-small-edit'):
                law.verify_edits(changed,observed)

    def test_normalizing_hides_failure(self):
        import unicodedata
        history = list(law.edits(2,0,1))
        outputs, = law.execute([history],'-I')
        values = [x for (name,_,_),run in zip(history,outputs,strict=True)
                  if name=='category' for x, in run['calls']]
        self.assertEqual(values[-1],'e\u0301')
        self.assertTrue(any(not unicodedata.is_normalized('NFC',v) for v in values))
        category = next(p for name,p,_ in history if name=='category')
        control, = law.execute([[('normalize',dict(category,normalize=True),None)]],'-I')
        self.assertEqual(control[0]['calls'],[[''],['eé']])
        self.assertEqual(control[0]['failures'],[])

    def test_interactions(self):
        for campaign,count in [(law.visibility,11),(law.persistence,21),(law.rounding,18)]:
            distinct = set()
            for seed,suffix in [(1533101,''),(1533259,'-fresh')]:
                batch = law.run(campaign,seed)
                self.assertEqual(batch,report('public-'+campaign.__name__+suffix))
                self.assertEqual(len(batch['subsets']),count)
                for row in batch['examples']:
                    distinct.add(row['k'])
                if campaign==law.rounding:
                    batch = report('before-search-rounding'+suffix)
                for name,r in batch['subsets'].items():
                    replay = name.endswith(('-exact','-miss','-rounded'))
                    self.assertEqual(r['total'],4)
                    self.assertEqual(r['exact'],4 if campaign==law.visibility or replay else 0)
                    if campaign==law.rounding and not replay:
                        self.assertEqual(r['errors'],4)
                    if name.endswith('-empty'):
                        self.assertEqual(r['unreached'],4)
            self.assertEqual(len(distinct),7)

    def test_hidden_final(self):
        history = list(law.visibility(7))
        results, = law.execute([history],'-I')
        self.assertEqual(results[0]['events'][0][0],None)
        self.assertEqual(results[0]['failures'],[['ValueError',['7']]])
        self.assertEqual(results[-1]['failures'],[['ValueError',['0']]])
        self.assertEqual(law.difference(history[0][2],dict(results[0],events=[]))[0],'.events.length')

    def test_numeric_reuse_mutation(self):
        history = list(law.persistence(2))
        results, = law.execute([history],'-I')
        runs = {name:r for (name,_,_),r in zip(history,results,strict=True)}
        carry = runs['carry-reveal']
        self.assertEqual(carry['calls'][:2],[256,255])
        self.assertEqual(runs['next-reveal']['calls'][:2],[256,257])
        self.assertEqual(runs['continue-narrow']['calls'],carry['calls'])
        self.assertNotEqual(runs['continue-narrow']['failures'],carry['failures'])
        numeric = dict(carry,calls=[255,256]+carry['calls'][2:])
        self.assertEqual(law.difference(history[1][2],numeric)[0],'.calls[0]')

    def test_wrong_tie_direction(self):
        history = list(law.rounding(2))
        results, = law.execute([history],'-I')
        run = next(r for (name,_,_),r in zip(history,results,strict=True) if name=='up-32-probe')
        run['calls'][-1] = run['events'][-1][2]['x_1'] = 2**24+2
        run['events'][-1][4]['target:gap'] = 0
        with self.assertRaisesRegex(ValueError,'precision'):
            law.verify_rounding(history,results)

    def test_control_flow(self):
        for campaign,count in [(law.accounting,5),(law.health,8),(law.repeat,6)]:
            for seed,suffix in [(1534101,''),(1534259,'-fresh')]:
                batch = law.run(campaign,seed)
                self.assertEqual(batch,report('public-'+campaign.__name__+suffix))
                if campaign==law.accounting:
                    batch = report('before-summary-accounting'+suffix)
                self.assertEqual(len(batch['subsets']),count)
                for name,r in batch['subsets'].items():
                    self.assertEqual(r['total'],4)
                    self.assertEqual(r['exact'],4 if name in ('at','exhaust') else 0)
                    if campaign==law.repeat:
                        self.assertEqual(r['errors'],4)
                        self.assertIn('new_repeat',r['first']['native']['failures'][0][1][0])
                    if campaign==law.accounting:
                        self.assertEqual(r['first']['field'],'.events.length')
                        self.assertEqual(r['first']['original']['events'][:-1],r['first']['native']['events'])

    def test_overrun_is_not_rejection(self):
        history = list(law.health(2))
        outputs, = law.execute([history],'-I')
        self.assertEqual([len(r['calls']) for r in outputs],[1,29,127,459,29,29,2,50])
        outputs[1]['events'][0][2] = 1
        with self.assertRaisesRegex(ValueError,'abandonment'):
            law.verify_health(history,outputs)

    def test_rejected_step_is_essential(self):
        history = list(law.repeat(2,4))
        results, = law.execute([history],'-I')
        self.assertEqual(results[2]['calls'],[[[0,2],[2]]])
        self.assertEqual(results[3]['calls'],[[[0,2],[0,2]]])
        self.assertEqual(results[4]['failures'],[['DidNotReproduce',[]]])
        results[2] = results[3]
        with self.assertRaisesRegex(ValueError,'assumption'):
            law.verify_repeat(history,results)

    def test_duplicate_label(self):
        history = list(law.accounting(2))
        results, = law.execute([history],'-I')
        ordinary,early,reverse,collision,hidden = [r['events'] for r in results]
        self.assertEqual(ordinary[-1],reverse[-1])
        self.assertEqual(ordinary[-1],early[-1])
        self.assertNotEqual(ordinary[0],early[0])
        self.assertEqual(hidden,[ordinary[-1]])
        rows = collision[-1][1]
        self.assertEqual(sum(s.startswith('* reading:') for s in rows),2)
        rows.remove('* reading: 100.0% of test cases')
        self.assertIsNotNone(law.difference(history[3][2],results[3]))

    def test_collections(self):
        for campaign,count in [(law.projections,17),(law.iterator,6)]:
            for seed,suffix in [(1535101,''),(1535259,'-fresh')]:
                batch = law.run(campaign,seed)
                self.assertEqual(batch,report('public-'+campaign.__name__+suffix))
                self.assertEqual(len(batch['subsets']),count)
                for name,r in batch['subsets'].items():
                    self.assertEqual(r['total'],4)
                    self.assertEqual(r['exact'],0 if name=='shrink' else 4)
                    if name=='shrink':
                        a,b = (r['first'][side] for side in ('original','native'))
                        self.assertEqual(a['hints'],b['hints'])
                        self.assertEqual([len(a['calls']),len(b['calls'])],[31,13])

    def test_key_edits(self):
        history = list(law.projections(2,0,1))
        results, = law.execute([history],'-I')
        runs = {name:r['calls'][0] for (name,_,_),r in zip(history,results,strict=True)}
        self.assertEqual(runs['ab'][-2:],[['list',[0,3]],['suffix',0]])
        self.assertEqual(runs['joint'][-2:],[['list',[0,2]],['suffix',1]])
        self.assertEqual(runs['duplicate'][-2],runs['edit'][-2])
        self.assertNotEqual(runs['duplicate'][-1],runs['edit'][-1])
        self.assertEqual(runs['cut'][-1][0],'dict')
        self.assertEqual(runs['edit-cut'][-1][0],'suffix')
        _,p,expected = history[0]
        mutant, = law.execute([[('early',dict(p,premature=True),None)]],'-I')
        self.assertEqual(mutant[0]['failures'],[['DidNotReproduce',[]]])
        self.assertEqual(mutant[0]['calls'],[runs['ab'][:-2]+[['a',0],['b',0]]]*4)
        self.assertIsNotNone(law.difference(expected,mutant[0]))
        # Consume a value on the duplicate key.
        broken = runs['duplicate'][:3]+[['value',1]]+runs['duplicate'][3:]
        self.assertEqual(law.difference(runs['duplicate'],broken)[0],'[3][0]')

    def test_live_iterator_snapshot(self):
        history = list(law.iterator(2,5))
        results, = law.execute([history],'-I')
        r = results[0]
        r['events'][-1][2]['stream_1'] = r['calls'][-1][1]
        with self.assertRaisesRegex(ValueError,'snapshot'):
            law.verify_iterator(history,results)

    def test_generated_duplicate(self):
        p = dict(chain=['dict'],base=0,seed=0,budget=1,phases=['generate'],fail_at=2)
        duplicate = next(q for name,q,_ in law.projections(2,0,1) if name=='duplicate')
        for flag in ['-I','-S']:
            history = [('draw',p,None),('saved',dict(p,recording=0),None)]
            (draw,saved), = law.execute([history],flag)
            self.assertEqual(draw['hints'],[duplicate['blob']])
            self.assertEqual(saved['calls'],draw['calls'][:1])
            self.assertEqual(saved['failures'],[['ValueError',['2']]])

    def test_numeric_conversion(self):
        for campaign,count in [(law.omitted,37),(law.scores,16)]:
            for seed,suffix in [(1536101,''),(1536259,'-fresh')]:
                batch = law.run(campaign,seed)
                self.assertEqual(batch,report('public-'+campaign.__name__+suffix))
                self.assertEqual(len(batch['subsets']),count)
                if campaign==law.scores:
                    batch = report('before-search-scores'+suffix)
                for name,r in batch['subsets'].items():
                    scored = campaign==law.scores and name not in (
                        'tied-replay','changed','remote-replay','reject','without-score','plain-reject')
                    self.assertEqual(r['total'],4)
                    self.assertEqual(r['exact'],0 if scored else 4)
                    if scored:
                        self.assertEqual(r['errors'],4)
                        self.assertIn('target',r['first']['native']['failures'][0][1][0])

    def test_symmetric_bound_mutation(self):
        history = list(law.omitted(2,0,1))
        name,p,expected = next(item for item in history if item[0]=='zero-negative-hit')
        altered = (name,dict(p,far=1-2**127),expected)
        baseline,mutant = law.execute([[(name,p,expected),altered]],'-I')[0]
        self.assertEqual(baseline,expected)
        self.assertEqual(mutant['calls'],[[['parent',0],['test',1]]]*4)
        self.assertEqual(mutant['failures'],[['DidNotReproduce',[]]])

    def test_score_rounding_boundary(self):
        history = list(law.scores(2,0,1))
        outputs, = law.execute([history],'-I')
        runs = {name:r for (name,_,_),r in zip(history,outputs,strict=True)}
        self.assertEqual(runs['tie']['calls'][10:],[0,1])
        self.assertEqual(runs['up']['calls'][10:12],[220065,220066])
        self.assertEqual(runs['unit']['calls'][10]-2**200,18598378766165)
        self.assertEqual(runs['midpoint']['calls'][10]-2**200,0)
        self.assertEqual(runs['disqualify']['calls'][11]-2**200,759977847)
        self.assertEqual(runs['overflow']['failures'][0][0],'OverflowError')
        # Preserve the predicate and all inputs. Treat a rounded tie as an exact improvement.
        outputs[[name for name,_,_ in history].index('midpoint')] = runs['unit']
        with self.assertRaisesRegex(ValueError,'midpoint'):
            law.verify_scores(history,outputs)

    def test_frontier(self):
        for seed,suffix in [(1538211,''),(1538517,'-fresh')]:
            actual = law.run(law.frontier,seed)
            self.assertEqual(actual,report('public-frontier'+suffix))
            actual = report('before-search-frontier'+suffix)
            self.assertEqual(len(actual['subsets']),8)
            for r in actual['subsets'].values():
                self.assertEqual((r['total'],r['errors'],r['exact']),(4,4,0))
                self.assertIn('target',r['first']['native']['failures'][0][1][0])

    def test_discovery_seeds(self):
        for outer,k,seed,budget in [(1538211,1719,12053,7),(1538517,823,392,13),
                (1538863,4038,57,19),(1539101,1024,7,6),(1539803,1726,506,7)]:
            row = dict(k=k,seed=seed,budget=budget)
            self.assertIn(row,law.examples(outer))
            self.assertFalse(law.interior(k,seed,budget,law.scores))
            history = list(law.frontier(**row))
            self.assertIn(seed,[p['seed'] for _,p,_ in history])
            results, = law.execute([history],'-I')
            law.verify_frontier(history,results)
            native, = law.execute([history],'-S')
            self.assertIsNone(law.difference(results,native))
            self.assertEqual(results[5]['calls'][4]-history[5][1]['lo'],1)
            # Treat the last repeated proposal as fresh generation.
            results[3]['events'][14][0] = 'generate'
            with self.assertRaisesRegex(ValueError,'near-finish'):
                law.verify_frontier(history,results)
            for campaign in [law.search,law.scores]:
                histories = [list(campaign(**r)) for r in law.examples(outer,campaign)]
                self.assertEqual(len(histories),4)
                outputs = law.execute(histories,'-I')
                self.assertIsNone(law.difference(outputs,law.execute(histories,'-S')))
                verify = law.verify_search if campaign==law.search else law.verify_scores
                for h,r in zip(histories,outputs,strict=True):
                    verify(h,r)

    def test_exception_histories(self):
        for campaign,count in [(law.identity,24),(law.confirmation,25),(law.signals,6)]:
            for seed,suffix in [(1541101,''),(1541259,'-fresh')]:
                batch = law.run(campaign,seed)
                self.assertEqual(batch,report('public-'+campaign.__name__+suffix))
                if campaign == law.confirmation:
                    batch = report('before-stateful-confirmation'+suffix)
                self.assertEqual(len(batch['subsets']),count)
                for name,r in batch['subsets'].items():
                    self.assertEqual(r['total'],4)
                    if campaign==law.identity:
                        passed = name.startswith(('same-','mask-','saved-','ascending-','duplicate-'))
                        self.assertEqual(r.get('unreached',0),4 if name=='captured' else 0)
                    elif campaign==law.signals:
                        passed = name!='nested'
                    else:
                        passed = name in ('type-7','site-7','initial','replacement','repair')
                        if not passed:
                            self.assertEqual(r['errors'],4)
                            b = r['first']['native']
                            if name.startswith('graph-'):
                                self.assertEqual(b['calls'],[])
                                self.assertEqual(b['failures'],[['ValueError',['expected raw blob']]])
                            else:
                                self.assertEqual(b['failures'][0][0],'NameError')
                                self.assertIn('Flaky',b['failures'][0][1][0])
                    self.assertEqual(r['exact'],4 if passed else 0)

    def test_group_order_and_context(self):
        history = list(law.identity(2,0,1))
        results, = law.execute([history],'-I')
        runs = {name:r for (name,_,_),r in zip(history,results,strict=True)}
        self.assertEqual(runs['hidden-upper']['hints'],[law.canonical((1,)),law.canonical((0,))])
        self.assertEqual(runs['captured'],runs['saved-both'])
        self.assertEqual(runs['duplicate-fix-lower']['calls'],[0]*8+[1])
        # Ignore context when a cause was explicitly suppressed.
        hidden = next(e for name,p,e in history if name=='hidden-upper')
        self.assertIsNotNone(law.difference(hidden,runs['mask-upper']))
        # Flattening one extra group loses a distinct origin.
        wrapped = next(e for name,p,e in history if name=='wrap-upper')
        self.assertIsNotNone(law.difference(wrapped,runs['same-upper']))
        self.assertEqual(runs['repeat-upper']['failures'][0][1][0][1][2],['ValueError',['1']])

    def test_replay_budget_changes_with_recording(self):
        history = list(law.confirmation(2,0,1))
        # Substitute the ordinary hint for a graph with the same first integer.
        altered = [(name,dict(p,blob=law.canonical((0,))),expected)
                   for name,p,expected in history if name in ('graph-last','graph-diverge')]
        results, = law.execute([altered],'-I')
        for (_,_,expected),result in zip(altered,results,strict=True):
            self.assertEqual(law.difference(expected,result)[0],'.calls.length')
            self.assertEqual(result['calls'],[0]*4)
            self.assertEqual(result['failures'],[['DidNotReproduce',[]]])

    def test_group_control_order(self):
        history = list(law.signals(2,0,1))
        results, = law.execute([history],'-I')
        mixed,nested,original,reverse,reject,invalid = results
        self.assertEqual(mixed['hints'],nested['hints'])
        self.assertNotEqual(mixed['calls'],nested['calls'])
        self.assertNotEqual(original['failures'],reverse['failures'])
        self.assertEqual(reject['calls'],[1]*4)
        self.assertEqual(invalid['calls'],[1])
        self.assertEqual(invalid['failures'],[['InvalidArgument',['bad']]])

    def test_graph_edits(self):
        for seed,suffix in [(1542101,''),(1542259,'-fresh')]:
            batch = law.run(law.walks,seed)
            self.assertEqual(batch,report('public-walks'+suffix))
            batch = report('before-stateful-walks'+suffix)
            self.assertEqual(len(batch['subsets']),66)
            for name,r in batch['subsets'].items():
                self.assertEqual(r['total'],4)
                if name.startswith('flat-'):
                    self.assertEqual(r['exact'],4)
                else:
                    self.assertEqual((r['exact'],r['errors']),(0,4))
                    actual = r['first']['native']
                    if name.startswith('graph-save-'):
                        self.assertEqual(actual['failures'][0][0],'NameError')
                    else:
                        self.assertEqual(actual['calls'],[])
                        self.assertEqual(actual['failures'],[['ValueError',['expected raw blob']]])

    def test_graph_controls(self):
        history = list(law.walks(2,0,1))
        results, = law.execute([history],'-I')
        runs = {name:r['calls'] for (name,_,_),r in zip(history,results,strict=True)}
        self.assertNotIn([1,2,4,6,'end'],runs['graph-save-bridge'])
        self.assertEqual(runs['graph-bridge-1246'],[[1,2,4,6,'end']])
        self.assertEqual(runs['flat-bridge-1246'],[[1,2,4,5,'end']])
        self.assertEqual(runs['graph-apart-126'],[[1,2]]*29)
        self.assertEqual(runs['graph-discard'],[[]]*29)
        self.assertEqual(runs['graph-earlier'],[[3,True]]*29)
        self.assertEqual(runs['graph-later'],[[3,False,True,7,'end']])
        self.assertEqual(runs['graph-parent'],[['clone']*3+[2,1]]*29)
        self.assertEqual(runs['flat-parent'],[['clone']*3]*4)
        # Substitute ordinary hints, retaining the edited program.
        by_name = {name:p for name,p,_ in history}
        changes = []
        for name,p,expected in history:
            if name in ('graph-bridge-1246','graph-between','graph-omit','graph-unused'):
                flat = by_name[name.replace('graph-','flat-')]
                changes.append((name,dict(p,blob=flat['blob']),expected))
        self.assertEqual(len(changes),4)
        outputs, = law.execute([changes],'-I')
        for (name,_,expected),actual in zip(changes,outputs,strict=True):
            self.assertIsNotNone(law.difference(expected,actual),name)

    def test_rule_histories(self):
        for campaign,count in [(law.rules,17),(law.attempts,13)]:
            for seed,suffix in [(1543101,''),(1543259,'-fresh')]:
                batch = law.run(campaign,seed)
                self.assertEqual(batch,report('public-'+campaign.__name__+suffix))
                batch = report('before-stateful-'+campaign.__name__+suffix)
                self.assertEqual(len(batch['subsets']),count)
                for r in batch['subsets'].values():
                    self.assertEqual((r['total'],r['errors'],r['exact']),(4,4,0))
                    failure, = r['first']['native']['failures']
                    self.assertEqual(failure[0],'AttributeError')
                    self.assertIn('new_state_machine',failure[1][0])

    def test_replay_preserves_rule_choices(self):
        steps = list(law.rules(2,0,1))
        outputs, = law.execute([steps],'-I')
        rows = {name:r['calls'][0] for (name,_,_),r in zip(steps,outputs,strict=True)}
        self.assertEqual(rows['weighted'],rows['swap'])
        self.assertNotEqual(rows['reversed'],rows['swap'])
        self.assertEqual(rows['none']['accepted'],0)
        self.assertEqual(rows['none']['suffix'],2)
        self.assertNotIn('suffix',rows['early'])
        self.assertEqual(rows['sampled-toggle']['probes'],[0,1,2,2])
        self.assertEqual(rows['always-toggle']['probes'],[0,1])
        self.assertNotIn('end',rows['always-toggle'])
        self.assertTrue(rows['always-repair']['end'])
        # Ignore always_run when interpreting an edited tape.
        _,q,r = next(step for step in steps if step[0]=='sampled-toggle')
        mutant, = law.execute([[('unchanged',dict(q,always=False),None)]],'-I')
        self.assertEqual(mutant[0]['failures'],[['ValueError',['1']]])
        self.assertEqual(r['failures'],[['ValueError',['2']]])

    def test_attempt_cap_mutation(self):
        steps = {name:(p,r) for name,p,r in law.attempts(2,0,1)}
        p,at = steps['at']
        _,never = steps['never']
        self.assertEqual(at['hints'],never['hints'])
        self.assertEqual(len(at['events'][0][3]),4910)
        self.assertEqual(at['calls'][0]['path'].count('A'),659)
        self.assertEqual(at['calls'][0]['suffix'],5)
        self.assertEqual(steps['before'][1]['calls'][0]['suffix'],8)
        self.assertEqual([law.machine_witness(r)['event_counts'][0]['discarded']
                          for r in [at,never]],[999,1000])
        # A bound of ten attempts per step from the start would stop too soon.
        self.assertGreater(len(at['calls'][0]['path']),10*p['steps'])
        # Continuing until the requested step count after late success is also wrong.
        q,late = steps['late-cap']
        self.assertEqual(late['calls'][0]['accepted'],1)
        self.assertEqual(len(late['calls'][0]['path']),10*q['steps']+1)
        self.assertNotIn('suffix',steps['cut'][1]['calls'][0])
        self.assertEqual(steps['extend'][1]['calls'][0]['suffix'],8)

    def test_summary_repair(self):
        for name in 'handoff listeners reentrant wrappers accounting wire'.split():
            for suffix in ('','-fresh'):
                old = report('before-summary-'+name+suffix)
                prefix = 'before-files-' if name=='wire' else 'public-'
                new = report(prefix+name+suffix)
                for key in ('law','seed','examples','hegeltest','libhegel'):
                    self.assertEqual(old[key],new[key])
                self.assertEqual(list(old['subsets']),list(new['subsets']))
                for step,r in new['subsets'].items():
                    passed = name!='wire' or step=='callback-replay'
                    self.assertEqual((r['total'],r['exact']),(4,4 if passed else 0),(name,step))
                    self.assertEqual(r.get('unreached',0),0)
                    self.assertGreaterEqual(r['exact'],old['subsets'][step]['exact'])
                    if name=='wire':
                        self.assertEqual(r['same_execution'],4)
                        if not passed:
                            self.assertEqual(r['first']['native']['files'][::2],[0,0])

    def test_handoff(self):
        for seed,suffix in [(1601101,''),(1601259,'-fresh')]:
            batch = law.run(law.handoff,seed)
            self.assertEqual(batch,report('public-handoff'+suffix))
            batch = report('before-summary-handoff'+suffix)
            self.assertEqual(len(batch['subsets']),17)
            for r in batch['subsets'].values():
                self.assertEqual((r['exact'],r['total']),(0,4))
                self.assertFalse(any('Hegel Statistics' in event[-1] for event in r['first']['native']['events']))

    def test_handoff_mutations(self):
        steps = list(law.handoff(2,0,1))
        rows, = law.execute([steps],'-I')
        by_name = {name:r for (name,_,_),r in zip(steps,rows,strict=True)}
        raised = by_name['raise-6-fail']
        self.assertEqual(raised['hints'],['AAEAAAAACgEAAAAH'])
        self.assertEqual([e[0] for e in raised['events']],['old','error','new'])
        self.assertEqual(raised['events'][0][-1][-1]['ordinal'],6)
        self.assertIn('* ordinal: count 1, min 1, median 1, mean 1.00, p90 1, max 1',
                      raised['events'][-1][-1][-1])
        self.assertEqual(by_name['global-1-repair']['calls'],[7]*4)
        for source,edit in [('parent-5-fail','parent-6-fail'),('global-6-fail','parent-6-fail'),
                            ('local-6-fail','delivery-6-fail'),('raise-6-fail','delivery-6-fail'),
                            ('global-6-abort','global-6-fail'),('none-1-fail','none-5-fail')]:
            self.assertIsNotNone(law.difference(by_name[source]['events'],by_name[edit]['events']))

    def test_listener_histories(self):
        for seed,suffix in [(1544101,''),(1544259,'-fresh')]:
            batch = law.run(law.listeners,seed)
            self.assertEqual(batch,report('public-listeners'+suffix))
            batch = report('before-summary-listeners'+suffix)
            self.assertEqual(len(batch['subsets']),10)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['exact'],r['total']),(0,4))
                same = name.startswith(('child-','parent-','delivery-'))
                self.assertEqual(r['without_statistics'],4 if same else 0)

    def test_listener_mutations(self):
        steps = list(law.listeners(2,1,2))
        outputs, = law.execute([steps],'-I')
        cases = {name:(p,r) for (name,p,_),r in zip(steps,outputs,strict=True)}
        # Execute changed schedules and predicates against the old expectation.
        for source,other in [('child-pass','parent-pass'),('body-fail','delivery-fail'),
                             ('raise-fail','delivery-fail'),('raise-fail','raise-pass')]:
            self.assertNotEqual(law.without_statistics(cases[source][1]),
                                law.without_statistics(cases[other][1]))
        p,expected = cases['child-fail']
        for edit in [dict(copies=1),dict(copies=3),dict(threshold=3)]:
            actual, = law.execute([[('edit',dict(p,**edit),None)]],'-I')[0]
            self.assertNotEqual(law.without_statistics(expected),law.without_statistics(actual))
        self.assertEqual([e[0] for e in expected['events'] if e[2]=='global'],
                         ['first']*3+['child']*3)
        self.assertEqual([e[0] for e in expected['events'] if e[2]=='local' and e[0]=='outside'],
                         ['outside']*3)
        raised = cases['raise-fail'][1]
        self.assertEqual(raised['calls'][-4:],[['repair',2]]*4)
        self.assertEqual(raised['failures'],[['ValueError',['2']],['DidNotReproduce',[]]])

    def test_nested_listener_histories(self):
        for seed,suffix in [(1544101,''),(1544259,'-fresh')]:
            batch = law.run(law.reentrant,seed)
            self.assertEqual(batch,report('public-reentrant'+suffix))
            batch = report('before-summary-reentrant'+suffix)
            self.assertEqual(len(batch['subsets']),12)
            for name,r in batch['subsets'].items():
                missed = '-summary-' in name
                self.assertEqual((r['exact'],r['total']),(0,4))
                self.assertEqual(r.get('unreached',0),4 if missed else 0)
                self.assertEqual(r['without_statistics'],4 if not missed and name.endswith('pass') else 0)

    def test_nested_listener_ownership(self):
        steps = list(law.reentrant(2,0,1))
        outputs, = law.execute([steps],'-I')
        cases = {name:r for (name,_,_),r in zip(steps,outputs,strict=True)}
        same = cases['same-generate-fail']
        self.assertEqual(same['hints'][0][1],same['hints'][1][1])
        self.assertEqual([h[0] for h in same['hints']],['inner','outer'])
        longer = cases['longer-generate-fail']
        self.assertNotEqual(longer['hints'][0][1],longer['hints'][1][1])
        for change in ('same-final-fail','same-summary-fail','same-generate-pass','longer-generate-fail'):
            self.assertNotEqual(same['calls'],cases[change]['calls'])
        # Moving the nested call to the summary leaves the draw schedule unchanged.
        final = cases['same-final-fail']
        summary = cases['same-summary-fail']
        self.assertEqual(final['calls'],summary['calls'])
        self.assertNotEqual(final['events'],summary['events'])
        edited = dict(same,hints=list(reversed(same['hints'])))
        self.assertIsNotNone(law.difference(same,edited))

    def test_target_generation_repair(self):
        names = ('masking','search','competition','cadence','octets','suffix','scores','frontier','rounding')
        for suffix in ('','-fresh'):
            for name in names:
                before = report('before-search-'+name+suffix)
                after = report('public-'+name+suffix)
                for key in ('seed','examples','law','hegeltest','libhegel'):
                    self.assertEqual(before[key],after[key])
                self.assertEqual(before['subsets'].keys(),after['subsets'].keys())
                for step,old in before['subsets'].items():
                    with self.subTest(name=name,subset=step,seed=after['seed']):
                        self.assertEqual(old['total'],4)
                        self.assertEqual(after['subsets'][step],dict(total=4,exact=4))

    def test_masking(self):
        for seed,suffix in [(1598101,''),(1598259,'-fresh')]:
            batch = law.run(law.masking,seed)
            self.assertEqual(batch,report('public-masking'+suffix))
            batch = report('before-search-masking'+suffix)
            self.assertEqual(len(batch['subsets']),16)
            for name,r in batch['subsets'].items():
                replay = name.endswith(('-replay','-repair'))
                self.assertEqual((r['total'],r['exact'],r.get('errors',0)),
                                 (4,4,0) if replay else (4,0,4))

    def test_masking_controls(self):
        from copy import deepcopy
        steps = list(law.masking(2,0,1))
        original, = law.execute([steps],'-I')
        runs = {name:r for (name,_,_),r in zip(steps,original,strict=True)}
        self.assertEqual(runs['named-before'],runs['named-after'])
        reset = runs['named-reset']
        self.assertEqual(reset['calls'],[0]+[79]*6)
        self.assertEqual([e[-1]['target:x'] for e in reset['events']],[-7.,79.,79.])
        self.assertEqual(reset['hints'],['AAIAAAAACgEAAABPBQAAAAA='])
        self.assertEqual(runs['named-repair']['calls'],[79]*4)
        for i,value in [(0,1e10),(0,-3.),(1,-7.),(2,-7.)]:
            mutant = deepcopy(reset)
            mutant['events'][i][-1]['target:x'] = value
            self.assertIsNotNone(law.difference(reset,mutant))

    def test_reservations(self):
        labels, depths, flags = set(), set(), set()
        for seed,suffix in [(1597101,''),(1597285,'-fresh'),(1597259,'-extra')]:
            batch = law.run(law.reservations,seed)
            self.assertEqual(batch,report('public-reservations'+suffix))
            self.assertEqual(len(batch['subsets']),12)
            for r in batch['subsets'].values():
                self.assertEqual(r,dict(total=4,exact=4))
            for row in batch['examples']:
                _,p,expected = next(law.reservations(**row))
                labels.add(p['reservations'][0][2])
                depths.add(p['levels'])
                flags.add(expected['calls'][0][-1])
        self.assertEqual((len(labels),depths,flags),(4,{1,2,3},{True,False}))

    def test_before_target_replay(self):
        for name,gained in [('reservations',12),('competition',4),('scores',4)]:
            for suffix in ('','-fresh','-extra') if name=='reservations' else ('','-fresh'):
                before = report('before-target-'+name+suffix)
                after = report(('public-' if name=='reservations' else 'before-search-')+name+suffix)
                for k in ('examples','seed','law','hegeltest','libhegel'):
                    self.assertEqual(before[k],after[k])
                self.assertEqual(before['subsets'].keys(),after['subsets'].keys())
                changes = 0
                for step,r in before['subsets'].items():
                    current = after['subsets'][step]
                    if r!=current:
                        changes += 1
                        self.assertEqual((r['total'],r['exact'],r['errors']),(4,0,4))
                        self.assertIn("no attribute 'target'",r['first']['native']['failures'][0][1][0])
                        self.assertEqual(current,dict(total=4,exact=4))
                self.assertEqual(changes,gained)

    def test_reservation_mutations(self):
        steps = list(law.reservations(3,0,1))
        observed, = law.execute([steps],'-I')
        for (name,_,expected),actual in zip(steps,observed,strict=True):
            self.assertEqual(actual,expected)
            trace = actual['calls'][0]
            # Simulate checking duplicates before finiteness, or independent clone labels.
            for i,value in [(2,trace[3]),(3,None),(5,trace[4])]:
                edited = trace.copy()
                edited[i] = value
                self.assertIsNotNone(law.difference(expected,dict(actual,calls=[edited]+actual['calls'][1:])))
            if name.endswith('-repair'):
                self.assertEqual(len(actual['calls']),4)
                self.assertIsNotNone(law.difference(expected,dict(actual,calls=actual['calls'][:1])))

    def test_competing_targets(self):
        for seed,suffix in [(1545101,''),(1545259,'-fresh')]:
            batch = law.run(law.competition,seed)
            self.assertEqual(batch,report('public-competition'+suffix))
            batch = report('before-search-competition'+suffix)
            self.assertEqual(len(batch['subsets']),22)
            for name,r in batch['subsets'].items():
                replay = name.startswith(('hit-','handoff-'))
                self.assertEqual((r['total'],r['exact'],r.get('errors',0)),
                                 (4,4,0) if replay else (4,0,4))
                if not replay:
                    self.assertIn("no attribute 'target'",r['first']['native']['failures'][0][1][0])

    def test_competition_edits(self):
        steps = list(law.competition(2,0,1))
        outputs, = law.execute([steps],'-I')
        cases = {name:r for (name,_,_),r in zip(steps,outputs,strict=True)}
        self.assertEqual(cases['transfer'],cases['declaration'])
        self.assertEqual(cases['reject']['calls'],cases['omit']['calls'])
        self.assertNotEqual(cases['reject']['events'],cases['omit']['events'])
        self.assertEqual(cases['hit']['hints'],[law.canonical((220067,))])
        self.assertFalse(cases['miss']['hints'])
        self.assertEqual(cases['handoff']['hints'],[law.canonical((1,))])
        self.assertFalse(cases['short']['hints'])
        for name in ['hit','handoff']:
            self.assertEqual(cases[name+'-single'],cases[name+'-plain'])
            self.assertEqual(cases[name+'-repair'],cases[name+'-plain-repair'])
            self.assertEqual(len(cases[name+'-repair']['calls']),4)
        # Mutate the actual program. Merging Unicode equivalents must
        # collide. Moving the second peak or dropping its score loses the hit.
        p = next(p for name,p,_ in steps if name=='hit')
        (b,x),(a,y) = p['goals']
        edits = [dict(goals=[[a,x],[a,y]]),dict(goals=[[b,y],[a,x]]),
                 dict(omit=[b,x]),dict(budget=14)]
        changed, = law.execute([[('edit',dict(p,**edit),None) for edit in edits]],'-I')
        self.assertEqual(changed[0]['failures'][0][0],'InvalidArgument')
        for actual in changed:
            self.assertFalse(actual['hints'])
            self.assertIsNotNone(law.difference(cases['hit'],actual))

    def test_interleaved_targeting(self):
        for seed,suffix in [(1546101,''),(1546259,'-fresh')]:
            batch = law.run(law.cadence,seed)
            self.assertEqual(batch,report('public-cadence'+suffix))
            batch = report('before-search-cadence'+suffix)
            self.assertEqual(len(batch['subsets']),8)
            for name,r in batch['subsets'].items():
                plain = name in ('replay','repair')
                self.assertEqual((r['total'],r['exact'],r.get('errors',0)),
                                 (4,4,0) if plain else (4,0,4))
                if not plain:
                    self.assertIn("no attribute 'target'",r['first']['native']['failures'][0][1][0])

    def test_target_slice_edges(self):
        steps = list(law.cadence(2,0,1))
        outputs, = law.execute([steps],'-I')
        law.verify_cadence(steps,outputs)
        cases = {name:r for (name,_,_),r in zip(steps,outputs,strict=True)}
        def lengths(name):
            return [n for _,n,_,_ in law.cadence_witness(cases[name])['phases']]
        self.assertEqual(lengths('single'),[499,500])
        self.assertEqual(lengths('split'),[200]*5)
        self.assertEqual(lengths('tail'),[200]*5+[1])
        self.assertEqual(lengths('quarter'),[200,201,201,200,200,200,2,200,83,3,118])
        self.assertEqual(cases['reach']['calls'][:400],cases['cut']['calls'][:400])
        self.assertFalse(cases['cut']['hints'])
        self.assertEqual(cases['repair']['calls'],[448897693287285]*4)
        # Substitute one phase flag and one draw from the wrong schedule.
        # Both mutations keep the budget intact.
        p = cases['split']
        p['events'][400][0] = 'target'
        with self.assertRaisesRegex(ValueError,'split'):
            law.verify_cadence(steps,outputs)
        p['events'][400][0] = 'generate'
        p['calls'][400] = cases['reach']['calls'][400]
        with self.assertRaisesRegex(ValueError,'callback sequence'):
            law.verify_cadence(steps,outputs)

    def test_byte_target_histories(self):
        for seed,suffix in [(1547101,''),(1547259,'-fresh')]:
            batch = law.run(law.octets,seed)
            self.assertEqual(batch,report('public-octets'+suffix))
            batch = report('before-search-octets'+suffix)
            self.assertEqual(len(batch['subsets']),16)
            for name,r in batch['subsets'].items():
                replay = '-' in name
                self.assertEqual((r['total'],r['exact'],r.get('errors',0)),
                                 (4,4,0) if replay else (4,0,4))
                if not replay:
                    self.assertIn("no attribute 'target'",r['first']['native']['failures'][0][1][0])

    def test_byte_target_width(self):
        steps = list(law.octets(2,0,1))
        outputs, = law.execute([steps],'-I')
        rows = {name:(p,r) for (name,p,_),r in zip(steps,outputs,strict=True)}
        self.assertEqual(rows['carry'][1]['calls'][10:14],['ff','0100','0102','00ff'])
        self.assertEqual(rows['bounded'][1]['calls'][10:12],['ff','fe'])
        self.assertEqual(rows['empty'][1]['calls'][10:14],['','01','03','00'])
        # Replace two-byte 255 by the shortest encoding of the same integer.
        # The one-byte limit now admits it but the original predicate misses.
        import base64
        p = rows['carry-short'][0]
        compact = base64.b64encode(bytes.fromhex('00 01000000 03 01000000 ff')).decode()
        mutant = dict(p,blob=compact)
        for flag in ['-I','-S']:
            repaired,hit = law.execute([[('drop',mutant,None),
                                         ('match',dict(mutant,octets='ff'),None)]],flag)[0]
            self.assertEqual(repaired['calls'],['ff']*4)
            self.assertEqual(hit['calls'],['ff'])
            self.assertEqual(hit['failures'],[['ValueError',['ff']]])
        for name in ('carry','bounded','empty','padded'):
            self.assertEqual(rows[name][1]['hints'],[rows[name+'-replay'][0]['blob']])
            self.assertEqual(rows[name+'-short'][1]['calls'],[None]*4)
            self.assertEqual(rows[name+'-repair'][1]['calls'],rows[name+'-replay'][1]['calls']*4)

    def test_suffix_histories(self):
        for seed,tail in [(1548101,''),(1548261,'-fresh')]:
            batch = law.run(law.suffix,seed)
            self.assertEqual(batch,report('public-suffix'+tail))
            batch = report('before-search-suffix'+tail)
            self.assertEqual(len(batch['subsets']),12)
            for name,r in batch['subsets'].items():
                replay = name in ('replay','repair','ban','extend','retype')
                self.assertEqual((r['total'],r['exact'],r.get('errors',0)),
                                 (4,4,0) if replay else (4,0,4))
                if not replay:
                    self.assertIn("no attribute 'target'",r['first']['native']['failures'][0][1][0])

    def test_suffix_edits(self):
        steps = list(law.suffix(2,0,1))
        results, = law.execute([steps],'-I')
        rows = {name:(p,r) for (name,p,_),r in zip(steps,results,strict=True)}
        for name,third in [('grow',220064),('drop',220068),('flat',220068),
                           ('range',220068),('kind',220068)]:
            self.assertEqual(rows[name][1]['calls'][12][0],third)
        self.assertIs(rows['kind'][1]['calls'][11][1],True)
        self.assertIs(type(rows['range'][1]['calls'][11][1]),int)
        self.assertIsNotNone(law.difference(rows['kind'][1]['calls'][11],
                                            rows['range'][1]['calls'][11]))
        p,r = rows['reject']
        self.assertEqual(r['calls'][10:15],[[220065],[220066,5],[220068,5],[220066,5],[220066,6]])
        self.assertEqual(r['hints'],[rows['replay'][0]['blob']])
        self.assertEqual(rows['ban'][1]['calls'],rows['repair'][1]['calls'])
        self.assertNotEqual(rows['ban'][1]['completed'],rows['repair'][1]['completed'])
        self.assertEqual(rows['retype'][1]['calls'],[[220066]]*4)
        # Remove rejection, reduce the valid-case budget, or flatten the peak.
        edits = [dict(ban=None),dict(budget=13),dict(tie=True)]
        changed, = law.execute([[('edit',dict(p,**edit),None) for edit in edits]],'-I')
        for result in changed:
            self.assertEqual(result['hints'],[])
            self.assertNotIn([220066,6],result['calls'])
        self.assertEqual(changed[0],rows['accept'][1])

    def test_graph_minima(self):
        for seed,tail in [(1549101,''),(1549259,'-fresh')]:
            batch = law.run(law.minima,seed)
            self.assertEqual(batch,report('public-minima'+tail))
            self.assertEqual(len(batch['subsets']),27)
            for name,r in batch['subsets'].items():
                exact = name in ('flat-left','flat-repair')
                error = name.startswith('graph-') and not name.endswith('-save')
                self.assertEqual((r['total'],r['exact'],r.get('errors',0)),
                                 (4,4 if exact else 0,4 if error else 0))
                if error:
                    native = r['first']['native']
                    self.assertEqual(native['calls'],[])
                    self.assertEqual(native['failures'],[['ValueError',['expected raw blob']]])

    def test_replay_both_shrunk_paths(self):
        steps = list(law.minima(2,0,1))
        results, = law.execute([steps],'-I')
        rows = {name:(p,r) for (name,p,_),r in zip(steps,results,strict=True)}
        for variant,values,attempts in [('shared',[7,7],1),('apart',[3,7],29),
                                        ('shared-bound',[9,9],1),('apart-bound',[3,9],2)]:
            prefix = 'graph-'+variant+'-'
            saved = rows[prefix+'save'][1]
            self.assertEqual([rows[prefix+side][1]['calls'][0][0] for side in ('left','right')],values)
            self.assertEqual(rows[prefix+'repair'][0]['blob'],saved['hints'][0])
            self.assertEqual(len(rows[prefix+'shift'][1]['calls']),attempts)
            self.assertEqual(len(rows[prefix+'repair'][1]['calls']),29)
        # Merge both value addresses, and separately erase the stricter
        # bound. Replay each mutated recording under the original cutoffs.
        for old,new in [('apart','shared'),('apart-bound','apart')]:
            p,expected = rows['graph-'+old+'-shift']
            q = rows['graph-'+new+'-shift'][0]
            changed, = law.execute([[('mutant',dict(q,cutoffs=p['cutoffs']),None)]],'-I')[0]
            self.assertNotEqual(changed['failures'],expected['failures'])
        self.assertEqual(len(rows['flat-repair'][1]['calls']),4)

    def test_spine_histories(self):
        for seed,tail in [(1550101,''),(1550259,'-fresh')]:
            batch = law.run(law.spines,seed)
            self.assertEqual(batch,report('public-spines'+tail))
            self.assertEqual(len(batch['subsets']),19)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['total'],r['exact']),(4,4 if '-' in name else 0))

    def test_spine_replay_progress(self):
        steps = list(law.spines(2,0,1))
        results, = law.execute([steps],'-I')
        law.verify_spines(steps,results)
        rows = {name:(p,r) for (name,p,_),r in zip(steps,results,strict=True)}
        self.assertEqual(rows['right'][1]['hints'],rows['forced'][1]['hints'])
        self.assertNotEqual(rows['right'][1]['events'][-1],rows['forced'][1]['events'][-1])
        for name,n in [('one',0),('shallow',1),('two',2)]:
            r = rows['left-'+name][1]
            self.assertEqual(r['branches'],[n]*4)
            self.assertEqual(r['calls'],[[]]*4)
        for name,n in [('raise',2),('filter',1)]:
            self.assertEqual([len(c) for c in rows['left-'+name][1]['calls']],[n]*4)
        # Identical displayed trees hide different size decisions. Replay
        # the actual native witness in both engines before reducing its cap.
        p,original = rows['left']
        native, = law.execute([[steps[0]]],'-S')[0]
        self.assertEqual(original['calls'][-1],native['calls'][-1])
        self.assertNotEqual(original['hints'],native['hints'])
        edited = [('edit',dict(p,blob=r['hints'][0],leaves=n),None)
                  for r in (original,native) for n in (3,1)]
        for flag in ('-I','-S'):
            a,b,c,d = law.execute([edited],flag)[0]
            self.assertEqual(a,c)
            self.assertEqual(a['calls'],[original['calls'][-1]])
            self.assertEqual(b['branches'],[0]*4)
            self.assertEqual(d['branches'],[1]*4)
            self.assertEqual(b['failures'],d['failures'])
        # A change to forced metadata alone leaves the bytes intact.
        next(n for n in rows['forced'][1]['events'][-1][3] if n['was_forced'])['was_forced'] = False
        with self.assertRaises(ValueError):
            law.verify_spines(steps,results)

    def test_grammar_histories(self):
        for seed,tail in [(1551101,''),(1551259,'-fresh')]:
            batch = law.run(law.grammar,seed)
            self.assertEqual(batch,report('public-grammar'+tail))
            self.assertEqual(len(batch['subsets']),14)
            for name,r in batch['subsets'].items():
                raw = name=='fit-transport'
                self.assertEqual((r['total'],r['exact'],r.get('errors',0)),
                                 (4,4,0) if raw else (4,0,4))
                if not raw:
                    error, = r['first']['native']['failures']
                    self.assertEqual(error[0],'AttributeError')
                    self.assertIn('GrammarBuilder',error[1][0])

    def test_grammar_edits(self):
        steps = list(law.grammar(2,0,1))
        outputs, = law.execute([steps],'-I')
        rows = {name:(p,r) for (name,p,_),r in zip(steps,outputs,strict=True)}
        self.assertEqual(rows['fit'][1]['calls'][0],[['X',1]]*3)
        self.assertEqual(rows['fit-repeat'][1]['calls'],[[['X',1],['X',1],['X',0],'a🙂',0]])
        self.assertEqual(rows['fit-more'][1]['calls'],[[['X',1],'ae\u0301']]*4)
        self.assertEqual(rows['fit-compose'][1]['calls'],[[['X',1],'aé']]*4)
        self.assertEqual(rows['slots-order'][1],rows['slots-repeat'][1])
        self.assertEqual(rows['slots-wrapper'][1],rows['slots-repeat'][1])
        self.assertEqual(rows['slots-delimiter'][1]['calls'],[[]]*4)
        self.assertEqual(rows['slots-repeat'][1]['calls'][0][-2:],['A1:B6',4])
        self.assertEqual(rows['slots-remove'][1]['calls'][0][-2:],['A1:B6',6])
        self.assertEqual(rows['slots-move'][1]['failures'],[['ValueError',['6']]])
        # Replace the stored terminal marker by a different name of equal
        # length. Plain text still replays, grammar resolution must stop.
        from mixed_campaign import payload
        from wide_replay import envelope
        p = rows['fit-repeat'][0]
        raw = payload(p['blob'])
        edited = raw.replace('EXPLICIT_X'.encode('utf-32le'),'EXPLICIT_Y'.encode('utf-32le'))
        self.assertNotEqual(raw,edited)
        q = dict(p,blob=envelope(edited))
        failed,control = law.execute([[('replace',q,None),('raw',dict(q,raw=3),None)]],'-I')[0]
        self.assertEqual(failed['calls'],[[]]*4)
        self.assertEqual(control['failures'],[['ValueError',['0']]])

    def test_clock_histories(self):
        for seed,tail in [(1552101,''),(1552259,'-fresh')]:
            batch = law.run(law.clocks,seed)
            self.assertEqual(batch,report('public-clocks'+tail))
            self.assertEqual(len(batch['subsets']),15)
            for r in batch['subsets'].values():
                self.assertEqual((r['total'],r['exact'],r['errors']),(4,0,4))
                error, = r['first']['native']['failures']
                self.assertEqual(error[0],'AttributeError')
                self.assertIn('ZonedSpec',error[1][0])

    def test_clock_mutations(self):
        steps = list(law.clocks(2,0,1))
        results, = law.execute([steps],'-I')
        rows = {name:(p,r) for (name,p,_),r in zip(steps,results,strict=True)}
        old = rows['fold-repeat'][1]['calls'][0]
        new = rows['fold-fix'][1]['calls'][0]
        self.assertEqual(old[0],new[0])
        self.assertEqual(old[0][1],1)
        self.assertEqual([old[1],new[1]],[False,True])
        self.assertEqual(rows['gap-disallow'][1]['calls'],[[]]*4)
        self.assertEqual(rows['gap-fold'][1]['calls'],[[old[0]]]*4)
        self.assertEqual(rows['instant-miss'][1]['calls'],[[]]*4)
        self.assertEqual(rows['instant-lower'][1]['calls'][0][0][2],'2000-01-01T00:31:00+00:00')
        # Crossing the allowed instant by one microsecond loses the draw.
        p = rows['instant-move'][0]
        q = dict(p,offset=p['offset']+0.000001)
        # Changing only the fold selection changes UTC but preserves the suffix.
        early = dict(rows['fold-shift'][0],fold='earlier')
        missing,other = law.execute([[('outside',q,None),('earlier',early,None)]],'-I')[0]
        self.assertEqual(missing['calls'],[[]]*4)
        self.assertNotEqual(other['calls'][0][0][2],new[0][2])
        self.assertEqual(other['calls'][0][1],new[1])

    def test_registry_histories(self):
        for seed,tail in [(1553101,''),(1553259,'-fresh')]:
            batch = law.run(law.registry,seed)
            self.assertEqual(batch,report('public-registry'+tail))
            self.assertEqual(len(batch['subsets']),17)
            for row in batch['subsets'].values():
                self.assertEqual(row,dict(exact=4,total=4))

    def test_registry_mutations(self):
        rows = {name:(p,r) for name,p,r in law.registry(2,0,1)}
        self.assertEqual(rows['outer-repeat'][0]['blob'],'AAIAAAAACgEAAAADAAoBAAAABw==')
        self.assertEqual(rows['pair-fresh'][0]['blob'],'AXicY2EAAi5GIMEIoZhRKCYAA88AOg==')
        mutations = [
            ('repair',dict(invalid=1),'calls'),
            ('outer-repeat',dict(registry='inner'),'calls'),
            ('lazy',dict(registry='infer'),'failures'),
            ('pair-replace',dict(registry='pair-fresh'),'failures'),
            ('pair-selector',dict(registry='pair-build'),'calls'),
        ]
        steps = [(name,dict(rows[name][0],**changes),None) for name,changes,_ in mutations]
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            for (name,_,field),actual in zip(mutations,results,strict=True):
                self.assertNotEqual(rows[name][1][field],actual[field],name)
            self.assertEqual(results[0]['calls'][0][1],[3,3,7])
            self.assertEqual(results[1]['calls'],[[['old'],[3]]]*4)
            self.assertEqual(results[3]['calls'],[[['new','new'],[[3,3],3]]]*4)
            self.assertEqual(results[4]['calls'],[[['old'],[]]]*4)

    def test_selection_histories(self):
        for seed,tail in [(1554101,''),(1554259,'-fresh')]:
            batch = law.run(law.picks,seed)
            self.assertEqual(batch,report('public-picks'+tail))
            self.assertEqual(len(batch['subsets']),23)
            for name,r in batch['subsets'].items():
                shrink = name in ('two-shrink','alias-shrink','equal-count')
                self.assertEqual((r['exact'],r['total']),(0 if shrink else 4,4),name)
                if shrink:
                    self.assertEqual((r['same_minimum'],r['same_blob']),(4,4))
                    a,b = (r['first'][key] for key in ('original','native'))
                    self.assertNotEqual(a['calls'],b['calls'])
                    self.assertEqual(len(a['calls'])==len(b['calls']),name=='equal-count')
                    self.assertTrue(any(e[0]=='shrink' for e in a['events']))
                    self.assertFalse(any(e[0]=='shrink' for e in b['events']))

    def test_selection_mutations(self):
        from copy import deepcopy
        rows = {name:(p,r) for name,p,r in law.picks(2,0,1)}
        self.assertEqual(rows['repeat'][0]['blob'],'AXicY2YAAi5GIMEIoaA8JgACHwAo')
        self.assertEqual(rows['alias-repeat'][0]['blob'],'AXicY2EAAi5GIMEIoRhQKEYAA4kAMw==')
        p,r = rows['equal-count']
        changed = deepcopy(r)
        changed['calls'][1][1].reverse()
        with self.assertRaisesRegex(ValueError,'selection callbacks'):
            law.verify_picks(p,changed)
        p,r = rows['alias-shrink']
        changed = deepcopy(r)
        changed['events'][0][3][1]['constraints']['max_value'] += 1
        with self.assertRaisesRegex(ValueError,'selection bounds'):
            law.verify_picks(p,changed)
        changed = deepcopy(r)
        changed['calls'].remove([])
        with self.assertRaisesRegex(ValueError,'selection callbacks'):
            law.verify_picks(p,changed)
        # Keeping both visible values and suffix cannot validate the order.
        for flag in ('-I','-S'):
            tests = [rows[key][0] for key in ('repeat','sorted','variable','fixed-hit','alias-repeat')]
            tests.append(dict(tests[-1],mark=0))
            same,sort,stop,hit,alias,mark = law.execute([[('',q,None) for q in tests]],flag)[0]
            self.assertEqual(same['calls'][0][::2],sort['calls'][0][::2])
            self.assertNotEqual(same['calls'][0][1],sort['calls'][0][1])
            self.assertEqual(stop['calls'],[[]]*4)
            self.assertEqual(hit['calls'],[[[[2]],[1],0]])
            self.assertEqual(alias['calls'][0][1],[1,0,0])
            self.assertEqual(mark['calls'][0][0],[[2],[2,-1],[2,-1]])

    def test_field_histories(self):
        for seed,tail in [(1555101,''),(1555259,'-fresh')]:
            batch = law.run(law.fields,seed)
            self.assertEqual(batch,report('public-fields'+tail))
            self.assertEqual(len(batch['subsets']),17)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['exact'],r['total']),(0 if name=='shrink' else 4,4),name)
            shrink = batch['subsets']['shrink']
            self.assertEqual((shrink['same_minimum'],shrink['same_blob']),(4,4))
            original = shrink['first']['original']
            self.assertEqual(len(original['calls']),16)
            self.assertEqual(sum(e[1]=='gave_up' for e in original['events']),2)
            self.assertEqual(len(shrink['first']['native']['calls']),11)

    def test_field_mutations(self):
        steps = list(law.fields(2,0,1))
        p = dict(next(q for name,q,_ in steps if name=='present'),reverse=True)
        # Swap the key types without changing the observed argument.
        p['goal'] = [[['2',None],[2,None]],False]
        steps.append(('reverse',p,None))
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            rows = {name:r for (name,_,_),r in zip(steps,results,strict=True)}
            for key in ('absent','present','reverse'):
                self.assertEqual(rows[key]['events'][-1][2],{'item_1':{'2':None},'tail_1':False})
            self.assertEqual(len(rows['absent']['calls'][0][0]),1)
            self.assertEqual(rows['present']['calls'][0][0],[[2,None],['2',None]])
            self.assertNotEqual(rows['reverse']['calls'],rows['present']['calls'])
            self.assertEqual(rows['nullable']['hints'],['AAMAAAABAQEAAQE='])
            self.assertEqual(rows['nullable']['events'][-1][2]['item_1'],{'2':None})
            self.assertEqual(rows['integer']['calls'],[[]]*4)
            self.assertEqual(rows['required']['calls'],[[]]*4)
            self.assertEqual(rows['required-nested']['calls'],rows['nullable-repeat']['calls'])
            self.assertEqual(rows['constant']['calls'],rows['shift']['calls']*4)
            self.assertEqual(rows['shift']['calls'],[[[[2,2],['2',None]],False]])

    def test_set_representatives(self):
        for seed,tail in [(1556101,''),(1556259,'-fresh')]:
            batch = law.run(law.representatives,seed)
            self.assertEqual(batch,report('public-representatives'+tail))
            self.assertEqual(len(batch['subsets']),20)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['exact'],r['total']),(0 if name=='shrink' else 4,4),name)
            r = batch['subsets']['shrink']
            self.assertEqual((r['same_minimum'],r['same_blob']),(4,4))
            a,b = (r['first'][key] for key in ('original','native'))
            self.assertEqual([len(a['calls']),len(b['calls'])],[24,17])
            self.assertEqual([e[1] for e in a['events']].count('gave_up'),4)
            self.assertTrue(all(e[0]!='shrink' for e in b['events']))

    def test_representative_mutations(self):
        steps = list(law.representatives(2,0,1))
        params = {name:p for name,p,_ in steps}
        self.assertEqual(params['repeat']['blob'],'AXicY2EAAi5GIMEIoRhQKBYAA4wANg==')
        self.assertEqual(params['zero']['blob'],'AXicY2EAAi5GBhwUIwADcwAy')
        # Swap the first two candidates, then remove the final singleton.
        steps.append(('swap',dict(params['repeat'],blob=law.canonical((0,0,0,4))),None))
        steps.append(('cut',dict(params['repeat'],blob=law.canonical((1,0,4))),None))
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            rows = {name:r['calls'] for (name,_,_),r in zip(steps,results,strict=True)}
            self.assertEqual(rows['repeat'][0][2][0],['bool',False])
            self.assertEqual(rows['swap'][0][2][0],['int',0])
            self.assertEqual(len(rows['swap']),4)
            self.assertEqual(rows['swap'][0][2:],rows['exclude'][0][2:])
            self.assertEqual([len(row[0]) for row in rows['cut']],[2]*4)
            self.assertEqual([len(row[0]) for row in rows['exhaust']],[3]*4)
            self.assertEqual(rows['freeze'][0][1],'frozenset')
            self.assertEqual(rows['positions'][0][2][-1],['int',2])
            self.assertEqual(rows['replace'][0][2][-1],['int',0])
            self.assertEqual(rows['zero'][0][2][0][1].hex(),(-0.0).hex())
            self.assertEqual(rows['opposite-sign'][0][2][0][1].hex(),0.0.hex())
            self.assertEqual(rows['allow-bool'][0][2][0],['bool',False])
            self.assertEqual(rows['earlier'],rows['lower']*4)
            self.assertEqual(rows['lower'][0][-1],0)

    def test_decorated_histories(self):
        exact = {'siblings','reverse','fallthrough','missing','explicit-keyword'}
        for seed,tail in [(1557101,''),(1557259,'-fresh')]:
            batch = law.run(law.wrappers,seed)
            self.assertEqual(batch,report('public-wrappers'+tail))
            batch = report('before-summary-wrappers'+tail)
            self.assertEqual(len(batch['subsets']),15)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['exact'],r['total']),(4 if name in exact else 0,4),name)
                self.assertEqual(r['without_statistics'],4)
                if name not in exact:
                    original,native = (r['first'][path] for path in ('original','native'))
                    self.assertTrue(original['events'])
                    self.assertEqual(native['events'],[])

    def test_decorator_mutations(self):
        steps = list(law.wrappers(2,0,1))
        inputs = {name:q for name,q,_ in steps}
        p = inputs['insert']
        # Duplicate recordings must survive in both callback and report order.
        a,b,c = p['wrappers']
        steps.append(('duplicate',dict(p,wrappers=[a,a,c]),None))
        steps.append(('swap',dict(p,wrappers=[b,a,c]),None))
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            rows = {name:r for (name,_,_),r in zip(steps,results,strict=True)}
            def visits(name):
                return [[entry[-1] for entry in row[-1]] for row in rows[name]['calls']]
            self.assertEqual(visits('insert'),[[1,0],[2,1,0]])
            self.assertEqual(visits('swap'),[[0,1],[2,0,1]])
            self.assertEqual(visits('duplicate'),[[0,0],[2,0,0]])
            self.assertEqual(rows['duplicate']['failures'][0][1],
                             ['MultipleFailures',[['ValueError',['0']]]*2])
            self.assertEqual(visits('precedence'),[[1]*4+[0]*4,[0]*4])
            self.assertEqual(visits('siblings'),[[4],[3],[5]])
            self.assertEqual(visits('keyword'),[[]])
            self.assertTrue(rows['keyword']['calls'][0][2])
            self.assertFalse(rows['missing']['calls'][0][2])
            self.assertEqual(visits('positional'),[[0]])
            self.assertEqual(visits('retry'),[[],[],[0]*4,[0]])

    def test_machine_dispatch(self):
        for seed,tail in [(1558101,''),(1558259,'-fresh')]:
            batch = law.run(law.dispatch,seed)
            self.assertEqual(batch,report('public-dispatch'+tail))
            batch = report('before-stateful-dispatch'+tail)
            self.assertEqual(len(batch['subsets']),21)
            for name,r in batch['subsets'].items():
                if name in ('constructor','invalid-limit'):
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total'],r['errors']),(0,4,4))
                error, = r['first']['native']['failures']
                self.assertEqual(error[0],'AttributeError')
                self.assertIn('new_state_machine',error[1][0])

    def test_machine_dispatch_mutations(self):
        steps = list(law.dispatch(2,0,1))
        params = {name:q for name,q,_ in steps}
        self.assertEqual(params['initial']['blob'],'AXicY2MAAi5GEMnIyAhnAiEAAjkAIg==')
        steps.append(('move',dict(params['rule'],visit=3),None))
        steps.append(('remove-role',dict(params['rule'],dispatch='plain'),None))
        steps.append(('reverse-instance',dict(params['instance-retry'],retry='reverse'),None))
        actual, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,actual,strict=True)}
        self.assertEqual(rows['rule']['trailers'],['Rule advance failed:'])
        self.assertEqual(rows['move']['trailers'],['Invariant verify failed:'])
        self.assertEqual(rows['remove-role']['calls'],[['init',1]]*4)
        self.assertEqual(rows['shadow']['calls'],rows['rename']['calls'])
        self.assertNotEqual(rows['shadow']['trailers'],rows['rename']['trailers'])
        self.assertEqual(rows['reverse-instance'],rows['instance-retry'])
        self.assertEqual(rows['reverse']['calls'][0][-1],['suffix',8])
        self.assertEqual(rows['partial']['calls'],[rows['reverse']['calls'][0][:-2]]*4)
        self.assertEqual(rows['early']['calls'],rows['early-hit']['calls']*4)

    def test_pattern_histories(self):
        controls = {'letter-text','literal-char','octet-text','wide-text',
                    'pair-text','pair-char','pair-exclude'}
        for seed,tail in [(1559101,''),(1559259,'-fresh')]:
            batch = law.run(law.patterns,seed)
            self.assertEqual(batch,report('public-patterns'+tail))
            self.assertEqual(len(batch['subsets']),25)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['exact'],r['total']),(4 if name in controls else 0,4),name)
                if name in controls:
                    continue
                a,b = (r['first'][path] for path in ('original','native'))
                if name in ('letter','wide'):
                    self.assertEqual((r['same_minimum'],r['same_blob']),(4,4))
                    self.assertEqual([len(a['calls']),len(b['calls'])],[6,1])
                    self.assertEqual(a['events'][:-1],b['events'])
                else:
                    self.assertEqual(r['errors'],4)
                    error, = b['failures']
                    self.assertEqual(error[0],'AttributeError')
                    self.assertIn('regex',error[1][0])

    def test_pattern_mutations(self):
        steps = list(law.patterns(2,0,1))
        p = {name:q for name,q,_ in steps}
        self.assertEqual(p['literal-char']['blob'],'AAIAAAAEAQAAAOkAAAAACgEAAAAH')
        self.assertEqual(p['letter-text']['blob'],'AAIAAAAEAQAAAOkAAAAACgEAAAAB')
        # ASCII rejects the first scalar as a word character, but it is
        # still a valid literal next to a case-insensitive suffix.
        steps.append(('literal-ascii',dict(p['prefix-ascii'],pattern='éa'),None))
        steps.append(('flip',dict(p['search'],goal=['str','éA',8]),None))
        results, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,results,strict=True)}
        self.assertEqual(rows['literal']['hints'],rows['octet']['hints'])
        self.assertEqual(rows['literal']['calls'][0],['str','é',7])
        self.assertEqual(rows['octet']['calls'][0],['bytes','e9',7])
        for name in ('wide-byte','ascii','byte-word','full','case','prefix-ascii'):
            self.assertEqual(rows[name]['calls'],[[]]*4,name)
        self.assertEqual(rows['byte-type']['calls'],[['bytes','e9',1]]*4)
        self.assertEqual(rows['byte-hit']['calls'],[['bytes','e9',1]])
        self.assertEqual(rows['literal-ascii']['calls'],[['str','éA',7]])
        self.assertEqual(rows['flip']['calls'],rows['search']['calls']*4)

    def test_temporal_ticks(self):
        for seed,tail in [(1560101,''),(1560259,'-fresh')]:
            batch = law.run(law.ticks,seed)
            self.assertEqual(batch,report('public-ticks'+tail))
            self.assertEqual(len(batch['subsets']),26)
            for name,r in batch['subsets'].items():
                if name in ('signed-count','relative-count','wide-count'):
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total'],r['errors']),(0,4,4))
                error, = r['first']['native']['failures']
                self.assertEqual(error[0],'AttributeError')
                self.assertIn('validate_',error[1][0])

    def test_temporal_tick_mutations(self):
        steps = list(law.ticks(2,0,1))
        inputs = {name:q for name,q,_ in steps}
        self.assertEqual(inputs['instant-cross']['blob'],'AAIAAAAACgEAAAD/AAoBAAAABA==')
        tick = -(2**56+1)
        self.assertEqual(inputs['wide-hit']['blob'],'AXicY2IAAi4OIPEfAv4xcDECeSwAXYwIGw==')
        # A float conversion loses a microsecond but still fits the window.
        steps.append(('round',dict(inputs['wide-hit'],blob=law.canonical((int(float(tick)),4))),None))
        # Move the upper bound by one microsecond across an exact millisecond.
        steps.append(('boundary',dict(inputs['instant-shift'],bounds=[-1999999,0]),None))
        results, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,results,strict=True)}
        self.assertEqual(rows['duration']['calls'],rows['instant']['calls'])
        self.assertNotEqual(rows['duration']['hints'],rows['instant']['hints'])
        self.assertEqual(rows['duration']['hints'],rows['offset']['hints'])
        self.assertEqual(rows['instant-cross']['calls'],[[]]*4)
        self.assertEqual(rows['instant-shift']['calls'],[[-2000,4]])
        self.assertEqual(rows['boundary']['calls'],[[-1000,4]]*4)
        self.assertEqual(rows['empty-grid']['failures'][0][0],'InvalidArgument')
        self.assertEqual(rows['miss-grid']['calls'],[[]]*4)
        self.assertEqual(rows['quarter_hours']['calls'],[[-900000000,4]])
        self.assertEqual(rows['wide-hit']['calls'],[[tick,4]])
        self.assertEqual(rows['round']['calls'],[[tick+1,4]]*4)

    def test_calendar_histories(self):
        for seed,tail in [(1561101,''),(1561259,'-fresh')]:
            batch = law.run(law.calendar,seed)
            self.assertEqual(batch,report('public-calendar'+tail))
            self.assertEqual(len(batch['subsets']),26)
            missing = set()
            for name,r in batch['subsets'].items():
                if name=='invalid-day':
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total'],r['errors']),(0,4,4))
                error, = r['first']['native']['failures']
                self.assertEqual(error[0],'AttributeError')
                missing.add(error[1][0].split("'")[-2])
            self.assertEqual(missing,{'validate_date','DateOptions','validate_time','validate_offset'})

    def test_calendar_mutations(self):
        steps = list(law.calendar(2,0,1))
        p = {name:q for name,q,_ in steps}
        self.assertEqual(p['past-same']['blob'],'AAIAAAAACgEAAAD/AAoBAAAABw==')
        self.assertEqual(p['future-same']['blob'],'AAIAAAAACgEAAAABAAoBAAAABw==')
        self.assertEqual(p['zoned-same']['blob'],'AXicY2YAAi5GIMEIoZggFAcAAjUAMA==')
        for side in ('past','future'):
            q = p[side+'-tie']
            steps.append((side+'-reverse',dict(q,weekdays=q['weekdays'][::-1]),None))
        # A valid offset with no following integer still delivers the time.
        steps.append(('short',dict(p['zoned-same'],blob=law.canonical((1,2))),None))
        actual, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,actual,strict=True)}
        for side,day in [('past','1996-03-01'),('future','2000-02-28')]:
            self.assertEqual(rows[side+'-tie']['calls'],[[day,7]]*4)
            self.assertEqual(rows[side+'-reverse'],rows[side+'-tie'])
        self.assertEqual(rows['cap-first']['calls'],[[]]*4)
        self.assertEqual(rows['bad-zone']['failures'][0][0],'InvalidArgument')
        self.assertEqual(rows['short']['calls'],[['02:00:00+02:00']]*4)
        self.assertEqual(rows['fixed-hit']['calls'],[['02:00:00+02:00',2]])
        self.assertEqual(rows['minutes-hit']['calls'],[['00:02:00+02:00',8]])
        self.assertEqual(rows['time-day']['calls'],[['2000-02-29',2]])

    def test_rendering_histories(self):
        for seed,tail in [(1562101,''),(1562259,'-fresh')]:
            batch = law.run(law.rendering,seed)
            self.assertEqual(batch,report('public-rendering'+tail))
            self.assertEqual(len(batch['subsets']),28)
            for result in batch['subsets'].values():
                self.assertEqual(result,dict(exact=4,total=4))

    def test_rendering_mutations(self):
        steps = list(law.rendering(2,0,1))
        inputs = {name:q for name,q,_ in steps}
        for flag in ('-I','-S'):
            source, = law.execute([steps[:1]],flag)[0]
            blob, = source['hints']
            self.assertEqual(blob,'AAIAAAAACgEAAAAHAAoBAAAAAg==')
            replay = dict(inputs['interrupt'],blob=blob,goal=2)
            extra = [('broken',replay,None),('handled',dict(replay,recover=True),None),
                     ('restored',dict(replay,broken=False),None),
                     ('moved',dict(replay,rendering='repr'),None)]
            actual, = law.execute([steps+extra],flag)
            rows = {name:r for (name,_,_),r in zip(steps+extra,actual,strict=True)}
            self.assertEqual(rows['broken']['failures'],[['LookupError',['7']]])
            self.assertEqual(rows['handled']['calls'],[[['show',7],['caught','7'],2]])
            self.assertEqual(rows['handled']['trailers'],[])
            self.assertEqual(rows['recover']['events'][-1][2],{})
            self.assertEqual(rows['recover']['events'][-1][3],source['events'][-1][3])
            self.assertEqual(rows['restored'],rows['call-same'])
            self.assertEqual(rows['moved']['trailers'],['item_1 = 9\ntail_1 = 2'])
            self.assertEqual(rows['bare-silent']['calls'],[[]])
            self.assertEqual(rows['bare-fixed-miss']['calls'],[['entered',['add',7],9,2]]*4)

    def test_alternative_histories(self):
        for seed,tail in [(1563101,''),(1563259,'-fresh')]:
            batch = law.run(law.alternatives,seed)
            self.assertEqual(batch,report('public-alternatives'+tail))
            self.assertEqual(len(batch['subsets']),17)
            for name,r in batch['subsets'].items():
                if name not in ('no-data','filter','exhaust'):
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total'],r['same_draws']),(0,4,4))
                original,native = (r['first'][side] for side in ('original','native'))
                if name=='no-data':
                    self.assertEqual(native['failures'],[])
                    self.assertEqual(original['failures'][0][0],'Unsatisfiable')
                else:
                    self.assertEqual(original['calls'],50 if name=='filter' else 459)
                    self.assertEqual(native['failures'][0][0],original['failures'][0][0])

    def test_alternative_mutations(self):
        for seed,blob in [(0,'AAIAAAAACgEAAAABAAoBAAAABw=='),(1,'AAIAAAAACgEAAAACAAoBAAAABQ==')]:
            steps = list(law.alternatives(2,seed,1))[:-3]
            for flag in ('-I','-S'):
                source, = law.execute([steps[:1]],flag)[0]
                self.assertEqual(source['hints'],[blob])
                replay = [(name,dict(p,blob=source['hints'][0]),None) for name,p,_ in steps[1:]]
                results, = law.execute([replay],flag)
                rows = {name:r for (name,_,_),r in zip(replay,results,strict=True)}
                self.assertEqual(rows['same'],rows['flat'])
                self.assertEqual(rows['reject']['calls'],[[]]*4)
                self.assertEqual(rows['invalid']['calls'][0][-1],'end')
                self.assertEqual(rows['shift']['calls'],[[True,['branch',3],3,seed+1]])
                if seed==0:
                    self.assertEqual(rows['wrapped']['calls'],[[]]*4)
                    self.assertEqual(rows['group']['calls'],[[['branch',4],4,7]]*4)
                    self.assertEqual(rows['duplicate']['calls'],[[['branch',2],2,7]]*4)
                else:
                    self.assertEqual(rows['wrapped'],rows['flat'])
                    self.assertEqual(rows['group']['calls'],[[]]*4)

    def test_address_histories(self):
        for seed,tail in [(1564101,''),(1564259,'-fresh')]:
            batch = law.run(law.addresses,seed)
            self.assertEqual(batch,report('public-addresses'+tail))
            self.assertEqual(len(batch['subsets']),28)
            for name,r in batch['subsets'].items():
                if name!='float-version':
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total']),(0,4))
                a,b = (r['first'][path] for path in ('original','native'))
                self.assertEqual(a['trailers'],["while processing 'version'"])
                self.assertEqual(b['trailers'],[])
                self.assertEqual(a['failures'][0][0],b['failures'][0][0])
                self.assertNotEqual(a['failures'],b['failures'])

    def test_address_mutations(self):
        steps = {name:q for name,q,_ in law.addresses(2,0,1)}
        self.assertEqual(steps['either']['blob'],'AXicY2MAAi5GBjjFCKGYIBQzhGKBUKwAB+YAWA==')
        for flag in ('-I','-S'):
            sources = [(name,steps[name],None) for name in ('nil','words','wide')]
            captures, = law.execute([sources],flag)
            nil,words,wide = [r['hints'][0] for r in captures]
            self.assertEqual(nil,'AAIAAAABAQAKAQAAAAg=')
            self.assertEqual(words,'AXicY2FgYGBkYOACYgZUih0AAk8ALg==')
            self.assertEqual(wide,'AXicY2IAAi5BIMHEgAIagMKMQJodAAhcALI=')
            mutations = [
                dict(steps['words-consume'],blob=nil),
                dict(steps['words-consume'],blob=words),
                dict(steps['short-ip'],blob=words),
                dict(steps['full-network'],blob=words),
                dict(steps['widen'],blob=wide,net='8000::2/127'),
                dict(steps['widen'],blob=wide,net='8000::/127'),
                dict(steps['either'],blob=law.canonical((0,1,6,3,4,5))),
            ]
            results, = law.execute([[('',p,None) for p in mutations]],flag)
            self.assertEqual(results[0]['calls'],[[True]]*4)
            self.assertEqual(results[1]['calls'][0][-3:],[(4<<76)|(1<<63),4,7])
            self.assertEqual(results[2]['calls'],[[False,'IPv6Address','::7',7,6]]*4)
            self.assertEqual(results[3]['calls'],[[False,'IPv6Address','::',0,6,0]])
            self.assertEqual(results[4]['calls'],[['IPv6Address','8000::2',2**127+2,6,7]])
            self.assertEqual(results[5]['calls'],[[]]*4)
            self.assertEqual(results[6]['calls'],[['IPv4Address','192.0.0.3',0xc0000003,4,4]]*4)

    def test_internet_histories(self):
        for seed,tail in [(1565101,''),(1565259,'-fresh')]:
            batch = law.run(law.internet,seed)
            self.assertEqual(batch,report('public-internet'+tail))
            self.assertEqual(len(batch['subsets']),26)
            missing = set()
            for name,r in batch['subsets'].items():
                if name=='invalid':
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total'],r['errors']),(0,4,4))
                error, = r['first']['native']['failures']
                self.assertEqual(error[0],'AttributeError')
                missing.add(error[1][0].split("'")[-2])
            self.assertEqual(missing,{'domain','email','url'})

    def test_internet_mutations(self):
        steps = list(law.internet(2,0,1))
        inputs = {name:q for name,q,_ in steps}
        actual, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,actual,strict=True)}
        for mode in ('short','domain','email','url'):
            blob, = rows[mode]['hints']
            for suffix in ('-same','-miss'):
                key = mode+suffix
                replay, = law.execute([[('',dict(inputs[key],blob=blob),None)]],'-I')[0]
                self.assertEqual(replay,rows[key])
        self.assertEqual(rows['bare']['calls'],[['COM',7]])
        self.assertEqual(rows['at-limit']['calls'],[['aa.COM',7]]*4)
        self.assertEqual(rows['skip']['calls'],[['b.COM',7]]*4)
        self.assertEqual(rows['prepend']['calls'],[['b.aa.COM',7]]*4)
        self.assertEqual(rows['fits']['calls'],rows['fits-parts']['calls'])
        self.assertEqual(rows['over']['calls'],[[]]*4)
        self.assertEqual(len(rows['over-parts']['calls'][0][0]),255)
        self.assertEqual(rows['literal'],rows['unsafe'])
        self.assertEqual(rows['short-fragment']['calls'],[[]]*4)
        changed = dict(inputs['literal'],blob=inputs['forced']['blob'])
        miss, = law.execute([[('',changed,None)]],'-I')[0]
        self.assertEqual(miss['calls'],[['https://a.COM:1/a%2F%3F#%E9%3F',7]]*4)

    def test_civil_histories(self):
        for seed,tail in [(1566101,''),(1566269,'-fresh')]:
            batch = law.run(law.civil,seed)
            self.assertEqual(batch,report('public-civil'+tail))
            self.assertEqual(len(batch['subsets']),32)
            for name,r in batch['subsets'].items():
                if name in ('links','scalar','overflow'):
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total'],r['errors']),(0,4,4))
                error, = r['first']['native']['failures']
                self.assertEqual(error[0],'AttributeError')
                expected = 'TimeZoneSpec' if name.startswith('zone') else 'SpanSpec'
                self.assertIn('bundled' if name=='zone-narrow' else expected,error[1][0])

    def test_civil_mutations(self):
        steps = list(law.civil(2,0,1))
        actual, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,actual,strict=True)}
        self.assertEqual(rows['minimum']['hints'],['AXicY2YAAi5GIMHEwMXJAAcNUFF2AAgzALY='])
        self.assertEqual(rows['minimum-shift']['calls'][0][-1],2**63)
        self.assertEqual(rows['minimum-cap']['calls'],[rows['minimum-shift']['calls'][0][:-1]]*4)
        self.assertEqual(rows['neighbor-cap']['calls'][0][-1],2**63-1)
        self.assertEqual(rows['mixed']['calls'][0][2],'-2mo +3d')
        self.assertEqual(rows['rename']['calls'][0][2],'-2d +3ns')
        self.assertEqual(rows['combined-omit']['calls'],[rows['combined-same']['calls'][0][:3]]*4)
        self.assertEqual(rows['extra-sign']['calls'],[[]]*4)
        inputs = {name:p for name,p,_ in steps}
        # Use the emitted envelopes directly, including the engine's compression.
        for source,changes in [('minimum',['same','shift','cap']),('zone',['reverse','omit','miss']),
                               ('combined',['same','narrow','omit','miss'])]:
            blob, = rows[source]['hints']
            keys = [source+'-'+change for change in changes]
            replay, = law.execute([[(key,dict(inputs[key],blob=blob),None) for key in keys]],'-I')
            self.assertEqual(replay,[rows[key] for key in keys])
        bit = dict(inputs['sign-bit'],blob=law.internet_blob([False,2,3,'Europe/Paris',2]))
        flipped, = law.execute([[('',bit,None)]],'-I')[0]
        self.assertEqual(flipped['calls'],rows['positive']['calls']*4)

    def test_source_histories(self):
        for seed,tail in [(1567101,''),(1567261,'-fresh')]:
            batch = law.run(law.sources,seed)
            self.assertEqual(batch,report('public-sources'+tail))
            self.assertEqual(len(batch['subsets']),36)
            for name,r in batch['subsets'].items():
                mode = name.split('-')[0]
                if mode in ('identity','invalid'):
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total'],r['errors']),(0,4,4))
                error, = r['first']['native']['failures']
                self.assertEqual(error[0],'AttributeError')
                missing = dict(version='tzdb_version',key='TimeZoneSpec',stamp='ZonedSpec',
                               naive='ZonedSpec',repair='ZonedSpec')
                self.assertIn(missing.get(mode,'add_zone'),error[1][0])

    def test_source_mutations(self):
        steps = list(law.sources(2,0,1))
        inputs = {name:p for name,p,_ in steps}
        results, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,results,strict=True)}
        self.assertEqual(rows['stamp']['hints'],['AXicY2YAAi5GBnSKHQACFQAs'])
        self.assertEqual(rows['stamp-restore']['calls'],[[True,True,[False,True]]])
        self.assertEqual(rows['stamp-restore']['failures'][0][0],'InvalidArgument')
        self.assertEqual(rows['key-restore']['calls'],[[True,[True,True]]])
        self.assertEqual(rows['snapshot-a']['calls'],[[True,True,[True,True]]]*4)
        self.assertEqual(rows['extended-a']['calls'],[[True,True,'Test/A',[True,True],7]])
        self.assertEqual(rows['links-exclude'],rows['snapshot-a'])
        self.assertEqual(rows['links-explicit'],rows['extended-a'])
        for source,keys in [('stamp',['stamp-restore','repair','stamp-miss']),
                            ('key',['key-empty','key-override','key-miss'])]:
            blob, = rows[source]['hints']
            replay, = law.execute([[(key,dict(inputs[key],blob=blob),None) for key in keys]],'-I')
            self.assertEqual(replay,[rows[key] for key in keys])
        # A different local version does not change the engine's bundled release.
        changed = dict(inputs['version-same'],version='another')
        miss, = law.execute([[('',changed,None)]],'-I')[0]
        self.assertEqual(miss['calls'],[[True,'another','2026e',[True,True],7]]*4)

    def test_worker_histories(self):
        for seed,tail in [(1568101,''),(1568273,'-fresh')]:
            batch = law.run(law.workers,seed)
            self.assertEqual(batch,report('public-workers'+tail))
            batch = report('before-stateful-workers'+tail)
            self.assertEqual(len(batch['subsets']),24)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['exact'],r['total']),(0,4))
                if name in ('unmarked','unmarked-same','negative','overflow','no-notes'):
                    self.assertEqual(r['without_rendering'],4)
                    self.assertIn(r['first']['field'],('.events[0][4]','.trailers[0]'))
                else:
                    self.assertEqual((r['errors'],r['without_rendering']),(4,0))
                    error, = r['first']['native']['failures']
                    self.assertEqual(error[0],'AttributeError')
                    self.assertTrue(any(x in error[1][0] for x in ('new_pool','set_worker')))

    def test_worker_mutations(self):
        steps = list(law.workers(2,0,1))
        inputs = {name:q for name,q,_ in steps}
        actual, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,actual,strict=True)}
        self.assertEqual(rows['shared']['hints'],['AXicZca3DQAACMRAE75h/4GhQkI0PgegmFDGQ75vh2wJ+gBb'])
        self.assertEqual(rows['marked']['hints'],['AXicY2ZgYGBlBBIMXCCSGYnNBKFYAAPnADo='])
        self.assertEqual(rows['early-empty']['calls'],[[[2,1,False],[3,0,True]]]*4)
        self.assertEqual(rows['child-short']['calls'],[[[2,2,False],[3,1,False]]]*4)
        self.assertEqual(rows['caught']['calls'][0][:2],[[2,3],2])
        self.assertEqual(rows['accepted']['calls'][0][:2],[[2,3],1])
        self.assertEqual(rows['exhaust']['calls'],[[[2,3]]]*4)
        self.assertEqual(rows['maximum']['trailers'],[
            'L\nx_1 = 3\n[worker 9223372036854775807] R\n[worker 9223372036854775807] x_2 = 2\n'
            '[worker 3] P\n[worker 3] x_3 = 4'])
        for source,keys in [('shared',['early-empty','child-short','retain-miss','reverse']),
                            ('marked',['maximum','renumber','reverse-notes','label-miss'])]:
            blob, = rows[source]['hints']
            replay, = law.execute([[(key,dict(inputs[key],blob=blob),None) for key in keys]],'-I')
            self.assertEqual(replay,[rows[key] for key in keys])
        # Changing the worker alone should change attribution without moving a digit.
        swapped = dict(inputs['reverse-notes'],index=8)
        changed, = law.execute([[('',swapped,None)]],'-I')[0]
        self.assertEqual(changed['calls'],rows['reverse-notes']['calls'])
        self.assertNotEqual(changed['trailers'],rows['reverse-notes']['trailers'])

    def test_command_histories(self):
        for seed,tail in [(1569101,''),(1569261,'-fresh')]:
            batch = law.run(law.command,seed)
            self.assertEqual(batch,report('public-command'+tail))
            self.assertEqual(len(batch['subsets']),22)
            for name,r in batch['subsets'].items():
                if name not in ('seed','last','hide','override','bad-seed'):
                    self.assertEqual(r,dict(exact=4,total=4))
                    continue
                self.assertEqual((r['exact'],r['total'],r['errors']),(0,4,4))
                a,b = (r['first'][path] for path in ('original','native'))
                self.assertEqual(b['calls'],[])
                self.assertEqual(b['failures'],[['AttributeError',['set_from_string'],[]]])
                if name!='override':
                    self.assertEqual(a['retry'],b['retry'])

    def test_command_mutations(self):
        steps = list(law.command(2,0,1))
        inputs = {name:p for name,p,_ in steps}
        results, = law.execute([steps],'-I')
        rows = {name:r for (name,_,_),r in zip(steps,results,strict=True)}
        a, = rows['default']['hints']
        b, = rows['seed']['hints']
        self.assertEqual((a,b),('AAEAAAAACgEAAAAH','AAEAAAAACgEAAAAF'))
        self.assertEqual(rows['default'],rows['seed']['retry'])
        self.assertEqual(rows['both']['calls'],rows['override']['calls'])
        self.assertEqual(rows['both']['calls'],rows['last-blob']['calls'])
        self.assertEqual(rows['duplicate']['calls'],rows['call']['calls']*2)
        self.assertEqual(rows['outer']['calls'],[[['add',7],['show',9],9]])
        self.assertEqual(rows['plain']['calls'],[[['add',7],9]])
        self.assertEqual(rows['budget']['calls'],[])
        self.assertEqual(rows['budget']['retry'],rows['call'])
        for flag in ('-I','-S'):
            names = ['both','second','neither']
            replay = [(n,dict(inputs[n],decorators=[a],argv=['--failure-blob',b]),None) for n in names]
            swapped = dict(inputs['second'],decorators=[b],argv=['--failure-blob',a])
            replay.append(('swap',swapped,None))
            out, = law.execute([replay],flag)
            self.assertEqual(out[:-1],[rows[n] for n in names])
            self.assertEqual([r[-1] for r in out[-1]['calls']],[7,9,9,9,9])
            self.assertEqual(len(out[-1]['retry']['calls']),1)

    def test_layout_histories(self):
        for seed,suffix in [(1570101,''),(1570260,'-fresh')]:
            actual = law.run(law.layout,seed)
            self.assertEqual(actual,report('public-layout'+suffix))
            self.assertEqual(len(actual['subsets']),15)
            for name,result in actual['subsets'].items():
                passes = name in ('direct-early','first-early','exhaust')
                self.assertEqual((result['exact'],result['total']),(4 if passes else 0,4),name)
            self.assertEqual(actual['subsets']['generate']['first']['field'],'.calls[1][2][0]')

    def test_layout_mutations(self):
        steps = list(law.layout(2,0,1))
        inputs = {n:p for n,p,_ in steps}
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            rows = {n:r for (n,_,_),r in zip(steps,results,strict=True)}
            saved, = rows['generate']['hints']
            self.assertEqual(saved,'AAMAAAABAAEBAQA=')
            replay = [('saved',dict(inputs['replay'],blob=saved),None),
                      ('short',dict(inputs['replay'],blob=law.internet_blob([True,False])),None)]
            (again,short), = law.execute([replay],flag)
            self.assertEqual(again,rows['replay'])
            self.assertEqual(short['calls'][0][:3],[True,[True],'(True, 0)'])
            self.assertEqual(short['failures'],[['DidNotReproduce',[]]])
            self.assertEqual(rows['accept-first-changed']['calls'][0][-1],True)
            self.assertEqual(rows['wrap-restored']['calls'][0][3],'(True,\n 1)')
            self.assertEqual(rows['abort-restored']['calls'][0][3],'')
            self.assertEqual(again['calls'][0][2],[flag=='-S',True])
            direct, = rows['direct']['calls']
            self.assertEqual(direct[4],[False]*3)
            self.assertEqual(direct[5],'(True, 1)' if flag=='-I' else '(True,\n 1late)')

    def test_profile_histories(self):
        for seed,suffix in [(1571101,''),(1571262,'-fresh')]:
            actual = law.run(law.profiles,seed)
            self.assertEqual(actual,report('public-profiles'+suffix))
            actual = report('before-files-profiles'+suffix)
            self.assertEqual(len(actual['subsets']),16)
            for name,result in actual['subsets'].items():
                self.assertEqual((result['exact'],result['total']),(0 if name=='unknown' else 4,4),name)
            mismatch = actual['subsets']['unknown']['first']
            self.assertEqual(mismatch['field'],'.problems[0][1]')
            self.assertEqual(mismatch['original'],dict(mismatch['native'],problems=mismatch['original']['problems']))

    def test_profile_mutations(self):
        steps = list(law.profiles(2,0,1))
        inputs = {n:p for n,p,_ in steps}
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            rows = {n:r for (n,_,_),r in zip(steps,results,strict=True)}
            live = rows['live']
            def blob(errors):
                return errors[0][2][-1].split('"')[1]
            a,b = blob(live['initial'][2]),blob(live['failures'])
            self.assertEqual((a,b),('AAEAAAAACgEAAAAH','AAEAAAAACgEAAAAF'))
            self.assertEqual(live['calls'],[5]*6)
            self.assertEqual(rows['snapshot']['calls'],[7]*6)
            self.assertEqual(rows['inherited']['calls'],[0]*6)
            self.assertEqual(rows['cli-child']['calls'],[7]*6)
            replay = [(n,dict(inputs[n],blob=t),None)
                      for n,t in [('quiet-replay',a),('quiet-changed',a),('quiet-changed',b)]]
            (hit,miss,changed), = law.execute([replay],flag)
            self.assertEqual(hit,rows['quiet-replay'])
            self.assertEqual(miss,rows['quiet-changed'])
            self.assertEqual([r['prints'] for r in (hit,miss,changed)],[[7],[7]*4,[5]])
            self.assertEqual(changed['failures'],[['ValueError',['5'],[]]])
            self.assertEqual(rows['fixed-replay']['failures'][0][2],['item_1 = v2=7'])

    def test_scalar_step_repair(self):
        for name in ('ties','ordinals','wire'):
            for suffix in ('','-fresh'):
                before = report('before-steps-'+name+suffix)
                after = report('public-'+name+suffix)
                for key in ('law','seed','examples','libhegel','hegeltest'):
                    self.assertEqual(before[key],after[key])
                self.assertEqual(list(before['subsets']),list(after['subsets']))
                for step,r in after['subsets'].items():
                    self.assertEqual((r['exact'],r['same_execution'],r['total']),(4,4,4),(name,step))

    def test_ties(self):
        for seed,suffix in [(1604101,''),(1604259,'-fresh')]:
            actual = law.run(law.ties,seed)
            self.assertEqual(actual,report('public-ties'+suffix))
            for name,r in report('before-steps-ties'+suffix)['subsets'].items():
                self.assertEqual((r['same_execution'],r['total']),(4,4))
                self.assertEqual(r['exact'],0 if name in ('probe','cached') else 4)

    def test_tie_mutations(self):
        from copy import deepcopy
        steps = list(law.ties(6,0,6))
        original = law.execute([steps],'-I')[0]
        law.verify_ties(steps,original)
        for fault in ('renumber','adopt','sign','collapse','swap'):
            with self.subTest(fault=fault):
                rows = deepcopy(original)
                if fault=='renumber':
                    next(s for _,_,s in rows[5]['events'] if s['kind']=='probe')['candidate'] = 1
                elif fault=='adopt':
                    next(s for x,_,s in rows[0]['events'] if x==-7)['accepted'] = True
                elif fault=='sign':
                    rows[2]['calls'] = [7]
                elif fault=='collapse':
                    rows[0]['opposite'] = rows[0]['hints']
                else:
                    next(s for x,_,s in rows[5]['events'] if x==7)['pass'] = 'zero_choices'
                with self.assertRaises(ValueError):
                    law.verify_ties(steps,rows)

    def test_ordinals(self):
        for seed,suffix in [(1603101,''),(1603259,'-fresh')]:
            batch = law.run(law.ordinals,seed)
            self.assertEqual(batch,report('public-ordinals'+suffix))
            batch = report('before-steps-ordinals'+suffix)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['same_execution'],r['total']),(4,4))
                self.assertEqual(r['exact'],4 if name in ('changed','restored') else 0)
                if not r['exact']:
                    self.assertEqual(r['first']['field'],'.events[0][2].candidate')

    def test_relocated_ordinal_prefix(self):
        # Campaign 1603561, k=1206, seed=2047, budget=8, reduced to the
        # first even k with offset 53 for inner seed 1 and width 99.
        for args in [(1206,2047,8),(76,1,1)]:
            steps = list(law.ordinals(*args))
            original,native = (law.execute([steps],flag)[0] for flag in ('-I','-S'))
            law.verify_ordinals(steps,original)
            i = next(i for i,(name,_,_) in enumerate(steps) if name=='relocated')
            self.assertEqual(original,native)
            self.assertEqual([s['candidate'] for _,_,s in original[i]['events']
                              if s['invocation']==34],list(range(2,17)))

    def test_ordinal_mutations(self):
        from copy import deepcopy
        steps = list(law.ordinals(2,0,1))
        original = law.execute([steps],'-I')[0]
        law.verify_ordinals(steps,original)
        for fault in ('dense','stale','probe','carry','replay','translated'):
            with self.subTest(fault=fault):
                rows = deepcopy(original)
                events = rows[0]['events']
                if fault=='dense':
                    counts = {}
                    for _,_,s in events:
                        i = s['invocation']
                        counts[i] = counts.get(i,int(i==34))+1
                        s['candidate'] = counts[i]
                elif fault=='stale':
                    next(s for x,_,s in events if x==21)['accepted'] = True
                elif fault=='probe':
                    for _,_,s in events:
                        s['kind'] = 'full'
                elif fault=='carry':
                    for _,_,s in rows[-1]['events']:
                        s['invocation'] += 79
                elif fault=='replay':
                    rows[1]['calls'].pop()
                else:
                    rows[-2]['events'][-1][2]['candidate'] += 1
                with self.assertRaises(ValueError):
                    law.verify_ordinals(steps,rows)

    def test_journal(self):
        for seed,suffix in [(1602101,''),(1602259,'-fresh')]:
            batch = law.run(law.journal,seed)
            self.assertEqual(batch,report('public-journal'+suffix))
            batch = report('before-files-journal'+suffix)
            self.assertEqual(len(batch['subsets']),10)
            for name,r in batch['subsets'].items():
                self.assertEqual((r['exact'],r['total']),(0,4))
                self.assertEqual(r['first']['native']['stored'],[])
                self.assertEqual(r['first']['native']['titles'],[])

    def test_observation_files_repair(self):
        for name in ('profiles','journal','wire'):
            for suffix in ('','-fresh'):
                old = report('before-files-'+name+suffix)
                new = report(('before-steps-' if name=='wire' else 'public-')+name+suffix)
                for key in ('law','seed','examples','hegeltest','libhegel'):
                    self.assertEqual(old[key],new[key])
                self.assertEqual(list(old['subsets']),list(new['subsets']))
                for step,r in new['subsets'].items():
                    partial = name=='wire' and step in ('all','callback','raised','shrinking')
                    self.assertEqual((r['total'],r['exact']),(4,0 if partial else 4),(name,step))
                    self.assertGreaterEqual(r['exact'],old['subsets'][step]['exact'])
                    if partial:
                        self.assertEqual(r['same_execution'],4)
                        self.assertTrue(r['first']['field'].endswith('.shrink.candidate'))
                        self.assertEqual(r['first']['native']['files'],r['first']['original']['files'])

    def test_journal_mutations(self):
        steps = list(law.journal(2,0,1))
        rows, = law.execute([steps],'-I')
        cases = {name:r for (name,_,_),r in zip(steps,rows,strict=True)}
        baseline = cases['both']
        self.assertEqual(baseline['hints'],['AAEAAAAACgEAAAAH']*2)
        self.assertEqual([e[2:] for e in baseline['events']],
                         [[0,0],[1,0],[2,0],[2,1],[3,1],[3,2],[3,3]])
        self.assertEqual(baseline['totals'][-1],[3,4,True,1])
        self.assertEqual(cases['joined'],baseline)
        self.assertEqual(cases['alone'],cases['parent'])
        self.assertEqual(cases['alone']['stored'],baseline['stored'])
        for edit in ('reverse','disable','enable','alone'):
            self.assertIsNotNone(law.difference(baseline,cases[edit]))
        for field in ('stored','titles','events'):
            truncated = dict(baseline,**{field:baseline[field][1:]})
            self.assertIsNotNone(law.difference(baseline,truncated))

    def test_wire_histories(self):
        for seed,suffix in [(1572101,''),(1572285,'-fresh')]:
            actual = law.run(law.wire,seed)
            self.assertEqual(actual,report('public-wire'+suffix))
            actual = report('before-summary-wire'+suffix)
            self.assertEqual(len(actual['subsets']),11)
            for name,result in actual['subsets'].items():
                self.assertEqual((result['exact'],result['same_execution'],result['total']),(0,4,4),name)
                first = result['first']
                self.assertEqual(first['native']['files'][::2],[0,0])
                if name not in ('callback','callback-replay'):
                    o = first['original']
                    self.assertEqual(o['files'],[len(o['events']),True,1,True])

    def test_wire_mutations(self):
        steps = list(law.wire(2,0,1))
        inputs = {n:p for n,p,_ in steps}
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            rows = {n:r for (n,_,_),r in zip(steps,results,strict=True)}
            events = rows['all']['events']
            self.assertEqual([e[0] for e in events],['failed','gave_up','failed','failed','failed'])
            self.assertEqual([e[4]['shrink']['accepted'] for e in events[1:4]],[False,True,False])
            self.assertEqual(rows['confirmation']['events'],events[-1:])
            self.assertIsNone(events[1][4]['reproduction_blob'])
            minimum,probe = [e[4]['reproduction_blob'] for e in events[2:4]]
            self.assertEqual((minimum,probe),('AAEAAAAACgEAAAAB','AAEAAAAACgEAAAAC'))
            self.assertEqual(events[-1][4]['reproduction_blob'],minimum)
            replay = [('changed',dict(inputs['minimum-changed'],blob=tape),None)
                      for tape in (minimum,probe)]
            (miss,hit), = law.execute([replay],flag)
            self.assertEqual(miss,rows['minimum-changed'])
            self.assertEqual(hit,rows['probe-changed'])
            self.assertEqual((miss['calls'],hit['calls']),([1]*4,[2]))
            self.assertEqual(hit['failures'],[['ValueError',[2]]])
            self.assertEqual(miss['failures'],[['DidNotReproduce',[]]])

    def test_partition_histories(self):
        depths = set()
        for seed,suffix in [(1573101,''),(1573262,'-fresh')]:
            actual = law.run(law.partitions,seed)
            self.assertEqual(actual,report('public-partitions'+suffix))
            self.assertEqual(len(actual['subsets']),14)
            for name,result in actual['subsets'].items():
                self.assertEqual((result['exact'],result['total']),(4,4),name)
            for row in actual['examples']:
                depths.add(next(law.partitions(**row))[1]['depth'])
        self.assertEqual(depths,{0,1,2})

    def test_partition_mutations(self):
        steps = list(law.partitions(2,0,1))
        inputs = {n:p for n,p,_ in steps}
        for flag in ('-I','-S'):
            (source,), = law.execute([[next(law.profiles(2,0,1))]],flag)
            a,b = [errors[0][2][-1].split('"')[1] for errors in (source['initial'][2],source['failures'])]
            self.assertEqual([a,b],inputs['alarm']['tapes'])
            replay = [('actual',dict(inputs[n],tapes=t),None) for n,t in
                      [('duplicate',[b,a,b]),('duplicate-only',[b,a,b]),('alarm',[a,b]),
                       ('fix-alarm',[a,b]),('alarm',[b,a]),('mixed',[a,b]),('only-control',[a,b])]]
            (dup,fixed,pair,single,swap,mixed,rejected), = law.execute([replay],flag)
            yes,no = dup['split']
            self.assertTrue(yes[1])
            self.assertFalse(no[1])
            first,inner,last = yes[4]
            self.assertEqual([first[-1],inner[4][0][-1],last[-1]],[0,2,3])
            self.assertEqual(inner[3],no[4][0][3])
            self.assertEqual(inner[3],['x_1 = 7'])
            self.assertEqual(fixed['calls'],[5,7,7,7,7,5])
            self.assertIsNone(fixed['remaining'])
            kept, = pair['remaining'][4]
            bare, = single['failures']
            self.assertEqual(kept[:-1],bare[:-1])
            self.assertEqual((kept[-1],bare[-1]),(1,0))
            self.assertEqual(pair['remaining'][3],['outer'])
            self.assertEqual(swap['calls'],[5,7])
            self.assertEqual(mixed['calls'],[7,5])
            self.assertEqual(rejected['calls'],single['calls'])

    def test_annual_histories(self):
        for seed,suffix in [(1574101,''),(1574287,'-fresh')]:
            actual = law.run(law.annual,seed)
            self.assertEqual(actual,report('public-annual'+suffix))
            self.assertEqual(len(actual['subsets']),26)
            for name,result in actual['subsets'].items():
                if name.startswith('invalid-'):
                    self.assertEqual((result['exact'],result['total']),(4,4))
                else:
                    self.assertEqual((result['exact'],result['errors'],result['total']),(0,4,4))
                    self.assertEqual(result['first']['native']['failures'],
                                     [['AttributeError',["'ZoneSource' object has no attribute 'add_zone'"]]])

    def test_annual_mutations(self):
        steps = list(law.annual(2,0,1))
        inputs = {n:p for n,p,_ in steps}
        results, = law.execute([steps],'-I')
        rows = {n:r for (n,_,_),r in zip(steps,results,strict=True)}
        tape, = rows['generate']['hints']
        self.assertEqual(tape,'AAEAAAAACgEAAAAH')
        names = ['start-lower-0','julian','repair','restore','changed']
        replay = [(n,dict(inputs[n],blob=tape),None) for n in names]
        actual, = law.execute([replay],'-I')
        self.assertEqual(actual,[rows[n] for n in names])
        self.assertEqual([len(r['calls']) for r in actual],[1,4,1,4,4])
        _,old,error,unchanged,new = rows['repair']['calls'][0]
        self.assertEqual(error[0],'InvalidArgument')
        self.assertEqual(old,unchanged)
        self.assertEqual((old[0],new[0]),('unique','fold'))
        self.assertEqual(new[3],'2024-02-28T18:00:00+00:00')
        self.assertEqual(rows['start-lower-1']['calls'][0][1][3],'2024-02-28T17:30:00+00:00')
        for side,kind in [('start','fold'),('end','gap')]:
            for flip in (0,1):
                readings = [rows[f'{side}-{edge}-{flip}']['calls'][0][1]
                            for edge in ('before','lower','last','after')]
                self.assertEqual([r[0] for r in readings],['unique',kind,kind,'unique'])
                selected = readings[1][1+(7+flip)%2]
                self.assertEqual(readings[1][4]==selected,side=='start')

    def test_loading_histories(self):
        for seed,suffix in [(1575101,''),(1575271,'-fresh')]:
            actual = law.run(law.loading,seed)
            self.assertEqual(actual,report('public-loading'+suffix))
            self.assertEqual(len(actual['subsets']),17)
            for name,result in actual['subsets'].items():
                if name in ('generate','version','version-changed'):
                    self.assertEqual((result['exact'],result['total']),(4,4))
                else:
                    self.assertEqual((result['exact'],result['errors'],result['total']),(0,4,4))
                    error, = result['first']['native']['failures']
                    self.assertEqual(error[0],'AttributeError')
                    self.assertIn({'eager-oracle':'add_oracle','eager-bytes':'add_tzif'}.get(
                        name,'timezone_offset_at'),error[1][0])

    def test_loading_mutations(self):
        steps = list(law.loading(2,0,1))
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            tape, = results[0]['hints']
            self.assertEqual(tape,'AAEAAAAACgEAAAAH')
            replay = [(n,dict(p,blob=tape),None) for n,p,_ in steps[1:]]
            actual, = law.execute([replay],flag)
            self.assertEqual(actual,results[1:])
            self.assertEqual([len(r['calls']) for r in actual[:2]],[1,4])
            if flag=='-S':
                continue
            rows = {n:r['calls'][0] for (n,_,_),r in zip(replay,actual,strict=True)}
            self.assertEqual(rows['missing'].count(['first','Test/Key']),1)
            self.assertEqual(rows['declared-fields'].count(['first','Test/Key']),4)
            self.assertEqual(rows['alias-error'][1:3],[['first','Test/Alias'],['first','Test/Key']])
            self.assertIs(rows['alias-error'][3][-1],True)
            self.assertEqual(rows['alias-error'][5],['second','Test/Key'])
            probe = ['probe',946684800]
            for name,eager in [('eager-oracle',True),('declared-oracle',False)]:
                row = rows[name]
                self.assertEqual(row.count(probe),1)
                self.assertEqual(row.index(probe)<row.index('ready'),eager)
                self.assertEqual(row[-2:],rows['eager-bytes'][-2:])

    def test_sequence_histories(self):
        for seed,suffix in [(1576101,''),(1576259,'-fresh')]:
            actual = law.run(law.sequences,seed)
            self.assertEqual(actual,report('public-sequences'+suffix))
            self.assertEqual(len(actual['subsets']),22)
            for name,result in actual['subsets'].items():
                broken = name in ('inner','inner-changed','comment','comment-changed','wide')
                self.assertEqual((result['exact'],result['total']),(0 if broken else 4,4),name)

    def test_sequence_mutations(self):
        steps = list(law.sequences(2,0,1))
        for flag in ('-I','-S'):
            results,(layout,) = law.execute([steps,[next(law.layout(2,0,1))]],flag)
            digit, = results[0]['hints']
            bits, = layout['hints']
            replay = [(n,dict(p,blob=bits if 'wrapped' in p else digit),None) for n,p,_ in steps[1:]]
            actual, = law.execute([replay],flag)
            self.assertEqual(actual,results[1:])
            rows = {n:r['calls'][0] for (n,_,_),r in zip(replay,actual,strict=True)}
            self.assertEqual(rows['noop-bare'][-3:],['NotPrintable','',True])
            self.assertEqual(rows['silent-bare'][-3:],[['draw',True],'',False])
            self.assertEqual(rows['noop-wrapped'],rows['silent-bare'])
            self.assertEqual(rows['live-bare'][-2:],['[False, ]',True])
            self.assertEqual(rows['live-wrapped'][-2:],['[False,\n True]',False])
            self.assertEqual(rows['inner'][:-1],rows['prefix'][:-1])
            self.assertEqual(rows['inner']==rows['prefix'],flag=='-S')
            self.assertEqual(rows['wide'],rows['comment'])
            self.assertEqual('7,  # note' in rows['comment'][-1],flag=='-I')
            self.assertNotIn('note',rows['fit'][-1])

    def test_gate_histories(self):
        for seed,suffix in [(1577101,''),(1577259,'-fresh')]:
            actual = law.run(law.gates,seed)
            self.assertEqual(actual,report('public-gates'+suffix))
            self.assertEqual(len(actual['subsets']),12)
            for name,result in actual['subsets'].items():
                diagnostic = name in ('cutoff','reverse','cause','generated-only')
                self.assertEqual((result['exact'],result['total']),(0 if diagnostic else 4,4),name)
                if diagnostic:
                    pair = result['first']
                    self.assertEqual(pair['original']['calls'],pair['native']['calls'])
                    self.assertEqual(pair['original']['retry']['calls'],pair['native']['retry']['calls'])

    def test_gate_mutations(self):
        steps = list(law.gates(2,0,1))
        inputs = {n:p for n,p,_ in steps}
        for flag in ('-I','-S'):
            results, = law.execute([steps],flag)
            rows = {n:r for (n,_,_),r in zip(steps,results,strict=True)}
            self.assertEqual(rows['cutoff']['calls'][-1],1925)
            self.assertEqual(len(rows['cutoff']['calls']),51)
            self.assertEqual(rows['cause']['cause'],rows['cutoff']['failures'][0])
            self.assertEqual(rows['cause']['failures'],rows['explicit-only']['failures'])
            self.assertEqual(rows['cause']['retry'],rows['group']['retry'])
            self.assertEqual(rows['group']['calls'][51:],[128]*6)
            def recording(run):
                return run['failures'][0][2][-1].split('"')[1]
            late,early = recording(rows['released']),recording(rows['released']['retry'])
            self.assertEqual(late,'AAEAAAAACgIAAACAAA==')
            names = ['all-replay','no-generation','empty-replay']
            replay = [(n,dict(inputs[n],blob=early if n=='empty-replay' else late),None) for n in names]
            replay.append(('swap',dict(inputs['empty-replay'],blob=late),None))
            actual, = law.execute([replay],flag)
            self.assertEqual(actual[:-1],[rows[n] for n in names])
            self.assertEqual(actual[-1]['calls'],[128])
            self.assertEqual(actual[-1]['retry']['calls'],[128]*4)

    def test_ceiling_reports(self):
        matched = {'adjacent','projected','enabled','normal','excluded','restored','stale','retry'}
        for seed,suffix in [(1579101,''),(1579259,'-fresh')]:
            result = law.run(law.ceilings,seed)
            self.assertEqual(result,report('public-ceilings'+suffix))
            self.assertEqual(len(result['subsets']),16)
            self.assertTrue(all(g==dict(exact=4,total=4) for g in result['subsets'].values()))
            before = report('python-float-before/public-'+result['law']+suffix)
            self.assertEqual(before['examples'],result['examples'])
            self.assertEqual(before['subsets'].keys(),result['subsets'].keys())
            for name,group in before['subsets'].items():
                self.assertEqual(group['exact'],4 if name in matched else 0,name)
                self.assertEqual(group['total'],4)
                if name not in matched:
                    self.assertEqual(group['first']['native']['calls'][0],['0000000000000000',True])

    def test_ceiling_tape_and_predicate_mutations(self):
        steps = list(law.ceilings(2,0,1))
        ps = {name:p for name,p,_ in steps}
        self.assertEqual(ps['open-zero']['blob'],'AAIAAAAC/////////8cBAQ==')
        self.assertEqual(ps['projected']['blob'],'AAIAAAACAAAAAAAAoLYBAQ==')
        self.assertEqual(dict(ps['open-zero'],negative=False),ps['opposite'])
        self.assertEqual(dict(ps['projected'],subnormal=True),ps['enabled'])
        mutations = [('raw',dict(ps['open-zero'],blob=ps['projected']['blob']),None),
                     ('suffix',dict(ps['enabled'],blob='AAIAAAACAAAAAAAAoLYBAA=='),None)]
        for flag in ('-I','-S'):
            outputs, = law.execute([steps+mutations],flag)
            actual = {name:r for (name,_,_),r in zip(steps+mutations,outputs,strict=True)}
            self.assertEqual(actual['raw'],actual['projected'])
            self.assertEqual(actual['raw']['calls'],[[]]*4)
            self.assertEqual(actual['suffix']['calls'],[['b6a0000000000000',False]])
            self.assertEqual(actual['enabled']['calls'],[['b6a0000000000000',True]])
            self.assertEqual(actual['cross'],actual['closed'])
            self.assertEqual(actual['retry']['calls'],[['b810000000000000',True]])
            self.assertEqual(len(actual['opposite']['calls']),4)
            self.assertEqual(len(actual['open-zero']['calls']),1)

    def test_floor_reports(self):
        import direct_floors as direct
        from affine_history import measure
        different = {'disabled','retry','opposite','inside','across','minus-zero'}
        for seed,suffix in [(1580101,''),(1580259,'-fresh')]:
            result = law.run(law.floors,seed)
            self.assertEqual(result,report('public-floors'+suffix))
            self.assertEqual(len(result['subsets']),21)
            self.assertTrue(all(g==dict(exact=4,total=4) for g in result['subsets'].values()))
            before = report('python-float-before/public-'+result['law']+suffix)
            self.assertEqual(before['examples'],result['examples'])
            self.assertEqual(before['subsets'].keys(),result['subsets'].keys())
            for name,group in before['subsets'].items():
                self.assertEqual(group['exact'],0 if name in different else 4,name)
                self.assertEqual(group['total'],4)
            rows,cases,digest = direct.campaign(seed)
            data = report('direct-floors'+suffix)
            self.assertEqual((rows,digest,seed),(data['examples'],data['sha256'],data['seed']))
            self.assertEqual(rows,result['examples'])
            groups = measure('python -S ../implementations/python/worker.py',cases)
            self.assertEqual({'python':groups},data['workers'])
            self.assertEqual(set(groups),set(result['subsets'])-{'empty','retry','opposite'})
            self.assertTrue(all(g['counts']==dict(exact=4) for g in groups.values()))
            before = report('python-float-before/direct-floors'+suffix)
            self.assertEqual(before['sha256'],digest)
            self.assertEqual(before['workers']['python'].keys(),groups.keys())
            for name,g in before['workers']['python'].items():
                category = 'exact'
                if name in ('finite-only','clipped'):
                    category = 'accepted-stale'
                elif name in ('direct','widen','wide-power'):
                    category = 'replay:event'
                    self.assertEqual(g['first']['difference']['field'],
                                     '.choice_nodes[0].constraints.max_value')
                elif name in different:
                    category = 'replay:event'
                    self.assertEqual(g['first']['difference']['field'],'.draws[0][0][1]')
                self.assertEqual(g['counts'],{category:4},name)

    def test_floor_controls(self):
        steps = list(law.floors(2,0,1))
        inputs = {name:p for name,p,_ in steps}
        self.assertEqual(inputs['disabled']['blob'],'AAIAAAACAAAAAAAA8EcBAQ==')
        self.assertEqual(inputs['neighbor']['blob'],'AAIAAAACAQAA4P//70cBAQ==')
        self.assertEqual(inputs['only-infinity']['blob'],'AAIAAAACAAAAAAAA8H8BAQ==')
        self.assertEqual(dict(inputs['disabled'],negative=True),inputs['opposite'])
        self.assertEqual(inputs['retry'],inputs['disabled'])
        for flag in ('-I','-S'):
            outputs, = law.execute([steps],flag)
            results = {name:r for (name,_,_),r in zip(steps,outputs,strict=True)}
            self.assertEqual(results['disabled'],results['retry'])
            self.assertEqual(results['empty']['calls'],[])
            self.assertEqual(results['empty']['failures'][0][0],'InvalidArgument')
            for name in ('finite-only','no-infinity','clipped','excluded','wide-infinity'):
                self.assertEqual(results[name]['calls'],[[]]*4)
            self.assertEqual(results['only-infinity']['calls'],[['7ff0000000000000',True]])
            self.assertEqual(results['neighbor']['calls'],[['47efffffe0000000',True]])
            self.assertEqual(results['widen']['calls'],[['47efffffe0000001',True]])
            self.assertEqual(len(results['opposite']['calls']),4)
            self.assertEqual(len(results['disabled']['calls']),1)

    def test_special_reports(self):
        from affine_history import measure
        import direct_specials
        for seed,suffix in [(1581103,''),(1581259,'-fresh')]:
            result = law.run(law.specials,seed)
            self.assertEqual(result,report('public-specials'+suffix))
            self.assertEqual(len(result['subsets']),16)
            for group in result['subsets'].values():
                self.assertEqual(group,dict(exact=4,total=4))
            rows,cases,digest = direct_specials.campaign(seed)
            self.assertEqual({r['k']%2 for r in rows},{0,1})
            self.assertEqual({r['budget']%2 for r in rows},{0,1})
            data = report('direct-specials'+suffix)
            self.assertEqual((rows,digest,seed),(data['examples'],data['sha256'],data['seed']))
            self.assertEqual(rows,result['examples'])
            groups = measure('python -S ../implementations/python/worker.py',cases)
            self.assertEqual({'python':groups},data['workers'])
            self.assertEqual(set(groups),set(result['subsets'])-{'opposite'})
            self.assertTrue(all(g['counts']==dict(exact=4) for g in groups.values()))
            before = report('python-float-before/direct-specials'+suffix)
            self.assertEqual(before['sha256'],digest)
            self.assertEqual(before['workers']['python'].keys(),groups.keys())
            for name,g in before['workers']['python'].items():
                category = 'exact'
                if name in ('outside','clipped'):
                    category = 'accepted-stale'
                elif name in ('edge','payload','finite'):
                    category = 'replay:event'
                    self.assertIn('.constraints.',g['first']['difference']['field'])
                self.assertEqual(g['counts'],{category:4},name)

    def test_special_mutations(self):
        steps = list(law.specials(2,0,1))
        inputs = {name:p for name,p,_ in steps}
        self.assertEqual(inputs['payload']['blob'],'AAIAAAACAQAAAAAA8H8BAQ==')
        self.assertEqual(dict(inputs['payload'],negative=True),inputs['opposite'])
        swap = dict(inputs['payload'],blob=inputs['blocked']['blob'])
        for flag in ('-I','-S'):
            outputs, = law.execute([steps+[('swap',swap,None)]],flag)
            rows = dict(zip(inputs,outputs[:-1],strict=True))
            self.assertEqual(outputs[-1]['calls'],[[]]*4)
            self.assertEqual(rows['payload']['calls'],[['7ff0000000000001',True]])
            self.assertEqual(rows['opposite']['calls'],rows['payload']['calls']*4)
            self.assertEqual(rows['neither']['calls'],[[]]*4)
            self.assertEqual(rows['rounded'],rows['edge'])
            self.assertEqual(rows['outside']['calls'],[[]]*4)
