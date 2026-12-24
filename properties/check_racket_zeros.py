"""Recheck both histories of all three endpoint laws on the installed Racket worker."""
import json
from pathlib import Path

from affine_history import measure
import float_collision
import float_plateau
import zero_projection


def main():
    for slug, law in [('zero-projection',zero_projection),('float-collision',float_collision),("float-plateau",float_plateau)]:
        for suffix in ('','-fresh'):
            saved = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            _,cases,digest = law.campaign(saved['seed'])
            actual = measure('racket ../implementations/racket/worker.rkt',cases)
            if digest != saved['sha256'] or actual != saved['workers']['racket']:
                raise ValueError((slug,saved['seed'],actual))
            print(slug,saved['seed'],sum(len(history) for history in cases))


if __name__ == '__main__':
    main()
