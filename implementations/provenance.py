"""Compare tracked frontend sources with the baseline archives, without building them."""
import argparse
import difflib
import json
from pathlib import Path
import subprocess
import sys
import tarfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'baselines'))
from prepare import ARCHIVES, DEFAULT, PIN, PINS, fetch, verify

SHARED = {'ruby': ('meganemura', 'meganemura-adapted', 'hiasinho'), 'swift': ('nassersala', 'semantical')}
UPSTREAM = {p['directory'] for p in json.loads((HERE.parent / 'docs/ports.json').read_text())
            if p['baseline']}
SUFFIXES = set('.py .pyi .go .ex .exs .erl .hrl .clj .hs .lean .odin .rb .swift .rs .ml .mli .ts .cs .fs .java .cpp .h .hpp'.split())


def paths(name, local):
    """Explicit layout changes only. A path match alone never establishes origin."""
    if name == 'ocaml-adapted' and local.startswith('lib/generators/') and local.endswith('.ml'):
        yield local + '.in'
    if name == 'python':
        if local == 'upstream-native.pyi':
            yield 'python/hegel/_native.pyi'
        yield 'python/' + local
    if name == "haskell":
        if local.startswith("src/"):
            yield "library/" + local[4:]
        if local.startswith("test/"):
            yield "tests/unit/" + local[5:]
    if name == 'java':
        yield 'shared/' + local
    if name == 'csharp':
        yield 'src/' + local
    if name == 'fsharp' and local.startswith('Hegel/'):
        yield 'src/Hegel.FSharp/' + local[6:]
    if name == 'ocaml':
        yield 'lib/' + ('hegel.mli.in' if local == 'hegel.mli' else local)
    yield local


def sources(name, cache, offline):
    if name != 'cpp-adapted':
        name = name.removesuffix('-adapted')
    if name == 'cpp-adapted':
        pin = 'd3a78cb7d2339888c7e6e9fd1d6ce68dbf784ccf'
        repo = 'hegeldev/hegel'
        digest = '6916c62b16ff2085c6a9e78031bd186490415bedc543c4443e9b7f0e35842954'
    else:
        pin = PIN if name == 'python' else PINS[name]
        repo, digest = ARCHIVES[pin]
    archive = cache / (('pinned' if pin == PIN else name) + '.tar.gz')
    if offline:
        verify(archive, digest)
    else:
        cache.mkdir(parents=True, exist_ok=True)
        fetch(archive, f'https://codeload.github.com/{repo}/tar.gz/{pin}', digest)
    prefix = 'frontends/' + ('csharp' if name == 'fsharp' else name) + '/' if pin == PIN else ''
    if name == 'cpp-adapted':
        prefix = 'frontends/cpp/'
    result = {}
    with tarfile.open(archive) as tar:
        for member in tar:
            path = member.name.partition('/')[2]
            if member.isfile() and path.startswith(prefix):
                result[path[len(prefix):]] = tar.extractfile(member).read()
    return result


def compare(root, name, files, originals):
    for path in files:
        if path.suffix not in SUFFIXES:
            continue
        target = path.relative_to(root).as_posix()
        source = next((p for p in paths(name, target) if p in originals), None)
        data = path.read_bytes()
        if source is None:
            yield 'unmapped', path, None
        elif originals[source] == data:
            yield 'identical', path, source
        else:
            yield 'different', path, source


def audit(language, cache, offline, diff):
    directory = HERE / language.replace('-adapted', '/adapted')
    tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=directory)
    files = [directory / f.decode() for f in tracked.split(b'\0') if f]
    if (directory / 'adapted').is_dir():
        files = [f for f in files if not f.is_relative_to(directory / 'adapted')]
    for name in SHARED.get(language, (language,)):
        root = directory / name if language in SHARED else directory
        originals = sources(name, cache, offline)
        selected = [f for f in files if f.is_relative_to(root)]
        rows = list(compare(root, name, selected, originals))
        print(name, *(f'{key}={sum(r[0] == key for r in rows)}'
                      for key in ('identical', 'different', 'unmapped')))
        for status, path, source in rows:
            local = path.relative_to(HERE)
            print(f'  {status}  {local}  {source or "-"}')
            if diff and status == 'different':
                old = originals[source].decode().splitlines(keepends=True)
                new = path.read_text().splitlines(keepends=True)
                sys.stdout.writelines(difflib.unified_diff(old, new, name+'/'+source, str(local)))


LANGUAGES = sorted(p.name for p in HERE.iterdir() if (p/"README.md").is_file() and p.name in UPSTREAM) + [p.parent.name+'-adapted' for p in sorted(HERE.glob('*/adapted'))]

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('language', nargs='?', choices=LANGUAGES)
    parser.add_argument('--diff', action='store_true')
    parser.add_argument('--cache', type=Path, default=DEFAULT)
    parser.add_argument('--offline', action='store_true')
    args = parser.parse_args()
    for language in [args.language] if args.language else LANGUAGES:
        audit(language, args.cache, args.offline, args.diff)
