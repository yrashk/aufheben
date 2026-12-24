"""Replace a saved integer by a numerically equal forced Boolean, then release it."""
from copy import deepcopy
import hashlib
import json

from affine_history import ref, run_campaign
from diffuse_copy_public import public_values
from flag_release import campaign as parent
from forced_product import integer, replay


def history(row, source):
    # Preserve every other field of the generated flag-release program.
    _,q,result = next(step for step in source if step[0]=='original')
    p = public_values(q['program'])
    del p['fail_at'],p['fail_through']
    event, = public_values(result['trace'])
    nodes = event['choice_nodes']
    slot = row.get('size',0)
    nested = row.get('nested',False)
    position = 0 if nested else slot
    bit = nodes[slot]['value']
    if type(bit) is not bool:
        raise ValueError('expected an ordinary Boolean')
    boolean_tape = [n['value'] for n in nodes]
    int_tape = list(boolean_tape)
    int_tape[slot] = int(bit)
    def project(v):
        fields = deepcopy(event['draws'][0])
        inner = fields[1] if nested else fields
        inner[position] = v
        return tuple(tuple(x) if isinstance(x,list) else x for x in fields)
    def step(name,part,tape,node,bound,verdict):
        program = deepcopy(p)
        target = program['parts'][1]['parts'] if nested else program['parts']
        target[position] = part
        program.update(fail_at=bound,fail_through=bound)
        expected = list(nodes)
        expected[slot] = node
        value = project(node['value'])
        request,answer = replay(program,tape,expected,value,verdict,row.get('offset',0))
        # Python's equality alone would accept 0 for False and 1 for True.
        observed = ref.record(program,0,request['blob'],fail_always=True)['result']['draws']
        if json.dumps(observed) != json.dumps([value]):
            raise ValueError('wrong public type')
        return name,request,answer

    raw = dict(type='integer',value=int(bit),was_forced=False,
               constraints=dict(min_value=0,max_value=1,shrink_towards=0,weights=None))
    forced = dict(type='boolean',value=bit,was_forced=True,constraints=dict(p=float(bit)))
    ordinary = nodes[slot]
    weighted = dict(kind='weighted',p=float(bit))
    released = dict(kind='weighted',p=ordinary['constraints']['p'])
    yield step('integer',integer(0,1),int_tape,raw,project(int(bit)),'fail')
    yield step('replace',weighted,int_tape,forced,project(bit),'fail')
    yield step('repair',weighted,int_tape,forced,project(not bit),'pass')
    yield step('ordinary',released,boolean_tape,ordinary,project(not bit),'pass')
    if slot:
        yield step('append',weighted,int_tape[:-1],forced,project(bit),'fail')


def campaign(seed):
    rows,histories,_ = parent(seed)
    cases = [list(history(r,h)) for r,h in zip(rows,histories,strict=True)]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1511101,__doc__)
