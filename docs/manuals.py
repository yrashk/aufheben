"""Check every public binding against the current human manual template."""
import json
import re
import sys
from pathlib import Path

from markdown_it import MarkdownIt

ROOT = Path(__file__).resolve().parents[1]
PORTS = ROOT / 'implementations'


def contract():
    template = (PORTS / 'MANUAL.md').read_text().split('\n---\n')[0]
    edition = re.search(r'^Edition (\d+)$', template, re.M)[1]
    rules = {}
    for section in template.split('\n## ')[1:]:
        heading, _, body = section.partition('\n')
        blocks = re.match(r'\nBlocks: (.+)\n', body)
        if not blocks or heading in rules:
            raise ValueError(f'Invalid template section {heading}')
        rules[heading] = [] if blocks[1] == 'none' else blocks[1].split()
    if not rules:
        raise ValueError('Empty manual template')
    return edition, rules


def has_comment(tag, source):
    marks = {
        '--': 'ada haskell lean lua',
        ';;': 'clojure lisp racket',
        '*>': 'cobolfree',
        '!': 'fortran',
        '%': 'erlang prolog logtalk',
        '#': 'elixir python julia nim ruby',
        ';': 'lira',
        '(*': 'ocaml',
        '"': 'smalltalk',
    }
    mark = next((m for m, langs in marks.items() if tag in langs.split()), '//')
    return any(line.lstrip().startswith(mark) and
               len(line.lstrip()[len(mark):].split()) >= 4
               for line in source.splitlines())


def inspect(name, text):
    edition, rules = contract()
    errors = []
    if not re.match(rf'# [^\n]+\n\n<!-- manual:{edition} -->\n\n\S', text):
        errors.append(f'Review title, introduction and edition {edition}')
    if re.search(r'github\.com|\b[0-9a-f]{40}\b|\b(?:verification|provenance|fixtures|NATIVE\.md|MAINTENANCE\.md)\b|--worker\b', text, re.I):
        errors.append('Move engineering notes to MAINTENANCE.md')
    tokens = MarkdownIt().parse(text)
    sections = {}
    section = None
    language = None
    for i, token in enumerate(tokens):
        if token.type == 'heading_open':
            if i == 0 and token.tag == 'h1':
                continue
            section = tokens[i + 1].content
            if token.tag != 'h2' or section in sections:
                errors.append(f'Unexpected or repeated heading {section}')
            sections[section] = []
        elif token.type in ('paragraph_open', 'fence'):
            sections.setdefault(section, []).append(token)
    if not sections.pop(None, None):
        errors.append('Introduce the problem before setup')
    if list(sections) != list(rules):
        errors.append('Expected this order: ' + ', '.join(rules))
    for title, blocks in rules.items():
        content = sections.get(title, [])
        actual = []
        for token in content:
            if token.type != 'fence':
                continue
            tag = token.info.strip()
            if not token.content.strip() or tag in ('', 'text', 'bash', 'shell'):
                errors.append(f'{title} needs a runnable labeled example')
            if tag != 'sh':
                if not has_comment(tag, token.content):
                    errors.append(f'{title} needs a comment explaining an API decision')
                language = language or tag
                if language != tag:
                    errors.append('Both examples must use the same language')
            actual.append('sh' if tag == 'sh' else 'native')
            if title == 'Set up' and token.content.splitlines()[:1] != [f'cd implementations/{name}']:
                errors.append('Start in the correct API directory')
        if actual != blocks or not any(t.type == 'paragraph_open' for t in content):
            errors.append(f'{title} needs prose and blocks {blocks}')
    return errors


def check_task(task, text, directory, gaps):
    if task.get('open'):
        if not gaps:
            return ['Missing API gap for ' + task['task']]
        return []
    test = directory / task['test']
    errors = []
    if not task['example'] or task['example'] not in text:
        errors.append('Missing manual example for ' + task['task'])
    if not test.is_file() or not task['assertion'] or task['assertion'] not in test.read_text():
        errors.append('Missing regression in ' + str(test))
    return errors


def audit():
    tasks = json.loads((PORTS / 'manual-tasks.json').read_text())
    known = set()
    for p in json.loads((ROOT / 'docs/ports.json').read_text()):
        name = '/'.join(filter(None, (p['directory'], p['project'])))
        known.add(name)
        path = PORTS / name / 'README.md'
        text = path.read_text() if path.is_file() else ''
        gaps = re.findall(r'^\*\*API gap\*\* (.+)', text, re.M)
        errors = inspect(name, text)
        assigned = [task for task in tasks if task['api'] == name]
        if len(gaps) != sum(bool(t.get('open')) for t in assigned):
            errors.append('Pair each remaining API gap with an open manual task')
        for task in assigned:
            errors.extend(check_task(task, text, path.parent, gaps))
        yield dict(api=name, errors=errors, gaps=gaps, tasks=assigned)
    unknown = {task['api'] for task in tasks} - known
    if unknown:
        raise ValueError(f'Unknown manual tasks: {unknown}')


if __name__ == '__main__':
    rows = list(audit())
    if '--json' in sys.argv:
        print(json.dumps(rows, indent=2))
    else:
        for row in rows:
            for issue in row['errors'] + row['gaps']:
                print(row['api'], issue)
        print(len(rows), 'manuals checked against edition', contract()[0])
    sys.exit(any(row['errors'] for row in rows))
