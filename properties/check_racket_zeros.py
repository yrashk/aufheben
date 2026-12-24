"""Recheck both signed-zero histories on the installed Racket worker."""
import json
from pathlib import Path

from affine_history import measure
import float_collision
import zero_projection


def main():
    for slug, law in [('zero-projection',zero_projection),('float-collision',float_collision)]:
        for suffix in ('','-fresh'):
            saved = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            _,cases,digest = law.campaign(saved['seed'])
            actual = measure('racket ../implementations/racket/worker.rkt',cases)
            if digest != saved['sha256'] or actual != saved['workers']['racket']:
                raise ValueError((slug,saved['seed'],actual))
            print(slug,saved['seed'],sum(len(history) for history in cases))


if __name__ == '__main__':
    main()
