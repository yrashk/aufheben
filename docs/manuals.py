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
                language = language or tag
                if language != tag:
                    errors.append('Both examples must use the same language')
            actual.append('sh' if tag == 'sh' else 'native')
            if title == 'Set up' and token.content.splitlines()[:1] != [f'cd implementations/{name}']:
                errors.append('Start in the correct API directory')
        if actual != blocks or not any(t.type == 'paragraph_open' for t in content):
            errors.append(f'{title} needs prose and blocks {blocks}')
    return errors


def audit():
    for p in json.loads((ROOT / 'docs/ports.json').read_text()):
        name = '/'.join(filter(None, (p['directory'], p['project'])))
        path = PORTS / name / 'README.md'
        text = path.read_text() if path.is_file() else ''
        yield dict(api=name, errors=inspect(name, text),
                   gaps=re.findall(r'^\*\*API gap\*\* (.+)', text, re.M))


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
