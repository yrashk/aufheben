"""Bind the catalog to the exact branches used by the differential runner."""
import ast
import hashlib
import json
import re
import sys
from pathlib import Path

DOCS = Path(__file__).resolve().parent
ROOT = DOCS.parent
SOURCE = ROOT / "properties/differential.py"
sys.path.insert(0, str(SOURCE.parent))
import differential
sys.path.insert(0, str(ROOT / "baselines"))
from prepare import ARCHIVES, PIN, PINS


def require(condition, message):
    if not condition:
        raise ValueError(message)


def spans(source):
    """Use the actual dispatch keys as references, including shared branches."""
    func = next(f for f in ast.parse(source).body if isinstance(f, ast.FunctionDef) and f.name == "program")
    helpers = {f.name: f for f in func.body if isinstance(f, ast.FunctionDef)}
    found = {}
    for branch in func.body:
        if not isinstance(branch, ast.If):
            continue
        test = branch.test
        require(isinstance(test, ast.Compare) and isinstance(test.left, ast.Name)
                and test.left.id == "family" and len(test.ops) == 1
                and isinstance(test.ops[0], (ast.Eq, ast.In)), f"Unrecognized dispatch at {branch.lineno}")
        keys = ast.literal_eval(test.comparators[0])
        blocks = [branch]
        for block in blocks:
            for name in ast.walk(block):
                if isinstance(name, ast.Name) and name.id in helpers and helpers[name.id] not in blocks:
                    blocks.append(helpers[name.id])
        for key in (keys,) if isinstance(keys, str) else keys:
            require(key not in found, f"Duplicate source reference {key}")
            found[key] = blocks
    return found


def catalog(items, source, review=()):
    branches = spans(source)
    registry = differential.FAMILIES + differential.EXPERIMENTAL
    ids = [item['id'] for item in items]
    require(len(set(ids)) == len(ids), "Duplicate property ID")
    require(len(set(registry)) == len(registry), "Duplicate registry entry")
    for label, keys in [('catalog', ids), ('source', branches)]:
        delta = set(registry) ^ set(keys)
        require(not delta, f"{label} differs from registered properties: {sorted(delta)}")
    require(not set(review)-set(ids), "Unknown review ID")
    changed = []
    for item in items:
        key = item['id']
        require(re.fullmatch(r'[a-z0-9-]+', key) and item['description'].strip()
                and item['group'].strip(), f"Missing description, group or invalid ID for {key}")
        # Exclude line numbers and formatting. Changing a shared helper affects its callers.
        text = '\n'.join(ast.dump(b) for b in branches[key])
        digest = hashlib.sha256(text.encode()).hexdigest()
        if key in review:
            item['reviewed'] = digest
        if item.get('reviewed') != digest:
            changed.append(key)
    require(not changed, f"Review descriptions for changed code: {', '.join(changed)}")
    return branches


def ports(items):
    directories = {d.name for d in (ROOT/'implementations').iterdir()
                   if d.is_dir() and not d.name.startswith(('.', '_'))}
    require({p['directory'] for p in items} == directories, "Implementation directories differ from catalog")
    ids = [p['baseline'] for p in items if p['baseline']]
    require(set(ids) == set(PINS) and len(ids) == len(PINS), "Missing or duplicate upstream project")
    unique = set()
    for p in items:
        name = p['directory']
        key = name, p['project']
        require(key not in unique, f"Repeated port {key}")
        unique.add(key)
        folder = ROOT/'implementations'/name
        for f in ('NATIVE.md', 'README.md', p['entry']):
            require((folder/f).is_file(), f"Missing {name}/{f}")
        notes = (folder/'NATIVE.md').read_text()
        if p['project']:
            section = f"## {p['language']} {p['project']}\n"
            require(section.lower() in notes.lower(), f"Missing notes for {key}")
            notes = re.split(re.escape(section), notes, maxsplit=1, flags=re.I)[1].split('\n## ', 1)[0]
        elif '## ' + p['language'] + ' adapted' in notes:
            notes = notes.split('## ' + p['language'] + ' adapted', 1)[0]
        require(p['origin'] in ('Native adaptation', 'From scratch')
                and f"**{p['origin']}.**".lower() in notes.lower()
                and p['entry'].lower() in notes.lower(), f"Check origin and entry for {key}")
        require('bridge' not in p and bool(p.get('upstream_bridge')) == bool(p['baseline']),
                f"Bridge metadata belongs only to upstream comparisons for {key}")
        if p.get('api_example'):
            symbol = p['api_example'].split('.')[-1]
            require(re.search(r'\b' + re.escape(symbol) + r'\b', (folder/p['entry']).read_text()),
                    f"Missing example API in {key}")
        if p['origin'] == 'Native adaptation' or p['baseline']:
            link = re.search(r'https://github.com/([\w.-]+/[\w.-]+)/tree/([0-9a-f]{40})(?:/[\w./-]+)?', notes)
            require(link, f"Missing pinned source for {key}")
            p['source_repo'], p['source_revision'] = link.groups()
            p['source_url'] = link.group()
            if (p['project'] or '').endswith('-adapted'):
                original = p['project'].removesuffix('-adapted')
                require(p['source_revision'] == PINS[original] and
                        p['source_repo'] == ARCHIVES[PINS[original]][0], f'Wrong source for {key}')
        if p['baseline']:
            pin = PIN if p['baseline'] == 'python' else PINS[p['baseline']]
            repo = ARCHIVES[pin][0]
            require(p['source_repo'].lower() == repo.lower() and p['source_revision'] == pin
                    and f"baselines/reports/{p['baseline']}.json" in notes.lower(),
                    f"Wrong upstream comparison for {key}")
            report = json.loads((ROOT/f"baselines/reports/{p['baseline']}.json").read_text())
            require(report['project'] == p['baseline'] and p['baseline'] == (p['project'] or name)
                    and report['revision'] == PINS[p['baseline']], f"Wrong baseline for {key}")
            p['report'] = report
    return items
