"""Replace individual decisions inside a pair and an abandoned tree attempt."""
from contextlib import redirect_stderr
import io

from boundary_campaign import run
from conformance import difference, request
from mixed_campaign import payload, reference
from oracle import validate_tree
from reference import h
from tree_markers import blob, number, TRUE, FALSE


def probes():
    # Both reference runs visit a pair. With just one permitted leaf the
    # second child exhausts the budget before its integer can be drawn.
    for name, seed, leaves in [('pair', 1, 2), ('overflow', 4, 1)]:
        p = dict(kind='tree', depth=1, leaves=leaves, lo=1, hi=3)
        case = dict(program=p, seed=seed)
        event, saved = reference(case)
        validate_tree(p, dict(event, verdict='pass'), fresh=True)
        nodes = event['choice_nodes']
        records = [(TRUE if n['value'] else FALSE) if n['type'] == 'boolean'
                   else number(n['value']) for n in nodes]
        if payload(saved) != payload(blob(records)):
            raise ValueError('unexpected reference tape')
        for i, n in enumerate(nodes):
            if n['was_forced']:
                changes = [('true', TRUE), ('integer', number(1))]
            elif n['type'] == 'integer':
                changes = [('boolean', FALSE), ('outside', number(4))]
            else:
                changes = [('integer', number(1))]
            for label, replacement in changes:
                edited = blob(records[:i] + [replacement] + records[i+1:])
                key = f'{name}-{i}-{label}'
                expected = dict(event=event, blob=saved) if n['was_forced'] else None
                with redirect_stderr(io.StringIO()):
                    try:
                        replayed, _ = reference(case, edited)
                    except h.errors.DidNotReproduce:
                        if expected is not None:
                            raise
                    else:
                        if expected is None or difference(event['draws'], replayed['draws']):
                            raise ValueError(('unexpected replay', key, replayed))
                yield dict(name=key, program=p, seed=seed, blob=edited, expected=expected)


def verify(worker, item):
    result = request(worker, dict(op='replay', program=item['program'], blob=item['blob']))
    expected = item['expected']
    if expected is None:
        if not result.get('error') or 'event' in result:
            return dict(stage='required choice', response=result)
    else:
        diff = difference(expected['event'], result.get('event'))
        if diff or payload(result['blob']) != payload(expected['blob']):
            return dict(stage='forced choice', difference=diff, response=result)


if __name__ == '__main__':
    run(__doc__, probes, verify, 'name')
