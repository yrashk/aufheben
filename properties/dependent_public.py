"""Check callback sequences through isolated original and native Python imports."""
import argparse
import json

from dependent_history import campaign, canonical
from stacked_replay import compare_rows


def requests(seed, switch=False, health=False, failure=False, width=False, rounding=False):
    if width or rounding:
        if rounding:
            from dependent_round import examples, history
        else:
            from dependent_width import examples, history
        for row in examples(seed):
            for name,req,run in history(**row):
                if 'blob' not in req:
                    yield name,req,dict(calls=[e['draws'] for e in run['trace']],status='returned')
                    continue
                xs = run['trace'][0]['draws']
                miss = name=='repair'
                yield name,req,dict(calls=[xs]*(4 if miss else 1),status='miss' if miss else 'failure')
        return
    if failure:
        from dependent_failure import campaign as search
        _, histories, _ = search(seed, wire=False)
        for history in histories:
            for name, req, run in history:
                calls = [e['draws'] for e in run['trace']]
                if name in ('repair','below'):
                    yield name, req, dict(calls=calls*4, status='miss')
                else:
                    yield name, req, dict(calls=calls, status='returned' if name=='filtered' else 'failure')
        return
    if health:
        from dependent_health import campaign as budget
        _, histories, _ = budget(seed,wire=False)
        for history in histories:
            for name,request,result in history:
                calls = [e['draws'] for e in result['trace']]
                status = {'pass':'returned','health_check':'filter_too_much',
                              'unsatisfiable':'unsatisfiable'}
                yield name,request,dict(calls=calls,status=status[result['result']['status']])
        return
    if switch:
        from dependent_switch import campaign as wide
        _, histories, _ = wide(seed, wire=False)
    else:
        _, histories, _ = campaign(seed)
    for history in histories:
        for name, request, result in history:
            if 'blob' not in request:
                calls = [e['draws'] for e in result['trace']]
                yield name, request, dict(calls=calls, status='returned')
            else:
                values = result['trace'][0]['draws']
                repaired = name == 'repair'
                yield name, request, dict(calls=[values]*(4 if repaired else 1),
                                          status='miss' if repaired else 'failure')
        if switch and not seed:
            continue
        # Keep the donor's third value when collapsing the endpoints.
        # The invalid draw must never return to the callback.
        x = history[1][2]['trace'][9]['draws'][2]
        y = history[1][2]['trace'][10]['draws'][2]
        stale = dict(history[-1][1], blob=canonical((y, y, x)))
        yield 'stale', stale, dict(calls=[[y, y]]*4, status='miss')


def run(seed, subset=None, switch=False, health=False, failure=False, width=False, rounding=False):
    rows, predictions = [], {}
    for name, request, expected in requests(seed, switch, health, failure, width, rounding):
        if subset is None or name == subset:
            rows.append((name, request))
            predictions[json.dumps(request, sort_keys=True)] = expected
    if not rows:
        raise ValueError('unknown subset')
    law = 'dependent-health-public' if health else ('dependent-switch-public' if switch else 'dependent-public')
    if failure:
        law = 'dependent-failure-public'
    if width:
        law = "dependent-width-public"
    if rounding:
        law = "dependent-round-public"
    data = compare_rows(law, seed, rows,
                        lambda p: predictions[json.dumps(p, sort_keys=True)])


    if failure:
        # Preserve the digest of the full comparison and the first divergence.
        for group in data['subsets'].values():
            if 'first' not in group:
                continue
            first = group['first']
            a,b = first['original']['calls'], first['native']['calls']
            index = next((i for i,(x,y) in enumerate(zip(a,b)) if x != y), min(len(a),len(b)))
            first['index_in_calls'] = index
            for side in ('original','native'):
                calls = first[side].pop('calls')
                first[side].update(count=len(calls), sample=calls[index:index+1])
    return data


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1479001)
    parser.add_argument('--subset')
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--switch', action='store_true')
    group.add_argument('--health', action='store_true')
    group.add_argument('--failure', action='store_true')
    group.add_argument("--rounding", action="store_true")
    group.add_argument("--width", action="store_true")
    group.add_argument("--modulus",action="store_true")
    group.add_argument("--gate", action="store_true")
    group.add_argument("--sign",action="store_true")
    group.add_argument("--decimal",action="store_true")
    args = parser.parse_args()
    if args.decimal or args.sign:
        from dependent_decimal import public
        data = public(args.seed,args.subset,binary=args.sign)
    elif args.modulus:
        from dependent_modulus import public
        data = public(args.seed,args.subset)
    elif args.gate:
        from dependent_gate import public
        data = public(args.seed,args.subset)
    else:
        data = run(args.seed, args.subset, args.switch, args.health, args.failure, args.width, args.rounding)
    print(json.dumps(data,indent=2))
