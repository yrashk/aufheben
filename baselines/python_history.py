"""Exercise the same public calls under isolated upstream and native imports."""
import json
from pathlib import Path
import sys
import os
from tempfile import TemporaryDirectory

os.environ["HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES"] = "1"

if sys.flags.no_site:
    local = Path(__file__).resolve().parents[1] / "implementations/python"
    sys.path.insert(0, str(local))
elif not sys.flags.isolated:
    raise RuntimeError("use -I for the original or -S for the native package")

import hegel as h
from hegel import generators as g

if sys.flags.no_site:
    if Path(h.__file__).resolve().parent != local / "hegel":
        raise RuntimeError("wrong native package")
elif (h.__version__, h._native.version()) != ("0.6.1", "0.53.8"):
    raise RuntimeError("wrong original package")


def run(p, db):
    calls, events, hints, failures = [], [], [], []

    def prop(tc):
        x = tc.draw(g.integers(p['lo'],p['hi']),name='x')
        calls.append(x)
        if 'threshold' in p:
            if x >= p['threshold']:
                raise AssertionError(x)
        elif p.get('collapse') or x==p['lo']:
            raise ValueError(x)
        else:
            raise IndexError(x)

    def observe(o):
        if isinstance(o,h.TestCaseObservation):
            events.append([o.metadata.phase,o.status,o.arguments,o.metadata.choice_nodes])

    def hint(blob):
        hints.append(blob)
        return 'saved '+blob

    try:
        with h.observe(observe):
            h.run(prop,seed=p['seed'],test_cases=p['budget'],
                  database=db if 'key' in p else '',database_key=p.get('key'),
                  phases=[h.Phase[x] for x in p['phases']],observability_phases=list(h.Phase),
                  report_multiple_failures=p.get('multiple',False),
                  stop_on_first_failure=p.get('stop',True),verbosity=h.Verbosity.quiet,
                  reproducer=hint,reproduce_blob=p.get('blob'))
    except Exception as e:
        for exc in getattr(e,'exceptions',[e]):
            args = [] if isinstance(exc,h.DidNotReproduce) else [str(x) for x in exc.args]
            failures.append([type(exc).__name__,args])
    return dict(calls=calls,events=events,hints=hints,failures=failures)


for line in sys.stdin:
    history = json.loads(line)
    with TemporaryDirectory() as db:
        outputs = []
        for p in history:
            if 'recording' in p:
                hints = outputs[p['recording']]['hints']
                if len(hints)!=1:
                    outputs.append(dict(unreached='missing recording'))
                    continue
                p = dict(p,blob=hints[0])
            outputs.append(run(p,db))
        print(json.dumps(outputs),flush=True)
