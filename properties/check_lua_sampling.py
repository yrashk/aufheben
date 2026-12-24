"""Repeat the saved generation and scalar float shrink campaigns on native Lua."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from affine_history import measure
import float_stream
import float_shrink
import float_windows

FAMILIES = ('float32 float64 float-zero float-subnormal float-normal-seam '
            'float-adjacent float-fraction float-extremes float-bounds').split()
BATCHES = [('',1584491,12), ('-fresh',1585491,12), ('-expanded',1585683,100)]


def main():
    lua = os.environ.get('LUA','lua')
    worker = [lua, '../implementations/lua/worker.lua']
    for slug, law in [('float-stream',float_stream), ('float-shrink',float_shrink)]:
        for suffix in ('', '-fresh'):
            data = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            rows, cases, digest = law.campaign(data['seed'])
            if rows != data['examples'] or digest != data['sha256']:
                raise ValueError('float inputs changed', slug, suffix)
            actual = measure(' '.join(worker), cases)
            if actual != data['workers']['lua']:
                raise ValueError('float history changed', slug, suffix, actual)
    for suffix, seed, count in [('',1586501,128),('-fresh',1586699,128),('-expanded',1586981,1024)]:
        expected = json.loads(Path(f'reports/lua-float-windows{suffix}.json').read_text())
        if float_windows.campaign(' '.join(worker),seed,count) != expected:
            raise ValueError('float windows changed', seed)
    with tempfile.TemporaryDirectory(dir='.') as tmp:
        out = Path(tmp) / 'sampling.json'
        for suffix, seed, count in BATCHES:
            subprocess.run([sys.executable, 'differential.py', '--seed', str(seed),
                            '--cases', str(count), '--vary-budget',
                            *(v for family in FAMILIES for v in ('--family',family)),
                            '--out', str(out), '--worker', *worker], check=True)
            expected = Path(f'reports/lua-sampling{suffix}.json')
            if json.loads(out.read_text()) != json.loads(expected.read_text()):
                raise ValueError('float campaign changed', seed)


if __name__ == '__main__':
    main()
