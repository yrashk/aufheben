"""Keep small raw choices exact through large even shifts and one-unit replay changes."""
import hashlib
import json

from affine_history import oracle_check, run_campaign
from filtered_history import programs, probes as mapped_probes


def probes(row):
    for name, req, run in mapped_probes(**row):
        if name == 'base':
            continue
        if name in ('positive','negative'):
            rejected = [e['draws'][0] for e in run['trace'] if e['verdict'] == 'reject']
            if not rejected or any(int(float(y)) == y for y in rejected):
                raise ValueError('missing inexact rejected projection')
        yield name, req, run
        if not name.endswith('_replay'):
            continue
        p = req['program']
        # Keep the raw window and tape identical. Only parity should change.
        q = dict(p, offset=p['offset']+1, fail_at=p['fail_at']+1, fail_through=p['fail_through']+1)
        original, = run['trace']
        y = original['draws'][0]+1
        if not (q['fail_at'] <= y <= q['fail_through'] and y % 2):
            raise ValueError('shift must reject inside the window')
        oracle_check(q, row['seed'], req['blob'], None)
        event = dict(original, draws=[y], verdict='reject')
        yield name.replace('_replay','_reject'), dict(req, program=q, observe_rejection=True), dict(
            trace=[event], result=run['result'])


def campaign(seed):
    rows = [dict(row, shift=(-1 if row['program']['fail_at'] < 0 else 1) * (2**55+6))
            for row in programs(seed)]
    histories = [list(probes(row)) for row in rows]
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1494001, __doc__)
