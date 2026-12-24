"""Keep the projection but release the raw integer under varied budgets."""
import hashlib
import json

from affine_history import ref, run_campaign
from diffuse_copy_public import public_values
from projection_edges import campaign as replay


def campaign(seed):
    rows, histories, _ = replay(seed)
    cases = []
    for i, (row, history) in enumerate(zip(rows, histories, strict=True)):
        p = public_values(history[0][1]['program'])
        del p['fail_at'], p['fail_through']
        # With the original centering offset the image is exactly
        # scale * (raw - center), including when raw crosses zero.
        inner = seed + i
        budget = row['size'] + i + 2
        row.update(seed=inner, budget=budget)
        run = ref.record(p, inner, budget=budget)
        if len(run['trace']) != budget or run['result']['status'] != 'pass':
            raise ValueError('generation ended early')
        draws = set()
        for event in run['trace']:
            raw = event['choice_nodes'][row['size']+1]['value']
            draws.add(raw)
            value, = event['draws']
            mapped = value[1][1] if row['nested'] else value[row['size']+1]
            if mapped != row['scale']*(raw-row['x']):
                raise ValueError('wrong generation projection')
        if draws == {row['x']}:
            raise ValueError('never left cancellation point')
        q = ref.encode(dict(program=p, seed=inner, budget=budget))
        cases.append([('release', q, ref.encode(run))])
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1500011, __doc__)
