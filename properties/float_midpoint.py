"""Shrink to the first integer in a binary32 rounding interval and replay at full precision."""
import contextlib
import hashlib
import io
import json

from affine_history import run_campaign
import oracle
import reference as ref


def probes(exponent, pair, budget, seed):
    spacing = 2.**(exponent-23)
    for parity, name in enumerate(('even', 'odd')):
        high = 2.**exponent + (2*pair - parity)*spacing
        p = dict(kind='float', width=32, lo=high-spacing, hi=high, fail_at=high, fail_through=high)
        run = ref.encode(oracle.record(p, 0, budget))
        winner = high - spacing/2 + parity
        final = run['trace'][-1]
        if (final['phase'] != 'final' or final['draws'] != [oracle.portable(high)]
                or final['choice_nodes'][0]['value'] != winner
                or not any(e.get('accepted') for e in run['trace'])):
            raise ValueError((p, winner, final))
        yield name, dict(program=p, seed=0, budget=budget), run

        blob = run['result']['blob']
        node = final['choice_nodes'][0]
        full = dict(node, constraints=dict(node['constraints'], smallest_nonzero_magnitude=2.**-1022))
        for suffix, floor in [('widen',high), ('restore',winner)]:
            verdict = 'pass' if winner < floor else 'fail'
            changed = dict(p, width=64, fail_at=floor)
            with contextlib.redirect_stderr(io.StringIO()):
                try:
                    replay = ref.record(changed,0,blob,generator=oracle.generator(changed))
                except ref.h.DidNotReproduce:
                    if verdict != 'pass':
                        raise
                else:
                    if verdict != 'fail' or replay['result'].get('draws') != [winner]:
                        raise ValueError(('unexpected replay', replay))
            event = dict(final, choice_nodes=[full], draws=[oracle.portable(winner)], verdict=verdict)
            yield name+'-'+suffix, dict(op='replay',program=changed,blob=blob), dict(trace=[event],result=dict(blob=blob))

    # Independent search with no guaranteed hit.
    yield 'search', dict(program=p,seed=seed,budget=budget), ref.encode(oracle.record(p,seed,budget))


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(24,35)),
                         pair=tc.draw(ref.g.integers(1,4)),
                         budget=tc.draw(ref.g.sampled_from([3,5,8,16,32])),
                         seed=tc.draw(ref.g.integers(0,2**63-1))))
    ref.h.run(draw, seed=seed, test_cases=12, phases=[ref.h.Phase.generate], database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1587101, __doc__)
