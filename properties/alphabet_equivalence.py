"""Replay identical seeds under reorderings, repetitions and Unicode changes."""
import json
from pathlib import Path
import sys

from oracle import record
from reference import h


def groups():
    for alphabet in ('é🙂', 'e\u0301🙂', '\0/09:AZ[', '\ud7ff\ue000\U0010ffff',
                     ''.join(map(chr, range(255))), ''.join(map(chr, range(256))),
                     ''.join(map(chr, range(257)))):
        for seed, budget in ((42, 8), (2**64 - 1, 1), (0, 13)):
            yield [dict(program=dict(kind='text', minimum=1, maximum=3, alphabet=form),
                        seed=seed, budget=budget)
                   for form in (alphabet, alphabet[::-1], alphabet[::-1] + alphabet[-1])]


def examples():
    for group in groups():
        histories = [record(case['program'], case['seed'], case['budget']) for case in group]
        for other in histories[1:]:
            if histories[0]['trace'] != other['trace'] or histories[0]['result'] != other['result']:
                raise ValueError(('alphabet changed the history', group))
        for case in group:
            yield dict(case=case)


if __name__ == '__main__':
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(), examples=list(examples()))
    Path(sys.argv[1]).write_text(json.dumps(report, indent=2) + '\n')
