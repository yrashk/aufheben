"""Audit advanced lessons and keep unconverted material visible."""
from collections import Counter
import json
import re
import sys

from markdown_it import MarkdownIt
from manuals import ROOT, PORTS, has_comment


def contract():
    template = (PORTS / 'EXAMPLE-TEMPLATE.md').read_text().split('\n---\n')[0]
    edition = re.search(r'^Edition (\d+)$', template, re.M)[1]
    rules = {}
    for part in template.split('\n### ')[1:]:
        heading, body = part.split('\n', 1)
        blocks = re.match(r'\nBlocks: (.+)\n', body)
        if not blocks or heading in rules:
            raise ValueError('Invalid lesson template ' + heading)
        rules[heading] = [] if blocks[1] == 'none' else blocks[1].split()
    if not rules:
        raise ValueError('Empty lesson template')
    return edition, rules


def split(text):
    tokens = MarkdownIt().parse(text)
    lines = text.splitlines()
    headings = [(t.map[0], tokens[i+1].content) for i, t in enumerate(tokens)
                if t.type == 'heading_open' and t.tag == 'h2']
    for i, (start, title) in enumerate(headings):
        end = headings[i+1][0] if i+1 < len(headings) else len(lines)
        yield title, '\n'.join(lines[start+1:end]).strip()


def inspect(body, topic, language):
    edition, rules = contract()
    errors = []
    if body.splitlines()[:1] != [f'<!-- example:{topic}:{edition} -->']:
        errors.append('Expected edition ' + edition)
    if re.search(r'\b(?:MAINTENANCE|NATIVE)\.md|github\.com|\b[0-9a-f]{40}\b|--worker\b', body):
        errors.append('Move maintenance notes out of the example')
    tokens = MarkdownIt().parse(body)
    headings, prose, blocks = [], set(), {}
    section = None
    for i, t in enumerate(tokens):
        if t.type == 'heading_open':
            section = tokens[i+1].content
            if t.tag != 'h3':
                errors.append('Use level-three sections')
            headings.append(section)
        elif t.type == 'paragraph_open':
            prose.add(section)
        elif t.type == 'fence':
            if not t.content.strip():
                errors.append('Empty code block')
            if t.info.strip() == language and not has_comment(language, t.content):
                errors.append('Explain an API decision in a code comment')
            blocks.setdefault(section, []).append('native' if t.info.strip() == language else t.info.strip())
    if headings != list(rules) or prose != set(rules):
        errors.append('Provide prose in order under ' + ', '.join(rules))
    if blocks != {s: b for s, b in rules.items() if b}:
        errors.append('Check code blocks and language ' + language)
    return errors


def audit():
    catalog = json.loads((PORTS / 'example-topics.json').read_text())
    paths = set()
    for row in json.loads((ROOT / 'docs/ports.json').read_text()):
        name = '/'.join(filter(None, (row['directory'], row['project'])))
        paths.add(name)
        if row['directory'] in ('swift', 'ruby'):
            paths.add(row['directory'])
    if paths != set(catalog['guides']):
        raise ValueError('Align example guides with docs/ports.json')
    for api in sorted(paths):
        guide = catalog['guides'][api]
        expected = guide['topics']
        legacy = Counter(guide['pending'])
        current, pending, errors = [], [], []
        path = PORTS / api / 'examples/README.md'
        text = path.read_text() if path.exists() else ''
        for title, body in split(text):
            if legacy[title]:
                pending.append(title)
                legacy[title] -= 1
                continue
            topic = expected.get(title)
            if not topic or topic not in catalog['topics']:
                errors.append('Unregistered lesson ' + title)
                continue
            current.append(topic)
            filename = guide.get('files', {}).get(topic)
            source = path.parent / (filename or '')
            blocks = [t.content for t in MarkdownIt().parse(body)
                      if t.type == 'fence' and t.info.strip() == guide['language']]
            if (not source.is_file() or source.parent != path.parent or
                    blocks != [source.read_text().rstrip() + '\n']):
                errors.append('Synchronize runnable file for ' + title)
            errors.extend(title + ' / ' + issue for issue in inspect(body, topic, guide['language']))
        if any(legacy.values()) or not current + pending or Counter(current) != Counter(expected.values()):
            errors.append('Missing or repeated lessons')
        if len(set(current)) != len(current):
            errors.append('Duplicate topic ID')
        yield dict(api=api, current=current, pending=pending, errors=errors)


if __name__ == '__main__':
    rows = list(audit())
    if '--json' in sys.argv:
        print(json.dumps(rows, indent=2))
    else:
        for row in rows:
            for issue in row['errors']:
                print(row['api'], issue)
        for key in ('current', 'pending'):
            print(sum(len(row[key]) for row in rows), key)
    sys.exit(any(row['errors'] for row in rows))
