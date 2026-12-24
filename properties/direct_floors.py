"""Compare raw Python replay against the public floors law on identical packets."""
import base64
import hashlib
import json
import math
import struct
import zlib

from affine_history import run_campaign
from conformance import difference
import oracle
import public_history as public
import reference as ref

LIMIT = float.fromhex('0x1.fffffep127')


def translate(p, expected):
    options = p.get('floors') or p['specials']
    allow_nan = options.get('allow_nan',False)
    opened = 'min_value_exclusive' in options
    floor = options.get('min_value_exclusive' if opened else 'min_value',-math.inf)
    width = p['width']
    allow = options['allow_infinity']
    tiny, normal = (-149,-126) if width == 32 else (-1074,-1022)
    minimum = 2.0**(normal if p['subnormal'] is False or floor >= 2.0**normal else tiny)
    spec = dict(kind='float', width=width, lo=floor, lo_open=opened,
                allow_infinity=allow, snm=minimum)
    if 'specials' in p:
        spec = dict(kind='float',width=width,allow_nan=allow_nan,allow_infinity=allow,snm=minimum)
    program = dict(kind='tuple', parts=[spec, dict(kind='boolean')])
    req = dict(op='replay', program=program, blob=p['blob'])
    if not expected['calls'][0]:
        return req, None

    # Use the exact binary32 successor for the selected intervals.
    low = floor
    if opened:
        if width == 64:
            low = math.nextafter(floor, math.inf)
        elif floor == LIMIT:
            low = math.inf
        elif floor == -(2.0**tiny):
            low = -0.0
        else:
            assert abs(floor) <= 2.0**normal
            low += 2.0**tiny
    high = math.inf if allow else (LIMIT if width == 32 else float.fromhex('0x1.fffffffffffffp1023'))

    if 'specials' in p:
        if width == 64 and allow_nan:
            high = math.inf
        low = -high

    def wire(x):
        word, = struct.unpack('<Q',struct.pack('<d',x))
        return ['float',word] if word == 1<<63 or not math.isfinite(x) else x

    body = base64.b64decode(p['blob'])[1:]
    count, tag, raw, suffix, bit = struct.unpack('<IBdBB',body)
    word, flag = expected['calls'][0]
    if (count,tag,suffix,bit) != (2,2,1,int(flag)):
        raise ValueError('wrong tuple shape')
    nodes = [dict(type='float',value=wire(raw),was_forced=False,
                  constraints=dict(min_value=wire(low),max_value=wire(high),allow_nan=allow_nan,
                                   allow_infinity=allow,smallest_nonzero_magnitude=minimum)),
             dict(type='boolean',value=flag,was_forced=False,constraints=dict(p=0.5))]
    # Supplied replay omits nodes. Obtain constraints from a separate draw.
    gen = ref.g.tuples(ref.g.floats(width=width,allow_subnormal=p['subnormal'],**options),
                       ref.g.booleans())
    sample = ref.record(program,p['seed'],budget=1,generator=gen)['trace'][0]
    oracle.normalize_floats(sample)
    for model, original in zip(nodes,sample['choice_nodes'],strict=True):
        diff = difference(ref.encode(model['constraints']),ref.encode(original['constraints']))
        if diff:
            raise ValueError(('wrong replay constraints',spec,diff))
    event = dict(phase='final',verdict='fail',choice_nodes=nodes,draws=[[['f64',word],flag]])
    packed = zlib.compress(body)
    blob = base64.b64encode(bytes([1])+packed).decode() if len(packed)<len(body) else p['blob']
    return req, ref.encode(dict(trace=[event],result=dict(blob=blob)))


def campaign(seed, law=public.floors):
    rows = public.examples(seed, law)
    programs = [list(law(**row)) for row in rows]
    cases = []
    for history, observed in zip(programs, public.execute(programs,'-I'), strict=True):
        checks = []
        for (name,p,expected),actual in zip(history,observed,strict=True):
            if difference(expected,actual):
                raise ValueError((name,expected,actual))
            # No public constructor or changed predicate in the raw protocol.
            if name in ('empty','retry','opposite'):
                continue
            req, result = translate(p,expected)
            checks.append((name,req,result))
        controls = {'finite-only':'enabled','no-infinity':'infinite','clipped':'neighbor',
                    'excluded':'neighbor','wide-infinity':'infinite'}
        if law == public.specials:
            controls = {'neither':'both','blocked':'infinity','outside':'rounded',
                        'clipped':'overflow','wide-neither':'wide-payload','wide-blocked':'infinity'}
        valid = {name:(req,result) for name,req,result in checks if result}
        for name,req,result in checks:
            if result is None and valid[controls[name]][0]['blob'] != req['blob']:
                raise ValueError(('mismatched replay control',name))
        cases.append([(name,req,result or dict(control=valid[controls[name]],retry=True))
                      for name,req,result in checks])
    digest = hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()
    return rows,cases,digest


if __name__ == '__main__':
    run_campaign(campaign,1580101,__doc__)
