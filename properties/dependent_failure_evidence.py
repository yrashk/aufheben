"""Preserve inputs, full trace digests and results for strict blob rechecks."""
import hashlib
import json

from dependent_failure import campaign, ref

BATCHES = [(0,'-edge'), (1515101,''), (1515257,'-fresh')]


def evidence(histories):
    for history in histories:
        for step,q,r in history:
            if step != 'search':
                continue
            trace = r['trace']
            yield dict(case=q, callbacks=len(trace),
                       first=next(e['draws'] for e in trace if e['verdict']=='fail'),
                       adopted=[e['draws'] for e in trace if e.get('accepted')],
                       attempts=sum(e['phase']=='shrink' for e in trace),
                       interrupted=sum(e['verdict']=='interrupted' for e in trace),
                       final=r['result'],
                       sha256=hashlib.sha256(json.dumps(ref.encode(trace),sort_keys=True).encode()).hexdigest())


if __name__ == '__main__':
    print(json.dumps(dict(hegeltest=ref.h.__version__,libhegel=ref.h._native.version(),
                          examples=[r for seed,_ in BATCHES for r in evidence(campaign(seed,wire=False)[1])]),
                     indent=2))
