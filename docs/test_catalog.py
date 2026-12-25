import json
import re
import unittest

from catalog import DOCS, SOURCE, catalog, ports
from historical_workers import workers_33


class CatalogTest(unittest.TestCase):
    def setUp(self):
        self.items = json.loads((DOCS/'properties.json').read_text())
        self.source = SOURCE.read_text()

    def test_guide_rejects_unregistered_and_missing_checks(self):
        import build
        with self.assertRaisesRegex(ValueError, 'Unregistered'):
            build.index_sections('<details id="unknown"><summary>Example</summary></details>',set())
        with self.assertRaisesRegex(ValueError, 'Missing checks'):
            build.index_sections('',set())
        with self.assertRaisesRegex(ValueError, 'Duplicate property ID'):
            build.index_sections('',{'public-ties'})

    def test_each_family_has_current_source(self):
        branches = catalog(self.items, self.source)
        self.assertEqual(len(self.items), len(branches))
        self.assertIn('num', [b.name for b in branches['integer'][1:]])

    def test_documentation_drift(self):
        for items in [self.items[:-1], self.items + self.items[:1],
                      [dict(self.items[0], id='retired'), *self.items[1:]],
                      [dict(self.items[0], description=''), *self.items[1:]]]:
            with self.assertRaises(ValueError):
                catalog(items, self.source)

    def test_moved_lines_are_harmless_but_code_changes_need_review(self):
        catalog(self.items, '\n' + self.source)
        with self.assertRaisesRegex(ValueError, 'Review descriptions'):
            catalog(self.items, self.source.replace('lo = num(-100, 50)', 'lo = num(-99, 50)'))

    def test_wrong_dispatch_key(self):
        with self.assertRaisesRegex(ValueError, 'source differs'):
            catalog(self.items, self.source.replace('if family == "wide":', 'if family == "wrong":'))

    def test_source_and_baseline_coverage(self):
        data = json.loads((DOCS/'ports.json').read_text())
        ports(data)
        for missing in ('racket', 'hiasinho'):
            with self.assertRaises(ValueError):
                ports([p for p in data if missing not in (p['directory'], p['baseline'])])

    def test_bridge_only_describes_upstream(self):
        data = json.loads((DOCS/'ports.json').read_text())
        next(p for p in data if not p['baseline'])['upstream_bridge'] = 'C ABI'
        with self.assertRaisesRegex(ValueError, 'Bridge metadata'):
            ports(data)

    def test_historical_workers_survive_catalog_growth(self):
        from build import original_workers
        ranked = json.loads((DOCS.parent / 'properties/reports/matrix.json').read_text())
        before = original_workers(ranked)
        ranked['workers']['future'] = {}
        self.assertEqual(original_workers(ranked), before)
        del ranked['workers']['racket']
        with self.assertRaisesRegex(ValueError, 'Missing historical worker'):
            original_workers(ranked)

    def test_changed_input_invalidates_upstream_comparison(self):
        from build import matrix_data, upstream_sample
        data = ports(json.loads((DOCS/'ports.json').read_text()))
        ids = {item['id'] for item in self.items}
        _, report = matrix_data(data, ids)
        report['inputs'][0]['budget'] += 1
        with self.assertRaisesRegex(ValueError, 'Refresh upstream sample'):
            upstream_sample(next(p for p in data if p.get('baseline')), report, ids)

    def test_list_replay_table_rejects_stale_evidence(self):
        from build import list_replay_table
        from pathlib import Path
        from tempfile import TemporaryDirectory
        directory = DOCS.parent / 'properties/reports'
        with TemporaryDirectory() as tmp:
            target = Path(tmp)
            for source in directory.glob('list-replay-*.json'):
                (target / source.name).write_bytes(source.read_bytes())
            matrix = 'list-multiple-high-matrix.json'
            (target / matrix).write_bytes((directory / matrix).read_bytes())
            path = target / 'list-replay-current.json'
            report = json.loads(path.read_text())
            for field, value in [('sha256', {}), ('passing_callbacks', ['go'] * 30),
                                 ('request', {}), ('nonfailures', -1)]:
                path.write_text(json.dumps(dict(report, **{field: value})))
                with self.subTest(field=field), self.assertRaises(ValueError):
                    list_replay_table(target)

    def test_supplemental_matrix_rejects_stale_evidence(self):
        from build import supplemental_data
        from copy import deepcopy
        directory = DOCS.parent / 'properties/reports'
        report = json.loads((directory / 'list-minima-matrix.json').read_text())
        inputs, workers = supplemental_data(report, directory)
        self.assertEqual(len(inputs), 111)
        self.assertEqual(inputs[26]['seed'], 1451880)
        with self.assertRaisesRegex(ValueError, 'Oracle version mismatch'):
            supplemental_data(dict(report, libhegel='other'), directory)
        self.assertEqual(len(workers), 30)
        self.assertLessEqual(workers.keys(), json.loads((directory / 'matrix.json').read_text())['workers'].keys())
        self.assertTrue(all(row['matched'] == len(inputs) for row in workers.values()))
        self.assertTrue(all(x['program']['fail_at'] > x['program']['hi'] for x in inputs[75:]))
        for field, value in [('sha256', 'stale'), ('count', 27), ('start', 1)]:
            bad = deepcopy(report)
            bad['sources']['list-minima-before.json'][field] = value
            with self.assertRaises(ValueError):
                supplemental_data(bad, directory)
        bad = deepcopy(report)
        bad['workers']['ruby']['list-minima-before.json']['matched'] -= 1
        with self.assertRaisesRegex(ValueError, 'Bad counts'):
            supplemental_data(bad, directory)
        bad = deepcopy(report)
        row = bad['workers']['ruby']['list-minima-before.json']
        row.update(matched=25, errors=1, error=dict(index=26, message='wrong report'))
        with self.assertRaisesRegex(ValueError, 'Wrong witness'):
            supplemental_data(bad, directory)

    def test_cpp_regression_inputs(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        for name, count, paths in [('cpp-tree-map', 50, 22), ('cpp-values', 2757, 2)]:
            report = json.loads((directory / f'{name}-matrix.json').read_text())
            inputs, workers = supplemental_data(report, directory)
            self.assertEqual(len(inputs), count)
            self.assertEqual(len(workers), paths)
            self.assertTrue({'cpp', 'cpp-adapted'} <= workers.keys())
            for worker, row in workers.items():
                with self.subTest(worker=worker):
                    self.assertEqual(row['matched'], count)

    def test_ocaml_tree_regressions(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        for name, count, paths in [('matrix', 226, 24), ('history', 989, 2)]:
            report = json.loads((directory / f'ocaml-tree-{name}.json').read_text())
            inputs, workers = supplemental_data(report, directory)
            self.assertEqual(len(inputs), count)
            self.assertEqual(len(workers), paths)
            self.assertTrue({'ocaml', 'ocaml-adapted'} <= workers.keys())
            for worker, row in workers.items():
                with self.subTest(worker=worker):
                    self.assertEqual(row['matched'], count)

    def test_tree_marker_comparisons(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        for report, count, paths in [('matrix', 256, 27), ('history', 989, 3)]:
            data = json.loads((directory / f'tree-native-{report}.json').read_text())
            cases, workers = supplemental_data(data, directory)
            self.assertEqual(len(cases), count)
            self.assertEqual(len(workers), paths)
            self.assertTrue({'haskell', 'nassersala', 'semantical'} <= workers.keys())
            for worker, row in workers.items():
                with self.subTest(worker=worker):
                    self.assertEqual(row['matched'], count)
        for stage in ('before', 'current'):
            data = json.loads((directory / f'tree-markers-{stage}.json').read_text())
            self.assertEqual(len(data['cases']), 11)
            failed = {'branch-int', 'branch-true', 'forced-int', 'forced-true', 'omit-3'}
            for errors in data['workers'].values():
                self.assertEqual(set(errors), failed if stage == 'before' else set())

    def test_v_address_replay(self):
        from hashlib import sha256
        directory = DOCS.parent / 'properties/reports'
        replay = json.loads((directory / 'v-address-replay.json').read_text())
        bounds = json.loads((directory / 'v-address-bounds.json').read_text())
        reference = json.loads((directory / 'address-bounds.json').read_text())
        self.assertEqual(bounds['examples'], reference['examples'])
        self.assertEqual(bounds['workers'], {'v': {}})
        for key in ('hegeltest', 'libhegel', 'revision'):
            self.assertEqual(bounds[key], replay[key])
        self.assertEqual(replay['workers'], {'v': {'matched': 289}})
        sources = {}
        for name, start, count in [('v-address.json', 0, 256), ('ipv4-prefixes.json', 256, 33)]:
            raw = (directory / name).read_bytes()
            sources[name] = dict(start=start, count=count, sha256=sha256(raw).hexdigest())
            report = json.loads(raw)
            self.assertEqual(count, len(report['examples']) if 'examples' in report else
                             sum(len(b['inputs']) + len(b['findings']) for b in report['batches']))
        self.assertEqual(replay['sources'], sources)

    def test_recursive_port_evidence(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return json.loads((directory / (name + '.json')).read_text())

        ranked = read('matrix')
        current = workers_33(ranked)
        three = {'blood', 'clever', 'v'}
        for name, size, paths in [('tree-new-matrix', 768, three | {'racket', 'go'}),
                                  ('tree-new-history', 1711, three),
                                  ('tree-ports-matrix', 96, current)]:
            inputs, workers = supplemental_data(read(name), directory)
            self.assertEqual(len(inputs), size)
            self.assertEqual(workers.keys(), paths)
            for worker, row in workers.items():
                self.assertEqual(row['matched'], size, worker)
        comparison = read('tree-ports-matrix')
        source = comparison['sources']['v-tree-integers.json']
        replay = read('tree-ports-replay')
        self.assertEqual(replay['source'], 'v-tree-integers.json')
        self.assertEqual(replay['sha256'], source['sha256'])
        self.assertEqual(replay['programs'], source['count'])
        self.assertEqual(replay['workers'], dict.fromkeys(current, source['count']))
        self.assertTrue(0 <= replay['forced_stops'] <= replay['programs'])
        positions = read('tree-positions')
        self.assertEqual(positions['workers'], dict.fromkeys(current, {}))
        for report in (positions, replay):
            for key in ('hegeltest', 'libhegel', 'revision'):
                self.assertEqual(report[key], comparison[key])

    def test_signed_tree_reports(self):
        from pathlib import Path
        from build import signed_tree_table, supplemental_data
        from tempfile import TemporaryDirectory
        directory = DOCS.parent / 'properties/reports'
        for name, size, paths in [('tree-signed-matrix.json', 466, 30), ('tree-all-history.json', 1245, 3)]:
            inputs, workers = supplemental_data(json.loads((directory / name).read_text()), directory)
            self.assertEqual((len(inputs), len(workers)), (size, paths))
            for worker, row in workers.items():
                self.assertEqual(row['matched'], size, worker)
        table = signed_tree_table(directory)
        self.assertIn('1,950 / 1,950', table)
        self.assertIn('330 / 330', table)
        with TemporaryDirectory() as temp:
            root = Path(temp)
            for name in ('matrix.json', 'tree-signed-matrix.json', 'tree-markers-all.json',
                         'tree-markers-before.json', 'tree-signed-replay.json'):
                (root / name).write_bytes((directory / name).read_bytes())
            path = root / 'tree-signed-replay.json'
            data = json.loads(path.read_text())
            data['sha256'] = '0' * 64
            path.write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, 'Stale signed tree replay'):
                signed_tree_table(root)

    def test_signed_pair_baselines(self):
        import hashlib
        directory = DOCS.parent / 'baselines/samples'
        batch, = json.loads((directory / 'signed-pair-input.json').read_text())['batches']
        inputs = [dict(case, family=batch['family']) for case in batch['inputs']]
        digest = hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest()
        for key in ('python', 'lean', 'elixir'):
            row = json.loads((directory / f'signed-pair-{key}.json').read_text())
            full = json.loads((directory / f'{key}.json').read_text())
            self.assertEqual(row['inputs_sha256'], digest)
            for field in ('project', 'revision', 'identity'):
                self.assertEqual(row[field], full[field])
            family = row['families']['signed-cardinality']
            self.assertEqual(family['counts']['run'], 1)
            if key == 'python':
                self.assertEqual(family['counts']['run_matches'], 1)
            else:
                self.assertEqual(family['run_difference'],
                                 dict(field='.trace[0].draws[0]', index=0, actual=2**127, oracle=2**127-1))

    def test_affine_replay_evidence(self):
        from build import supplemental_data, strict_replay_summary
        directory = DOCS.parent / 'properties/reports'
        matrix = 'affine-predicates-matrix.json'
        replay = 'affine-predicates-replay.json'
        report = json.loads((directory / matrix).read_text())
        inputs, workers = supplemental_data(report, directory)
        self.assertEqual(len(inputs), 96)
        self.assertTrue(all(row['program']['kind'] == 'affine' for row in inputs))
        self.assertEqual(len(workers), 30)
        self.assertTrue(all(row['matched'] == len(inputs) for row in workers.values()))
        self.assertIn('matched 62 failures and 62 changed predicates',
                      strict_replay_summary(directory, matrix, replay))
        before = json.loads((directory / 'scalar-predicates-before.json').read_text())
        after = json.loads((directory / 'scalar-predicates.json').read_text())
        self.assertEqual(after['requests'], before['requests'])
        self.assertEqual(after['revision'], report['revision'])
        self.assertEqual([req['program']['kind'] for req in after['requests']], ['integer', 'affine'])
        for stage, passes in ((before, 16), (after, 30)):
            self.assertEqual(stage['workers'].keys(), workers.keys())
            rows = list(stage['workers'].values())
            self.assertEqual(sum(row['affine']['pass'] == 'pass' for row in rows), passes)
            for row in rows:
                self.assertEqual(row['integer']['pass'], 'pass')
                for kind in ('integer', 'affine'):
                    self.assertEqual(row[kind]['fail'], 'fail')
                    self.assertEqual(row[kind]['removed'], 'rejected')

    def test_counted_replay_evidence(self):
        from build import supplemental_data, strict_replay_summary
        directory = DOCS.parent / 'properties/reports'
        matrix_name = 'counted-joint-matrix.json'
        replay_name = 'counted-joint-replay.json'
        report = json.loads((directory / matrix_name).read_text())
        inputs, workers = supplemental_data(report, directory)
        self.assertEqual(len(inputs), 1305)
        self.assertEqual(len({json.dumps(x, sort_keys=True) for x in inputs}), 1300)
        ranked = json.loads((directory / 'matrix.json').read_text())
        families = {row['family'] for row in ranked['inputs'] if row['program']['kind'] == 'counted'}
        for name, count in [('typescript', 16), ('rust', 12), ('java', 12)]:
            fresh = json.loads((directory / f'{name}-counted.json').read_text())
            self.assertEqual({b['family'] for b in fresh['batches']}, families)
            self.assertTrue(all(len(b['inputs']) == count and b['failures'] == 0
                                for b in fresh['batches']))
        self.assertTrue(all(ranked['workers'][worker][family]['matched'] == ranked['count']
                            for worker in workers for family in families))
        self.assertEqual(len(workers), 30)
        self.assertTrue(all(row['matched'] == len(inputs) for row in workers.values()))
        old = json.loads((directory / 'counted-pass-errors.json').read_text())
        self.assertEqual(old['sha256'], report['sources'][old['source']]['sha256'])
        self.assertTrue(old['errors'].keys() <= workers.keys())
        self.assertEqual(len(old['errors']), 9)
        self.assertTrue(all(row['count'] == 76 and row['example'] for row in old['errors'].values()))
        summary = strict_replay_summary(directory, matrix_name, replay_name, 'counted-draws')
        self.assertIn('matched 765 failures and 765 changed predicates', summary)
        replay = json.loads((directory / replay_name).read_text())
        self.assertEqual(replay['sources'].keys(), report['sources'].keys())
        self.assertEqual(replay['revision'], report['revision'])
        self.assertEqual(summary, strict_replay_summary(directory, matrix_name, replay_name))

    def test_address_evidence(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        report = json.loads((directory / 'addresses-joint-matrix.json').read_text())
        inputs, workers = supplemental_data(report, directory)
        self.assertEqual(len(inputs), 1192)
        self.assertEqual(len({json.dumps(x, sort_keys=True) for x in inputs}), 1185)
        ranked = json.loads((directory / 'matrix.json').read_text())
        from build import original_workers
        self.assertEqual(workers.keys(), original_workers(ranked).keys())
        prefixes = json.loads((directory / 'ipv4-prefixes.json').read_text())
        self.assertEqual([x['case']['program']['prefix'] for x in prefixes['examples']], list(range(33)))
        for key, row in workers.items():
            self.assertEqual(row['matched'], len(inputs))
            for family in ('ipv4', 'ipv4-boundaries', 'ipv6', 'uuid'):
                self.assertEqual(ranked['workers'][key][family]['matched'], ranked['count'])

    def test_float_comparisons(self):
        from build import replay_table, supplemental_data
        directory = DOCS.parent / 'properties/reports'
        data = ports(json.loads((DOCS / 'ports.json').read_text()))
        report = json.loads((directory / 'float-joint-matrix.json').read_text())
        inputs, workers = supplemental_data(report, directory)
        self.assertEqual(len(inputs), 2169)
        self.assertEqual(len({json.dumps(x, sort_keys=True) for x in inputs}), 2165)
        self.assertEqual(len(workers), 16)
        self.assertTrue(all(w['matched'] == len(inputs) for w in workers.values()))
        table = replay_table(directory, data, 'float', ('rust-floats.json',))
        self.assertEqual(table.count('<td>0 / 864</td>'), 14)
        self.assertEqual(table.count('<td>864 / 864</td>'), 18)
        self.assertIn('36 boundary checks', table)

    def test_expanded_float_comparisons(self):
        from build import expanded_float_summary, supplemental_data
        directory = DOCS.parent / 'properties/reports'
        report = json.loads((directory / 'float-expanded-matrix.json').read_text())
        inputs, workers = supplemental_data(report, directory)
        self.assertEqual(len(inputs), 3465)
        self.assertEqual(len(workers), 23)
        self.assertTrue(all(w['matched'] == len(inputs) for w in workers.values()))
        ranked = json.loads((directory / 'matrix.json').read_text())
        families = {r['family'] for r in ranked['inputs'] if r['family'].startswith('float')}
        self.assertEqual(len(families), 9)
        for key in workers:
            for family in families:
                self.assertEqual(ranked['workers'][key][family]['matched'], ranked['count'])
        summary = expanded_float_summary(directory)
        self.assertIn('864 replay probes', summary)
        self.assertIn('36 changed-bound checks', summary)

    def test_float_endpoint_sweep(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        report = json.loads((directory / 'float-endpoint-matrix.json').read_text())
        inputs, workers = supplemental_data(report, directory)
        previous = json.loads((directory / 'float-expanded-matrix.json').read_text())
        self.assertEqual(workers.keys(), previous['workers'].keys() | {'sbcl'})
        self.assertEqual(len(inputs), 674)
        self.assertTrue(all(row['matched'] == len(inputs) for row in workers.values()))

    def test_additional_float_paths(self):
        from build import expanded_float_summary, supplemental_data
        directory = DOCS.parent / 'properties/reports'
        cohorts = [('float-five-matrix.json', 5300, {'odin', 'erlang', 'elixir', 'elixir-adapted', 'sbcl'}),
                   ('float-final-matrix.json', 5878, {'haskell', 'lean'})]
        for filename, size, expected in cohorts:
            report = json.loads((directory / filename).read_text())
            inputs, workers = supplemental_data(report, directory)
            self.assertEqual(len(inputs), size)
            self.assertEqual(workers.keys(), expected)
            self.assertTrue(all(row['matched'] == size for row in workers.values()))
            summary = expanded_float_summary(directory, filename)
            self.assertIn('864 replay probes', summary)
            self.assertIn('36 changed-bound checks', summary)

    def test_clone_and_new_port_campaigns(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        for name, size, paths in [
                ('clone-expanded', 1561, {'clojure', 'clojure-adapted', 'ocaml', 'ocaml-adapted',
                                          'rust', 'rust-adapted', 'nassersala', 'semantical'}),
                ('clone-rust-recheck', 1561, {'rust', 'rust-adapted'}),
                ('rust-interleaved', 141, {'rust', 'rust-adapted'}),
                ('java-streams', 436, {'java', 'typescript', 'racket'}),
                ('branch-pairs', 1020, {'cpp', 'cpp-adapted', 'elixir', 'elixir-adapted',
                                        'erlang', 'java', 'racket'}),
                ('java-clones', 624, {'go', 'java', 'racket'}),
                ('cpp-mixed', 433, {'cpp', 'cpp-adapted'}),
                ('stream-chains-cpp', 1299, {'cpp', 'cpp-adapted'}),
                ('stream-chains', 1299, {'cpp', 'cpp-adapted', 'elixir', 'elixir-adapted',
                                         'erlang', 'java', 'racket'}),
                ('typescript-clones', 312, {'typescript', 'racket'}),
                ('blood-sized', 1842, {'blood', 'v', 'racket'}),
                ('blood-scalar', 672, {'blood', 'racket'}),
                ('v-sized', 1762, {'v', 'racket'}),
                ('blood-v', 258, {'blood', 'v', 'racket', 'rust'})]:
            report = json.loads((directory / f'{name}-matrix.json').read_text())
            inputs, workers = supplemental_data(report, directory)
            self.assertEqual(len(inputs), size)
            self.assertEqual(workers.keys(), paths)
            for key, row in workers.items():
                if name == 'stream-chains' and key == 'cpp':
                    self.assertEqual(row['matched'], 1292)
                    self.assertEqual(row['differences'], 7)
                    continue
                mismatch = name == 'clone-expanded' and key in ('rust', 'rust-adapted')
                self.assertEqual(row['matched'], size - int(mismatch))
                if mismatch:
                    self.assertEqual(row['difference']['index'], 1214)
                    self.assertEqual(inputs[1214]['seed'], 1363374988791112094)
                    self.assertEqual(row['difference']['candidate'], -10)
                    self.assertEqual(row['difference']['rust'], -20)

    def test_mixed_branch_mutations_and_replay(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return json.loads((directory / (name + '.json')).read_text())

        cohort = set(read('clone-prefix')['workers'])
        self.assertEqual(len(cohort), 23)
        self.assertEqual(set(read('clone-prefix-before')['workers']),
                         {'go', 'python', 'python-frontend', 'racket', 'ruby',
                          'ruby-meganemura-adapted', 'rust', 'rust-adapted'})
        for suffix in ('-before', ''):
            inputs, workers = supplemental_data(read('stream-mutations' + suffix + '-matrix'), directory)
            self.assertEqual(len(inputs), 36)
            self.assertEqual(workers.keys(), cohort)
            for key, row in workers.items():
                if key == 'cpp' and suffix:
                    self.assertEqual(row['differences'], 13)
                    first = row['difference']
                    self.assertEqual(first['call'], 10)
                    self.assertEqual(inputs[first['index']]['budget'], 11)
                    self.assertEqual(first['candidate_draws'], [True, 40, True, 11])
                    self.assertEqual(first['rust_draws'], [True, 51, True, 15])
                else:
                    self.assertEqual(row['matched'], 36, key)
        strict = read('java-clones-strict')
        evidence = read('java-clones-matrix')
        self.assertIs(strict['exact_blob'], True)
        self.assertEqual(strict['sources'], {k: v['sha256'] for k, v in evidence['sources'].items()})
        for field in ('libhegel', 'hegeltest'):
            self.assertEqual(strict[field], evidence[field])
        self.assertEqual(strict['workers'], {
            name: dict(replays=436, changed=436, skipped=188) for name in ('java', 'racket', 'go')})

    def test_branch_blocks_and_v_streams(self):
        import hashlib
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return json.loads((directory / (name + '.json')).read_text())

        cohort = set(read('clone-prefix')['workers']) | {'v'}
        self.assertEqual(len(cohort), 24)
        for name, size in [('branch-blocks-before', 129), ('branch-blocks', 322), ('v-streams', 324)]:
            inputs, workers = supplemental_data(read(name + '-matrix'), directory)
            self.assertEqual(len(inputs), size)
            self.assertEqual(workers.keys(), cohort)
            for key, row in workers.items():
                if name == 'branch-blocks-before' and key not in ('rust', 'rust-adapted'):
                    self.assertEqual(row['differences'], 57, key)
                    self.assertEqual(row['difference']['category'], 'result.blob')
                else:
                    self.assertEqual(row['matched'], size, key)

        strict = read('v-streams-strict')
        self.assertIs(strict['exact_blob'], True)
        self.assertEqual(strict['sources'], {
            name: hashlib.sha256((directory / name).read_bytes()).hexdigest()
            for name in ('v-streams.json', 'java-streams.json', 'java-streams-before.json')})
        self.assertEqual(strict['workers'], {
            name: dict(replays=485, changed=485, skipped=239) for name in ('v', 'racket', 'go')})

        strict = read('branch-blocks-strict')
        matrix = read('branch-blocks-matrix')
        self.assertIs(strict['exact_blob'], True)
        self.assertEqual(strict['sources'], {k: v['sha256'] for k, v in matrix['sources'].items()})
        self.assertEqual(strict['workers'], {
            name: dict(replays=322, changed=322, skipped=0) for name in ('v', 'racket', 'go')})

    def test_fixed_pair_order(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(stem):
            return json.loads((directory / (stem + '.json')).read_text())

        saved = read('pair-order-seams')['examples']
        self.assertEqual(len(saved), 40)
        expected = {(hi, hi + offset) for hi in (5, 9, 10, 11, 16, 31, 127, 128, 255, 256)
                    for offset in (-2, 0, 1, 3)}
        self.assertEqual({example['case']['budget'] for example in saved}, {1, 3, 8, 16})
        self.assertEqual(sum(bool(e['interrupted']) for e in saved), 9)
        for example in saved:
            first, second = example['initial']
            self.assertGreater(first, second)
            self.assertGreater(second, 0)
            program = example['case']['program']
            hi, threshold = program['hi'], program['fail_at']
            expected.remove((hi, threshold))
            self.assertEqual(example['final'], [max(0, threshold - hi), min(hi, threshold)])
        self.assertFalse(expected)

        _, original = supplemental_data(read('pair-order-matrix'), directory)
        peers = {k for k, row in original.items() if row['matched'] == 2}
        fixed = {k for k, row in original.items() if row['differences']}
        for suffix, workers in [('peers', peers), ('fixed', fixed)]:
            name = 'pair-order-' + suffix
            report = read(name)
            inputs, rows = supplemental_data(report, directory)
            self.assertEqual(len(inputs), 205)
            self.assertEqual(rows.keys(), workers)
            for key, row in rows.items():
                self.assertEqual(row['matched'], len(inputs), key)
            strict = read(name + '-strict')
            self.assertTrue(strict['exact_blob'])
            self.assertEqual(strict['sources'], {k: v['sha256'] for k, v in report['sources'].items()})
            for key in ('hegeltest', 'libhegel', 'revision'):
                self.assertEqual(strict[key], report[key])
            self.assertEqual(strict['workers'].keys(), rows.keys())
            for counts in strict['workers'].values():
                self.assertEqual(counts, dict(changed=120, replays=120, skipped=85))

    def test_pair_window_evidence(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(stem):
            return json.loads((directory / (stem + '.json')).read_text())

        initial = read('window-peers-matrix')
        inputs, before = supplemental_data(initial, directory)
        self.assertEqual(len(inputs), 144)
        self.assertEqual(inputs[0]['program'], dict(kind='list', lo=0, hi=2,
                         minimum=2, maximum=2, fail_at=1, fail_through=1))
        self.assertEqual(inputs[0]['seed'], 15305450054214981733)
        self.assertEqual(inputs[0]['budget'], 1)
        unsupported = {'java', 'cpp'}
        incorrect = {'fsharp', 'typescript'}
        repaired = unsupported | incorrect
        added = {'blood', 'clever'}
        for key, row in before.items():
            if key in unsupported:
                self.assertEqual(row['errors'], 144)
            elif key in incorrect:
                self.assertEqual(row['differences'], 132)
                witness = row['difference']
                self.assertEqual(witness['rust_draws'], [[1, 1]])
                self.assertEqual(witness['candidate_draws'], witness['rust_draws'])
                self.assertEqual((witness['rust'], witness['candidate']), ('pass', 'fail'))
            else:
                self.assertEqual(row['matched'], 144, key)
        self.assertEqual(before.keys() | added, workers_33(read('matrix')))
        fixed = read('window-fixed-matrix')
        self.assertEqual(fixed['sources'], initial['sources'])
        _, rows = supplemental_data(fixed, directory)
        self.assertEqual(rows.keys(), repaired)
        for key, row in rows.items():
            self.assertEqual(row['matched'], 144, key)
        for name, keys in [('window-fixed', repaired),
                           ('window-peers', (before.keys() - repaired) | added)]:
            strict = read(name + '-strict')
            self.assertEqual(strict['sources'], {k: v['sha256'] for k, v in initial['sources'].items()})
            self.assertIs(strict['exact_blob'], True)
            for field in ('hegeltest', 'libhegel'):
                self.assertEqual(strict[field], initial[field])
            self.assertEqual(strict['workers'], {
                k: dict(replays=96, changed=96, above_window=96, skipped=48) for k in keys})

    def test_variable_list_evidence(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(stem):
            return json.loads((directory / (stem + '.json')).read_text())

        added = {'blood', 'clever'}
        others = workers_33(read('matrix')) - added
        for name, keys, size in [
            ('sum-window', others, 96),
            ('list-window-peers', {'v', 'racket', 'sbcl', 'go'}, 576),
            ('new-lists', added, 1758),
        ]:
            report = read(name + '-matrix')
            inputs, rows = supplemental_data(report, directory)
            self.assertEqual(len(inputs), size)
            self.assertEqual(rows.keys(), keys)
            for key, row in rows.items():
                self.assertEqual(row['matched'], size, key)
            if name == 'list-window-peers':
                self.assertEqual(set(report['sources']), {'blood-lists.json', 'clever-lists.json'})
                continue
            strict = read(name + '-strict')
            self.assertEqual(strict['sources'], {k: v['sha256'] for k, v in report['sources'].items()})
            self.assertIs(strict['exact_blob'], True)
            for field in ('hegeltest', 'libhegel', 'revision'):
                self.assertEqual(strict[field], report[field])
            count, upper = (69, 69) if name == 'sum-window' else (1126, 101)
            self.assertEqual(strict['workers'], {
                k: dict(replays=count, changed=count, above_window=upper, skipped=size-count)
                for k in keys})

    def test_rattle_catalog_and_address_evidence(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return json.loads((directory / f'rattle-{name}.json').read_text())

        before = read('catalog-before')
        self.assertEqual(len(before['failures']), 1)
        self.assertEqual(before['failures'][0]['family'], 'sum-window')
        self.assertEqual(before['failures'][0]['difference']['call'], 238)
        self.assertEqual(before['seed'], read('catalog-tail')['seed'])
        self.assertEqual(before['families']['sum-window']['matched'], 31)
        for name, count, replays in [('catalog', 16, 936), ('catalog-extra', 24, 1406),
                                     ('catalog-tail', 32, 1926)]:
            report = read(name)
            self.assertEqual(report['failures'], [])
            self.assertEqual(report['count'], count)
            self.assertEqual(len(report['families']), 170)
            self.assertEqual(report['families'].keys(), before['families'].keys())
            self.assertTrue(all(v['matched'] == count for v in report['families'].values()))
            self.assertEqual(sum(v['replayed'] for v in report['families'].values()), replays)
        inputs, workers = supplemental_data(read('address-law'), directory)
        self.assertEqual(len(inputs), 288)
        self.assertEqual(workers, {'rattle': dict(matched=288, differences=0, errors=0)})

    def test_integer_translation(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return supplemental_data(json.loads((directory / f'{name}.json').read_text()), directory)

        cases, initial = read('translate-before')
        same, prior = read('translate-many-before')
        repeat, repaired = read('translate-four')
        self.assertEqual(cases, same)
        self.assertEqual(cases, repeat)
        self.assertEqual(len(cases), 160)
        self.assertEqual(set(initial), {'prolog', 'logtalk', 'smalltalk', 'dart'})
        self.assertEqual(initial.keys(), repaired.keys())
        self.assertTrue(initial.keys().isdisjoint(prior))
        self.assertEqual(len(prior), 33)
        for key, row in initial.items():
            self.assertEqual(row['errors'], 160 if key == 'dart' else 80)
            self.assertEqual(repaired[key]['matched'], 160)
        self.assertEqual(prior['blood']['errors'], 14)
        self.assertEqual(sum(row['matched'] == 160 for row in prior.values()), 20)
        more, workers = read('translate-check')
        last, others = read('translate-last')
        compat, result = read('translate-compat')
        self.assertEqual(compat, more)
        self.assertEqual(result['rattle-compat']['matched'], 272)
        self.assertEqual(result['rattle-compat']['errors'], 272)
        for name, row in json.loads((directory / 'translate-compat.json').read_text())['workers']['rattle-compat'].items():
            self.assertEqual(row['matched'] == 0, 'dependent' in name)
        self.assertEqual(more, last)
        self.assertEqual(more[:160], cases)
        self.assertEqual(len(more), 544)
        self.assertTrue(workers.keys().isdisjoint(others))
        self.assertEqual(workers.keys() | others.keys(), prior.keys() | initial.keys())
        for key, row in (workers | others).items():
            self.assertEqual(row['matched'], 544, key)
        folder = DOCS.parent / 'implementations/dart'
        self.assertIn((folder/'examples/offsets.dart').read_text(), (folder/'examples/README.md').read_text())
        self.assertIn((folder/'examples/recorded.dart').read_text(), (folder/'examples/README.md').read_text())
        crossing, versions = read('zig-extra-matrix')
        identical, cross_paths = read('translated-crossing')
        self.assertEqual(crossing, identical)
        self.assertEqual(len(crossing), 60)
        self.assertEqual(versions['before']['differences'], 6)
        self.assertEqual(versions['after']['matched'], 60)
        delta = versions['before']['difference']
        self.assertEqual(crossing[delta['index']]['seed'], 2418832116394813018)
        self.assertEqual(delta['rust_draws'], [-1023, -6634965, -309862])
        self.assertEqual(len(cross_paths), 8)
        self.assertTrue(all(row['matched'] == 60 for row in cross_paths.values()))
        originals = {}
        for path in (DOCS.parent/'baselines/samples/translated').glob('*.json'):
            counts = [r['counts'] for r in json.loads(path.read_text())['families'].values()]
            originals[path.stem] = (sum(c.get('run_matches', 0) for c in counts),
                                    sum(c.get('skipped', 0) for c in counts))
        self.assertEqual(len(originals), 19)
        self.assertEqual({k for k,v in originals.items() if v == (160, 0)},
                         {'python','typescript','csharp','fsharp','java','meganemura'})
        self.assertEqual(originals['lean'], (14, 0))
        self.assertEqual(originals['elixir'], (20, 0))
        self.assertEqual(list(originals.values()).count((0, 160)), 11)
        direct = json.loads((DOCS.parent/'baselines/reports/lean-translated.json').read_text())
        self.assertEqual(direct['direct_core']['matches'], 81)
        self.assertEqual(direct['direct_core']['calls'], 1 + sum(x['budget'] for x in cases[:80]))
        probe = direct['probe']
        self.assertEqual(probe['original'], probe['direct'])
        self.assertEqual(probe['direct'], [2**129])
        self.assertEqual(probe['oracle'], [2**129+1])

    def test_dependent_and_wide_controls(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return supplemental_data(json.loads((directory / f'{name}.json').read_text()), directory)

        paths = {'ada', 'pascal', 'fortran', 'dart'}
        first, four = read('dependent-schedule-four')
        other, many = read('dependent-schedule-many')
        self.assertEqual(set(four), paths)
        self.assertTrue(paths.isdisjoint(many))
        self.assertEqual(len(many), 33)
        self.assertEqual((len(first), len(other)), (330, 138))
        self.assertEqual(first[-42:], other[:42])
        self.assertEqual(first[192:288], other[42:])
        for rows, cases in [(four, first), (many, other)]:
            for key, row in rows.items():
                self.assertEqual(row['matched'], len(cases), key)
        history, before = read('fortran-rounding-before')
        after, fixed = read('fortran-rounding-recheck')
        self.assertEqual(history, after)
        self.assertEqual(history[1:], other[42:])
        self.assertEqual(history[0]['budget'], 1)
        self.assertEqual(before['fortran']['differences'], 2)
        diff = before['fortran']['difference']
        self.assertEqual(int(diff['candidate']) - int(diff['rust']), 4096)
        self.assertEqual(set(fixed), paths)
        self.assertTrue(all(r['matched'] == 97 for r in fixed.values()))
        reduced, rest = read('fortran-tie-many')
        self.assertEqual(reduced, history[:1])
        self.assertEqual(rest.keys(), many.keys())
        self.assertTrue(all(r['matched'] == 1 for r in rest.values()))

    def test_open_float_comparisons(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return supplemental_data(json.loads((directory / f'{name}.json').read_text()), directory)

        original, before = read('float-open-before')
        cases, workers = read('float-open-recheck')
        same, more = read('float-open-six')
        self.assertEqual((len(original), len(cases)), (256, 448))
        self.assertEqual(original, cases[:256])
        self.assertEqual(cases, same)
        self.assertEqual(len(before), 31)
        self.assertEqual(before['python-frontend']['matched'], 256)
        for key, row in before.items():
            if key != 'python-frontend':
                self.assertEqual(row['matched'], 64, key)
                self.assertEqual(row['errors'], 192 if key in ('cpp','java') else 0, key)
        self.assertTrue(workers.keys().isdisjoint(more))
        self.assertEqual(workers.keys() | more.keys(), before.keys() |
                         {'blood','clever','prolog','logtalk','dart'})
        for key, row in (workers | more).items():
            self.assertEqual(row['matched'], len(cases), key)
        rattle, result = read('rattle-branch-float')
        self.assertEqual(rattle[:256], original)
        self.assertEqual(result['rattle']['matched'], len(rattle))
        first, initial = read('float-nan-before')
        second, revised = read('float-nan-recheck')
        self.assertEqual(first, second)
        self.assertEqual(initial['clever']['differences'], 48)
        self.assertEqual(initial['clever']['difference']['rust_draws'], [['f64','7ffdb2498bc19a4f']])
        self.assertEqual(len(revised), 7)
        self.assertTrue(all(row['matched'] == 78 for row in revised.values()))
        long, four = read('float-long-four')
        other, clever = read('float-long-clever')
        self.assertEqual(long, other)
        self.assertEqual(set(four | clever), {'blood','clever','prolog','logtalk','dart'})
        self.assertTrue(all(r['matched'] == 1284 for r in (four | clever).values()))
        from hashlib import sha256
        replay = json.loads((directory/'float-open-replay.json').read_text())
        sources = {}
        start = 0
        for name in ['float-nan-payloads'] + [f'float-{batch}-{side}' for batch in ('open','edge')
                                             for side in ('closed','lower','upper','both')]:
            raw = (directory / f'{name}.json').read_bytes()
            source = json.loads(raw)
            for key in ('hegeltest','libhegel'):
                self.assertEqual(source[key], replay[key])
            count = len(source['examples'])
            sources[f'{name}.json'] = dict(start=start, count=count, sha256=sha256(raw).hexdigest())
            start += count
        self.assertEqual(start, 526)
        self.assertEqual(replay['sources'], sources)
        self.assertEqual(replay['workers'], dict.fromkeys(four.keys() | clever.keys(), {'matched':start}))
        folder = DOCS.parent/'implementations/dart'
        self.assertIn((folder/'examples/between.dart').read_text(), (folder/'examples/README.md').read_text())
        self.assertIn((folder/'examples/replay.dart').read_text(), (folder/'examples/README.md').read_text())
        self.assertIn((folder/'examples/interval.dart').read_text(), (folder/'examples/README.md').read_text())

    def test_address_controls(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return supplemental_data(json.loads((directory / f'{name}.json').read_text()), directory)

        cases, initial = read('address-controls')
        fresh, controls = read('address-new-controls')
        repeated, final = read('address-controls-recheck')
        self.assertEqual([len(cases), len(fresh)], [288, 144])
        self.assertEqual(cases + fresh, repeated)
        self.assertEqual(len(initial), 31)
        self.assertEqual(initial.keys() - {'v'}, controls.keys())
        self.assertEqual(initial['v']['errors'], 32)
        self.assertEqual(initial['v']['matched'], 256)
        self.assertEqual(initial['v']['error']['message'], 'outside signed 64-bit range')
        self.assertEqual(set(final), {'blood', 'clever', 'dart', 'logtalk', 'prolog', 'v'})
        for name in controls:
            self.assertEqual(initial[name]['matched'], len(cases), name)
            self.assertEqual(controls[name]['matched'], len(fresh), name)
        for name, row in final.items():
            self.assertEqual(row['matched'], len(repeated), name)
        samples, result = read('dart-address-recheck')
        self.assertEqual(len(samples), 1059)
        self.assertEqual(result['dart']['matched'], len(samples))
        first = json.loads((directory/'dart-address-before.json').read_text())
        batch = next(b for b in first['batches'] if b['family'] == 'integer-tails')
        self.assertEqual(batch['failures'], 9)
        self.assertEqual(batch['findings'][0]['difference']['rust'], -2755565807181461504)
        from hashlib import sha256
        replay = json.loads((directory/'blood-addresses-replay.json').read_text())
        raw = (directory/'blood-addresses-fresh.json').read_bytes()
        self.assertEqual(replay['sources'], {'blood-addresses-fresh.json':
                         dict(start=0, count=192, sha256=sha256(raw).hexdigest())})
        self.assertEqual(replay['workers'], {'blood': {'matched': 192}})
        folder = DOCS.parent/'implementations/dart'
        self.assertIn((folder/'examples/addresses.dart').read_text(), (folder/'examples/README.md').read_text())

    def test_mixed_block_evidence(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return supplemental_data(json.loads((directory / name).read_text()), directory)

        cases, first = read('mixed-block-matrix.json')
        again, added = read('mixed-block-new.json')
        fresh, final = read('mixed-next-matrix.json')
        _, previous = read('boolean-long-matrix.json')
        for name, expected in [('mixed-block-rattle.json', cases), ('mixed-next-rattle.json', fresh)]:
            measured, native = read(name)
            self.assertEqual(measured, expected)
            self.assertEqual(native, {'rattle': dict(matched=len(expected), differences=0, errors=0)})
        self.assertEqual(cases, again)
        self.assertEqual((len(cases), len(fresh)), (128, 64))
        self.assertEqual(set(added), {'ada', 'cobol', 'dart', 'fortran', 'lira', 'pascal', 'smalltalk'})
        self.assertFalse(first.keys() & added.keys())
        self.assertEqual(first.keys() | added.keys(), final.keys())
        self.assertEqual(previous.keys(), final.keys())
        historical = {json.dumps(x, sort_keys=True) for x in cases}
        self.assertTrue(all(json.dumps(x, sort_keys=True) not in historical for x in fresh))
        for inputs, rows in [(cases, first | added), (fresh, final)]:
            for key, row in rows.items():
                self.assertEqual(row['matched'], len(inputs), key)

    def test_boolean_stream_recheck(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            path = directory / f'boolean-{name}.json'
            return supplemental_data(json.loads(path.read_text()), directory)

        short, initial = read('stream-before')
        long, copies = read('copy-before')
        cases, workers = read('stream-matrix')
        repeated, updates = read('stream-recheck')
        self.assertEqual(cases, short + long)
        self.assertEqual(repeated, cases)
        self.assertEqual([dict(case, budget=24) for case in short], long)
        self.assertEqual(len(initial), 33)
        self.assertEqual(len(workers), 42)
        self.assertEqual({k: row['differences'] for k, row in copies.items()},
                         {'racket': 96, 'cpp': 96})
        self.assertEqual(updates.keys(), {k for k, v in workers.items() if v['differences']})
        self.assertTrue(all(row['matched'] == 384 for row in updates.values()))
        limited = {'ada', 'cobol', 'dart', 'fortran', 'lira', 'pascal', 'smalltalk'}
        for key, row in (workers | updates).items():
            self.assertEqual(row['matched'], 192 if key in limited else 384)
            self.assertEqual(row['errors'], 192 if key in limited else 0)

        blocks, first = read('block-matrix')
        combined, fixed = read('block-recheck')
        fresh, later = read('long-matrix')
        measured, native = read('rattle')
        self.assertEqual(measured, combined + fresh)
        self.assertEqual(native, {'rattle': dict(matched=528, differences=0, errors=0)})
        self.assertEqual(len(blocks), 96)
        self.assertEqual(len(fresh), 48)
        self.assertEqual(combined, cases + blocks)
        self.assertEqual(first.keys(), workers.keys() - limited)
        affected = {k for k, row in first.items() if row['differences']}
        self.assertEqual(affected, {'haskell', 'ocaml', 'ocaml-adapted', 'odin',
                                    'sbcl', 'nassersala', 'semantical'})
        self.assertEqual(fixed.keys(), limited | affected)
        self.assertTrue(all(v['matched'] == len(combined) for v in fixed.values()))
        self.assertEqual(later.keys(), workers.keys())
        self.assertTrue(all(v['matched'] == len(fresh) for v in later.values()))

    def test_boolean_boundary_recheck(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        def read(name):
            path = directory / f'boolean-boundaries-{name}.json'
            return supplemental_data(json.loads(path.read_text()), directory)
        original, before = read('before')
        cases, after = read('matrix')
        self.assertEqual((len(original), len(cases), len(after)), (128, 384, 42))
        self.assertEqual(original, cases[:len(original)])
        self.assertEqual(before.keys(), after.keys())
        self.assertEqual(before['cobol']['differences'], 3)
        self.assertEqual({k for k, v in before.items() if v['errors']},
                         {'ada', 'pascal', 'dart', 'lira'})
        self.assertTrue(all(v['matched'] == len(cases) for v in after.values()))

    def test_initial_language_comparisons(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return json.loads((directory / (name + '.json')).read_text())

        logic = {'prolog', 'logtalk', 'smalltalk'}
        pair = {'ada', 'pascal'}
        new = logic | pair | {'lira', 'dart', 'fortran', 'cobol'}
        for name, size, workers in [
                ('logic-initial', 758, logic), ('ada-pascal', 818, pair),
                ('boolean-initial', 193, new | {'racket'})]:
            inputs, rows = supplemental_data(read(name + '-matrix'), directory)
            self.assertEqual(len(inputs), size)
            self.assertEqual(rows.keys(), workers)
            for row in rows.values():
                self.assertEqual(row['matched'], size)
        before = read('lira-boolean-before')['batches'][0]
        self.assertEqual(before['failures'], 141)
        self.assertEqual(before['inputs'], read('lira-boolean')['batches'][0]['inputs'])
        for name, count in [('lira-boolean', 160), ('dart-initial', 320),
                            ('cobol-initial', 60), ('fortran-initial', 192)]:
            batches = read(name)['batches']
            self.assertEqual(sum(len(b['inputs']) for b in batches), count)
            self.assertFalse(any(b['failures'] or b['findings'] for b in batches))

    def test_stream_port_evidence(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return json.loads((directory / (name + '.json')).read_text())

        four = {'blood', 'clever', 'sbcl', 'v'}
        self.assertEqual(read('clone-prefix-new')['workers'].keys(), four)
        streams = {'haskell', 'lean', 'odin', 'zig'}
        self.assertEqual(read('clone-prefix-four')['workers'].keys(), streams)
        import base64
        import zlib
        seen = set()
        for port in ('haskell', 'lean-odin', 'zig'):
            report = read(port + '-blocks-before')
            inputs, rows = supplemental_data(report, directory)
            self.assertEqual(len(inputs), 454)
            seen.update(rows)
            for key, row in rows.items():
                self.assertEqual((row['matched'], row['differences']), (144, 310))
                probe = report['workers'][key]['branch-probe.json']['difference']
                self.assertEqual(probe['category'], 'result.blob')
                def raw(field):
                    return zlib.decompress(base64.b64decode(probe[field])[1:])
                self.assertNotEqual(probe['candidate'], probe['rust'])
                self.assertEqual(raw('candidate'), raw('rust'))
        self.assertEqual(seen, streams)
        original = read('haskell-offset-before')['examples']
        self.assertEqual(len(original), 6)
        windows = read('clone-pair-window')['batches'][0]['inputs']
        for item in original:
            self.assertIn(item['case'], windows)
        self.assertEqual(original[0]['difference']['call'], 42)
        paired = set(read('clone-prefix')['workers']) | {'v', 'sbcl'}
        dotnet = {'csharp', 'fsharp'}
        self.assertEqual(read('clone-prefix-dotnet')['workers'].keys(), dotnet)
        expanded = paired | dotnet | four
        integer_paths = paired | dotnet | {'odin', 'lean', 'haskell', 'zig'}
        wide = {'go', 'sbcl', 'v', 'racket'}
        for name, size, cohort in [
                ('count-mutations', 54, integer_paths),
                ('v-counted', 1153, wide),
                ('v-shapes', 720, wide),
                ('new-pair-order', 605, {'blood', 'clever'}),
                ('new-shapes', 1776, {'blood', 'clever', 'go', 'v', 'racket'}),
                ('v-lists', 1086, wide | {'python'}),
                ('v-address', 256, wide),
                ('v-floats', 1624, wide),
                ('ruby-rounding', 1284, {'ruby', 'ruby-meganemura-adapted'}),
                ('new-counted', 486, four | {'racket'}),
                ('dotnet-pairs', 540, dotnet | {'v', 'sbcl', 'racket'}),
                ('paired-ports', 540, four | {'racket'}),
                ('dotnet-streams', 574, dotnet | {'racket', 'go'}),
                ('child-limits', 36, paired),
                ('child-limits-expanded', 36, expanded),
                ('stream-ports', 3058, streams),
                ('stream-racket', 2288, {'racket'}),
                ('new-streams', 1294, four | {'racket'}),
                ('expanded-pairs', 844, {'v', 'sbcl', 'go', 'racket'})]:
            inputs, workers = supplemental_data(read(name + '-matrix'), directory)
            self.assertEqual(len(inputs), size)
            self.assertEqual(workers.keys(), cohort)
            for key, row in workers.items():
                self.assertEqual(row['matched'], size, key)

        inputs, before = supplemental_data(read('v-lists-before-matrix'), directory)
        self.assertEqual(len(inputs), 337)
        self.assertEqual(before.keys(), wide | {'python'})
        self.assertEqual(before['sbcl']['matched'], 337)
        for key in before.keys() - {'sbcl'}:
            self.assertEqual(before[key]['differences'], 2)
            self.assertEqual(before[key]['difference']['call'], 33)
            self.assertEqual(before[key]['difference']['rust_draws'], [[0, 1]])
            self.assertEqual(before[key]['difference']['candidate_draws'], [])

        witnesses = read('pair-order')['examples']
        finding = next(b['findings'][0] for b in read('v-lists-before')['batches'] if b['findings'])
        self.assertEqual([w['case'] for w in witnesses], [finding['reduced'], finding['first']])
        _, rows = supplemental_data(read('pair-order-matrix'), directory)
        self.assertEqual(rows.keys(), workers_33(read('matrix')))
        self.assertEqual(sum(row['matched'] == 2 for row in rows.values()), 18)
        self.assertEqual({k for k, row in rows.items() if row['errors']}, {'blood', 'clever'})
        self.assertEqual([row['difference']['call'] for row in rows.values()
                          if row['differences']], [33] * 13)

        inputs, before = supplemental_data(read('dotnet-pairs-before-matrix'), directory)
        self.assertEqual(len(inputs), 36)
        self.assertEqual(before.keys(), dotnet)
        for row in before.values():
            self.assertEqual(row['differences'], 36)
            self.assertEqual(row['difference']['call'], 5)
            self.assertEqual(row['difference']['category'], 'unreported:.choice_nodes')

        for name, workers, replays, skipped in [
                ('child-limits-expanded', expanded, 36, 0),
                ('new-counted', {'blood', 'clever', 'v'}, 273, 213),
                ('new-pair-order', {'blood', 'clever'}, 337, 268),
                ('dotnet-pairs', dotnet, 435, 105),
                ('paired-ports', four, 419, 121),
                ('dotnet-streams', dotnet, 470, 104),
                ('v-counted', {'v', 'sbcl', 'racket'}, 747, 406),
                ('v-lists', wide | {'python'}, 677, 409),
                ('stream-ports', streams, 2207, 851),
                ('new-streams', four, 974, 320),
                ('v-pairs', {'v', 'racket', 'go'}, 488, 152),
                ('sbcl-pairs', {'sbcl', 'v', 'racket'}, 237, 63)]:
            strict = read(name + '-strict')
            self.assertIs(strict['exact_blob'], True)
            paired_run = name in ('v-pairs', 'sbcl-pairs')
            matrix = read('expanded-pairs-matrix' if paired_run else name + '-matrix')
            for key in ('hegeltest', 'libhegel'):
                self.assertEqual(strict[key], matrix[key])
            sources = matrix['sources']
            names = [name + '.json', 'branch-blocks-shrink.json'] if paired_run else sources
            self.assertEqual(strict['sources'], {k: sources[k]['sha256'] for k in names})
            self.assertEqual(sum(sources[k]['count'] for k in names), replays + skipped)
            self.assertEqual(strict['workers'], {
                k: dict(replays=replays, changed=replays, skipped=skipped) for k in workers})

        generation = read('v-floats-matrix')
        replay = read('v-floats-replay')
        bounds = read('v-floats-bounds')
        for report in (replay, bounds):
            for key in ('hegeltest', 'libhegel', 'revision'):
                self.assertEqual(report[key], generation[key])
        self.assertEqual(replay['sources'], {'v-floats.json': generation['sources']['v-floats.json']})
        self.assertEqual(replay['workers'], dict.fromkeys(wide, {'matched': 576}))
        self.assertEqual(bounds['examples'], read('float-bounds-replay')['examples'])
        self.assertEqual(bounds['workers'], dict.fromkeys(wide, {}))

        errors = read('child-limits-pass-errors')
        rerun = read('child-limits-expanded-strict')
        for field in ('hegeltest', 'libhegel', 'sources'):
            self.assertEqual(errors[field], rerun[field])
        self.assertEqual(set(errors['workers']), expanded)
        self.assertEqual({k: row['count'] for k, row in errors['errors'].items()},
                         dict.fromkeys(('clojure', 'clojure-adapted', 'julia', 'nim'), 36))
        self.assertEqual(rerun['revision'], read('child-limits-expanded-matrix')['revision'])

    def test_differential_worker_arguments_are_last(self):
        guide = (DOCS.parent / 'properties/README.md').read_text()
        for command in guide.replace('\\' + '\n', ' ').splitlines():
            if 'python differential.py ' in command:
                self.assertNotIn('--out ', command.partition('--worker ')[2], command)

    def test_clever_campaigns(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        cohort = set(json.loads((directory / 'clever-original-matrix.json').read_text())['workers'])
        self.assertEqual(len(cohort), 33)
        self.assertIn('clever', cohort)
        for name, size, paths in [
                ('seed-boundaries', 60, cohort),
                ('short-tapes', 154, cohort),
                ('long-tapes', 225, cohort),
                ('native-wide-shrink', 1436, {'blood', 'clever', 'v', 'racket'}),
                ('series-boundaries', 86, cohort),
                ('series-generation', 1472, cohort),
                ('alphabet-equivalence', 63, cohort),
                ('unsigned-seams', 2070, cohort),
                ('wide-intervals', 126, cohort),
                ('native-bigint', 1653, cohort),
                ('native-bigint-history', 2724, {'blood', 'clever', 'v', 'racket'}),
                ('clever-sized', 480, cohort),
                ('clever-sized-history', 2082, {'clever', 'racket'}),
                ('clever-scalar-before', 1008, cohort),
                ('v-landmarks', 566, cohort),
                ('clever-scalar', 1008, cohort),
                ('clever-original', 449, cohort),
                ('clever-generation', 1718, {'clever', 'v', 'blood', 'racket'})]:
            report = json.loads((directory / f'{name}-matrix.json').read_text())
            inputs, workers = supplemental_data(report, directory)
            self.assertEqual(len(inputs), size)
            self.assertEqual(workers.keys(), paths)
            for key, row in workers.items():
                if name == 'clever-scalar-before' and key == 'v':
                    self.assertEqual(row['matched'], 1006)
                    self.assertEqual(row['differences'], 2)
                    self.assertEqual(row['difference']['index'], 773)
                    self.assertEqual(row['difference']['rust'], 2**31)
                    self.assertEqual(row['difference']['candidate'], 2**31 - 1)
                elif name == 'clever-original' and key == 'clever':
                    self.assertEqual(row['differences'], 2)
                    self.assertEqual(row['difference']['index'], 192)
                    self.assertEqual(inputs[192]['seed'], 13156751560551314559)
                    self.assertEqual(row['difference']['rust'], -4476545115284280320)
                    self.assertEqual(row['difference']['candidate'], -4476545115284343808)
                else:
                    self.assertEqual(row['matched'], size, (name, key))

    def test_clever_property_is_the_checked_law(self):
        package = DOCS.parent / 'implementations/clever'
        snippets = (package / 'README.md').read_text().split('```clever\n')[1:2]
        snippets += (package / 'examples/README.md').read_text().split('```clever\n')[1:]
        laws = ['orderedDraws', 'affineShrink', 'affineReplay', 'dependentBounds',
                'listReplay', 'countedReplay', 'minimumThree', 'unicodeChoices', 'childReplay',
                'uuidVersionFour', 'floatTape']
        for law, snippet in zip(laws, snippets, strict=True):
            code = snippet.split('```', 1)[0]
            self.assertIn('law ' + law, code)
            self.assertIn(code, (package / 'worker.clvr').read_text())

    def test_probability_endpoints_keep_their_numeric_type(self):
        path = DOCS.parent / 'properties/reports/clever-probability-before.json'
        batches = json.loads(path.read_text())['batches']
        self.assertEqual(sum(b['failures'] for b in batches), 11)
        findings = [f for b in batches for f in b['findings']]
        self.assertEqual(len(findings), 3)
        for finding in findings:
            diff = finding['difference']
            self.assertEqual(diff['field'], '.choice_nodes[0].constraints.p')
            self.assertIs(type(diff['rust']), float)
            self.assertIs(type(diff['candidate']), int)
            self.assertEqual(diff['rust'], diff['candidate'])
            self.assertEqual(diff['rust_draws'], diff['candidate_draws'])

    def test_first_property_matches_linked_program(self):
        for port, filename in {
            'ada': 'example.adb', 'blood': 'example.blood', 'cobol': 'example.cob',
            'dart': 'example.dart', 'fortran': 'duration.f90', 'pascal': 'balance.pas',
            'lira': 'test.fi',
        }.items():
            with self.subTest(port=port):
                folder = DOCS.parent / 'implementations' / port
                intro = (folder / 'README.md').read_text().split('## Write a property', 1)[1]
                self.assertIn(f'](examples/{filename})', intro)
                snippet = intro.split('```')[1].split('\n', 1)[1].rstrip()
                self.assertIn(snippet, (folder / 'examples' / filename).read_text())

    def test_blood_property_examples_match_runnable_source(self):
        package = DOCS.parent / 'implementations/blood'
        guide = (package / 'README.md').read_text().split('## Test a function')[0]
        guide += (package / 'examples/README.md').read_text().split('## Shrink a variable-length list')[0]
        snippets = [block.split('```', 1)[0].rstrip() for block in guide.split('```blood\n')[1:]]
        self.assertEqual(len(snippets), 3)
        self.assertEqual('\n\n'.join(snippets) + '\n', (package / 'examples/example.blood').read_text())

        branch = (package / 'examples/README.md').read_text().split('## Independent child streams')[1]
        code = branch.split('```blood\n')[1].split('```')[0]
        self.assertIn(code, (package / 'branches_tests.blood').read_text())

    def test_sized_replay_matches_generation(self):
        directory = DOCS.parent / 'properties/reports'
        generation = json.loads((directory / 'clever-sized-matrix.json').read_text())
        replay = json.loads((directory / 'clever-sized-replay.json').read_text())
        for key in ('revision', 'hegeltest', 'libhegel', 'sources'):
            self.assertEqual(generation[key], replay[key])
        self.assertEqual(replay['workers'], dict.fromkeys(generation['workers'], {'matched': 480}))

    def test_new_port_replays(self):
        from hashlib import sha256
        directory = DOCS.parent / 'properties/reports'
        for prefix, paths, count in [('v', ('v', 'racket'), 560),
                                     ('blood', ('blood', 'v', 'racket'), 880)]:
            replay = json.loads((directory / f'{prefix}-sized-replay.json').read_text())
            generation = json.loads((directory / f'{prefix}-sized-matrix.json').read_text())
            for key in ('libhegel', 'hegeltest'):
                self.assertEqual(replay[key], generation[key])
            start = 0
            sources = {}
            for port in (*paths[:-1], 'clojure'):
                name = f'{port}-sized.json'
                raw = (directory / name).read_bytes()
                size = sum(len(b['inputs']) for b in json.loads(raw)['batches'])
                sources[name] = dict(start=start, count=size, sha256=sha256(raw).hexdigest())
                start += size
            self.assertEqual(replay['sources'], sources)
            self.assertEqual(start, count)
            self.assertEqual(replay['workers'], {name: {'matched': count} for name in paths})
        for report, name, replays, skipped in [
                ('new-ports-scalar-replay.json', 'blood-scalar.json', 498, 174),
                ('clever-scalar-replay.json', 'clever-scalar.json', 747, 261)]:
            scalar = json.loads((directory / report).read_text())
            raw = (directory / name).read_bytes()
            self.assertEqual(scalar['sources'], {name: sha256(raw).hexdigest()})
            campaign = json.loads(raw)
            for key in ('libhegel', 'hegeltest'):
                self.assertEqual(scalar[key], campaign[key])
            self.assertEqual(sum(len(b['inputs']) for b in campaign['batches']), replays + skipped)
            self.assertEqual(scalar['workers'], {
                path: dict(replays=replays, changed=replays, skipped=skipped)
                for path in ('blood', 'v', 'clever', 'racket')})

    def test_clever_wide_regressions(self):
        directory = DOCS.parent / 'properties/reports'
        for name, failures, reductions in [('unsigned', 77, 4), ('bigint', 106, 5)]:
            data = json.loads((directory / f'clever-{name}-before.json').read_text())
            self.assertEqual(sum(b['failures'] for b in data['batches']), failures)
            witnesses = [f for b in data['batches'] for f in b['findings']]
            self.assertEqual(len(witnesses), reductions)
            for witness in witnesses:
                self.assertEqual(witness['difference']['category'], 'worker')
                self.assertIn('unsupported', witness['difference']['error'])

    def test_long_tape_regression_and_strict_replay(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'

        def read(name):
            return json.loads((directory / (name + '.json')).read_text())

        before = read('long-tapes-before-matrix')
        inputs, workers = supplemental_data(before, directory)
        self.assertEqual(len(inputs), 97)
        self.assertEqual(len(workers), 30)
        for key, row in workers.items():
            if key in ('rust', 'rust-adapted'):
                self.assertEqual(row['matched'], 97)
            elif key == 'zig':
                self.assertEqual(row['errors'], 9)
            else:
                self.assertEqual(row['differences'], 61)
                self.assertEqual(row['difference']['category'], 'result.blob')
        report = read('native-wide-strict')
        self.assertIs(report['exact_blob'], True)
        sources = {}
        for matrix in ('native-wide-shrink-matrix', 'long-tapes-matrix'):
            evidence = read(matrix)
            for field in ('revision', 'hegeltest', 'libhegel'):
                self.assertEqual(report[field], evidence[field])
            sources.update({k: v['sha256'] for k, v in evidence['sources'].items()})
        self.assertEqual(report['sources'], sources)
        self.assertEqual(report['workers'], {
            name: dict(replays=1553, changed=1553, skipped=108)
            for name in ('blood', 'clever', 'v', 'racket')})

    def test_v_wide_replay(self):
        from hashlib import sha256
        directory = DOCS.parent / 'properties/reports'
        report = json.loads((directory / 'v-wide-replay.json').read_text())
        total = 0
        self.assertEqual(set(report['sources']), {'signed-wide.json', 'wide-offset-before.json',
                                                 'wide-residue-local.json', 'ocaml-block-before.json'})
        for name, digest in report['sources'].items():
            raw = (directory / name).read_bytes()
            self.assertEqual(sha256(raw).hexdigest(), digest)
            data = json.loads(raw)
            for field in ('hegeltest', 'libhegel'):
                self.assertEqual(data[field], report[field])
            total += sum(len(b['inputs']) + len(b['findings']) for b in data['batches'])
        self.assertEqual(total, 383)
        self.assertEqual(report['workers'], {
            path: dict(replays=323, changed=323, skipped=60) for path in ('v', 'racket')})

    def test_sequence_replay_inputs(self):
        from hashlib import sha256
        directory = DOCS.parent / 'properties/reports'
        paths = {'blood', 'clever', 'v', 'racket'}
        lists = json.loads((directory / 'new-ports-list-replay.json').read_text())
        self.assertEqual(lists['errors'], {})
        self.assertEqual(set(lists['passing_callbacks']), paths)
        self.assertEqual((lists['failures'], lists['nonfailures'], len(lists['focused'])), (55, 59, 7))
        self.assertEqual(set(lists['inputs']), lists['sha256'].keys())
        replay = json.loads((directory / 'new-ports-sequence-replay.json').read_text())
        self.assertEqual(len(replay['sources']), 9)
        self.assertEqual(replay['workers'], {
            key: dict(changed=401, replays=401, skipped=244) for key in paths})
        for report, sources in ((replay, replay['sources']), (lists, lists['sha256'])):
            total = 0
            for name, digest in sources.items():
                raw = (directory / name).read_bytes()
                self.assertEqual(sha256(raw).hexdigest(), digest)
                data = json.loads(raw)
                for key in ('hegeltest', 'libhegel'):
                    self.assertEqual(report[key], data[key])
                total += len(data.get('examples', [])) + sum(
                    len(b['inputs']) + len(b['findings']) for b in data.get('batches', []))
            self.assertEqual(total, 645 if report is replay else 114)

    def test_scalar_replay_table(self):
        from build import scalar_tape_table
        directory = DOCS.parent / 'properties/reports'
        data = ports(json.loads((DOCS / 'ports.json').read_text()))
        table = scalar_tape_table(directory, data)
        self.assertEqual(table.count('<td>1232 / 1296</td>'), 1)
        self.assertEqual(table.count('<td>1264 / 1296</td>'), 29)
        self.assertEqual(table.count('<td>1296 / 1296</td>'), 3 + 33)
        self.assertEqual(table.count('<td>1232 / 1232</td>'), 33)
        self.assertIn('implementation-clever.html', table)

    def test_sized_replay_table(self):
        from build import replay_table, supplemental_data
        directory = DOCS.parent / 'properties/reports'
        data = ports(json.loads((DOCS / 'ports.json').read_text()))
        report = json.loads((directory / 'sized-joint-matrix.json').read_text())
        inputs, workers = supplemental_data(report, directory)
        self.assertEqual(len(inputs), 1522)
        self.assertEqual(len({json.dumps(x, sort_keys=True) for x in inputs}), 1522)
        self.assertEqual(len(workers), 30)
        self.assertTrue(all(w['matched'] == len(inputs) for w in workers.values()))
        table = replay_table(directory, data, 'sized', ('clojure-sized.json',))
        self.assertEqual(table.count('<td>0 / 320</td>'), 18)
        self.assertEqual(table.count('<td>9 / 320</td>'), 6)
        self.assertEqual(table.count('<td>320 / 320</td>'), 36)
        self.assertNotIn('special network', table)

    def test_address_replay_table(self):
        from build import address_replay_table
        from pathlib import Path
        from unittest.mock import patch
        directory = DOCS.parent / 'properties/reports'
        data = ports(json.loads((DOCS / 'ports.json').read_text()))
        table = address_replay_table(directory, data)
        self.assertIn('44 special network checks', table)
        self.assertEqual(table.count('<td>0 / 289</td>'), 16)
        self.assertEqual(table.count('<td>289 / 289</td>'), 44)
        path = directory / 'addresses-replay-current.json'
        current = json.loads(path.read_text())
        self.assertTrue(all(row == {'matched': 289} for row in current['workers'].values()))
        read = Path.read_text
        def corrupted(file):
            return json.dumps(current) if file == path else read(file)
        with patch.object(Path, 'read_text', corrupted):
            current['workers'].pop('lean')
            with self.assertRaisesRegex(ValueError, 'Missing address replay worker'):
                address_replay_table(directory, data)
            current['sources']['ipv4-prefixes.json']['start'] += 1
            with self.assertRaisesRegex(ValueError, 'Different address replay inputs'):
                address_replay_table(directory, data)

    def test_signed_integer_evidence(self):
        from build import supplemental_data, strict_replay_summary
        from pathlib import Path
        from tempfile import TemporaryDirectory
        directory = DOCS.parent / 'properties/reports'
        matrix_name = 'signed-wide-matrix.json'
        replay_name = 'signed-wide-replay.json'
        report = json.loads((directory / matrix_name).read_text())
        inputs, workers = supplemental_data(report, directory)
        self.assertEqual(len(inputs), 547)
        self.assertEqual(len({json.dumps(x, sort_keys=True) for x in inputs}), 451)
        self.assertEqual(len(workers), 30)
        self.assertTrue(all(row['matched'] == len(inputs) for row in workers.values()))
        old = json.loads((directory / 'signed-wide-errors.json').read_text())
        self.assertEqual(old['sha256'], report['sources'][old['source']]['sha256'])
        self.assertTrue(old['errors'].keys() <= workers.keys())
        self.assertEqual(len(old['errors']), 18)
        self.assertTrue(all(row['count'] == 77 and row['example'] for row in old['errors'].values()))
        with TemporaryDirectory() as temp:
            root = Path(temp)
            for name in ('matrix.json', matrix_name):
                (root / name).write_bytes((directory / name).read_bytes())
            replay = json.loads((directory / replay_name).read_text())
            replay['workers']['odin']['changed'] -= 1
            (root / replay_name).write_text(json.dumps(replay))
            with self.assertRaisesRegex(ValueError, 'Inconsistent strict replay counts'):
                strict_replay_summary(root, matrix_name, replay_name)

    def test_saved_list_order_regression(self):
        from build import supplemental_data
        directory = DOCS.parent / 'properties/reports'
        report = json.loads((directory / 'list-multiple-high-matrix.json').read_text())
        inputs, workers = supplemental_data(report, directory)
        ranked = json.loads((directory / 'matrix.json').read_text())
        from build import original_workers
        self.assertEqual(workers.keys(), original_workers(ranked).keys())
        self.assertEqual(len(inputs), 114)
        for worker, row in workers.items():
            with self.subTest(worker=worker):
                self.assertEqual(row['matched'], len(inputs))

    def test_supplemental_campaign_labels_follow_saved_inputs(self):
        from build import supplemental_table
        data = ports(json.loads((DOCS/'ports.json').read_text()))
        entries = json.loads((DOCS/'findings.json').read_text())['findings']
        entry = next(e for e in entries if e['id'] == 'F160')
        args = (entry['id'], entry['matrix'], data)
        campaigns = entry['campaigns']
        table = supplemental_table(*args, campaigns)
        self.assertIn('Workers matching every input', table)
        for name, label in campaigns.items():
            self.assertIn(f'/properties/reports/{name}">{label}</a>', table)
        self.assertEqual(table.count('<td>30 / 30</td>'), len(campaigns))
        with self.assertRaisesRegex(ValueError, 'Stale campaign descriptions'):
            supplemental_table(*args, {})
        with self.assertRaisesRegex(ValueError, 'Missing description'):
            supplemental_table(*args, dict.fromkeys(campaigns, ' '))

    def test_matrix_for_every_property(self):
        from build import matrix, matrix_data, profile_url
        ids = {item['id'] for item in self.items}
        data = ports(json.loads((DOCS/'ports.json').read_text()))
        labels, report = matrix_data(data, ids)
        self.assertTrue({'cpp', 'cpp-adapted', 'ruby', 'ruby-meganemura-adapted'} <= labels.keys())
        for family in ids:
            html = matrix(family, labels, report)
            self.assertIn('<details class="matrix">', html)
            native, upstream = html.split('<h4>Unmodified upstream bindings</h4>')
            self.assertEqual(native.count('<th scope="row">'), len(labels))
            for p in data:
                if p['baseline']:
                    self.assertIn(f'{profile_url(p)}#baseline', upstream)
            self.assertEqual(native.count('class="evidence"'), sum(
                bool(worker.get(family, {}).get(key))
                for worker in report['workers'].values() for key in ('errors', 'differences')))

    def test_mixed_outcomes_keep_both_witnesses_and_sort_issues_first(self):
        from build import cumulative, matrix
        labels = dict(a='Exact', b='Absent', c='Unavailable', d='Mixed')
        report = dict(count=3, revision='a'*40, revisions={'d':'b'*40},
                      inputs=[dict(family='x', seed=i) for i in range(3)],
                      workers={
                          'a': {'x': dict(matched=3, differences=0, errors=0)},
                          'c': {'x': dict(matched=0, differences=0, errors=3,
                                          error=dict(index=2, message='unsupported'))},
                          'd': {'x': dict(matched=1, differences=1, errors=1,
                                          difference=dict(index=0, category='trace', call=2,
                                                          field='.draws', oracle=7, actual=9),
                                          error=dict(index=1, message='<invalid>'))}})
        totals = cumulative([dict(id='x')], labels, report)
        self.assertIn('1 of 4 workers matched every ranked family (1 sampled)', totals)
        self.assertIn('1 / 3', totals)
        self.assertEqual(totals.count('<button '), 4)
        html = matrix('x', labels, report)
        for key, rank in zip('abcd', [2, 3, 1, 0]):
            row = totals.split(f'data-worker="{key}"')[1].split('</tr>')[0]
            self.assertIn(f'data-outcome="{rank}"', row)
            self.assertIn(f'id="result-{key}--x" data-outcome="{rank}"', html)
        order = [html.index(label) for label in ('Mixed','Unavailable','Exact','Absent')]
        self.assertEqual(order, sorted(order))
        self.assertIn('1 difference · Call 3 · draws', html)
        self.assertIn('1 error · inspect', html)
        self.assertIn('&lt;invalid&gt;', html)
        self.assertEqual(html.count('class="evidence"'), 3)
        for seed in range(3):
            self.assertIn(f'&quot;seed&quot;: {seed}', html)
        self.assertIn('1 differ · 1 incomplete · 1 matched · 1 untested', html)

    def test_page_uses_current_asset_versions(self):
        import build
        import hashlib
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as directory, patch.object(build, "SITE", Path(directory)):
            build.page("index.html", "Test", "")
            body = (Path(directory) / "index.html").read_text()
            for name in ("site.js", "style.css", "favicon.svg"):
                version = hashlib.sha256((DOCS / name).read_bytes()).hexdigest()[:16]
                self.assertIn(f'"{name}?v={version}"', body)

    def test_dense_ranking_with_shared_workers_and_missing_inputs(self):
        from build import completion
        data = [dict(directory=k, project=None) for k in ('ruby', 'ruby', 'python', 'go', 'nim', 'zig')]
        ok = dict(matched=6, differences=0, errors=0)
        partial = dict(matched=5, differences=0, errors=1)
        bad = dict(matched=5, differences=1, errors=0)
        report = dict(workers={'ruby': {'x': ok, 'y': ok}, 'python-frontend': {'x': ok},
                               'go': {'x': ok, 'y': partial}, 'nim': {'x': bad}})
        self.assertEqual(completion(data, report),
                         {'ruby': (1, 2), 'python-frontend': (2, 1), 'go': (2, 1), 'nim': (3, 0)})

    def test_tied_leaders_are_followed_by_rank_two(self):
        from build import completion
        leaders = ('ruby', 'go', 'nim', 'racket', 'java', 'julia', 'rust')
        data = [dict(directory=k, project=None) for k in (*leaders, 'zig')]
        ok = dict(matched=6, differences=0, errors=0)
        workers = {k: {'x': ok, 'y': ok} for k in leaders}
        workers['zig'] = {'x': ok}
        scores = completion(data, {'workers': workers})
        for key in leaders:
            self.assertEqual(scores[key], (1, 2))
        self.assertEqual(scores['zig'], (2, 1))

    def test_implementation_pages_and_internal_links(self):
        import re
        from unittest.mock import patch
        import build
        data = ports(json.loads((DOCS/'ports.json').read_text()))
        pages = {}

        def capture(file, title, body, **kwargs):
            self.assertNotIn(file, pages)
            pages[file] = body

        with patch.object(build, 'page', capture):
            counts = build.guide(self.items, catalog(self.items, self.source, []), self.source, data)
            build.home(data, self.items, counts)
            guide = pages['properties.html']
            entries = guide.count(' data-group="')
            self.assertEqual(entries,len(self.items)+sum(counts.values()))
            self.assertIn(f'Explore {entries} property guide entries',pages['index.html'])
            self.assertIn(f'{entries} of {entries}',guide)
            for slug in ('float-collision','float-transfer','list-copy-budget','list-late-health','public-database','public-origins'):
                self.assertEqual(guide.count(f'data-section="{slug}"'),1)
            self.assertGreater(counts['Supplemental checks'],100)
            self.assertLess(guide.index('class="cards"'),guide.index('class="law-sections"'))
            self.assertEqual(guide.count('class="property-group"'),3)
            self.assertIn('Shrink order and replay for mapped integer pairs</summary>',guide)
            self.assertIn('<b>Example</b> How do two prices shrink',guide)
            self.assertNotIn('law sections',pages['index.html'])
            self.assertNotIn('law sections',guide)
            for slug in build.ILLUSTRATED_PROPERTIES:
                section = guide.split(f'id="{slug}"')[1].split('</details>')[0]
                self.assertLess(section.index('class="invariant"'),section.index('<b>Example</b>'))
            names = re.findall(r'data-section="[^"]+"[^>]*><summary>(.*?)</summary>',guide)
            self.assertEqual(len(names),sum(counts.values()))
            self.assertTrue(all('?' not in title for title in names))
            build.baselines(data)
            build.findings()
            for slug in ('midpoint', 'shrink'):
                for suffix in ('', '-fresh'):
                    self.assertIn(f'properties/reports/python-shrink-before/float-{slug}{suffix}.json',guide)
            self.assertIn('properties/reports/python-float-windows.json',guide)
            for suffix in ('','-fresh'):
                self.assertIn(f'properties/reports/float-winner{suffix}.json',guide)
                for slug in ('shrink','midpoint','verdict'):
                    self.assertIn(f'properties/reports/float-verdict-before/float-{slug}{suffix}.json',guide)
            for suffix in ('','-fresh'):
                for slug in ('float-product-before/float-product','float-product-observed/float-product','float-product-search','mixed-order','mixed-order-before','tuple-ties',
                             'c-float-product','c-float-product-search','c-mixed-order','c-tuple-ties'):
                    self.assertIn(f'properties/reports/{slug}{suffix}.json',guide)
            for slug in ('shape','winner','verdict','midpoint','shrink'):
                for suffix in ('','-fresh'):
                    self.assertIn(f'properties/reports/float-shape-before/float-{slug}{suffix}.json',guide)
            for suffix in ('','-fresh'):
                self.assertIn(f'properties/reports/float-overflow{suffix}.json',guide)
                self.assertIn(f'properties/reports/float-thirds{suffix}.json',guide)
            for slug in ('float-thirds','float-overflow','float-shape','float-product','float-verdict',
                         'float-slots','float-plateau','float-transfer','float-collision','zero-projection'):
                section = guide.split(f'id="{slug}"')[1].split('</details>')[0]
                self.assertRegex(section,r'11 of 15 (?:native paths|paths|workers) matched')
                if slug!='float-product':
                    self.assertIn('properties/reports/c-floats.json',section)
                self.assertIn('properties/reports/kotlin-floats.json',section)
            for slug in ('float-copy','float-stream'):
                section = guide.split(f'id="{slug}"')[1].split('</details>')[0]
                self.assertIn('11 of 15 paths matched',section)
                for suffix in ('','-fresh'):
                    self.assertIn(f'properties/reports/kotlin-{slug}{suffix}.json',section)
                    self.assertIn(f'properties/reports/c-{slug}{suffix}.json',section)
            for suffix in ('','-fresh','-expanded','-extra'):
                self.assertIn(f'properties/reports/kotlin-sampling{suffix}.json',guide)
            self.assertIn('properties/reports/kotlin-floats-generated.json',guide)
            for slug in ('float-zero-search','float-shrink','float-midpoint'):
                section = guide.split(f'id="{slug}"')[1].split('</details>')[0]
                self.assertIn('5 of 15 paths matched',section)
                for suffix in ('','-fresh'):
                    self.assertIn(f'properties/reports/kotlin-{slug}{suffix}.json',section)
            for suffix in ('','-fresh','-expanded','-extra'):
                self.assertIn(f'properties/reports/kotlin-float-windows{suffix}.json',guide)
            for name,count in [('ties',10),('ordinals',7),('wire',11)]:
                section = guide.split(f'id="public-{name}"')[1].split('</details>')[0]
                self.assertIn(f'{count} subsets',section)
                self.assertEqual(section.count('4/4 (4/4 matching calls and exceptions)'),2*count)
                for suffix in ('','-fresh'):
                    self.assertIn(f'properties/reports/before-steps-{name}{suffix}.json',section)
                if name!='wire':
                    self.assertIn('findings.html#F532"' if name=='ties' else 'findings.html#F531"',section)
            section = guide.split('id="public-journal"')[1].split('</details>')[0]
            self.assertIn('10 subsets',section)
            self.assertIn('findings.html#F530"',section)
            self.assertEqual(section.count('<td>4/4</td>'),20)
            for suffix in ('','-fresh'):
                self.assertIn(f'properties/reports/before-files-journal{suffix}.json',section)
            section = guide.split('id="public-handoff"')[1].split('</details>')[0]
            self.assertIn('17 subsets',section)
            self.assertIn('raise-6-fail',section)
            self.assertEqual(section.count('<td>4/4</td>'),34)
            for suffix in ('','-fresh'):
                self.assertIn(f'properties/reports/before-summary-handoff{suffix}.json',section)
            self.assertIn('findings.html#F529"',section)
            section = guide.split('id="public-publication"')[1].split('</details>')[0]
            self.assertIn('21 subsets',section)
            self.assertIn('hidden-stable-6',section)
            self.assertEqual(section.count('<td>4/4</td>'),42)
            for suffix in ('','-fresh'):
                self.assertIn(f'properties/reports/before-delivery-publication{suffix}.json',section)
            self.assertIn('findings.html#F528"',section)
            section = guide.split('id="public-restoration"')[1].split('</details>')[0]
            self.assertIn('10 subsets',section)
            self.assertEqual(section.count('<td>4/4</td>'),20)
            for suffix in ('','-fresh'):
                self.assertIn(f'properties/reports/before-stateful-restoration{suffix}.json',section)
            self.assertIn('predecessor',section)
            self.assertIn('findings.html#F527"',section)
            self.assertIn('properties.html#public-restoration"',pages['findings.html'].split('id="F527"')[1].split('</details>')[0])
            section = guide.split('id="public-masking"')[1].split('</details>')[0]
            self.assertIn('16 subsets',section)
            self.assertIn('named-reset',section)
            self.assertEqual(section.count('<td>4/4</td>'),32)
            self.assertIn('before-search-masking-fresh.json',section)
            self.assertIn('before-search-competition.json',guide)
            self.assertIn('before-target-competition.json',guide)
            self.assertIn('findings.html#F526"',section)
            self.assertIn('properties.html#public-masking"',pages['findings.html'].split('id="F526"')[1].split('</details>')[0])
            section = guide.split('id="public-reservations"')[1].split('</details>')[0]
            self.assertIn('12 subsets',section)
            self.assertEqual(section.count('<td>4/4</td>'),24)
            self.assertIn('before-target-reservations-fresh.json',section)
            self.assertIn('child-negative-inf-repair',section)
            self.assertIn('findings.html#F525"',section)
            self.assertIn('properties.html#public-reservations"',pages['findings.html'].split('id="F525"')[1].split('</details>')[0])
            section = guide.split('id="float-suffix"')[1].split('</details>')[0]
            self.assertIn('2 of 15 paths matched',section)
            for suffix in ('','-fresh','-extra'):
                self.assertIn(f'/reports/python-float-suffix{suffix}.json',section)
            self.assertIn('findings.html#F524"',section)
            self.assertIn('properties.html#float-suffix"',pages['findings.html'].split('id="F524"')[1].split('</details>')[0])
            section = guide.split('id="float-nan-tie"')[1].split('</details>')[0]
            self.assertIn('2 of 15 paths matched',section)
            for suffix in ('','-fresh','-extra'):
                self.assertIn(f'properties/reports/python-float-nan-tie{suffix}.json',section)
            self.assertIn('findings.html#F523"',section)
            self.assertIn('properties.html#float-nan-tie"',pages['findings.html'].split('id="F523"')[1].split('</details>')[0])
            section = guide.split('id="float-sign"')[1].split('</details>')[0]
            self.assertIn('2 of 15 paths matched',section)
            for suffix in ('','-fresh','-extra'):
                self.assertIn(f'properties/reports/python-float-sign{suffix}.json',section)
            self.assertIn('findings.html#F522"',section)
            self.assertIn('properties.html#float-sign"',pages['findings.html'].split('id="F522"')[1].split('</details>')[0])
            section = guide.split('id="float-infinity"')[1].split('</details>')[0]
            self.assertIn('2 of 15 paths matched',section)
            for suffix in ('','-fresh','-extra'):
                self.assertIn(f'properties/reports/python-float-infinity{suffix}.json',section)
            self.assertIn('findings.html#F521"',section)
            self.assertIn('properties.html#float-infinity"',pages['findings.html'].split('id="F521"')[1].split('</details>')[0])
            self.assertIn('findings.html#F520"',guide)
            self.assertIn('properties.html#float-zero-search"',pages['findings.html'].split('id="F520"')[1].split('</details>')[0])
            self.assertIn('findings.html#F519"',guide)
            self.assertIn('properties.html#float-copy"',pages['findings.html'].split('id="F519"')[1].split('</details>')[0])
            self.assertIn('findings.html#F518"',guide)
            self.assertIn('properties.html#float-thirds"',pages['findings.html'].split('id="F518"')[1].split('</details>')[0])
            self.assertIn('findings.html#F535"',guide)
            self.assertIn('findings.html#F517"',guide)
            self.assertIn('properties.html#float-overflow"',pages['findings.html'].split('id="F517"')[1].split('</details>')[0])
            for key in ('F515','F516'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-shape"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for key in ('F513','F514','F533','F534'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-product"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for key in ('F511','F512'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-verdict"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for key in ('F509','F510'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-midpoint"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for slug in ('subnormal-shrink','subnormal-shrink-reduced','subnormal-limit-guard','subnormal-limit','c-float-zero-search'):
                for suffix in ('','-fresh'):
                    self.assertIn(f'properties/reports/{slug}{suffix}.json',guide)
            for key in ('F507','F508','F537','F538'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-shrink"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for slug in ('float-shrink-before','float-shrink-before-fresh','lua-float-windows','lua-float-windows-fresh','lua-float-windows-expanded'):
                self.assertIn(f'properties/reports/{slug}.json',guide)
            for suffix in ('','-fresh','-expanded','-varied','-extra'):
                self.assertIn(f'properties/reports/c-sampling{suffix}.json',guide)
            for suffix in ('','-fresh'):
                self.assertIn(f'properties/reports/c-subnormal-stream{suffix}.json',guide)
            for key in ('F505','F506','F536'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-stream"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for slug in ('float-stream-before','float-stream-before-fresh','lua-sampling','lua-sampling-fresh','lua-sampling-expanded'):
                self.assertIn(f'properties/reports/{slug}.json',guide)
            for key in ('F503','F504'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-slots"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for slug in ('float-slots','float-transfer','zero-projection','float-collision','float-plateau'):
                for suffix in ('','-fresh'):
                    self.assertIn(f'lua-float-before/{slug}{suffix}.json',guide)
            for key in ('F501','F502'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-plateau"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for slug in ('zero-projection','float-collision','float-plateau'):
                for suffix in ('','-fresh'):
                    self.assertIn(f'endpoint-before/{slug}{suffix}.json',guide)
            for key in ('F499','F500'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#zero-projection"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for slug in ('zero-projection','float-collision'):
                self.assertIn(f'racket-zero-before/{slug}-fresh.json',guide)
            for key in ('F488','F489','F490'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-collision"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for key in ('F485','F486','F487'):
                self.assertIn(f'findings.html#{key}"',guide)
                self.assertIn('properties.html#float-transfer"',pages['findings.html'].split(f'id="{key}"')[1].split('</details>')[0])
            for name,keys in build.PUBLIC_FINDINGS.items():
                self.assertEqual(guide.count(f'data-section="public-{name}"'),1)
                for key in keys:
                    self.assertIn(f'findings.html#{key}"',guide)
                    self.assertIn(f'id="{key}"',pages['findings.html'])
                self.assertEqual(pages['findings.html'].count(f'properties.html#public-{name}"'),len(keys))


        for filename, body in pages.items():
            if filename.startswith('implementation-'):
                for language, code in re.findall(r'<pre(?: tabindex="0")?><code class="language-([^"]+)">(.*?)</code>',
                                                 body, re.S):
                    if language not in ('text', 'sh', 'bash'):
                        self.assertIn('<span class=', code, (filename, language))
                        self.assertNotIn('class="err"', code, (filename, language))

        for key in ('language', 'group', 'matches'):
            self.assertEqual(pages['index.html'].count(f'data-sort="{key}"'), 1)
        # Verify the visible ranking as well as the score calculation.
        scores = re.findall(r'<b>#(\d+)</b> (\d+) /', pages['index.html'])
        self.assertEqual(len(scores) + pages['index.html'].count('>Untested<'), len(data))
        tiers = sorted({int(score) for _, score in scores}, reverse=True)
        for rank, score in scores:
            self.assertEqual(int(rank), tiers.index(int(score)) + 1)
        self.assertIn('Implementation type', pages['index.html'])
        self.assertIn('All types', pages['index.html'])
        self.assertIn('All categories', pages['findings.html'])
        self.assertIn('id="result-ruby--F160"', pages['findings.html'])
        self.assertIn('111 saved examples', pages['findings.html'])
        self.assertIn('114 saved examples', pages['findings.html'])
        self.assertIn('Workers showing every passing callback', pages['findings.html'])
        for stage in ('before', 'after', 'current'):
            filename = f'list-replay-{stage}.json'
            sample = json.loads((DOCS.parent/'properties/reports'/filename).read_text())
            self.assertIn(f'/commit/{sample["revision"]}', pages['findings.html'])
            self.assertIn(f'/properties/reports/{filename}', pages['findings.html'])
        for anchor in ('count-chain', 'count-limits', 'count-edit', 'count-span', 'count-schedule', 'count-empty', 'count-single', 'count-pairs', 'count-groups', 'count-totals', 'total-schedule', 'total-empty', 'total-unit', 'total-lower'):
            section = pages['properties.html'].split(f'id="{anchor}">', 1)[1]
            self.assertIn('42 of 42 paths matched every step', section.split('</summary>', 1)[0])
            if anchor in ('total-unit', 'total-lower'):
                table = section.split('Compare paths and inspect the test</summary>', 1)[1].split('</table>', 1)[0]
                self.assertIn('<th>Holdout</th>' if anchor == 'total-unit' else '<th>Values 2–10</th>', table)
                self.assertEqual(table.count('<td>'), 42 * 4)
        for lang in ('dart', 'lira', 'ada', 'cobol', 'pascal', 'fortran', 'prolog', 'logtalk'):
            target = f'implementation-{lang}.html'
            anchor = {
                'prolog': 'guide-can-the-readings-add-up-to-more-than-ten',
                'logtalk': 'guide-can-a-generated-receipt-exceed-the-budget',
                'ada': 'guide-how-can-one-reading-turn-into-four',
                'cobol': 'guide-how-can-one-reading-turn-into-four',
            }.get(lang, 'guide-what-happens-when-the-count-changes')
            self.assertIn(f'{target}#{anchor}', pages['properties.html'])
            self.assertIn(f'id="{anchor}"', pages[target])
        for languages, anchor in [
            (('ada', 'cobol', 'dart'), 'why-does-the-seventeenth-reading-go-missing'),
            (('pascal', 'fortran'), 'can-the-failure-survive-an-empty-sample'),
            (('lira',), 'does-an-empty-sample-count-as-a-pair'),
            (('ada', 'cobol'), 'what-if-the-empty-sample-passes'),
            (('pascal', 'fortran'), 'what-if-an-empty-sample-passes'),
            (('dart', 'prolog'), 'is-a-zero-reading-the-same-as-no-readings'),
            (('lira',), 'why-does-a-shared-limit-add-retries'),
            (('logtalk',), 'does-a-free-item-make-a-basket-empty'),
            (('ada', 'cobol'), 'can-a-filter-rule-out-every-failure'),
            (('pascal', 'fortran'), 'what-if-the-meter-reads-in-pairs'),
            (('dart',), 'what-happens-to-a-single-reading'),
            (('prolog',), 'what-if-readings-come-in-pairs'),
            (('lira',), 'why-can-a-failing-count-never-occur'),
            (('dart', 'python'), 'which-reading-broke-the-silence'),
            (('racket',), 'keep-one-price'),
            (('dart', 'python'), 'can-seven-shrink-to-one'),
            (('go',), 'what-if-an-empty-packet-fails'),
            (('dart', 'python'), 'why-try-a-larger-packet-after-reaching-zero'),
            (('logtalk',), 'sell-items-in-pairs'),
            (('dart',), 'which-threes-can-disappear'),
            (('dart',), 'what-does-the-packet-add-up-to'),
            (('python', 'racket', 'prolog'), 'keep-the-first-failing-total'),
            (('dart',), 'can-a-shared-limit-silence-the-alarm'),
            (('ada',), 'why-does-sharing-the-limit-change-the-result'),
            (('lira',), 'can-the-same-packet-trip-the-alarm'),
            (('python',), 'what-does-a-two-item-receipt-cost'),
            (('racket',), 'which-readings-count-toward-the-total'),
            (('logtalk',), 'what-is-the-total-on-this-receipt'),
            (('typescript',), 'which-prices-belong-to-the-receipt'),
            (('lira',), 'can-two-readings-shrink-together'),
            (('fortran', 'pascal'), 'what-if-exactly-three-readings-cause-a-failure'),
            (('ada', 'cobol'), 'why-did-two-readings-change-together'),
            (('prolog',), 'keep-exactly-three-readings'),
            (('logtalk',), 'reproduce-a-three-item-checkout-bug'),
            (('prolog',), 'shrink-an-incomplete-delivery'),
            (('logtalk',), 'shrink-a-basket-to-zero'),
        ]:
            for lang in languages:
                target = f'implementation-{lang}.html'
                self.assertIn(f'{target}#guide-{anchor}', pages['properties.html'])
                self.assertIn(f'id="guide-{anchor}"', pages[target])
        self.assertIn('id="F272"', pages['findings.html'])
        self.assertIn('id="count-capacity"', pages['properties.html'])
        self.assertIn('id="F270"', pages['findings.html'])
        self.assertIn('id="F271"', pages['findings.html'])
        self.assertIn('4 matched the original batch before repairs', pages['properties.html'])
        for lang in ('python', 'racket'):
            target = f'implementation-{lang}.html'
            anchor = 'guide-will-saving-the-same-readings-produce-the-same-bytes'
            self.assertIn(f'{target}#{anchor}', pages['properties.html'])
            self.assertIn(f'id="{anchor}"', pages[target])
        for lang, title in [('dart', 'can-one-extra-reading-change-the-first-two'),
                            ('lira', 'why-does-a-third-reading-invalidate-the-second')]:
            path = f'implementation-{lang}.html'
            self.assertIn(f'{path}#guide-{title}', pages['properties.html'])
            self.assertIn(f'id="guide-{title}"', pages[path])
        self.assertIn('id="result-go--F163"', pages['findings.html'])
        self.assertIn('id="result-go--F166"', pages['findings.html'])
        self.assertIn('109 saved examples', pages['findings.html'])
        self.assertIn('id="result-cpp-adapted--F167"', pages['findings.html'])
        self.assertIn('50 saved examples', pages['findings.html'])
        self.assertIn('id="result-ocaml-adapted--F168"', pages['findings.html'])
        self.assertIn('226 saved examples', pages['findings.html'])
        self.assertIn('id="result-sbcl--F176"', pages['findings.html'])
        self.assertIn('id="result-rust-adapted--F176"', pages['findings.html'])
        self.assertIn('id="result-haskell--F177"', pages['findings.html'])
        self.assertIn('id="result-sbcl--F178"', pages['findings.html'])
        self.assertIn('id="result-odin--F172"', pages['findings.html'])
        self.assertIn('matched 77 failures and 77 changed predicates', pages['findings.html'])
        self.assertIn('id="result-lean--F170"', pages['findings.html'])
        self.assertIn('id="result-v--F170-followup"', pages['findings.html'])
        self.assertIn('id="result-haskell--F169"', pages['findings.html'])
        self.assertIn('Matching tree replays', pages['findings.html'])
        self.assertIn('162 / 297', pages['findings.html'])
        self.assertIn('297 / 297', pages['findings.html'])
        for filename in ('tree-markers-before.json', 'tree-markers-current.json',
                         'tree-native-matrix.json', 'ocaml-tree-matrix.json', 'cpp-tree-map-matrix.json', 'tree-generation-matrix.json', 'list-minima-matrix.json', 'list-multiple-high-matrix.json'):
            report = json.loads((DOCS.parent/'properties/reports'/filename).read_text())
            self.assertIn(f'/commit/{report["revision"]}', pages['findings.html'])
            self.assertIn(f'/properties/reports/{filename}', pages['findings.html'])
        self.assertIn('id="mapped-products"', pages['properties.html'])
        for page, anchor in re.findall(r'href="(implementation-[^"#]+\.html)#(guide-[^"]+)"',
                                       pages['properties.html']):
            self.assertIn(f'id="{anchor}"', pages[page], f'Broken guide link to {page}#{anchor}')
        for p in data:
            url = build.profile_url(p)
            self.assertIn(f'href="{url}"', pages['index.html'])
            self.assertIn(f'href="{url}"', pages['properties.html'])
            body = pages[url]
            row = pages['index.html'].split(f'href="{url}"', 1)[1].split('</tr>', 1)[0]
            self.assertIn('<th>Upstream project</th>', pages['index.html'])
            self.assertIn(f'href="properties.html#worker-{build.score_worker(p)}"', row)
            self.assertNotIn('<small>', row.split('</th>')[0])
            if p['origin'] == 'Native adaptation':
                role = 'Adapted from'
            else:
                role = 'API inspired by' if p['baseline'] else 'New API'
            self.assertIn(f'<span>{role}</span>', row)
            self.assertIn(role, body)
            if role != 'New API':
                self.assertIn(f'href="{url}#native">{p["source_repo"]}</a>', row)
                self.assertIn(p['source_url'], body)
            else:
                self.assertNotIn('source_repo', p)
            self.assertNotIn('github.com', row)
            self.assertIn('Source on GitHub', body)
            self.assertIn('engine runs without Hegel’s Rust core', body)
            self.assertNotIn('bridge', pages['index.html'].lower())
            if p.get('report'):
                self.assertIn(build.esc(p['upstream_bridge']), pages['baselines.html'])
            self.assertIn('/' + p['entry'] + '"', body)
            self.assertIn('id="native"', body)
            self.assertIn('placeholder="Search text and code"', body)
            self.assertLess(body.index('id="start"'), body.index('id="sample"'))
            self.assertLess(body.index('id="sample"'), body.index('id="native"'))
            lesson = body.split('id="start"', 1)[1].split('</section>', 1)[0]
            for heading in ('Write a property', 'Run it', 'See it fail', 'Test a function',
                            'What could still pass?', 'Repeat a failure'):
                self.assertIn(heading, lesson)
            self.assertEqual(body.count('id="replay-example"'), 1)
            self.assertIn('properties.html#list-prefix', body)
            self.assertIn('id="list-prefix"', pages['properties.html'])
            self.assertEqual(lesson.count('class="language-'), 5)
            self.assertIn('<span class=', lesson)
            self.assertNotIn('class="err"', lesson)
            if p["project"] == "adapted":
                self.assertIn(f"provenance.py {p['directory']}-adapted --diff", body)
                self.assertNotIn(f"provenance.py {p['directory']} --diff", body)
                self.assertIn('id="frontend"', body)
                self.assertNotIn('<strong>From scratch.</strong>', body)
            else:
                self.assertIn('id="guide"', body)
            self.assertEqual('id="baseline"' in body, bool(p.get('report')))
            self.assertIn(f'result-{build.worker_key(p)}--', body)
            if p.get('report'):
                self.assertIn('Unmodified upstream binding', body)
                self.assertIn('Upstream comparison', body)
                self.assertNotIn('original binding report', body.lower())
                self.assertIn('independently implements' if p['origin'] == 'From scratch'
                              else 'retains code from', body)
                self.assertIn(f'href="{url}#baseline"', pages['baselines.html'])
        ids = {}
        for file, body in pages.items():
            anchors = re.findall(r' id="([^"]+)"', body)
            ids[file] = set(anchors)
            self.assertEqual(len(ids[file]), len(anchors), file)
        for file, body in pages.items():
            for link in re.findall(r'href="([^"]+)"', body):
                if link.startswith('https://'):
                    continue
                target, _, fragment = link.partition('#')
                self.assertIn(target or file, pages)
                if fragment:
                    self.assertIn(fragment, ids[target or file], (file, link))


class HistoryEntriesTest(unittest.TestCase):
    def setUp(self):
        self.data = json.loads((DOCS.parent/'properties/reports/python-history-surface.json').read_text())

    def test_entry_is_independent_of_success(self):
        import build
        table = build.history_entries(self.data)
        self.assertIn('href="#public-grammar"', table)
        law = self.data['laws']['grammar']
        for origin in ('original','native'):
            self.assertEqual(self.data['functions'][origin]['hegel.composite']['names'],
                             ['hegel.composite','hegel.generators.composite'])
            for step in ('fit','fit-transport'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][origin]
                    self.assertEqual('hegel.generators.from_lark' in calls, step=='fit')
                    self.assertEqual('hegel.TestCase.draw' in calls, origin=='original' or step=='fit-transport')

    def test_history_drift(self):
        import build
        law = self.data['laws']['grammar']
        digest = law['sha256']
        law['sha256'] = '0'*64
        with self.assertRaisesRegex(ValueError,'history mismatch'):
            build.history_entries(self.data)
        law['sha256'] = digest
        law['subsets']['fit'][0] = -1
        with self.assertRaisesRegex(ValueError,'invalid profile'):
            build.history_entries(self.data)

    def test_constructor_selector_reach(self):
        law = self.data['laws']['registry']
        for path in ('original','native'):
            for step in ('pair','pair-default'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    for fn in ('from_type','register_type_generator','builds'):
                        self.assertIn('hegel.generators.'+fn,calls)
                    self.assertEqual('hegel.generators.one_of' in calls,step=='pair')

    def test_method_binding_reach(self):
        law = self.data['laws']['wrappers']
        for path in ('original','native'):
            for step in ('missing','keyword','bound','positional'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    for decorator in ('test','explicit_test_case','reproduce_failure'):
                        self.assertIn('hegel.'+decorator,calls)
                    self.assertEqual('hegel.run' in calls,step!='missing')
                    self.assertEqual('hegel.TestCase.draw' in calls,step in ('bound','positional'))

    def test_machine_dispatch_reach(self):
        law = self.data['laws']['dispatch']
        for path in ('original','native'):
            for step in ('constructor','invalid-limit','dual-class','rule'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    self.assertIn('hegel.run_state_machine',calls)
                    self.assertEqual('hegel.state_machine_test' in calls,step=='rule')
                    self.assertEqual('hegel.StateMachine.build_machine' in calls,step!='constructor')
                    runs = step in ('rule','dual-class')
                    self.assertEqual('hegel.Machine.run' in calls,runs)
                    self.assertEqual('hegel.TestCase.note' in calls,runs)

    def test_pattern_replay_reach(self):
        law = self.data['laws']['patterns']
        for path in ('original','native'):
            for step in ('word','byte-hit','letter-text','wide-byte'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    self.assertEqual('hegel.generators.from_regex' in calls,step!='letter-text')
                    self.assertEqual('hegel.generators.characters' in calls,step!='word')
                    self.assertEqual('hegel.TestCase.draw' in calls,path=='original' or step=='letter-text')
                    self.assertEqual('hegel.generators.integers' in calls,
                                     step=='letter-text' or (path=='original' and step!='wide-byte'))

    def test_alternative_rejection_reach(self):
        law = self.data['laws']['alternatives']
        for path in ('original','native'):
            for step in ('flat','deferred','empty','invalid','no-data','filter','exhaust'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    self.assertIn('hegel.generators.one_of',calls)
                    self.assertEqual('hegel.generators.nothing' in calls,step not in ('flat','empty'))
                    self.assertEqual('hegel.generators.deferred' in calls,step=='deferred')
                    self.assertEqual('hegel.TestCase.draw' in calls,step not in ('empty','invalid'))
                    self.assertEqual('hegel.TestCase.reject' in calls,step in ('no-data','filter','exhaust'))
                    self.assertEqual('hegel.generators.integers' in calls,step in ('flat','deferred'))

    def test_address_replay_reach(self):
        law = self.data['laws']['addresses']
        for path in ('original','native'):
            for step in ('words','nil','short-ip','full-network','conflict','wide','adjacent'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    uuid = step in ('words','nil')
                    self.assertEqual('hegel.generators.uuids' in calls,uuid)
                    self.assertEqual('hegel.generators.ip_addresses' in calls,not uuid)
                    self.assertEqual('hegel.generators.booleans' in calls,step in ('short-ip','full-network'))
                    self.assertEqual('hegel.TestCase.draw' in calls,step!='conflict')
                    self.assertEqual('hegel.generators.integers' in calls,step!='conflict')

    def test_internet_constructor_reach(self):
        law = self.data['laws']['internet']
        for path in ('original','native'):
            for step,method in [('invalid','domains'),('bare','domains'),('over','emails'),
                                ('over-parts','domains'),('short-fragment','urls')]:
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    self.assertIn('hegel.generators.'+method,calls)
                    self.assertEqual('hegel.TestCase.draw' in calls,
                                     step=='over-parts' or (path=='original' and step!='invalid'))
                    self.assertEqual('hegel.generators.integers' in calls,
                                     path=='original' and step in ('bare','over-parts'))

    def test_civil_replay_reach(self):
        law = self.data['laws']['civil']
        for path in ('original','native'):
            for step in ('minimum','zone','zone-reverse','combined','combined-omit','scalar'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    first = step=='minimum' or step.startswith('combined')
                    self.assertEqual('hegel.generators.temporal.spans' in calls,first)
                    self.assertEqual('hegel.generators.temporal.zones' in calls,step=='zone-reverse')
                    self.assertEqual('hegel.TestCase.draw' in calls,path=='original' and step!='scalar')
                    self.assertEqual('hegel.generators.integers' in calls,
                                     path=='original' and step not in ('combined-omit','scalar'))

    def test_zone_source_reach(self):
        law = self.data['laws']['sources']
        for path in ('original','native'):
            for step in ('identity','invalid','version','stamp','stamp-restore','key','links-exclude'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    prefix = 'hegel.generators.temporal.'
                    self.assertIn(prefix+'set_default_zone_source',calls)
                    self.assertEqual(prefix+'tzdb_version' in calls,step=='version')
                    self.assertEqual(prefix+'zoned_datetimes' in calls,step.startswith('stamp'))
                    self.assertEqual('hegel.generators.integers' in calls,
                                     step in ('identity','invalid') or
                                     (path=='original' and step in ('version','stamp','key')))

    def test_worker_replay_reach(self):
        law = self.data['laws']['workers']
        for path in ('original','native'):
            for step in ('shared','ordinary','marked','unmarked','negative'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    pooled = step in ('shared','ordinary')
                    self.assertIn('hegel.TestCase.clone',calls)
                    self.assertEqual('hegel.ConcurrentPool.add' in calls,step=='shared')
                    self.assertEqual('hegel.Pool.values_reusable' in calls,pooled)
                    self.assertEqual('hegel.TestCase.set_worker' in calls,step in ('marked','negative'))
                    self.assertEqual('hegel.TestCase.note' in calls,not pooled)

    def test_restoration_reach(self):
        law = self.data['laws']['restoration']
        for path in ('original','native'):
            for step in ('record','accept','duplicate','outside'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    self.assertIn('hegel.Pool.add',calls)
                    for method in ('values_consumed','values_reusable'):
                        self.assertEqual('hegel.Pool.'+method in calls,step!='duplicate')

    def test_command_reach(self):
        law = self.data['laws']['command']
        for path in ('original','native'):
            for step in ('unmapped','call','plain','pass','outer','override'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    self.assertIn('hegel.main',calls)
                    self.assertIn('hegel.engine_version',calls)
                    self.assertEqual('hegel.Generator.print_as_call' in calls,step=='unmapped')
                    self.assertEqual('hegel.pretty_print' in calls,
                                     step in ('call','pass','outer') or (step=='override' and path=='original'))

    def test_layout_completion(self):
        law = self.data['laws']['layout']
        for path in ('original','native'):
            for step in ('replay','missing-tail','exhaust'):
                for index in law['subsets'][step]:
                    calls = law['profiles'][index][path]
                    self.assertIn('hegel.PrettyPrinter.should_print.get',calls)
                    self.assertIn('hegel.TestCase.draw_and_print',calls)
                    self.assertIn('hegel.Speculation.abort',calls)
                    self.assertEqual('hegel.Document.finish' in calls,step!='exhaust')

    def test_profile_resolution(self):
        law = self.data['laws']['profiles']
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                for index in indices:
                    calls = law['profiles'][index][path]
                    for op in ('from_profile','register_profile','set_default_profile'):
                        self.assertIn('hegel.Settings.'+op,calls)
                    self.assertEqual('hegel.main' in calls,step.startswith('cli-'))
                    self.assertEqual('hegel.TestCase.draw_and_print' in calls,step!='disabled')

    def test_metadata_serialization_on_confirmation(self):
        law = self.data['laws']['wire']
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                for index in indices:
                    calls = law['profiles'][index][path]
                    generating = step in ('all','raised','callback','generation','shrinking','confirmation')
                    self.assertEqual('hegel.ObservationMetadata.to_json' in calls,generating)
                    self.assertEqual('hegel.reproduce_failure' in calls,not generating)
                    self.assertIn('hegel.TestCase.assume',calls)

    def test_replay_group_partition_entries(self):
        law = self.data['laws']['partitions']
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                for index in indices:
                    calls = law['profiles'][index][path]
                    self.assertEqual('hegel.MultipleFailures.derive' in calls,
                                     step not in ('fix-alarm','fix-value','fix-both'))
                    self.assertEqual('hegel.TestCase.reject' in calls,
                                     step in ('mixed','only-control','control-miss'))

    def test_annual_zone_query_reach(self):
        law = self.data['laws']['annual']
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                installs = not step.startswith('invalid-')
                for index in indices:
                    calls = law['profiles'][index][path]
                    prefix = 'hegel.generators.temporal.'
                    self.assertTrue(any(c.startswith(prefix+'RuleDate.') for c in calls))
                    self.assertEqual(prefix+'ZoneSource.add_zone' in calls,installs)
                    for method in ('resolve','offset_at'):
                        self.assertEqual(prefix+'ZoneSource.'+method in calls,installs and path=='original')

    def test_zone_loading_entries(self):
        law = self.data['laws']['loading']
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                for index in indices:
                    calls = law['profiles'][index][path]
                    prefix = 'hegel.generators.temporal.ZoneSource.'
                    version = step in ('generate','version','version-changed')
                    self.assertEqual(prefix+'zoneinfo' in calls,version)
                    self.assertEqual(prefix+'declare' in calls,step.startswith('declared-'))
                    self.assertEqual(prefix+'add_tzif' in calls,step=='eager-bytes')
                    self.assertEqual(prefix+'add_oracle' in calls,step=='eager-oracle')
                    query = not version and (path=='original' or not step.startswith('eager-'))
                    self.assertEqual(prefix+'offset_at' in calls,query)
                    self.assertEqual(prefix+'set_loader' in calls,query)

    def test_sequence_printer_entries(self):
        law = self.data['laws']['sequences']
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                for index in indices:
                    calls = law['profiles'][index][path]
                    prefix = 'hegel.PrettyPrinter.'
                    pair = step.startswith(('live-','noop-','silent-'))
                    self.assertIn(prefix+'seq',calls)
                    self.assertEqual(prefix+'noop' in calls,step.startswith('noop-'))
                    self.assertEqual(prefix+'deferred' in calls,pair)
                    for operation in ('comment','if_break','shift_indent'):
                        self.assertEqual(prefix+operation in calls,not pair)

    def test_phase_and_health_complements(self):
        law = self.data['laws']['gates']
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                for index in indices:
                    calls = law['profiles'][index][path]
                    self.assertIn('hegel.HealthCheck.all',calls)
                    self.assertIn('hegel.Phase.all',calls)
                    self.assertEqual('hegel.TestCase.assume' in calls,step not in ('explicit-only','no-input'))
                    self.assertEqual('hegel.reproduce_failure' in calls,
                                     step in ('all-replay','no-generation','empty-replay'))

    def test_open_float_replay_calls(self):
        law = self.data['laws']['ceilings']
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                for index in indices:
                    calls = law['profiles'][index][path]
                    for name in ('floats','booleans','tuples'):
                        self.assertIn('hegel.generators.'+name,calls)
                    self.assertIn('hegel.TestCase.draw',calls)
                    self.assertIn('hegel.TestCase.start_span',calls)
                    self.assertEqual('hegel.TestCase.stop_span' in calls,
                                     step not in ('projected','excluded','stale'))

    def test_floor_construction_and_replay(self):
        import build
        law = self.data['laws']['floors']
        stale = {'finite-only','no-infinity','clipped','excluded','wide-infinity'}
        for path in ('original','native'):
            for step,indices in law['subsets'].items():
                for index in indices:
                    calls = law['profiles'][index][path]
                    self.assertIn('hegel.generators.floats',calls)
                    if step=='empty':
                        self.assertEqual(calls,['hegel.generators.floats'])
                        continue
                    for name in ('hegel.run','hegel.generators.tuples','hegel.TestCase.draw',
                                 'hegel.TestCase.start_span'):
                        self.assertIn(name,calls)
                    self.assertEqual('hegel.TestCase.stop_span' in calls,step not in stale)
        table = build.direct_floor_results()
        self.assertIn('python-float-before/direct-floors.json',table)
        self.assertIn('4 exact',table)
        self.assertIn('direct-floors-fresh.json',table)
