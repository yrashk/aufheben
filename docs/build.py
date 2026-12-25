"""Generate a static field guide. No browser-side API or Python runtime required."""
import argparse
import ast
import hashlib
import json
import math
import re
import shutil
import subprocess
import textwrap
from collections import Counter
from html import escape as esc
from pathlib import Path

from pygments import highlight
from pygments.formatters import HtmlFormatter
from pygments.lexers import PythonLexer
from pygments.util import ClassNotFound
from markdown_it import MarkdownIt

import manuals
from guide_lexers import guide_lexer
from catalog import DOCS, ROOT, SOURCE, catalog, differential, ports, require

SITE = DOCS / '_site'
SHA = subprocess.check_output(['git','rev-parse','HEAD'], cwd=ROOT, text=True).strip()
REPO = 'https://github.com/yrashk/aufheben'
TREE = f'{REPO}/tree/{SHA}'
BLOB = f'{REPO}/blob/{SHA}'
FORMATTER = HtmlFormatter(nowrap=True)
LOGO = '<svg width="31" height="31" viewBox="0 0 32 32" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="2.6" d="M2 27 16 4l14 23M8 27l8-13 8 13"/><circle cx="16" cy="25" r="3.5" fill="var(--red)"/></svg>'


def plate():
    # Three ruled surfaces share one fold. Each line is a cubic Bézier.
    parts = ['<svg viewBox="0 0 520 330" aria-hidden="true" class="plate" fill="none">',
             '<path stroke="#b0aa9e" stroke-dasharray="2 5" d="M62 56V293 M459 24V272 M260 10V316 M27 169H493"/>']
    for j, color in enumerate(('#242723','#c53a1c','#242723')):
        y = 237 - j*77
        for i in range(27):
            t = i/26
            x = 55+72*t
            a = y+52*t
            parts.append(f'<path stroke="{color}" stroke-width="1.05" d="M{x:.2f} {a:.2f} C{x+138:.2f} {a-163+165*t:.2f} {x+184:.2f} {a+132-232*t:.2f} {x+338:.2f} {a-31:.2f}"/>')
        for x,b in ((55,y),(465,y+21)):
            parts.append(f'<circle cx="{x}" cy="{b}" r="3.8" fill="{color}"/>')
    parts.append('<path d="M45 30h18m-9-9v18m399 261h18m-9-9v18" stroke="currentColor"/></svg>')
    return ''.join(parts)


def asset_url(name):
    # Pages and static assets have different cache lifetimes.
    digest = hashlib.sha256((DOCS / name).read_bytes()).hexdigest()[:16]
    return f'{name}?v={digest}'


def page(file, title, body):
    script = f'<script defer src="{asset_url("site.js")}"></script>'
    nav = [('index.html#implementations','Implementations'), ('properties.html','Properties'),
           ('baselines.html','Baselines'), ('findings.html','Findings')]
    links = ''.join(f'<a href="{url}" class="{"here" if url == file else ""}">{label}</a>' for url,label in nav)
    html = f'''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title} · Aufheben</title>
<meta name="description" content="An executable specification for Hegel. Explore native implementations, property generators and comparisons with original bindings.">
<link rel="preload" href="fonts/newsreader.woff2" as="font" type="font/woff2" crossorigin>
<link rel="icon" type="image/svg+xml" href="{asset_url("favicon.svg")}">
<link rel="stylesheet" href="{asset_url("style.css")}">{script}</head>
<body><a class="skip" href="#main">Skip to content</a>
<header><a class="brand" href="index.html">{LOGO}Aufheben</a><nav>{links}</nav>
<a class="github" href="{REPO}">GitHub ↗</a></header>
<main id="main">{body}</main>
<footer><a class="brand" href="index.html">{LOGO}Aufheben</a>
<a href="{BLOB}/CONFORMANCE.md">Coverage and limits ↗</a>
<a href="{REPO}/commit/{SHA}">Revision {SHA[:8]} ↗</a></footer>
</body></html>'''
    (SITE/file).write_text(html.replace("↗", '<svg class="external" width="12" height="12" viewBox="0 0 12 12" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="1.4" d="M2 10 10 2M3 2h7v7"/></svg>'))


def toolbar(kind, groups, count):
    options = ''.join(f'<option>{esc(group)}</option>' for group in groups)
    label = {"implementations": "types", "properties": "topics", "findings": "categories"}.get(kind)
    select = f'<select aria-label="Filter {kind}" id="group"><option value="">All {label}</option>{options}</select>' if groups else ''
    return f'''<div class="toolbar"><label><svg width="18" height="18" viewBox="0 0 20 20" aria-hidden="true">
    <g stroke="currentColor" stroke-width="1.6" fill="none"><circle cx="8" cy="8" r="6"/><path d="m12 12 6 6"/></g></svg>
    <input type="search" id="q" aria-label="Search {kind}" placeholder="Search {kind}"></label>{select}
    <output aria-live="polite">{count} of {count}</output></div>
    <p hidden id="empty">No matches. <button id="clear">Clear filters</button></p>'''


def source_role(p):
    if p['origin'] == 'Native adaptation':
        return 'Adapted from'
    return 'API inspired by' if p.get('source_repo') else 'New API'


def native_name(p):
    return esc(p['language']) + (f' <small>{esc(variant(p))}</small>' if p['project'] else '')


def variant(p):
    project = (p['project'] or '').removesuffix('-adapted')
    if project in ('', 'adapted'):
        return p['origin']
    return project + (' · ' + p['origin'] if p['directory'] == 'ruby' else '')


def name(p):
    return esc(p['language']) + (f' <small>{esc(p["project"])}</small>' if p['project'] else '')


def colored(code, lang, attrs):
    if not lang:
        return esc(code)
    try:
        lexer = guide_lexer(lang)
    except ClassNotFound as error:
        raise ValueError(f"Unknown code fence {lang!r}. Add a lexer or use text.") from error
    return highlight(code,lexer,FORMATTER)

def profile_url(p):
    return 'implementation-' + '-'.join(filter(None, (p['directory'], p['project']))) + '.html'


def worker_key(p):
    if p['directory'] == 'swift':
        return p['project']
    if p['project'] == 'adapted' or (p['project'] or '').endswith('-adapted'):
        return p['directory'] + '-' + p['project']
    return p['directory']


def profile_links(data):
    links = {}
    for p in data:
        links.setdefault(worker_key(p), []).append((profile_url(p), p['project']))
    links['python-frontend'] = links['python']
    return links


def worker_link(label, key, links):
    targets = links.get(key, [])
    if len(targets) == 1:
        return f'<a href="{targets[0][0]}">{label}</a>'
    return label + ''.join(f' <a href="{url}"><small>{esc(project)}</small></a>'
                           for url,project in targets)


def render_guide(path, p, siblings, prefix, *, first_property=False):
    md = MarkdownIt('commonmark', {'html': False, 'highlight': colored}).enable('table')
    text = path.read_text()
    text = re.sub(r'(?m)^<a id="[a-z0-9-]+"></a>$', "", text)
    if path.parent.name == 'examples':
        text = re.sub(r'^<!-- example:[a-z0-9-]+:\d+ -->$', '', text, flags=re.M)
    if first_property:
        issues = manuals.inspect(str(path.parent.relative_to(manuals.PORTS)), text)
        require(not issues, f'{path}: {issues}')
        text = re.sub(r'^<!-- manual:\d+ -->$', '', text, flags=re.M)
    if prefix == 'native' and len(siblings) > 1:
        # Show only the selected frontend's notes and shared sections.
        sections = {f"## {s['language']} {s['project']}".lower(): s['project']
                    for s in siblings if s['project']}
        parts = re.split(r'(?m)(?=^## )', text)
        if 'adapted' in sections.values():
            # The preamble and first provenance command describe the scratch API.
            first = next(i for i,part in enumerate(parts) if part.startswith(f"## {p['language']} adapted"))
            text = ''.join(parts[first:]).removeprefix('#') if p['project'] else ''.join(parts[:first])
        else:
            text = ''.join(part for part in parts
                           if sections.get(part.splitlines()[0].lower(), p['project']) == p['project'])
    tokens = md.parse(text)
    headings = []
    slugs = Counter()
    for i,token in enumerate(tokens):
        if token.type in ('heading_open', 'heading_close'):
            token.tag = 'h' + str(min(6, int(token.tag[1])+1))
            if token.type == 'heading_open':
                slug = re.sub(r'[^a-z0-9-]+', '-', tokens[i+1].content.lower()).strip('-')
                anchor = f'{prefix}-{slug}' + (f'-{slugs[slug]}' if slugs[slug] else '')
                slugs[slug] += 1
                token.attrSet('id', anchor)
                # List the question once, without repeating the same seven
                # section labels in the navigation for every lesson.
                if path.parent.name != 'examples' or token.tag in ('h2', 'h3'):
                    headings.append((anchor, tokens[i+1].content))
        for child in token.children or []:
            if child.type != 'link_open':
                continue
            url = child.attrGet('href')
            if url.startswith('https://'):
                continue
            file, sep, fragment = url.partition('#')
            if not file and fragment:
                child.attrSet('href', f'#{prefix}-{fragment}')
                continue
            target = (path.parent/file).resolve()
            require(target.is_relative_to(ROOT) and target.exists(), f'Broken link in {path}: {url}')
            folder = ROOT/'implementations'/p['directory']
            if target == folder/'NATIVE.md':
                href = '#native'
            elif target == folder/'README.md' and not fragment:
                href = (f"implementation-{p['directory']}.html" if p['project']=='adapted' else '') + '#guide'
            elif target == folder/'adapted/README.md':
                href = f"implementation-{p['directory']}-adapted.html#frontend"
            else:
                root = TREE if target.is_dir() else BLOB
                href = f'{root}/{target.relative_to(ROOT)}{sep}{fragment}'
            child.attrSet('href', href)
    require(headings, f'Missing title in {path}')
    def render(part):
        return md.renderer.render(part, md.options, {})

    if not first_property:
        return render(tokens), headings
    # The page title already names the binding.
    return render(tokens[3:]), headings


def receipt():
    prices = [2, 3, 7]
    rows = []
    for n in range(1, 4):
        total = sum(prices[:n])
        for limit in (5, 6):
            verdict = 'Pass' if total < limit else 'Fail'
            rows.append(f'<tr data-read="{n}" data-limit="{limit}"><td>{n}</td>'
                        f'<td>{total}</td><td>{limit}</td><td>{verdict}</td></tr>')
    return f'''<details class="receipt" id="replay-example">
    <summary>New to replay? Try a saved shopping list</summary>
    <div class="receipt-body"><div>
    <h3>Keep the total below the limit</h3>
    <p>A property is a claim we test on many inputs. Here the claim fails when the total
    reaches the limit. The runner saves the choices that led to that failure.</p>
    <p>Replay reads those choices in order. Try reading just two prices, then raise the
    limit by one. The saved prices stay the same.</p>
    <a href="properties.html#list-prefix">How we check replay across implementations →</a>
    </div><div class="slip">
    <div class="kicker">Reference example</div>
    <ol aria-label="Recorded prices">{''.join(f'<li>{x}</li>' for x in prices)}</ol>
    <div class="receipt-controls" hidden>
    <label>Prices to read <select name="read"><option>1</option><option selected>2</option><option>3</option></select></label>
    <label>Limit <select name="limit"><option>5</option><option>6</option></select></label></div>
    <table><thead><tr><th>Read</th><th>Total</th><th>Limit</th><th>Result</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table><div role="status"></div></div></div></details>'''


def profile(p, data, report, items):
    folder = ROOT/'implementations'/p['directory']
    siblings = [s for s in data if s['directory'] == p['directory']]
    suffix = variant(p) if len(siblings) > 1 else ''
    title = esc(p['language'] + (' · ' + suffix if suffix else ''))
    if p.get('source_repo'):
        role = source_role(p)
        ancestry = f'{role} <a href="{esc(p["source_url"])}">{esc(p["source_repo"])} at {p["source_revision"][:8]}</a>.'
    else:
        ancestry = source_role(p) + "."
    source = folder/(p['project'] or '')
    pages = [('start', 'Manual', source/'README.md')]
    if (source/'examples/README.md').is_file():
        pages.append(('frontend' if p['project'] else 'guide', 'More examples', source/'examples/README.md'))
    if p['directory'] in ('ruby', 'swift') and (folder/'examples/README.md').is_file():
        pages.append(('guide', 'Shared examples', folder/'examples/README.md'))
    pages.append(('native', 'Origin and changes', folder/'NATIVE.md'))
    menu, content = [], []
    for key, label, path in pages:
        html, headings = render_guide(path, p, siblings, key, first_property=key == 'start')
        if key == 'native':
            menu.append('<a href="#sample">Property results</a>')
        menu.append(f'<a href="#{key}">{label}</a>')
        if len(headings)>1:
            toc = ''.join(f'<a href="#{a}">{esc(t.replace("`", ""))}</a>' for a,t in headings[1:])
            expanded = ' open' if key == 'start' else ''
            menu.append(f'<details class="chapters"{expanded}><summary>{label} sections ({len(headings)-1})</summary>{toc}</details>')
        if path.parent.name == 'examples':
            url, caption = f'{TREE}/{path.parent.relative_to(ROOT)}', 'Browse examples'
        else:
            url, caption = f'{BLOB}/{path.relative_to(ROOT)}', path.name
        bar = '' if key == 'start' else f'''<div class="docbar"><span class="kicker">{label}</span>
        <a href="{url}">{caption} ↗</a></div>'''
        content.append(f'<section id="{key}">{bar}{html}</section>')
    opening = content.pop(0)
    if p['project'] and not any(key == 'frontend' for key, _, _ in pages):
        opening = '<div id="frontend">' + opening + '</div>'
    if p['project'] != 'adapted' and not any(key == 'guide' for key, _, _ in pages):
        opening = '<div id="guide">' + opening + '</div>'
    baseline = ''
    if 'report' in p:
        r = p['report']
        c = r['counts']
        menu.append('<a href="#baseline">Upstream comparison</a>')
        baseline = f'''<section id="baseline"><div class="kicker">Separate comparison</div>
        <h2>Unmodified upstream binding</h2><p>These results apply only to the upstream binding at version <code>{esc(r["revision"])}</code>.
        With Rust core <code>{esc(r["identity"]["core"])}</code>,
        the upstream binding matched {c["run_matches"]} of {c["runs"]} attempted runs
        and {c["replay_matches"]} of {c["replays"]} replay checks.
        This battery has a separate <a href="baselines.html">scope and method</a>.</p>
        <a href="{BLOB}/baselines/reports/{p["baseline"]}.json">Upstream test report ↗</a></section>'''
    samples = []
    for worker in ([worker_key(p),'python-frontend'] if p['directory']=='python' else [worker_key(p)]):
        results = report['workers'].get(worker, {})
        rev = report.get('revisions',{}).get(worker,report['revision'])
        groups = [[] for _ in OUTCOMES]
        for item in items:
            family = item['id']
            groups[outcome(results.get(family))].append(
                f'<a href="properties.html#result-{worker}--{family}">{family}</a>')
        caption = {'ruby':'Shared Ruby engine','python':'Python engine',
                   'python-frontend':'Python frontend'}.get(worker,'Native worker')
        breakdown = ''.join(f'<details><summary>{OUTCOMES[i]} · {len(groups[i])}</summary>{"".join(groups[i])}</details>'
                            for i in (0,1,3,2) if groups[i])
        revision = f'<a href="{REPO}/commit/{rev}">{rev[:8]} ↗</a>' if results else 'Untested'
        samples.append(f'''<div class="worker"><div>{caption} · {revision}</div>
        <b>{len(groups[2])} / {len(items)}</b> properties matched{breakdown}</div>''')
    related = ''.join(f'<a href="{profile_url(s)}">Also see {native_name(s)} →</a>' for s in siblings if s != p)
    if p['project'] == 'adapted':
        other = next(s for s in siblings if not s['project'])
        related = f'<a href="{profile_url(other)}">From scratch →</a><a href="{profile_url(other)}#baseline">Upstream comparison →</a>'
    elif (p['project'] or '').endswith('-adapted'):
        other = next(s for s in siblings if s['project'] == p['project'].removesuffix('-adapted'))
        related += f'<a href="{profile_url(other)}#baseline">Upstream comparison →</a>'
    source = folder/p['project'] if p['project'] else folder
    page(profile_url(p), title, f'''<section class="sub profile">
    <a class="kicker" href="index.html#implementations">01 / Implementations</a>
    <h1>{title}<span>.</span></h1><div class="identity">
    <span class="tag {"adapt" if p["origin"]=="Native adaptation" else "new"}">{esc(p["origin"])}</span>
    <a href="{TREE}/{source.relative_to(ROOT)}">Source on GitHub ↗</a>
    <a href="{BLOB}/{(folder/p["entry"]).relative_to(ROOT)}">Entry point ↗</a></div>
    <div class="reading"><aside aria-label="Guide contents">
    <div class="chapter-search" hidden><label for="chapter-filter">Find a section</label>
    <input type="search" id="chapter-filter" placeholder="Search text and code">
    <span role="status"></span></div>{''.join(menu)}{related}</aside>
    <div class="prose">{opening}{receipt()}
    <details class="supplement"><summary>More examples</summary>{"".join(content[:-1])}</details>
    <details class="supplement"><summary>Results and source history</summary><section id="sample"><div class="kicker">Property results</div>
    <div class="workers">{''.join(samples)}</div>
    <p class="note">A match covers all {report["count"]} generated inputs for one property.
    Incomplete runs include unsupported inputs and worker errors.
    <a href="properties.html#results">Compare all workers →</a></p></section>
    <p class="note">{ancestry} Its {esc(p["language"])} engine runs without Hegel’s Rust core.</p>
    {content[-1]}{baseline}</details></div></div></section>''')


def score_worker(p):
    return 'python-frontend' if p['directory'] == 'python' else worker_key(p)


def completion(data, report):
    # Count each measured path once, even when two API guides share a worker.
    keys = {score_worker(p) for p in data}
    scores = {k: sum(outcome(row) == 2 for row in report['workers'][k].values())
              for k in keys if report['workers'].get(k)}
    ranks = {score: rank for rank, score in enumerate(sorted(set(scores.values()), reverse=True), 1)}
    return {key: (ranks[score], score) for key, score in scores.items()}


def home(data, items, counts):
    _, report = matrix_data(data, {item['id'] for item in items})
    scores = completion(data, report)
    rows = []
    for p in data:
        origin = p['origin']
        url = profile_url(p)
        tag = 'adapt' if origin=='Native adaptation' else 'new'
        source = f'<span>{source_role(p)}</span>'
        if p.get('source_repo'):
            source += f' <a href="{url}#native">{esc(p["source_repo"])}</a>'
        key = score_worker(p)
        rank, matched = scores.get(key, (None, 0))
        shared = '<small>Shared engine</small>' if key in ('ruby', 'prolog', 'logtalk') else ''
        score = (f'<b>#{rank}</b> {matched} / {len(items)}' if rank else '<span>Untested</span>')
        rows.append(f'''<tr data-language="{esc(p["language"])}" data-group="{origin}" data-matches="{matched if rank else -1}"><th scope="row"><a href="{url}">{esc(p["language"])}</a></th>
        <td><span class="tag {tag}">{origin}</span></td>
        <td class="ancestry">{source}</td>
        <td class="completion"><a href="properties.html#worker-{esc(key)}">{score} ↗</a>{shared}</td></tr>''')
    n = len({p['directory'] for p in data})
    page('index.html','An executable specification',f'''
    <section class="hero"><div><div class="kicker">Property-based testing</div>
    <h1>Aufheben<span>.</span></h1>
    <p>One executable specification for <a href="https://hegel.dev/">Hegel</a>.<br>Independent engines in {n} languages.</p>
    <a class="cta" href="properties.html">Explore {len(items)+sum(counts.values())} property guide entries <b>→</b></a>
    <div class="guide-counts">{len(items)} matrix families · {counts["Supplemental checks"]} supplemental checks · {counts["Follow-ups"]} follow-ups</div></div>
    <figure>{plate()}<figcaption>Fig. 01 &nbsp; / &nbsp; Preserve, abolish, elevate</figcaption></figure></section>
    <div class="principles">
    <article><i>01</i><h3>Preserve</h3><p>Record how Hegel draws values, rejects cases and shrinks failures for a given seed.</p></article>
    <article><i>02</i><h3>Abolish</h3><p>Remove the dependency on Hegel’s Rust core. Each engine runs in its own language.</p></article>
    <article><i>03</i><h3>Elevate</h3><p>Turn observed behavior into shared tests. Generate fresh programs and shrink any differences.</p></article></div>
    <section id="implementations"><div class="kicker">01 / Native engines</div><h2>Implementations</h2>
    <p class="intro">A native adaptation retains code from an upstream binding. A frontend written from scratch can still follow an existing API or reuse its tests.
    Both run without Hegel’s Rust core.</p>
    <p class="intro">Rank covers the {len(items)} matrix families. It counts families that matched all {report["count"]} sampled inputs.
    Ties share a rank, and the next score gets the next rank. Select a score to inspect the results.</p>
    {toolbar('implementations',['Native adaptation','From scratch'],len(rows))}
    <table><thead><tr>
    <th scope="col"><button type="button" data-sort="language">Language <span aria-hidden="true">↕</span></button></th>
    <th scope="col"><button type="button" data-sort="group">Implementation type <span aria-hidden="true">↕</span></button></th>
    <th>Upstream project</th>
    <th scope="col"><button id="rank" type="button" data-sort="matches" title="Sort by matched properties">Rank · Properties <span aria-hidden="true">↕</span></button></th>
    </tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    </section>''')


def callback_counts(counts, mode, title):
    n = counts[mode + '_matches']
    errors = counts[mode + '_errors']
    extra = counts[mode + '_extra_confirmation']
    differences = counts[mode] - n - errors
    text = f'{title} · {n} matched, {differences} differed, {errors} errors'
    if extra:
        text += f' ({extra} differences were one extra final confirmation)'
    return text


def sample_summary(p):
    sample = json.loads((ROOT / 'baselines/samples' / (p['baseline'] + '.json')).read_text())
    totals = sum((Counter(r['counts']) for r in sample['families'].values()), Counter())
    outcomes = []
    for mode, title in [('run', 'Runs'), ('replay', 'Replays')]:
        outcomes.append(callback_counts(totals, mode, title))
    return f"""<article><h3>{name(p)}</h3><p>{'<br>'.join(outcomes)}<br>
    {totals['skipped']} inputs outside the adapter’s scope</p>
    <a href="{BLOB}/baselines/samples/{p['baseline']}.json">Generated input report ↗</a></article>"""


def baselines(data):
    rows = []
    for p in data:
        if not p.get('report'):
            continue
        r = p['report']
        c = r['counts']
        url = profile_url(p) + '#baseline'
        rows.append(f'''<tr data-group=""><th scope="row"><a href="{url}">{name(p)} →</a></th>
        <td class="bridge">{esc(p['upstream_bridge'])}</td><td>{esc(r['identity']['core'])}</td><td>{c['run_matches']} / {c['runs']}</td>
        <td>{c['replay_matches']} / {c['replays']}</td></tr>''')
    page('baselines.html','Original bindings',f'''<section class="sub"><div class="kicker">03 / Comparison</div>
    <h1>Original bindings<span>.</span></h1>
    <p class="intro">These runs use the unmodified bindings with their own Rust cores. Only these upstream packages use the bridges listed here.
    Each fraction shows matches out of attempted cases. Select a language to inspect its report.</p>
    <p class="note">Python compares full traces. The other reports compare draws, verdicts and status.
    Skipped cases are excluded. Versions and API coverage differ, so the fractions cannot rank the native ports.
    <a href="{BLOB}/baselines/README.md">Read the method ↗</a></p>
    <h2>Frozen fixtures</h2>
    {toolbar("bindings",[],len(rows))}
    <table class="results"><thead><tr><th>Binding</th><th class="bridge">Upstream bridge</th><th>Core</th><th>Runs</th><th>Replays</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table></section>
    <section id="generated"><h2>Generated properties</h2>
    <p class="intro">We compare original bindings on the integer, affine, boolean, weighted boolean, dependent
    and list programs in the <a href="properties.html">property sample</a>.
    Other programs and inputs outside each adapter’s range are marked skipped.
    Open a property’s results for callback comparisons and the first discrepancy.
    The native workers also compare exact choice traces.</p>
    {''.join(sample_summary(p) for p in data if p.get('baseline'))}</section>''')


def excerpt(lines, block, label, filename='differential.py'):
    first, last = block.lineno, block.end_lineno
    text = textwrap.dedent(''.join(lines[first-1:last]))
    code = highlight(text, PythonLexer(), FORMATTER)
    return f'''<div class="codehead">{esc(label)} · Python
    <a href="{BLOB}/properties/{filename}#L{first}-L{last}">{filename} · L{first}–{last} ↗</a></div>
    <pre tabindex="0"><code>{code}</code></pre>'''


def upstream_sample(p, report, ids, directory=ROOT / 'baselines/samples'):
    key = p['baseline']
    path = directory / (key + '.json')
    sample = json.loads(path.read_text())
    inputs = report['inputs']
    digest = hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest()
    require(sample['inputs_sha256'] == digest and set(sample['families']) == ids,
            f'Refresh upstream sample for {key}')
    require(key == sample['project'] and
            sample['revision'] == p['report']['revision'] and
            sample['identity'] == p['report']['identity'], f'Wrong upstream version for {key}')
    sizes = Counter(item['family'] for item in inputs)
    for family, row in sample['families'].items():
        c = Counter(row['counts'])
        require(c['run'] + c['skipped'] == sizes[family] and c['replay'] <= c['run']
                and min(c.values()) >= 0, f'Incomplete upstream counts for {key}/{family}')
        for mode in ('run', 'replay'):
            errors = c[mode + '_errors']
            differences = c[mode] - c[mode + '_matches'] - errors
            require(c[mode + '_extra_confirmation'] <= differences, f'Bad confirmation count for {key}/{family}')
            for count, suffix in ((errors, '_error'), (differences, '_difference')):
                evidence = row.get(mode + suffix)
                require(count >= 0 and bool(count) == bool(evidence),
                        f'Incomplete upstream evidence for {key}/{family}')
                if evidence:
                    i = evidence['index']
                    require(0 <= i < len(inputs) and inputs[i]['family'] == family,
                            f'Wrong upstream evidence for {key}/{family}')
    return sample


def upstream_results(family, report):
    parts = []
    for label, sample in report.get('upstream', []):
        row = sample['families'][family]
        c = Counter(row['counts'])
        text = []
        evidence = []
        for mode, title in [('run', 'Runs'), ('replay', 'Replays')]:
            if not c[mode]:
                continue
            text.append(callback_counts(c, mode, title))
            for suffix in ('difference', 'error'):
                if detail := row.get(mode + '_' + suffix):
                    evidence.append(witness(report, detail, f'{title} · first {suffix}'))
        if c['skipped']:
            text.append(f'{c["skipped"]} skipped · {esc(row["skip"])}')
        parts.append(f'<tr><th scope="row">{label}</th><td>{"<br>".join(text)}</td>'
                     f'<td>{"".join(evidence)}</td></tr>')
    if not parts:
        return ''
    return ('<h4>Unmodified upstream bindings</h4><p class="note">Same inputs, separate check of '
            'callback draws, verdicts and status. Replay uses the oracle’s failure blob. '
            'These counts are excluded from native trace totals.</p>'
            '<table class="originals"><thead><tr><th>Binding</th><th>Callbacks</th>'
            '<th>First issue</th></tr></thead><tbody>' + ''.join(parts) + '</tbody></table>')


def worker_labels(data):
    labels = {}
    for p in data:
        key = worker_key(p)
        labels[key] = native_name(p)
        if (p['project'] or '').endswith('-adapted'):
            upstream = p['project'].removesuffix('-adapted')
            labels[key] = esc(p['language']) + f' <small>{esc(upstream)} adaptation</small>'
    for p in data:
        if p['project'] == 'adapted':
            labels[p['directory']] = esc(p['language']) + ' <small>from scratch</small>'
            labels[worker_key(p)] = esc(p['language']) + ' <small>adapted</small>'
    labels['ruby'] = 'Ruby <small>shared engine</small>'
    labels['python'] = 'Python <small>engine</small>'
    labels['python-frontend'] = 'Python <small>frontend</small>'
    return labels


def matrix_data(data, ids):
    report = json.loads((ROOT/'properties/reports/matrix.json').read_text())
    labels = worker_labels(data)
    require(set(report['workers']) <= labels.keys(), 'Unlisted matrix worker')
    revisions = report.get('revisions', {})
    require(revisions.keys() <= report['workers'].keys(), 'Unknown worker revision')
    require(all(re.fullmatch('[0-9a-f]{40}', rev) for rev in [report['revision'], *revisions.values()]),
            'Invalid matrix revision')
    inputs = report['inputs']
    counts_by_family = Counter(case['family'] for case in inputs)
    require(report['count'] > 0 and set(counts_by_family) == ids and
            all(n == report['count'] for n in counts_by_family.values()),
            'Matrix inputs must cover every property at the stated sample size')
    for key, worker in report['workers'].items():
        require(set(worker) <= ids, f'Stale property ID in {key}')
        for family,row in worker.items():
            counts = [row[k] for k in ('matched','differences','errors')]
            require(min(counts)>=0 and sum(counts)==report['count'], f'Bad counts for {key}/{family}')
            for count,field in zip(counts[1:], ('difference','error')):
                require(bool(count)==(field in row), f'Missing evidence for {key}/{family}')
                if count:
                    idx = row[field]['index']
                    require(0 <= idx < len(inputs) and inputs[idx]['family']==family, f'Wrong witness for {key}/{family}')
    report['upstream'] = [(f'<a href="{profile_url(p)}#baseline">{name(p)}</a>', upstream_sample(p, report, ids))
                          for p in data if p.get('baseline')]
    return labels,report


def witness(report, evidence, title):
    case = report['inputs'][evidence['index']]
    request = {k:v for k,v in case.items() if k!='family'}
    details = {k:v for k,v in evidence.items() if k!='index'}
    return f'''<details class="evidence"><summary>{esc(title)}</summary>
    <b>Worker input</b><pre>{esc(json.dumps(request,ensure_ascii=False,indent=2))}</pre>
    <b>First observation</b><pre>{esc(json.dumps(details,ensure_ascii=False,indent=2))}</pre></details>'''


OUTCOMES = ('Differs', 'Incomplete', 'Matched', 'Untested')


def outcome(row):
    if not row:
        return 3
    if row['differences']:
        return 0
    return 1 if row['errors'] else 2


def cumulative(items, labels, report):
    rows = []
    full = 0
    order = (2, 0, 1, 3)
    headers = ''.join(f'<th scope="col">{OUTCOMES[i]}</th>' for i in order)
    for key, label in labels.items():
        worker = report['workers'].get(key, {})
        totals = Counter(outcome(worker.get(item['id'])) for item in items)
        matches = sum(row['matched'] for row in worker.values())
        full += totals[2] == len(items)
        cells = []
        for i in order:
            value = str(totals[i])
            if totals[i]:
                value = f'<button type="button" aria-label="{esc(key)} · {OUTCOMES[i]} · {value}" data-outcome="{i}" aria-expanded="false">{value}</button>'
            cells.append(f'<td class="s{i}" data-label="{OUTCOMES[i]}">{value}</td>')
        rows.append((-totals[2], -matches, key, f'''<tr id="worker-{esc(key)}" data-worker="{esc(key)}">
        <th scope="row">{label}</th>{''.join(cells)}
        <td data-label="Exact inputs">{matches:,} / {len(worker)*report["count"]:,}</td></tr>'''))
    return f'''<details id="results" class="rollup">
    <summary>Results by implementation <small>{full} of {len(labels)} workers matched every ranked family ({len(items)} sampled)</small></summary>
    <p class="note">Select a count to see the matrix families and jump to a worker’s trace.
    A match requires all {report["count"]} inputs. A trace difference takes priority over an error.
    Incomplete means at least one unsupported input or worker error. Untested means no run was recorded.
    Exact inputs include individual matches on partially supported properties.</p>
    <table aria-label="Property totals by worker"><thead><tr><th scope="col">Worker</th>{headers}
    <th scope="col">Exact inputs</th></tr></thead>
    <tbody>{''.join(r[-1] for r in sorted(rows))}</tbody></table></details>'''


def matrix(family, labels, report, sample_kind='generated inputs'):
    rows = []
    totals = [0,0,0,0]
    for key, label in labels.items():
        row = report['workers'].get(key,{}).get(family)
        rank = outcome(row)
        info = ''
        if not row:
            status,fraction = OUTCOMES[rank], '—'
        else:
            fraction = f'{row["matched"]} / {report["count"]}'
            status = OUTCOMES[rank]
            if row['errors']:
                error = row['error']
                status = 'Unsupported' if 'unsupported' in error['message'].lower() else 'Worker error'
                noun = 'error' if row['errors'] == 1 else 'errors'
                info = witness(report,error,f'{row["errors"]} {noun} · inspect')
            if row['differences']:
                status = OUTCOMES[rank]
                diff = row['difference']
                title = diff['category']
                if 'call' in diff:
                    title = f'Call {diff["call"]+1} · {diff["field"].lstrip(".")}'
                count = row['differences']
                noun = 'difference' if count == 1 else 'differences'
                info = witness(report,diff,f'{count} {noun} · {title}')+info
        totals[rank] += 1
        rows.append((rank, key, f'''<tr id="result-{esc(key)}--{family}" data-outcome="{rank}"><th scope="row">{label}</th>
        <td class="status s{rank}">{status}</td><td>{fraction}</td><td>{info}</td></tr>'''))
    table = ''.join(html for _,_,html in sorted(rows))
    summary = ' · '.join(f'{n} {kind}' for n,kind in zip(totals,('differ','incomplete','matched','untested')) if n)
    return f'''<details class="matrix"><summary>Implementation results <small>{summary}</small></summary>
    <p class="note">Same {report["count"]} {sample_kind} per worker.
    Worker names open implementation guides with tested revisions. Several frontends share a native engine. Each score covers the selected worker path.
    Counts show exact trace matches. Open a difference for the input and first discrepancy.
    Callback numbers start at one. The raw call index starts at zero.</p>
    <table><thead><tr><th>Worker</th><th>Outcome</th><th>Matches</th><th>First issue</th></tr></thead>
    <tbody>{table}</tbody></table>{upstream_results(family, report)}</details>'''


def original_booleans(data):
    return original_campaign(data, 'boolean-boundaries-matrix.json', 'boolean')


def original_campaign(data, filename, group):
    directory = ROOT / 'properties/reports'
    report = json.loads((directory / filename).read_text())
    cases, _ = supplemental_data(report, directory)
    inputs = []
    for filename, part in sorted(report['sources'].items(), key=lambda pair: pair[1]['start']):
        start = part['start']
        inputs.extend(dict(case, family=Path(filename).stem)
                      for case in cases[start:start + part['count']])
    return original_inputs(data, inputs, group)


def original_inputs(data, inputs, group):
    ids = {item['family'] for item in inputs}
    folder = ROOT / 'baselines/samples' / group
    rows = []
    for key, p in sorted({p['baseline']: p for p in data if p.get('baseline')}.items()):
        sample = upstream_sample(p, dict(inputs=inputs), ids, folder)
        totals = sum((Counter(row['counts']) for row in sample['families'].values()), Counter())
        different = totals['run'] - totals['run_matches'] - totals['run_errors']
        rows.append(f"""<tr><th scope="row"><a href="{BLOB}/baselines/samples/{group}/{key}.json">{esc(key)}</a></th>
            <td>{esc(sample['identity']['core'])}</td><td>{totals['run_matches']}</td>
            <td>{different}</td><td>{totals['run_errors']}</td><td>{totals['skipped']}</td></tr>""")
    return f"""<h4>Original bindings</h4><p>Each row covers {len(inputs)} callback histories.
        Select a binding for its first differing field per subset. Skips include unsupported
        adapter operations and seeds outside the host range.</p>
        <div style="overflow-x:auto"><table><thead><tr><th>Binding</th><th>Rust core</th>
        <th>Matched</th><th>Differed</th><th>Errors</th><th>Skipped</th></tr></thead>
        <tbody>{''.join(rows)}</tbody></table></div>"""


def choice_kind_law(data):
    labels = worker_labels(data)
    links = profile_links(data)
    evidence = []

    def read(stage):
        name = f'choice-kind-{stage}.json'
        report = json.loads((ROOT / 'properties/reports' / name).read_text())
        evidence.append(f'<a href="{BLOB}/properties/reports/{name}">{stage} · {report["revision"][:7]}</a>')
        return report['workers']

    first = read('before')
    recheck = read('lira')
    require(recheck.keys() == {k for k, r in first.items() if r['matched'] < 20},
            'Missing choice type recheck')
    rows = []
    for key in sorted(first, key=lambda k: (first[k]['matched'], labels[k])):
        label = worker_link(labels[key], key, links)
        score = recheck[key]['matched'] if key in recheck else '—'
        rows.append(f'<tr><th scope="row">{label}</th><td>{first[key]["matched"]}</td><td>{score}</td></tr>')
    compat = read('compat')['rattle-compat']['matched']
    raw = read('compat-raw')['rattle-compat']['matched']
    compressed = read('compat-compressed')['rattle-compat']['matched']
    filename = 'choice_kind.py'
    source = (ROOT / 'properties' / filename).read_text()
    code = ''.join(excerpt(source.splitlines(keepends=True), node, node.name, filename)
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="choice-kind"><summary>Replay · can true stand in for one?</summary>
    <p>A property asks for an integer between zero and one. The recording
    contains the integer 1 and the Boolean true. Which one comes first matters.
    <a href="implementation-lira.html#guide-can-true-stand-in-for-one">Run both orders in Lira</a>.</p>
    <table><thead><tr><th>Recorded order</th><th>Expected result</th></tr></thead>
    <tbody><tr><td>1</td><td>The callback runs and fails on 1.</td></tr>
    <tr><td>1, true</td><td>Same failure. Only 1 survives in the returned recording.</td></tr>
    <tr><td>true, 1</td><td>Reject before the callback. Replay cannot skip ahead.</td></tr>
    <tr><td>true</td><td>Reject before the callback. Replay cannot convert the Boolean.</td></tr></tbody></table>
    <p>Repeat with zero, with and without compression, and with five alternatives
    to an integer. We use a Boolean, a float, a byte sequence, a string and
    a nested recording. Each score counts complete cases out of 20.
    A worker that rejects the integer control earns no credit for rejections.</p>
    <table><thead><tr><th>Native path</th><th>First run</th><th>Recheck</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <h3>Separate Rattle compatibility check</h3>
    <p>The rustc compatibility build matched {compat} of 20 cases.
    Separate reruns matched {raw} of 10 raw and {compressed} of 10 compressed cases.
    The <a href="{BLOB}/implementations/rattle/worker/src/blob.rs">compatibility configuration</a>
    omits the compressed decoder. Native Rattle remains unmeasured here.
    This comparison leaves the rankings unchanged.</p>
    <p>Reports · {' · '.join(evidence)}</p>{code}</details>"""


def legacy_sign_law(data):
    directory = ROOT / 'properties/reports'
    links = profile_links(data)
    labels = worker_labels(data)
    reports = {}
    evidence = []
    for stage in ('before', 'fortran', 'expanded'):
        name = f'legacy-sign-{stage}.json'
        report = json.loads((directory / name).read_text())
        reports[stage] = report['workers']
        evidence.append(f'<a href="{BLOB}/properties/reports/{name}">{stage} · {report["revision"][:7]}</a>')
    first, repeat, current = (reports[k] for k in ('before', 'fortran', 'expanded'))
    require(first.keys() == current.keys() and repeat.keys() == {'fortran'}, 'Legacy replay paths changed')
    rows = []
    for key in sorted(first, key=lambda k: (first[k]['matched'], labels[k])):
        label = worker_link(labels[key], key, links)
        after = repeat[key]['matched'] if key in repeat else '—'
        rows.append(f'<tr><th scope="row">{label}</th><td>{first[key]["matched"]}</td>'
                    f'<td>{after}</td><td>{current[key]["matched"]}</td></tr>')
    extensions = {}
    for name in ('legacy-sign-cobol-old', 'legacy-sign-cobol', 'legacy-tail-before', 'legacy-tail-cobol',
                 'legacy-sign-lira-old', 'legacy-sign-lira', 'legacy-tail-lira-old', 'legacy-tail-lira'):
        report = json.loads((directory / f'{name}.json').read_text())
        extensions[name] = report['workers']
        evidence.append(f'<a href="{BLOB}/properties/reports/{name}.json">{name}</a>')
    initial = extensions['legacy-tail-before'] | extensions['legacy-tail-lira-old']
    require(initial.keys() == current.keys() | {'cobol','lira'}, 'Incomplete legacy suffix comparison')
    latest = initial | extensions['legacy-tail-cobol'] | extensions['legacy-tail-lira']
    sign = current | extensions['legacy-sign-cobol'] | extensions['legacy-sign-lira']
    suffix_rows = []
    for key in sorted(initial, key=lambda k: (initial[k]['matched'], labels[k])):
        label = worker_link(labels[key], key, links)
        suffix_rows.append(f'<tr><th scope="row">{label}</th><td>{sign[key]["matched"]}</td>'
                           f'<td>{initial[key]["matched"]}</td><td>{latest[key]["matched"]}</td></tr>')
    filename = 'legacy_sign.py'
    source = (ROOT / 'properties' / filename).read_text()
    code = ''.join(excerpt(source.splitlines(keepends=True), node, node.name, filename)
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="legacy-sign"><summary>Integer replay · does ff mean −1 or 255?</summary>
    <p>Both answers are possible. An older recording stores a tag just before the
    integer bytes. Change only the tag and the very same bytes describe a different number.
    <a href="implementation-fortran.html#guide-read-the-same-byte-two-ways">Try both in Fortran</a>.</p>
    <table><thead><tr><th>Stored bytes</th><th>Signed</th><th>Unsigned</th></tr></thead>
    <tbody><tr><td><code>ff</code></td><td>−1</td><td>255</td></tr>
    <tr><td><code>00 80</code></td><td>−32,768</td><td>32,768</td></tr></tbody></table>
    <h3>Which value actually reached the property?</h3>
    <p>For each width from 8 through 128 bits, we set the high bit and pair
    the signed and unsigned tags. The first check replays a current recording.
    The older format must produce the same value and return the shortest signed
    encoding. We then make only the opposite value fail. The callback should pass.
    Restrict the legal range to that opposite value or remove a byte and replay
    must reject the recording before the callback.</p>
    <p>The first run and Fortran recheck each used 140 schedules. Some inputs
    became identical at narrow widths. The expanded run keeps all 118 distinct
    inputs and adds 156 more. Each score counts complete cases. These columns
    overlap and leave the rankings unchanged.</p>
    <table><thead><tr><th>Native path</th><th>First / 140</th><th>Recheck / 140</th>
    <th>Distinct / 274</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
    <h3>Can the property ignore a damaged second choice?</h3>
    <p>Append the same bytes again with the opposite sign tag. The property
    reads only the first value. Its result and returned recording stay the same.
    But the decoder must still reject an unknown width or a missing byte in
    the second record. Change the count back to one and the unknown width
    becomes harmless trailing data.</p>
    <p>Each column counts complete cases out of 274. COBOL and Lira originally
    lacked replay and scored zero in both subsets. Both ran again after repairs.
    <a href="implementation-cobol.html#guide-replay-a-negative-balance">Replay a negative balance in COBOL</a>.</p>
    <table><thead><tr><th>Native path</th><th>Sign · latest</th><th>Unused · first run</th>
    <th>Unused · latest</th></tr></thead><tbody>{''.join(suffix_rows)}</tbody></table>
    <p>Reports · {' · '.join(evidence)}</p>{code}</details>"""


def wide_replay_law(data):
    directory = ROOT / 'properties/reports'
    links = profile_links(data)
    labels = worker_labels(data)
    evidence = []

    def read(stage, subset='replay'):
        name = f'wide-{subset}-{stage}.json'
        report = json.loads((directory / name).read_text())
        evidence.append(f'<a href="{BLOB}/properties/reports/{name}">{subset} · {stage} · {report["revision"][:7]}</a>')
        return report['workers']

    first = read('before') | read('many') | read('pascal-before') | read('ada-old')
    repeat = read('five') | read('recheck') | read('pascal')
    recent = read('seven', 'original')
    repeat['ada'] = recent['ada']
    tails = read('many', 'tail') | read('pascal', 'tail') | read('seven', 'suffix')
    initial = read('before', 'streams')
    repaired = read('seven', 'streams')
    for key in ('fortran', 'cobol', 'lira'):
        first.update(read(key + '-old', 'original'))
        repeat.update(read(key, 'original'))
        tails.update(read(key, 'suffix'))
        initial.update(read(key + '-old', 'streams'))
        repaired.update(read(key, 'streams'))
    require(initial.keys() == first.keys() and repaired.keys() ==
            {k for k, v in initial.items() if v['matched'] < 80}, 'Incomplete stream comparison')
    stream_rows = []
    descriptions = dict(extra_byte='Extra byte', second_stream='Second stream',
                        missing_checksum='Short checksum', wrong_checksum='Wrong checksum')
    for key in sorted(initial, key=lambda k: (initial[k]['matched'], labels[k])):
        label = worker_link(labels[key], key, links)
        groups = initial[key]['groups']
        misses = [desc for name, desc in descriptions.items() if groups[name]['differences']]
        if groups['original']['differences']:
            misses = ['No replay support']
        after = repaired[key]['matched'] if key in repaired else '—'
        stream_rows.append(f'<tr><th scope="row">{label}</th><td>{initial[key]["matched"]}</td>'
                           f'<td>{", ".join(misses) or "—"}</td><td>{after}</td></tr>')
    require(tails.keys() == first.keys(), 'Missing nested replay comparison')
    require(repeat.keys() == {k for k, v in first.items() if v['matched'] < 80},
            'Missing wide replay recheck')
    rows = []
    for key in sorted(first, key=lambda k: (first[k]['matched'], labels[k])):
        label = worker_link(labels[key], key, links)
        prior = first[key]
        after = repeat[key]['matched'] if key in repeat else '—'
        failure = prior['groups']['original'].get('first')
        witness = '—'
        if failure:
            side, index = divmod(failure['index'], 40)
            name = ('near', 'far')[side]
            witness = f'<a href="{BLOB}/properties/reports/translate-integer-{name}.json">{name} [{index}]</a>'
        rows.append(f'<tr><th scope="row">{label}</th><td>{prior["matched"]}</td>'
                    f"""<td>{after}</td><td>{witness}</td><td>{tails[key]['matched']}</td></tr>""")
    filename = 'wide_replay.py'
    source = (ROOT / 'properties' / filename).read_text()
    code = ''.join(excerpt(source.splitlines(keepends=True), node, node.name, filename)
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="wide-integer-replay"><summary>Replay · can a recorded integer survive a change to the property?</summary>
    <p>Imagine a counter with three possible readings. It starts at 2¹⁶⁰.
    Yesterday the middle reading triggered an alarm. Today you raise the alarm
    threshold by one. Replay should still produce the middle reading, this time
    without an alarm. If you instead raise the minimum legal reading past it,
    replay should reject the recording before the property runs.
    <a href="implementation-dart.html#guide-replay-one-integer-after-changing-the-property">Try it in Dart</a>.</p>
    <h3>Ten checks for each recording</h3>
    <ul><li>Reproduce the failure with the original recording, raw bytes,
    compressed bytes, extra sign bytes and a range containing only the recorded value.</li>
    <li>Move either edge of the failure window past the reading. Check that the
    callback now passes and still records the same integer.</li>
    <li>Exclude the reading on either side or cut off the last byte.
    Require an error without a callback. These checks stay untested if the original failed to replay.</li></ul>
    <h3>What if the recording contains a second choice?</h3>
    <p>Imagine deleting the second draw from your property. We append a nested
    record containing a Boolean, another integer and two text code points.
    It should decode even though the property only reads the first integer.
    Cut off one byte and the recording becomes invalid. Change just the count
    from two to one and replay succeeds again. The damaged bytes now sit outside
    the declared choices.</p>
    <p>The nested column repeats the original control and checks all three edits
    with and without compression. It is scored separately.
    <a href="implementation-pascal.html#guide-replay-a-reading-after-changing-the-alarm-threshold">Run a replay in Free Pascal</a>.</p>
    <p>We compare the final event and decoded choice bytes. Compression can differ.
    Scores count complete histories out of 80. The recheck covers paths with a
    mismatch on the first ten checks. Mismatch links use zero-based program indices.</p>
    <table><thead><tr><th>Native path</th><th>First run</th><th>Recheck</th><th>First mismatch</th><th>Nested</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Read about <a href="findings.html#F240">Swift’s range check</a> and
    <a href="findings.html#F241">the size of a single choice</a>.
    This supplemental check leaves rankings unchanged.</p>
    <h3 id="replay-streams">Where does a compressed recording end?</h3>
    <p>Start with a complete zlib stream. Append a byte or another stream
    holding zero. In both cases the original value should replay.
    Now remove the last checksum byte or flip its lowest bit. Both changes
    should stop replay before the callback runs.</p>
    <p><a href="implementation-ada.html#guide-read-a-saved-counterexample">Try the checksum edit in Ada</a>
    or <a href="findings.html#F242">compare the first failures</a>.
    Each history must pass the control and all four edits. The scores below
    are out of 80 and separate from the earlier checks.</p>
    <table><thead><tr><th>Native path</th><th>First run</th><th>Missed cases</th><th>Recheck</th></tr></thead>
    <tbody>{''.join(stream_rows)}</tbody></table>
    <p>Reports · {' · '.join(evidence)}</p>{code}</details>"""


def translated_law(data):
    directory = ROOT / 'properties/reports'
    links = profile_links(data)
    labels = {k: worker_link(v, k, links) for k, v in worker_labels(data).items()}

    def comparison(key, files):
        combined = {}
        inputs = None
        evidence = []
        for name in files:
            report = json.loads((directory / f'{name}.json').read_text())
            cases, rows = supplemental_data(report, directory)
            require(inputs is None or inputs == cases, 'Translated inputs differ')
            inputs = cases
            require(combined.keys().isdisjoint(rows) and rows.keys() <= labels.keys(),
                    'Repeated or unknown translated worker')
            combined.update({k: {key: v} for k, v in rows.items()})
            evidence.append(f'<a href="{BLOB}/properties/reports/{name}.json">{name} · {report["revision"][:7]}</a>')
        table = matrix(key, labels, dict(inputs=inputs, count=len(inputs), workers=combined),
                       'integer histories')
        return table + '<p>Reports · ' + ' · '.join(evidence) + '</p>'

    filename = 'translated_integers.py'
    source = (ROOT / 'properties' / filename).read_text()
    code = ''.join(excerpt(source.splitlines(keepends=True), node, node.name, filename)
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="translated-integers"><summary>Large integers · does moving the interval change the draw?</summary>
    <p>Number 257 seats starting at 2²⁰⁰. Repeat with the same seed, starting
    at 2⁵⁰⁰. The first four positions should be 0, 132, 105 and 50 both times.
    <a href="implementation-dart.html#guide-move-a-range-without-changing-its-width">Run the example in Dart</a>.</p>
    <p>Both intervals sit beyond the sampler’s preferred powers of two.
    With the same width and sign, the same random stream should pick the
    same offsets. For three draws, the first two set the bounds of the third.
    We check every offset, endpoint and recorded choice, including the
    decimal encoding of large integers.</p>
    <h3>Before the repairs</h3>
    <p>Each of 40 schedules tests a single draw and a dependent triple
    at two distances from zero. An implementation can pass all 80 single-draw
    histories while rejecting every triple.</p>
    {comparison('translate-original', ['translate-before', 'translate-many-before'])}
    <h3>After the repairs</h3>
    <p>Repeat the original 160 histories and add 384 from a fresh seed.
    These checks cover generation. They do not score shrinking or replay.</p>
    {comparison('translate-recheck', ['translate-check', 'translate-last'])}
    <p>The separate <a href="{BLOB}/properties/reports/translate-compat.json">Rattle compatibility build</a>
    matched all 272 single-integer histories and rejected all 272 dependent
    requests. The build uses rustc and skips Rattle contracts.</p>
    {original_campaign(data, 'translate-before.json', 'translated')}
    <p>Originals use the first 160 histories. The Python wheel also supplies
    the oracle, so its result checks reproducibility. A skipped interval
    is outside the comparison adapter’s range.
    <a href="findings.html#F238">Compare Lean directly with its pinned Rust core</a>.</p>
    {code}</details>"""


def update_dependent(batch, slug, suffix, prefix='health'):
    paths = {'ada','pascal'} if prefix=='health' else {prefix}
    path = ROOT / f'properties/reports/{prefix}-{slug}{suffix}.json'
    updated = json.loads(path.read_text())
    require(all(batch[k] == updated[k] for k in ('seed','examples','sha256','hegeltest','libhegel'))
            and set(updated['workers']) == paths, f'Changed dependent inputs in {path}')
    batch['workers'].update(updated['workers'])


def dependent_numeric_laws(data):
    directory = ROOT / 'properties/reports'
    labels, profiles = worker_labels(data), profile_links(data)
    links = []
    for law in ('history','switch','failure','gate'):
        for suffix in (['','-fresh'] if law=='history' else ['','-fresh','-edge']):
            name = 'dependent-'+law+suffix
            links.append(f'<a href="{BLOB}/properties/reports/lua-{name}.json">{name}</a>')
    sections = []
    for slug,steps,n,m,title,description in [
        ('dependent-modulus','odd parity even divisor joint repair outside retune',8,1,
         'Does changing only the divisor reject a saved dependent choice?',
         'Replay x, x + 1 and x + d with x an odd multiple of an odd divisor d. '
         'Odd accepts x and fails. Retune raises d by two and must reject x. '
         'Parity and Outside can reject before division. Joint accepts x + d, '
         'then Repair moves the failure down one. Seed zero makes x + d zero. '
         'All 136 requests are distinct. See the <a href="#dependent-gate">shared filter law</a>.'),
        ('dependent-sign','interior repair collapse below above singleton',8,1,
         'Can a dependent interval cross the sampler’s signed limit?',
         'Place the child at the signed minimum or maximum for 128, 192, 1088 and 2048 bits. '
         'The parent interval extends beyond that limit. Move the predicate up one, collapse '
         'the interval, then check stale values on both sides and at a singleton. '
         'Seed zero crosses the 1088-bit maximum by one without a suffix. '
         'The 102 scored requests and 51 compatibility calls contain 136 distinct inputs.'),
        ('dependent-decimal','interior repair collapse below above singleton',8,1,
         'Does a stale choice fit the outer bounds but miss the inner interval?',
         'Replay an interior value, move the failure up one and collapse both parents. '
         'Below and Above move the third choice one unit outside a derived bound. '
         'Singleton keeps both parents equal and moves only the third choice. '
         'Each stale check requires an exact replay of a valid control first. '
         'The 102 scores use 51 control calls, of which 34 add distinct inputs.'),
        ('dependent-width','canonical legacy extended reverse high repair low',6,1,
         'Can an unsigned endpoint survive a signed replay?',
         'Read a negative signed integer and a positive unsigned integer with its high bit set. '
         'Compare current, fixed-width and sign-extended tapes. Reverse the endpoints, then '
         'replay both extremes and move the failure above the high endpoint. '
         'Each result must preserve the consumed prefix in canonical bytes. '
         'The 91 requests include 83 distinct inputs.'),
        ('dependent-round','single scheduled filtered replay repair',4,2,
         'Does rounding change an already integral draw?',
         'Draw odd values between 2⁵² and 2⁵³ in magnitude on both sides of zero. '
         'Increase the budget to insert a simplest example before the first random draw. '
         'The parity filter must reject that random draw. Replay it and raise the failure point. '
         'All 50 requests are distinct.')]:
        steps = steps.split()
        matched,rows,code = history_results(data,slug,n,steps)
        headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
        edge = json.loads((directory/f'{slug}-edge.json').read_text())
        if slug == 'dependent-decimal':
            update_dependent(edge,slug,'-edge','c')
        if slug in ('dependent-width','dependent-round'):
            update_dependent(edge,slug,'-edge','cobol')
        small = []
        for key,groups in sorted(edge['workers'].items(),key=lambda item: labels[item[0]]):
            require(set(groups)==set(steps) and all(sum(g['counts'].values())==m for g in groups.values()),
                    f'Incomplete {slug} edge for {key}')
            cells = ''.join(f'<td>{groups[s]["counts"].get("exact",0)}</td>' for s in steps)
            small.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
        sections.append(f"""<details class="prose" id="{slug}"><summary>{title}</summary>
        <p>{description}</p>
        <p>{matched} of {len(rows)} paths matched every generated step. Each cell scores
        {2*n} histories across two seeds. A failed control counts as a miss.</p>
        <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
        <p>{history_links(slug,'Workers')} ·
        <a href="{BLOB}/properties/reports/{slug}-before-fresh.json">Earlier second seed</a></p>
        <h3>Seed zero</h3><p>Each column is scored out of {m} per path.</p>
        <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(small)}</tbody></table>
        <p><a href="{BLOB}/properties/reports/{slug}-before-edge.json">Earlier workers</a> ·
        <a href="{BLOB}/properties/reports/{slug}-edge.json">Same inputs</a> ·
        <a href="{BLOB}/properties/reports/{slug}-public-edge.json">Python callbacks</a></p>
        <h3>Original and native Python</h3><p>Each cell compares {n} callback histories.</p>
        <table><thead><tr><th>Seed</th>{headers}</tr></thead>
        <tbody>{public_product_rows(slug,steps,n)}</tbody></table>
        <details><summary>Read the executable law</summary>{code}</details></details>""")
    cobol_links = []
    for law in ('history','switch','failure','gate','width','round'):
        for suffix in (['','-fresh'] if law=='history' else ['','-fresh','-edge']):
            name = 'dependent-'+law+suffix
            cobol_links.append(f'<a href="{BLOB}/properties/reports/cobol-{name}.json">{name}</a>')
    return ''.join(sections)+f"""<details class="prose" id="cobol-dependent">
    <summary>Which dependent recordings can COBOL replay?</summary>
    <p>The tables include these rechecks. COBOL now replays the three choices
    as decimal integers. Dependent generation and shrinking still return errors.</p>
    <p>{' · '.join(cobol_links)}</p>
    <p><a href="{BLOB}/properties/reports/dependent-decimal-control.json">Disabled lower and upper checks</a> ·
    <a href="{BLOB}/properties/reports/dependent-decimal-replay.json">Nine original and edited recordings</a></p>
    </details><details class="prose" id="c-dependent">
    <summary>Which signed intervals can C replay?</summary>
    <p>The C worker now replays both 330-digit histories. See the
    <a href="{BLOB}/properties/reports/c-dependent-decimal.json">first seed</a>,
    <a href="{BLOB}/properties/reports/c-dependent-decimal-fresh.json">fresh seed</a> and
    <a href="{BLOB}/properties/reports/c-dependent-decimal-edge.json">boundary</a>.
    The signed limit checks include
    <a href="{BLOB}/properties/reports/dependent-sign-control.json">two C mutations</a> and
    <a href="{BLOB}/properties/reports/dependent-sign-replay.json">nine changed predicates</a>.</p>
    </details><details class="prose" id="modulus-controls">
    <summary>Which changes break wide divisibility?</summary>
    <p>Ignoring oversized divisors in <a href="{BLOB}/properties/reports/dependent-modulus-control-c.json">C</a>
    changes six rejections to failures. Refusing zero in
    <a href="{BLOB}/properties/reports/dependent-modulus-control-lua.json">Lua</a> breaks Joint and Repair.
    Leaving one divisor in the remainder in
    <a href="{BLOB}/properties/reports/dependent-modulus-control-cobol.json">COBOL</a> breaks Odd, Joint and Repair.
    All three matched <a href="{BLOB}/properties/reports/dependent-modulus-replay.json">nine archived failures and predicate changes</a>.</p>
    <p>COBOL after the generation change ·
    <a href="{BLOB}/properties/reports/cobol-dependent-modulus.json">first</a> ·
    <a href="{BLOB}/properties/reports/cobol-dependent-modulus-fresh.json">fresh</a> ·
    <a href="{BLOB}/properties/reports/cobol-dependent-modulus-edge.json">zero</a></p>
    </details><details class="prose" id="lua-dependent">
    <summary>Which Lua results changed?</summary>
    <p>The previous tables include these rechecks. {' · '.join(links)}</p>
    <p><a href="{BLOB}/properties/reports/dependent-width-control.json">Reader and writer mutations</a> ·
    <a href="{BLOB}/properties/reports/dependent-width-replay.json">Nine saved failures and edits</a></p>
    <p>Generation still requires signed Lua words. Fixing rounding recovered the
    original program and its reduction from the
    <a href="{BLOB}/properties/reports/dependent-width-same.json">earlier run</a>.
    The 1,129 rows cover 1,121 distinct inputs. 388 requests still returned errors.</p>
    {supplemental_table('dependent-round-same','dependent-round-same.json',data)}</details>"""


def dependent_gate_law(data):
    steps = 'odd parity even divisor joint repair outside'.split()
    matched,rows,code = history_results(data,'dependent-gate',6,steps)
    headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
    labels,profiles = worker_labels(data),profile_links(data)
    directory = ROOT / 'properties/reports'
    edge = json.loads((directory/'dependent-gate-edge.json').read_text())
    update_dependent(edge,'dependent-gate','-edge','lua')
    update_dependent(edge,'dependent-gate','-edge','cobol')
    small = []
    for key,groups in sorted(edge['workers'].items(),key=lambda item: labels[item[0]]):
        require(set(groups)==set(steps) and all(sum(g['counts'].values())==1 for g in groups.values()),
                f'Incomplete dependent filter replay for {key}')
        cells = ''.join(f'<td>{groups[s]["counts"].get("exact",0)}</td>' for s in steps)
        small.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
    return f"""<details class="prose" id="dependent-gate">
    <summary>Did a changed assertion pass or did the filter reject the draw?</summary>
    <p>Replay three integers. Odd and Even fail with one filter.
    Parity and Divisor add the other filter and reject the same recording.
    Joint fails with both filters. Repair moves the failure point down one.
    Outside moves the assertion away from an odd value that must still be rejected.</p>
    <p>{matched} of {len(rows)} paths matched every generated step.
    Each cell scores 12 histories, including one repeated history.
    The two batches cover 77 distinct requests. Errors count as misses.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('dependent-gate','Workers')} ·
    <a href="{BLOB}/properties/reports/dependent-gate-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/dependent-gate-control.json">Disabled filters</a></p>
    <h3>Reversed endpoints and zero</h3>
    <p>Draw 0 and −3. Test −3, −2 and 0 against divisibility by three and
    parity. Each cell scores one request without a suffix.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(small)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/dependent-gate-before-edge.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/dependent-gate-edge.json">Same inputs</a> ·
    <a href="{BLOB}/properties/reports/dependent-gate-replay.json">Nine earlier failures on five workers</a></p>
    <h3>Original and native Python</h3>
    <p>Each cell compares six callback histories, including whether the assertion ran.
    The <a href="{BLOB}/properties/reports/dependent-gate-public-edge.json">zero boundary</a>
    adds one per step.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('dependent-gate',steps,6)}</tbody></table>
    <details><summary>Read the executable law</summary>{code}</details></details>"""


def dependent_failure_law(data):
    steps = 'filtered search replay repair suffix below'.split()
    matched, rows, code = history_results(data,'dependent-failure',4,steps)
    headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
    labels, profiles = worker_labels(data), profile_links(data)
    directory = ROOT / 'properties/reports'
    edge = json.loads((directory/'dependent-failure-edge.json').read_text())
    update_dependent(edge,'dependent-failure','-edge','lua')
    update_dependent(edge,'dependent-failure','-edge','cobol')
    small = []
    for key,groups in sorted(edge['workers'].items(),key=lambda item: labels[item[0]]):
        require(set(groups)==set(steps) and all(sum(g['counts'].values())==1 for g in groups.values()),
                f'Incomplete dependent failure for {key}')
        cells = ''.join(f'<td>{groups[s]["counts"].get("exact",0)}</td>' for s in steps)
        small.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
    links = []
    for slug in ('dependent-history','dependent-switch','dependent-health'):
        for suffix in (['','-fresh'] if slug=='dependent-history' else ['','-fresh','-edge']):
            name = slug + suffix
            links.append(f'<a href="{BLOB}/properties/reports/fortran-{name}.json">{name}</a>')
    return f"""<details class="prose" id="dependent-failure">
    <summary>Can the worker shrink a failure between two changing endpoints?</summary>
    <p>Filter the third value, then make one accepted value fail. Search checks
    the entire callback history including five confirmations, shortened probes
    and the final choice tape. Replay uses the minimum. Repair and Below move
    the failing point up and down one unit. Suffix adds two unused choices.</p>
    <p>{matched} of {len(rows)} paths matched all steps. Each column scores
    eight generated cases. Unsupported requests count as misses.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('dependent-failure','Workers')} ·
    <a href="{BLOB}/properties/reports/dependent-failure-history.json">Nine saved failures</a> ·
    <a href="{BLOB}/properties/reports/dependent-failure-control.json">Endpoint and suffix mutations</a></p>
    <h3>Two adjacent values</h3>
    <p>Seed 7 rejects [0, −1, −1] and fails on [−1, 0, 0].
    The pinned runner makes 806 shrink attempts to reach [0, 0, 0].
    Each cell scores one request.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(small)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/dependent-failure-before-edge.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/dependent-failure-edge.json">Same inputs</a></p>
    <h3>Original and native Python</h3>
    <p>Each seed covers four generated cases. On the separate
    <a href="{BLOB}/properties/reports/dependent-failure-public-edge.json">adjacent case</a>
    the original made 814 calls and native Python made seven.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('dependent-failure',steps,4)}</tbody></table>
    <h3>Fortran rechecks</h3>
    <p>The preceding scores include these runs. {' · '.join(links)}</p>
    <p><a href="{BLOB}/properties/reports/dependent-failure-replay.json">Strict replay</a>
    checked nine recordings and nine edits. The separate generation
    comparison covers 1,046 distinct inputs in 1,053 rows.</p>
    {supplemental_table('dependent-failure-same','dependent-failure-same.json',data)}
    <details><summary>Read the executable law</summary>{code}</details></details>"""


def dependent_health_law(data):
    steps = ['suppressed','checked','nine','ten']
    matched, rows, code = history_results(data,'dependent-health',6,steps)
    headers = ''.join(f'<th>{name.title()}</th>' for name in steps)
    directory = ROOT / 'properties/reports'
    labels, profiles = worker_labels(data), profile_links(data)
    edge = json.loads((directory/'dependent-health-edge.json').read_text())
    update_dependent(edge,'dependent-health','-edge','fortran')
    boundary = []
    for key,groups in sorted(edge['workers'].items(),key=lambda item: labels[item[0]]):
        require(set(groups) == set(steps[:2]) and all(sum(g['counts'].values()) == 2
                for g in groups.values()), f'Incomplete dependent exhaustion for {key}')
        cells = ''.join(f'<td>{groups[s]["counts"].get("exact",0)}</td>' for s in steps[:2])
        boundary.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
    links = []
    for slug in ('dependent-history','dependent-switch'):
        for suffix in (['','-fresh','-edge'] if slug=='dependent-switch' else ['','-fresh']):
            name = slug + suffix
            links.append(f'<a href="{BLOB}/properties/reports/health-{name}.json">{name}</a>')
    return f"""<details class="prose" id="dependent-health">
    <summary>Do rejected dependent draws count toward the copy threshold?</summary>
    <p>Filter the third draw by divisibility. Suppressed runs through the
    requested valid budget. Checked enables the early health check. Half
    of the histories reach 50 rejections before the tenth pass. The rest
    reach ten passes first and continue copying after more rejections.
    Nine and Ten stop at those valid counts with the check suppressed.</p>
    <p>{matched} of {len(rows)} native paths matched every generated step.
    Each cell scores 12 histories across two seeds. Errors count as misses.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('dependent-health','Native results')} ·
    <a href="{BLOB}/properties/reports/dependent-health-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/dependent-health-control.json">Late check and rejected donor mutations</a></p>
    <h3>Exhaustion with zero or one pass</h3>
    <p>With the check enabled both stop on rejection 50. With suppression,
    459 rejections and no pass give an unsatisfiable result. One pass
    and 559 rejections give a partial pass. Each cell scores two runs.</p>
    <table><thead><tr><th>Path</th><th>Suppressed</th><th>Checked</th></tr></thead>
    <tbody>{''.join(boundary)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/dependent-health-before-edge.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/dependent-health-edge.json">Current workers</a> ·
    <a href="{BLOB}/properties/reports/dependent-health-control-edge.json">Off-by-one mutations</a></p>
    <h3>Original and native Python</h3>
    <p>Each column compares six callback histories per seed.
    <a href="{BLOB}/properties/reports/dependent-health-public-edge.json">Exhaustion callbacks</a>
    use the same two boundary programs.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('dependent-health',steps,6)}</tbody></table>
    <h3>Ada and Pascal rechecks</h3>
    <p>Updated scores on earlier inputs appear in the two preceding tables.
    {' · '.join(links)}</p>
    <p>The separate generation comparison covers 854 distinct inputs in 861 rows.</p>
    {supplemental_table('dependent-health-same','dependent-health-same.json',data)}
    <details><summary>Read the executable law</summary>{code}</details></details>"""


def dependent_switch_law(data):
    steps = 'before_copy copy filtered original reverse repair collapsed'.split()
    matched, rows, code = history_results(data, 'dependent-switch', 8, steps)
    headers = ''.join(f'<th>{esc(s.replace("_"," "))}</th>' for s in steps)
    labels, profiles = worker_labels(data), profile_links(data)
    directory = ROOT / 'properties/reports'
    reduced = ['filtered','original','repair']
    edge = json.loads((directory/'dependent-switch-edge.json').read_text())
    update_dependent(edge,'dependent-switch','-edge','lua')
    update_dependent(edge,'dependent-switch','-edge','cobol')
    update_dependent(edge,'dependent-switch','-edge')
    update_dependent(edge,'dependent-switch','-edge','fortran')
    small = []
    for key, groups in sorted(edge['workers'].items(), key=lambda item: labels[item[0]]):
        require(set(groups) == set(reduced) and all(sum(g['counts'].values()) == 3
                for g in groups.values()), f'Incomplete adjacent intervals for {key}')
        cells = ''.join(f'<td>{groups[s]["counts"].get("exact",0)}</td>' for s in reduced)
        small.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
    return f"""<details class="prose" id="dependent-switch">
    <summary>Can the third draw switch back to a smaller integer range?</summary>
    <p>The two parents straddle a signed 64-bit or 128-bit limit. The
    interval between their values sometimes fits inside the limit and
    sometimes extends beyond it. Every history exercises both outcomes
    before a copy collapses the interval at callback eleven.</p>
    <p>{matched} of {len(rows)} native paths matched every step.
    Each cell scores 16 requests. Errors count as misses. These histories
    use the <a href="#dependent-history">same seven checks</a> on new inputs.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('dependent-switch','Native results')} ·
    <a href="{BLOB}/properties/reports/dependent-switch-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/dependent-switch-control.json">Filter and interval mutations</a></p>
    <h3>Two adjacent integers</h3>
    <p>Seed 7 rejects [0, −1, −1] and accepts [−1, 0, 0] when the last
    value must be even. Each cell scores three intervals ending at zero,
    2⁶³ or 2¹²⁷. Original and Repair use the same recording.</p>
    <table><thead><tr><th>Path</th><th>Filtered</th><th>Original</th><th>Repair</th></tr></thead>
    <tbody>{''.join(small)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/dependent-switch-before-edge.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/dependent-switch-edge.json">Current workers</a> ·
    <a href="{BLOB}/properties/reports/dependent-switch-public-edge.json">Python comparison</a></p>
    <h3>Original and native Python callbacks</h3>
    <p>Each cell scores eight histories. Stale keeps the old last choice
    when the first two choices collapse to the same value. All four
    replay attempts must stop before returning that last choice.</p>
    <table><thead><tr><th>Seed</th>{headers}<th>stale</th></tr></thead>
    <tbody>{public_product_rows('dependent-switch',steps+['stale'],8)}</tbody></table>
    <h3>Same inputs across the three updated workers</h3>
    <p>192 new and 477 archived rows cover 663 distinct programs with their seeds and budgets.</p>
    {supplemental_table('dependent-switch-same','dependent-switch-same.json',data)}
    <details><summary>Read the executable law</summary>{code}</details></details>"""


def dependent_history_law(data):
    steps = 'before_copy copy filtered original reverse repair collapsed'.split()
    matched, rows, code = history_results(data, 'dependent-history', 10, steps)
    headers = ''.join(f'<th>{esc(name.replace("_", " "))}</th>' for name in steps)
    directory = ROOT / 'properties/reports'
    public = [json.loads((directory / f'dependent-public{suffix}.json').read_text())
              for suffix in ('', '-fresh')]
    require(all(set(r['subsets']) == set(steps) | {'stale'} for r in public),
            'Incomplete dependent callback comparison')
    callbacks = []
    for step in steps + ['stale']:
        cells = ''.join(f'<td>{r["subsets"][step]["exact"]}/{r["subsets"][step]["total"]}</td>'
                        for r in public)
        callbacks.append(f'<tr><th>{esc(step.replace("_", " "))}</th>{cells}</tr>')
    return f'''<details class="prose" id="dependent-history">
    <summary>Which number should a dependent filter test? · {matched} of {len(rows)} native paths matched every step</summary>
    <p>Draw 3 and 1, then choose 2 between them. A test that requires an even result
    must accept this callback. Filtering the first endpoint instead rejects it.
    Run through ten accepted cases, observe an interval collapse on the next
    callback of the unfiltered run and replay both intervals.</p>
    <h3>Native traces and recordings</h3>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>Each cell counts exact matches in 20 trials. Two batches share one history,
    leaving 133 distinct requests. These checks supplement the ranked families.</p>
    <p><a href="{BLOB}/properties/reports/dependent-history-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/dependent-history.json">Same inputs</a> ·
    <a href="{BLOB}/properties/reports/dependent-history-fresh.json">Fresh seed</a> ·
    <a href="{BLOB}/properties/reports/dependent-history-control.json">Disabled copy control</a></p>
    <h3>Original Python and native Python</h3>
    <p>The same public callback runs in isolated interpreters. A repaired predicate
    reads three values on each of four unsuccessful replay attempts. Keeping an
    incompatible third choice after collapse stops each attempt after two values.
    The comparison covers callback arguments and outcomes on 152 distinct requests.
    It does not add new worker scores.</p>
    <table><thead><tr><th>Subset</th>
    <th><a href="{BLOB}/properties/reports/dependent-public.json">First</a></th>
    <th><a href="{BLOB}/properties/reports/dependent-public-fresh.json">Fresh</a></th>
    </tr></thead><tbody>{''.join(callbacks)}</tbody></table>
    <h3>Boundary and schedule rechecks</h3>
    <p>477 executions include reduced witnesses and repeated inputs. There are
    471 distinct requests. The table preserves the earlier C and Lua errors.
    Later runs of <a href="{BLOB}/properties/reports/c-dependent-wide.json">C</a>
    and <a href="{BLOB}/properties/reports/racket-dependent-wide.json">Racket</a>
    matched all 477. Lua still has errors outside signed 64-bit bounds.</p>
    <p>{history_links('racket-dependent-history', 'Racket')}<br>
    {history_links('kotlin-dependent-history', 'Earlier Kotlin')}<br>
    Both C++ paths and Kotlin ·
    <a href="{BLOB}/properties/reports/retained-dependent-history.json">First seed</a> ·
    <a href="{BLOB}/properties/reports/retained-dependent-history-fresh.json">Second seed</a></p>
    {supplemental_table('dependent-recheck', 'dependent-history-recheck.json', data, {
        'dependent-meetings.json': 'Generated intervals',
        'dependent-schedule.json': 'Seven budgets',
        'whole-word-intervals.json': 'Whole-word intervals',
        'c-dependent-1479251.json': 'Fresh cases and reductions'})}
    <details><summary>Read the executable law</summary>{code}</details></details>'''


def dependent_law(data):
    filename = 'dependent_schedule.py'
    source = (ROOT / 'properties' / filename).read_text()
    code = ''.join(excerpt(source.splitlines(keepends=True), node, node.name, filename)
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    descriptions = {'dependent-schedule.json': 'Seven budgets for each of six dependent intervals',
                    'whole-word-intervals.json': 'Wide integers and signed boundaries'}
    return f"""<details class="prose" id="dependent-schedules"><summary>Dependent draws · when two bounds become one</summary>
    <p>Draw two endpoints, then draw a third number between them.
    What happens when a later case copies one endpoint over the other?
    <a href="implementation-dart.html#guide-pick-a-meeting-time-between-two-hours">Try choosing a meeting time in Dart</a>.</p>
    <table><thead><tr><th>Case</th><th>Endpoints</th><th>Third draw</th><th>Allowed interval</th></tr></thead>
    <tbody><tr><td>10</td><td>16 and −4</td><td>−3</td><td>−4 through 16</td></tr>
    <tr><td>11</td><td>16 and 16</td><td>16</td><td>16 only</td></tr></tbody></table>
    <p>The third draw must record the new bounds even if the previous interval
    would also allow 16. Repeat with budgets 2, 9, 10, 11, 12 and 31. All shared
    cases must match exactly. A budget of 1 skips the simplest input and
    should match the second case of a longer run.</p>
    <h3>Ada, Dart, Fortran and Pascal</h3>
    {supplemental_table('dependent-four', 'dependent-schedule-four.json', data,
                        descriptions | {'dependent-meetings.json': 'Original generated intervals'})}
    <h3>Other native paths tested</h3>
    {supplemental_table('dependent-many', 'dependent-schedule-many.json', data, descriptions)}
    <p>The wide integers provide a separate check on the sampler.
    <a href="findings.html#F237">See how rounding changed one draw by 4,096</a>.</p>
    {code}</details>"""


def float_interval_law(data):
    directory = ROOT / 'properties/reports'
    labels = worker_labels(data)
    links = profile_links(data)
    names = {k: worker_link(v, k, links) for k,v in labels.items()}
    batches = []
    reports = []
    for file in ('float-open-recheck', 'float-open-six', 'rattle-branch-float'):
        report = json.loads((directory / f'{file}.json').read_text())
        inputs, workers = supplemental_data(report, directory)
        batches.append((inputs, report['workers']))
        reports.append(f'<a href="{BLOB}/properties/reports/{file}.json">{file} · {report["revision"][:7]}</a>')
    require(batches[0][0] == batches[1][0] and batches[2][0][:256] == batches[0][0][:256],
            'Different float schedules')
    require(len(set().union(*(rows for _,rows in batches))) == sum(len(rows) for _,rows in batches),
            'Repeated float measurements')

    def comparison(prefix, start, size):
        family = f'float-{prefix}'
        rows = {}
        for _, results in batches:
            for key, groups in results.items():
                if key == 'rattle' and prefix == 'edge':
                    continue
                checked = [groups[f'{family}-{k}.json'] for k in ('closed','lower','upper','both')]
                require(key in names and all(x['matched'] == size//4 for x in checked),
                        'Float interval results need individual discrepancy evidence')
                rows[key] = {family: dict(matched=sum(x['matched'] for x in checked), differences=0, errors=0)}
        return matrix(family, names, dict(inputs=batches[0][0][start:start+size],
                                         count=size, workers=rows), 'float histories')

    code = ''
    for filename in ('float_open.py','float_nan.py','float_open_replay.py'):
        source = (ROOT / 'properties' / filename).read_text()
        lines = source.splitlines(keepends=True)
        code += ''.join(excerpt(lines, node, node.name, filename)
                        for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="float-intervals"><summary>Floating-point bounds · which numbers still fit?</summary>
    <p>Start at 1 and move two steps to the right in binary32. Exclude both ends.
    Exactly one number remains. Make either endpoint inclusive by moving it
    one step inward. The draws and the recorded bounds should stay identical.</p>
    <p><a href="implementation-dart.html#guide-leave-exactly-one-float-between-the-bounds">Try it in Dart</a>
    or <a href="implementation-racket.html#guide-floating-point-generation">step past negative zero in Racket</a>.</p>
    <h3>Four ways to describe one interval</h3>
    <p>Each of 64 schedules compares closed, lower-open, upper-open and fully open
    intervals. The sampler runs at both widths around zero, tiny values, the
    smallest normal number and one. <a href="findings.html#F235">See the original mismatches</a>.</p>
    {comparison('open', 0, 256)}
    <h3>When a single step changes the domain</h3>
    <p>Another 48 schedules put an endpoint directly on the boundary between
    subnormal and normal values, or step past both signs of zero. A matching
    callback can hide a different minimum magnitude in the recorded choice.</p>
    {comparison('edge', 256, 192)}
    <p>Reports · {" · ".join(reports)}</p>
    <h3>What survives a width conversion?</h3>
    <p>Check both widths on every seed below 2048 that draws a NaN in one case.
    The 64-bit payload must survive. <a href="findings.html#F236">Inspect the single-draw regression and results</a>.</p>
    <h3>Replay the same choice</h3>
    <p><a href="implementation-dart.html#guide-why-did-a-float-round-down">Try a halfway value in Dart</a>.
    The property sees 1.0, but rounding the choice on the tape would lose information.</p>
    <p>Blood, Clever, Dart, Logtalk and Prolog each reproduced
    <a href="{BLOB}/properties/reports/float-open-replay.json">526 single choices</a>
    in raw and compressed form. Each also passed
    <a href="{BLOB}/properties/reports/float-bounds-five.json">36 boundary checks</a> and
    <a href="{BLOB}/properties/reports/float-rounding-five.json">66 rounding checks</a>.
    Changing the bounds to exclude the choice must prevent reproduction.
    These probes do not exercise shrinking or add to the ranked totals.</p>
    <p>Pharo matched <a href="{BLOB}/properties/reports/pharo-float-bounds.json">36 boundary probes</a>,
    <a href="{BLOB}/properties/reports/pharo-float-rounding.json">66 rounding probes</a>
    and <a href="{BLOB}/properties/reports/pharo-float-open.json">72 endpoint probes</a>.
    <a href="implementation-smalltalk.html#guide-why-does-a-replay-of-one-fail-a-limit-of-one">Replay a value that rounds to one</a>.</p>
    <h3>Two choices, one rounded value</h3>
    <p>At width 32, change the lower bound from “at least 1” to “greater
    than 1”. Both recordings below originally displayed the same number.
    Only one still fits after the change.</p>
    <table><thead><tr><th>Recorded value</th><th>Original callback</th><th>Replay after change</th></tr></thead>
    <tbody><tr><td>1.0000001192092893</td><td>1.0000001192092896</td><td>Reject</td></tr>
    <tr><td>1.0000001192092896</td><td>1.0000001192092896</td><td>Accept</td></tr></tbody></table>
    <p>The first recording falls one binary64 step below the smallest
    allowed binary32 number. Checking only the displayed value would let it through.
    All <a href="{BLOB}/properties/reports/float-open-change.json">36 native paths</a>
    passed 72 probes. A separate
    <a href="{BLOB}/properties/reports/float-open-change-compat.json">Rattle compatibility build</a>
    passed the same probes under rustc. That build does not verify Rattle contracts.</p>
    {code}</details>"""


def address_law(data):
    directory = ROOT / 'properties/reports'
    def read(name):
        return supplemental_data(json.loads((directory / f'{name}.json').read_text()), directory)

    cases, initial = read('address-controls')
    fresh, subsequent = read('address-new-controls')
    combined, reruns = read('address-controls-recheck')
    require(cases + fresh == combined and initial.keys() - reruns.keys() == subsequent.keys(),
            'Address comparison inputs or worker paths changed')
    labels = worker_labels(data)
    profiles = profile_links(data)
    names = {key: worker_link(label, key, profiles) for key, label in labels.items()}
    require(subsequent.keys().isdisjoint(reruns) and (subsequent.keys() | reruns.keys()) <= names.keys(),
            'Unexpected address worker')
    rattle_cases, rattle = read('rattle-address-law')
    require(rattle_cases == cases and set(rattle) == {'rattle'}, 'Wrong Rattle address schedules')
    first = initial | rattle
    second = subsequent.copy()
    for key, row in reruns.items():
        require(row['matched'] == len(combined), 'Address recheck needs individual failure evidence')
        first[key] = dict(matched=len(cases), differences=0, errors=0)
        second[key] = dict(matched=len(fresh), differences=0, errors=0)

    def table(name, inputs, workers):
        sample = dict(inputs=inputs, count=len(inputs),
                      workers={k: {name: row} for k, row in workers.items()})
        return matrix(name, names, sample, sample_kind='histories')

    source = (ROOT / 'properties/address_laws.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'address_laws.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="address-laws"><summary>UUIDs and IP addresses · which choices change?</summary>
    <p>Draw two unsigned 64-bit integers with seed 1. Repeat the run with a UUID.
    The first ten cases use identical words. At case eleven the tuple can copy
    its first word into the second position. The UUID keeps drawing fresh words.</p>
    <table><thead><tr><th>Generator</th><th>First word</th><th>Second word</th></tr></thead>
    <tbody><tr><th>Tuple</th><td>18402</td><td>18402</td></tr>
    <tr><th>UUID</th><td>2048</td><td>31</td></tr>
    <tr><th>UUID version 4</th><td>2048</td><td>31</td></tr></tbody></table>
    <p>Changing the version changes the displayed identifier and leaves both recorded
    words alone. <a href="implementation-dart.html#guide-inspect-a-uuid-before-and-after-formatting">Run the Dart example →</a></p>
    <p>Three more comparisons use the same seed and budget. A nullable UUID starts
    with the same decision as a Boolean with probability 0.1. An IPv4 network draws
    the same integer as its inclusive interval. A mixed IP address starts with
    the same choice as an integer from zero to one.</p>
    <p>Each of 48 schedules runs nine programs. See
    <a href="findings.html#F233">V’s original failure and the recheck</a>
    and the <a href="{BLOB}/properties/reports/address-new-controls.json">fresh control runs</a>.
    These generation checks are separate from the ranked families.</p>
    <h3>32 schedules × nine programs</h3>
    <p>Includes <a href="{BLOB}/properties/reports/rattle-address-law.json">Rattle’s separate run</a>.</p>
    {table('address-laws', cases, first)}
    <h3>16 fresh schedules × nine programs</h3>
    {table('address-fresh', fresh, second)}{code}</details>"""


KOTLIN_FLOAT_UPDATES = {'float-copy-repaired','float-stream','float-shrink',
                        'float-midpoint','float-zero-search'}
KOTLIN_FLOAT_LAWS = set((
    'float-transfer zero-projection float-collision float-plateau float-slots '
    'float-shrink float-midpoint float-verdict float-winner float-product '
    'float-product-search float-shape float-overflow float-thirds').split())


def kotlin_float_scores(batch, slug, suffix):
    if slug in KOTLIN_FLOAT_UPDATES:
        name = slug.removesuffix('-repaired')
        report = json.loads((ROOT/f'properties/reports/kotlin-{name}{suffix}.json').read_text())
        require(all(report[k] == batch[k] for k in ('seed','examples','sha256','libhegel','hegeltest'))
                and set(report['workers']) == {'kotlin'}, f'Stale Kotlin scores for {slug}')
        batch['workers']['kotlin'] = report['workers']['kotlin']
        return
    evidence = json.loads((ROOT/'properties/reports/kotlin-floats-generated.json').read_text())
    update = evidence['laws'][slug+suffix]
    previous = batch['workers']['kotlin']
    require(all(evidence[k] == batch[k] for k in ('hegeltest','libhegel'))
            and all(update[k] == batch[k] for k in ('seed','sha256'))
            and update['counts'].keys() == previous.keys(),
            f'Stale Kotlin comparison for {slug}')
    for step, counts in update['counts'].items():
        if step not in update['replay']:
            require(set(counts) <= {'exact','worker'} and
                    sum(counts.values()) == sum(previous[step]['counts'].values()),
                    f'Changed Kotlin search cohort for {slug}')
        previous[step] = {'counts': counts}


C_FLOAT_LAWS = set(('overflow-order float-shape float-overflow float-thirds float-collision '
                    'float-transfer float-plateau zero-projection float-slots float-verdict '
                    'float-midpoint float-shrink float-winner').split())


def c_float_scores(batch,slug,suffix):
    evidence = json.loads((ROOT/'properties/reports/c-floats-reduced.json').read_text())
    require(set(evidence['laws']) == {law+tag for law in C_FLOAT_LAWS for tag in ('','-fresh')},
            'Changed C float coverage')
    update = evidence['laws'][slug+suffix]
    previous = batch['workers']['c']
    require(all(evidence[k]==batch[k] for k in ('hegeltest','libhegel'))
            and all(update[k]==batch[k] for k in ('seed','sha256'))
            and update['counts'].keys()==previous.keys(), f'Stale C comparison for {slug}')
    for step,counts in update['counts'].items():
        size = sum(previous[step]['counts'].values())
        require(counts=={'exact':size}, f'Changed C float results for {slug}/{step}')
        previous[step] = {'counts':counts}


def history_results(data, slug, count, steps, *, has_before=True):
    def report(suffix):
        return json.loads((ROOT / f'properties/reports/{slug}{suffix}.json').read_text())

    original = report('-before') if has_before else None
    current, fresh = map(report, ('', '-fresh'))
    if slug in C_FLOAT_LAWS:
        c_float_scores(current,slug,'')
        c_float_scores(fresh,slug,'-fresh')
    if slug in KOTLIN_FLOAT_LAWS or slug in KOTLIN_FLOAT_UPDATES:
        kotlin_float_scores(current,slug,'')
        kotlin_float_scores(fresh,slug,'-fresh')
    if slug == 'subnormal-shrink':
        current, fresh = map(report, ('-reduced', '-reduced-fresh'))
    if slug in ('float-stream','subnormal-stream','float-copy-repaired','float-zero-search'):
        name = slug.removesuffix('-repaired')
        for batch,suffix in [(current,''),(fresh,'-fresh')]:
            update = json.loads((ROOT/f'properties/reports/c-{name}{suffix}.json').read_text())
            require(all(update[k]==batch[k] for k in ('seed','examples','sha256','hegeltest','libhegel'))
                    and set(update['workers'])=={'c'} and 'c' in batch['workers'],
                    f'Changed C sampling inputs for {slug}{suffix}')
            batch['workers'].update(update['workers'])
    if slug in ('float-infinity','float-sign','float-nan-tie','float-suffix'):
        for batch, suffix in [(current,''),(fresh,'-fresh')]:
            update = json.loads((ROOT / f'properties/reports/python-{slug}{suffix}.json').read_text())
            require(all(batch[k] == update[k] for k in ('seed','examples','sha256','hegeltest','libhegel'))
                    and set(update['workers']) == {'python','python-frontend'}, f'Different {slug} inputs')
            batch['workers'].update(update['workers'])
    if slug == 'cancel-filter':
        for batch, suffix in [(current, ''), (fresh, '-fresh')]:
            update = json.loads(
                (ROOT / f'properties/reports/wide-cancel-filter{suffix}.json').read_text())
            require(all(batch[k] == update[k] for k in ('sha256','seed','hegeltest','libhegel'))
                    and set(update['workers']) == {'c','cpp'}, 'Different cancellation inputs')
            batch['workers'].update(update['workers'])
    if slug == 'signed-pair-relax':
        current, fresh = map(report, ('-observed', '-observed-fresh'))
        for batch, suffix in [(current, ''), (fresh, '-fresh')]:
            previous = report(suffix)
            require(batch['sha256'] == previous['sha256'] and
                    batch['workers'].keys() == previous['workers'].keys(), 'Changed rejection cohort')
    extras = {'float-product': ['c'], 'float-product-search': ['c'],
              'mixed-order': ['c'], 'tuple-ties': ['c'],
              'cancel-filter': ['pascal','fortran'], 'projected-health': ['fortran'],
              'cdf-window': ['cpp', 'cpp-adapted', 'fortran', 'pascal'],
              'shifted-filter': ['fortran', 'pascal'], 'joint-filter': ['pascal'],
              'signed-pair-history': ['lua', 'c'], 'signed-pair-relax': ['c'],
              'signed-pair-passes': ['c'], 'pair-windows': ['c'], 'list-transfer-history': ['lua'], 'list-cap-history': ['lua'],
              'list-schedule': ['c', 'kotlin','pascal'], 'list-exhaustion': ['kotlin','pascal'],
              'list-total-budget': ['pascal'],
              'list-precision-filter': ['kotlin','pascal'], 'affine-history': ['lua', 'kotlin', 'cobol', 'fortran', 'pascal'],
              'filtered-history': ['lua', 'kotlin', 'cobol', 'fortran', 'pascal'], 'anchored-history': ['kotlin', 'cobol'],
              'signed-tie-history': ['cobol'], 'diffuse-tuple': ['c'], 'forced-product': ['cobol'],
              'wide-flag-runs': ['lua', 'c', 'cobol'],
              'dependent-history': ['racket', 'kotlin'], 'unsigned-history': ['racket'],
              'wide-interval-history': ['racket']}
    for law in ('cdf-window','shifted-filter','joint-filter','affine-history',
                'filtered-history','residue-filter','residue-wide'):
        extras.setdefault(law, []).append('ada')
    for extra in extras.get(slug, []):
        for batch, suffix in [(current, ''), (fresh, '-fresh')]:
            path = ROOT / f'properties/reports/{extra}-{slug}{suffix}.json'
            update = json.loads(path.read_text())
            require(all(batch[k] == update[k] for k in ('sha256', 'seed', 'hegeltest', 'libhegel'))
                    and set(update['workers']) == {extra},
                    f'Different inputs in {path}')
            batch['workers'].update(update['workers'])
    labels, profiles = worker_labels(data), profile_links(data)
    if slug == 'dependent-history':
        for batch, suffix in [(current,''),(fresh,'-fresh')]:
            path = ROOT / f'properties/reports/retained-dependent-history{suffix}.json'
            updated = json.loads(path.read_text())
            require(all(batch[k] == updated[k] for k in ('seed','examples','sha256','hegeltest','libhegel'))
                    and set(updated['workers']) == {'cpp','cpp-adapted','kotlin'},
                    f'Changed dependent histories in {path}')
            batch['workers'].update(updated['workers'])
    if slug in ('dependent-history','dependent-switch'):
        update_dependent(current,slug,'')
        update_dependent(fresh,slug,'-fresh')
    if slug in ('dependent-history','dependent-switch','dependent-health'):
        update_dependent(current,slug,'','fortran')
        update_dependent(fresh,slug,'-fresh','fortran')
    if slug in ('dependent-history','dependent-switch','dependent-failure','dependent-gate'):
        update_dependent(current,slug,'','lua')
        update_dependent(fresh,slug,'-fresh','lua')
    if slug in ('dependent-history','dependent-switch','dependent-failure','dependent-gate',
                'dependent-width','dependent-round'):
        update_dependent(current,slug,'','cobol')
        update_dependent(fresh,slug,'-fresh','cobol')
    if slug == 'dependent-decimal':
        update_dependent(current,slug,'','c')
        update_dependent(fresh,slug,'-fresh','c')
    if slug == 'projected-release':
        for batch,suffix in [(current,''),(fresh,'-fresh')]:
            extend_modulus(batch,slug,suffix)
    extend_products(current, slug, '')
    extend_products(fresh, slug, '-fresh')
    keys = current['workers'].keys()
    if original is not None:
        require(original['sha256'] == current['sha256'] and original['workers'].keys() <= keys,
                f'Stale comparison for {slug}')
    require(keys == fresh['workers'].keys() <= labels.keys(),
            f'Missing comparison for {slug}')
    rows, matched = [], 0
    sizes = count if isinstance(count, tuple) else (count, count)
    for key in sorted(keys, key=labels.get):
        runs = [r['workers'][key] for r in (current, fresh)]
        require(all(set(run) == set(steps) and all(sum(g['counts'].values()) == size
                    for g in run.values()) for run, size in zip(runs, sizes, strict=True)), f'Incomplete {slug} history for {key}')
        scores = [sum(run[s]['counts'].get('exact', 0) for run in runs) for s in steps]
        matched += min(scores) == sum(sizes)
        cells = ''.join(f'<td>{score}</td>' for score in scores)
        name = worker_link(labels[key], key, profiles)
        rows.append(f'<tr><th>{name}</th>{cells}</tr>')
    filename = ('dependent_decimal' if slug=='dependent-sign' else slug.replace('-', '_')) + '.py'
    if slug == 'float-copy-repaired':
        filename = 'float_copy.py'
    source = (ROOT / 'properties' / filename).read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, filename)
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    if slug in KOTLIN_FLOAT_LAWS:
        code = (f'<p><a href="{BLOB}/properties/reports/kotlin-floats.json">Kotlin replay update</a> · <a href="{BLOB}/properties/reports/kotlin-floats-generated.json">After sampling</a>'
                ' · Original reports retain the earlier errors.</p>' + code)
    if slug in C_FLOAT_LAWS:
        code = (f'<p><a href="{BLOB}/properties/reports/c-floats.json">C reruns on the same inputs</a>'
                f' · <a href="{BLOB}/properties/reports/c-floats-reduced.json">After scalar shrinking</a></p>' + code)
    return matched, rows, code


def history_links(slug, label):
    return label + ' ' + ' · '.join(
        f'<a href="{BLOB}/properties/reports/{slug}{suffix}.json">{name}</a>'
        for suffix, name in [('-before', 'before'), ('', 'same inputs'), ('-fresh', 'fresh seed')])


def word_history_laws(data):
    sections = []
    for slug, count, distinct, steps, title, description in [
        ('unsigned-history', 10, 132, 'cross cross_replay upper upper_replay search replay repair',
         'Can a filter shrink across the signed wire boundary?',
         'Choose a value between endpoints on opposite sides of 2⁶³. Move the interval to the '
         'top of the unsigned range. Independently shrink a filtered scalar, requiring both a '
         'rejected attempt and an accepted change. Raise the threshold on its saved minimum.'),
        ('cardinality-history', 12, 138,
         'positive positive_replay positive_repair negative negative_replay negative_repair',
         'Which sampler handles two values across the signed 128-bit limit?',
         'Even two choices can require the large-integer sampler. Draw endpoints on opposite '
         'sides and require the dependent choice to cross the limit. Reflect the interval '
         'and check a changed predicate on each recording. '
         f'Taking the <a href="{BLOB}/properties/reports/cardinality-history-control.json">wrong byte</a> '
         'changed nine histories per sign but left all 48 replays intact.'),
        ('wide-interval-history', 12, 138,
         'positive positive_replay positive_repair negative negative_replay negative_repair',
         'Do opposite integer tails produce the same offsets?',
         'Translate the interval between positive and negative tails. Check random positions '
         'before the first copy attempt. Replay three choices with both verdicts. '
         f'A <a href="{BLOB}/properties/reports/wide-interval-history-control.json">truncated width</a> '
         'changed three histories on each side while all 48 replay requests still matched.')]:
        steps = steps.split()
        links = (history_links(slug, 'All six paths') if slug == 'cardinality-history' else
                 history_links(slug, 'C, Java, Lua and both Python paths') + '<br>' +
                 history_links('racket-'+slug, 'Racket'))
        matched, rows, code = history_results(data, slug, count, steps)
        headers = ''.join(f'<th>{esc(step.replace("_", " "))}</th>' for step in steps)
        sections.append(f'''<details class="prose" id="{slug}">
        <summary>{title} · {matched} of {len(rows)} native paths matched every step</summary>
        <p>{description}</p>
        <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
        <p>Each cell counts exact matches in {2*count} trials. The two seeds cover {distinct} distinct
        requests per path outside the ranking. Lua returned errors on every request.</p>
        <p>{links}</p>
        <details><summary>Read the executable law</summary>{code}</details></details>''')
    return ''.join(sections)


def pair_windows_law(data):
    matched, rows, code = history_results(data, 'pair-windows', 13,
                                          ('wide', 'short', 'narrow', 'reopen', 'raise'))
    return f'''<details class="prose" id="pair-windows">
    <summary>Can two different failures shrink to the same pair? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Draw two digits at a time. Flag a total between 10 and 18. Then lower the
    upper limit to 11 and start again with seed 0. The first four totals pass both checks.</p>
    <table><thead><tr><th>Failing totals</th><th>First failure</th><th>Accepted pairs in order</th></tr></thead>
    <tbody><tr><th>10 to 18</th><td>Draw 5 · (6, 7)</td><td>(3, 7) → (1, 9)</td></tr>
    <tr><th>10 to 11</th><td>Draw 6 · (8, 3)</td><td>(3, 8) → (2, 8) → (1, 9)</td></tr></tbody></table>
    <p>Both searches stop at <strong>(1, 9)</strong>. The first digit cannot be zero
    because the other digit can contribute at most nine. Comparing only that pair
    would miss the different paths. <a href="implementation-smalltalk.html#guide-can-two-different-failures-shrink-to-the-same-pair">Run both in Pharo</a>.</p>
    <details><summary>Compare paths · 26 runs per column</summary>
    <p>Run the wide rule. Stop the narrow rule one draw early, then give it
    the full budget. Reopen the recording under the wide rule. Finally raise
    the lower limit by one so the same choices pass.</p>
    <table><thead><tr><th>Path</th><th>Wide</th><th>Short</th><th>Narrow</th><th>Reopen</th><th>Raise</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Cells count exact matches, including every attempted reduction.
    The two batches share some examples. These checks carry no ranking points.</p>
    <p><a href="{BLOB}/properties/reports/pair-windows-before.json">Earlier Pharo result</a> ·
    <a href="{BLOB}/properties/reports/pair-windows.json">First batch</a> ·
    <a href="{BLOB}/properties/reports/pair-windows-fresh.json">Second batch</a> ·
    {history_links('c-pair-windows', 'C')}</p></details>
    <details><summary>Read the executable property</summary>{code}</details></details>'''


def python_replay_table(slug):
    reports = []
    links = []
    for suffix, label in [('-before', 'Before'), ('', 'Rechecked'), ('-fresh', 'Fresh seed')]:
        path = f'properties/reports/{slug}{suffix}.json'
        reports.append(json.loads((ROOT / path).read_text())['subsets'])
        links.append(f'<th><a href="{BLOB}/{path}">{label}</a></th>')
    rows = []
    for name in reports[0]:
        cells = ''.join(f'<td>{step["exact"]}/{step["total"]}</td>'
                        for step in (report[name] for report in reports))
        rows.append(f'<tr><th>{esc(name)}</th>{cells}</tr>')
    return f'''<table><thead><tr><th>Subset</th>{''.join(links)}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>'''


def replay_divergence_law():
    return f'''<details class="prose" id="python-replay-divergence">
    <summary>Where did replay leave the saved choices?</summary>
    <p>Draw two integers from a child stream, then ask for a Boolean where the
    recording holds an integer. On later attempts, continue past the end of
    the recording. If all attempts miss, Python reports the first mismatch
    once, at position 2 in that child. A later failure suppresses the warning.</p>
    <p>Cloning also matters. If the next saved choice is an integer, the
    callback still receives a child handle. It can raise an exception before
    requesting another draw. The old frontend missed that exception.</p>
    <p>Each cell compares completed draws, clone returns, outcomes and output
    lines against Python 0.6.1 with libhegel 0.53.8. The two current batches
    share 12 requests and cover 232 distinct requests outside the ranking.</p>
    {python_replay_table('replay-divergence')}
    <p><a href="{BLOB}/properties/README.md#python-replay-divergence">Subset definitions and commands</a>
    · <a href="{BLOB}/properties/replay_divergence.py">Executable law</a></p></details>'''


PUBLIC_FINDINGS = {
    'ties': ('F532',),
    'ordinals': ('F531',),
    'journal': ('F530',),
    'handoff': ('F529',),
    'publication': ('F528',),
    'restoration': ('F527',),
    'masking': ('F526',),
    'reservations': ('F525',),
    'database': ('F354',), 'origins': ('F355',), 'pool': ('F356',), 'search': ('F357',),
    'edits': ('F358','F359','F360'), 'visibility': ('F361',), 'persistence': ('F362',),
    'specials': ('F497','F498'),
    'floors': ('F494','F495','F496'),
    'ceilings': ('F491','F492','F493'),
    'gates': ('F482','F483','F484'),
    'sequences': ('F479','F480','F481'),
    'loading': ('F476','F477','F478'),
    'annual': ('F473','F474','F475'),
    'partitions': ('F470','F471','F472'),
    'wire': ('F467','F468','F469'),
    'profiles': ('F464','F465','F466'),
    'layout': ('F461','F462','F463'),
    'command': ('F458','F459','F460'),
    'workers': ('F455','F456','F457'),
    'sources': ('F452','F453','F454'),
    'civil': ('F449','F450','F451'),
    'internet': ('F446','F447','F448'),
    'addresses': ('F443','F444','F445'),
    'alternatives': ('F440','F441','F442'),
    'rendering': ('F437','F438','F439'),
    'calendar': ('F434','F435','F436'),
    'ticks': ('F431','F432','F433'),
    'patterns': ('F428','F429','F430'),
    'dispatch': ('F425','F426','F427'),
    'wrappers': ('F422','F423','F424'),
    'representatives': ('F419','F420','F421'),
    'fields': ('F416','F417','F418'),
    'picks': ('F413','F414','F415'),
    'registry': ('F410','F411','F412'),
    'clocks': ('F407','F408','F409'),
    'grammar': ('F404','F405','F406'),
    'spines': ('F401','F402','F403'),
    'minima': ('F399','F400'),
    'suffix': ('F396','F397','F398'),
    'cadence': ('F392','F393'), 'octets': ('F394','F395'),
    'reentrant': ('F388',), 'competition': ('F389','F390','F391'),
    'listeners': ('F385','F386','F387'),
    'rules': ('F382','F383'), 'attempts': ('F384',),
    'walks': ('F378','F379','F380','F381'),
    'identity': ('F374',), 'confirmation': ('F375','F376'), 'signals': ('F377',),
    'frontier': ('F373',), 'omitted': ('F370',), 'scores': ('F371','F372'),
    'projections': ('F367','F368'), 'iterator': ('F369',),
    'rounding': ('F363',), 'accounting': ('F364',), 'health': ('F365',), 'repeat': ('F366',),
}


def history_entries(data):
    revision = 'd5c3c7388768de8c039a46bc09edb44344ec438f'
    require(data['revision']==revision and set(data['laws'])==set(PUBLIC_FINDINGS),
            'Python history inventory drift')
    roots = dict(original=f'https://github.com/hegeldev/hegel/blob/{revision}/frontends/python/python/hegel',
                 native=f'{BLOB}/implementations/python/hegel')
    catalogs = data['functions']
    hits = {origin:{key:[] for key in catalogs[origin]} for origin in roots}
    for name,law in data['laws'].items():
        report = json.loads((ROOT/f'properties/reports/public-{name}.json').read_text())
        require(all(data[k]==report[k] for k in ('hegeltest','libhegel')) and
                all(law[k]==report[k] for k in ('sha256','seed')) and
                set(law['subsets'])==set(report['subsets']), f'{name} history mismatch')
        used = set()
        for step,indices in law['subsets'].items():
            require(len(indices)==report['subsets'][step]['total'] and
                    all(type(i) is int and 0<=i<len(law['profiles']) for i in indices),
                    f'{name}/{step} invalid profile')
            used.update(indices)
        require(used==set(range(len(law['profiles']))), f'{name} unused profile')
        for origin in roots:
            for key in {key for p in law['profiles'] for key in p[origin]}:
                require(key in hits[origin], f'{name} unknown function {key}')
                hits[origin][key].append(name)

    def cell(origin,key):
        if key not in catalogs[origin]:
            return '<td>Outside inventory</td>'
        meta = catalogs[origin][key]
        require(min(meta['names'])==key and 0<meta['start']<=meta['end'], f'Invalid span for {key}')
        url = f"{roots[origin]}/{meta['file']}#L{meta['start']}-L{meta['end']}"
        names = hits[origin][key]
        links = ' · '.join(f'<a href="#public-{name}">{name}</a>' for name in sorted(names))
        if len(names)>4:
            links = f'<details><summary>{len(names)} laws</summary>{links}</details>'
        return f'<td><a href="{esc(url)}">Source ↗</a> · {links or "No entry"}</td>'

    rows = []
    for key in sorted(set().union(*hits.values())):
        aliases = sorted({n for c in catalogs.values() if key in c for n in c[key]['names']})
        label = '<br>'.join(f'<code>{esc(n)}</code>' for n in aliases)
        rows.append(f'<tr><th scope="row">{label}</th>{cell("original",key)}{cell("native",key)}</tr>')
    totals = ' · '.join(f'{o} {sum(map(bool,h.values()))}/{len(h)}' for o,h in hits.items())
    return f'''<details class="prose" id="python-entry-matrix">
    <summary>Python function entries · {totals}</summary>
    <p>Which functions did the {len(data["laws"])} Python histories enter on their primary seeds?
    Follow a law to compare its subset results. Internal calls and calls that raised count as entries.
    Entry alone earns no credit. Other suites and refresh seeds are outside this table.</p>
    <p>Each row represents one Python function or method body. Aliases share a row.
    The <a href="{BLOB}/baselines/python_history.py">inventory</a> covers selected modules and public methods
    defined on exported Hegel classes, including property accessors. It excludes constructors,
    private names, duplicate inherited definitions and extension functions. See <a href="{BLOB}/properties/reports/python-history-surface.json">entries by subset and example ↗</a>.</p>
    <table><thead><tr><th>Function</th><th>Original {esc(data["hegeltest"])}</th><th>Native Python</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table></details>'''


def earlier_float_results(slug, language='Python'):
    archive = {'Python':'python-float-before','Racket':'racket-zero-before','endpoint':'endpoint-before','Lua':'lua-float-before'}[language]
    links = []
    for suffix in ('','-fresh'):
        filename = f'{slug}{suffix}.json'
        directory = ROOT/'properties/reports'
        before = json.loads((directory/archive/filename).read_text())
        current = json.loads((directory/filename).read_text())
        require(all(current[k]==before[k] for k in ('seed','examples','hegeltest','libhegel')),
                f'Different float inputs for {filename}')
        if 'workers' in current:
            require(current['sha256']==before['sha256'],f'Different replay programs in {filename}')
        links.append(f'<a href="{BLOB}/properties/reports/{archive}/{filename}">{before["seed"]}</a>')
    return f'<p>Before the {language} repair · '+' · '.join(links)+'</p>'


def direct_floor_results(name='floors'):
    groups,links = [],[]
    for suffix in ('','-fresh'):
        filename = f'direct-{name}{suffix}.json'
        report = json.loads((ROOT/'properties/reports'/filename).read_text())
        public = json.loads((ROOT/f'properties/reports/public-{name}{suffix}.json').read_text())
        require(all(report[key]==public[key] for key in ('examples','seed','hegeltest','libhegel')),
                'Different raw floor programs')
        groups.append(report['workers']['python'])
        require(set(groups[-1])==set(public['subsets'])-{'empty','retry','opposite'},
                'Changed direct floor coverage')
        links.append(f'<th><a href="{BLOB}/properties/reports/{filename}">{report["seed"]}</a></th>')
    rows = []
    for step in groups[0]:
        cells = []
        for group in groups:
            counts = group[step]['counts']
            require(sum(counts.values())==4, 'Incomplete direct floor evidence')
            cells.append('<td>'+esc(', '.join(f'{v} {k}' for k,v in counts.items()))+'</td>')
        rows.append(f'<tr><th>{esc(step)}</th>{"".join(cells)}</tr>')
    return f"""<h4>Direct Python worker on the same tapes</h4>
    {earlier_float_results('direct-'+name)}
    <p>The <a href="{BLOB}/properties/direct_floors.py">worker comparison</a> checks
    callback bits, choice metadata and recording bytes. A replay:event difference
    can concern just one bound. Accepted-stale means a forbidden tape
    replayed. Constructor and predicate checks belong to the public API above. The two tables overlap.</p>
    <table><thead><tr><th>Subset</th>{''.join(links)}</tr></thead><tbody>{''.join(rows)}</tbody></table>"""


def public_history_laws():
    source = (ROOT / 'properties/public_history.py').read_text()
    blocks = {node.name:node for node in ast.parse(source).body if isinstance(node,ast.FunctionDef)}
    sections = []
    for name,title,detail in [
        ('specials','Can a float admit NaN while rejecting infinity?',
         'Exchange a signaling NaN for infinity on the same generator. At width 32 '
         'also check the first binary64 value beyond the finite endpoint, which '
         'rounds back to the endpoint. Widen the generator and compare the '
         'recorded bounds with NaN admission on and off.'),
        ('floors','Can disabling infinity reject a finite recording?',
         'Open a lower bound and disable subnormals. Pinned Python can move a '
         'negative floor to the smallest positive normal during replay. The repaired '
         'frontend agrees. Compare the same finite and infinite '
         'recordings with infinity disabled, then widen the generator to 64 bits. '
         'Retry repeats the opening call after a rejection.'),
        ('ceilings','Can replay return a float that the same generator rejects?',
         'Disable subnormals and exclude zero. Pinned Python can still return the '
         'smallest negative subnormal after overflow. Recording that value directly '
         'causes four rejected draws. Native Python now reproduces this upstream '
         'inconsistency and both predicate outcomes.'),
        ('gates','What happens when a failing input needs one more draw?',
         'Move the first accepted input from attempt 50 to 51. Change just one '
         'health check or phase, retry the wrapper and inspect which failure is '
         'primary. Native Python shortens the filtering diagnostic.'),
        ('sequences','Which parts of a nested sequence break onto new lines?',
         'Commit or discard a comment, vary width and indentation, then compare '
         'printing to a disabled sink with drawing silently. Native Python differs '
         'at the inner width boundary and when closing groups around comments.'),
        ('loading','When will a zone source retry a missing name?',
         'Replace a loader after a successful lookup, a miss or a raised error. '
         'Compare aliases, declared names and direct installations. Native Python '
         'matches version capture but lacks offset lookup and two installation methods.'),
        ('annual','Which offset applies at a yearly clock change?',
         'Move a rule across leap day, reverse the clock shift and replace a rule '
         'after a rejected update. Native Python matches constructor errors but '
         'its engine lacks add_zone. No native offset or wall-time query runs.'),
        ('partitions','What remains after splitting replay failures?',
         'Suppress a failure after replay, then fix it before replay. Compare '
         'the resulting group with a bare error. Partition nested groups and '
         'check the identity and notes of duplicate failures on both Python paths.'),
        ('wire','Can a discarded shrink attempt still reproduce the failure?',
         'Compare callback metadata with the saved JSON lines. Replay both the '
         'accepted minimum and a larger failing probe under a stricter predicate. '
         'Both paths now record pass, invocation and candidate indices in these scalar runs.'),
        ('profiles','When does a wrapper resolve its settings profile?',
         'Replace the active profile between calls, fail a second update, then replay '
         'a saved draw with generation disabled. Compare the printer callbacks with '
         'the notes that reach the user. Both paths now list the known profiles.'),
        ('layout','Can a rejected draw change a finished document?',
         'Hold deferred printers across filter attempts. Change which attempt succeeds, '
         'abort an enclosing group and vary the width by one column. Native Python '
         'leaves rejected descendants active and accepts late writes after finish.'),
        ('command','Which recordings does the command line replay?',
         'Combine decorator and command-line failures, change the predicate and retry '
         'the same entry point. Native Python matches replay and printer dispatch. '
         'It lacks set_from_string for command-line settings.'),
        ('workers','Which worker owns a replayed draw?',
         'Reorder two clones and a parent. Distinguish a depleted pool from an exhausted '
         'clone stream and check the report after changing worker labels. Native Python '
         'matches the schedules after normalizing elapsed milliseconds.'),
        ('sources','Which time zone source does an existing generator use?',
         'Change the process default, add zone data and reverse an alias. Compare name '
         'snapshots with datetime lookup on replay. Native Python matches the default '
         'identity and invalid setter checks.'),
        ('civil','Can a negative calendar unit become a positive suffix?',
         'Reinterpret span magnitudes, change sign policy and narrow the following zone list. '
         'Native Python passes three validation controls. SpanSpec, TimeZoneSpec and the '
         'bundled zone source are missing.'),
        ('internet','Can a domain lose every label before the suffix?',
         'Move a length bound across a DNS label, replay email parts at the total length '
         'limit and change URL fragment encoding. Native Python matches the invalid bound '
         'control but lacks all three string generators.'),
        ('addresses','Where does a UUID end when replayed as an IP address?',
         'Consume the nil flag, change version bits and replay the same words as IPv6. '
         'Check absolute network bounds above 2¹²⁷. Native Python changes the diagnostic '
         'for a floating-point UUID version.'),
        ('alternatives','When does an empty branch consume a choice?',
         'Flatten a nested union, wrap an empty branch and replay the same selector. '
         'Both Python paths agree on branch and suffix draws. Native Python omits the '
         'no-data exception and changes two rejection diagnostics.'),
        ('rendering','Can a printer change which failure replays?',
         'Move a custom printer across a map and a composite. Compare reported arguments, '
         'callbacks and choices. Both Python paths omit the following draw from the report '
         'after a caught printer error, even though replay consumes it.'),
        ('calendar','Which side of leap day wins a tie?',
         'Exclude February 29, change the month mask and replay dates before and after the '
         'shrink origin. Then vary a silent zone draw and the precision of a local time. '
         'Native Python matches the weekday validation control only.'),
        ('ticks','Which time does a recorded integer denote?',
         'Replay signed unit counts as durations, UTC instants and offsets. Change precision, '
         'slide bounds across January 2000 and compare exact microseconds beyond binary64 precision. '
         'Only the three integer controls match on native Python. Temporal validators are missing.'),
        ('patterns','What survives when a pattern changes from Unicode to bytes?',
         'Replay character and pattern recordings with Latin-1 bytes, ASCII word classes '
         'and case-insensitive search. Native Python matches seven text and character replay '
         'controls, omits confirmation calls during character generation and lacks StringGenerator.regex.'),
        ('dispatch','Which method runs in an inherited rule slot?',
         'Replay one decorated body as both a rule and an invariant. Change its failure visit, '
         'then retry a failed settings update through a class, instance or built machine. '
         'Both engines reach the inherited rule and preserve its displayed name.'),
        ('wrappers','Which cases belong to a decorated method?',
         'Build sibling wrappers around one function. Change explicit cases and recordings '
         'before and during calls. Compare bound, positional and keyword receivers. Both '
         'paths reject an advertised call form. Both emit statistics for each replay.'),
        ('representatives','Which equal element survives a set draw?',
         'Track the type of each candidate as a filter changes. Compare sets, frozen sets and '
         'samples with and without replacement. The original and native paths save the same '
         'signed zero and recording but take different shrink steps.'),
        ('fields','Did the optional key appear, or did its value become null?',
         'Compare typed entries with the observation after two keys collapse to the same text. '
         'Move a presence decision from the key to its value and replay a Boolean continuation. '
         'Both frontends lose the key distinction. Their shrink histories differ.'),
        ('picks','Can equal objects hide a different selection?',
         'Check identities after clearing the input list and changing a shared element. '
         'Replay a permutation as a subsequence and track the next integer. Native Python '
         'saves the same minima and recordings but takes different shrink steps.'),
        ('registry','When does a deferred draw remember a registered type?',
         'Replace a singleton integer generator with a constant of the same type and value. '
         'Change which label resolves first, repair an invalid factory and compare optional '
         'constructor arguments. Watch the factory calls, the returned values and the next integer.'),
        ('clocks','Which choice follows a repeated or skipped wall time?',
         'Change a synthetic clock transition and replay with a different fold policy. '
         'Then hold the interval fixed in UTC and vary the offset. Native Python lacks '
         'ZonedSpec and errors before the datetime returns.'),
        ('grammar','How do silent terminal draws change the next integer?',
         'Replay a grammar after editing a terminal, the size limit or the grammar itself. '
         'Native Python lacks GrammarBuilder. Only fit-transport reads the template as '
         'plain text, so its matches give no credit for grammar support.'),
        ('spines','What can a printed minimum hide about a recursive failure?',
         'Require a branch on one side of a binary tree, then draw an integer. '
         'Change the depth, leaf cap, side or continuation on replay. Minimum and '
         'recording matches describe the same runs as the exact trace count.'),
        ('minima','Can one failure recording hold two different minima?',
         'Alternate two paths. Share a draw or separate its spans, then raise just '
         'the second lower bound. Replay both paths and change their thresholds. '
         'Native Python saves a flat recording and rejects the original graphs.'),
        ('suffix','When can search keep a changed sequence of draws?',
         'Insert, remove or replace a choice while crossing a score plateau. Reject '
         'an improving proposal and watch which draw the next probe changes. Native '
         'Python matches the changed schedules and replay controls.'),
        ('octets','Does a byte search remember its widest step?',
         'Cross the one-byte boundary and step back. Compare an empty value with a '
         'zero byte and change the replay length. Native Python matches both search and replay.'),
        ('cadence','When does a larger budget change the search schedule?',
         'Predict each fresh draw from its position in a plain run. Alternate generation '
         'and integer climbs, restarting early when a new record appears. Native Python '
         'matches the schedule on both sides of the 1,000-case boundary.'),
        ('masking','Which observation wins when a target and an event share a key?',
         'Record a score from a clone. Write two events on the same key before or after it. '
         'Reject zero, fail on the next value and check that the last event wins only within '
         'that callback. Then replay the saved choices under a changed predicate.'),
        ('reservations','Does a rejected score reserve its target label?',
         'Catch a nonfinite score, register a finite score from another handle and try both '
         'again across nested clones. Reverse the handles. Check the trailing Boolean and '
         'all four attempts after changing the predicate. These cases exercise replay only.'),
        ('competition','Can a losing probe win for another target?',
         'Give two labels adjacent peaks. Reverse registration, exchange the peaks, '
         'omit a score or reject the whole case. Then put the peaks at opposite bounds '
         'and vary the shared budget. Native Python matches all 22 subsets.'),
        ('reentrant','Can an observer save and replay its own failure?',
         'Start another test during generation, final reporting or statistics delivery. '
         'Repair each saved failure before leaving its scope. The second count omits '
         'summary events from the comparison. A missing trigger still counts as unreached.'),
        ('listeners','Who receives the next observation?',
         'Move a listener change from the test body to the first delivery. Raise inside the '
         'listener or leave an overlapping thread scope. The second count excludes only '
         'statistics from the same histories.'),
        ('rules','Which rule runs after a rejection?',
         'Change the weights and replay a saved choice. Toggle intermediate invariant checks '
         'and distinguish a second rule attempt from the final check. Both engines agree on these sequential traces.'),
        ('attempts','When does the first successful step shorten the attempt budget?',
         'Compare a late first success with no success. Inspect discarded spans even when '
         'the recordings match. Both engines match even at the retry cap.'),
        ('walks','Which paths can a failure graph replay?',
         'Record alternating paths. Cross their suffixes at a shared span, insert empty or '
         'forced draws and change clone order. Every graph edit has an ordinary tape control. '
         'Native Python matches ordinary controls. Graph creation diverges and graph replay errors.'),
        ('identity','What makes two failures distinct?',
         'Change a hidden context, override it with a cause or edit the structure of a group. '
         'Compare origin grouping during search with repeated failures in recording order. '
         'The captured pair requires two emitted hints.'),
        ('confirmation','When does a change of exception become visible?',
         'Move the hidden raise site or change the exception type on a selected invocation. '
         'Compare strict and quiet confirmation. Replay an ordinary recording and a graph '
         'through their retry limits. Strict changes on calls two through six match. Quiet retries and graph replay still differ.'),
        ('signals','Which nested exceptions control replay?',
         'Combine rejection, an invalid argument and a user error. Reverse the group or remove '
         'the user error. Wrapping one user error can change the final counterexample.'),
        ('frontier','When does target search return to generation?',
         'Start on or immediately below the upper bound. Reject the upward probe or let '
         'generation find the failure first. Five saved seeds exercise paths outside the '
         'interior search law. Native Python matches the boundary histories.'),
        ('omitted','Which draw consumes an integer at the signed boundary?',
         'Reject the first child of a dependent draw or accept it early. The next choice '
         'becomes a retry or the suffix. Compare derived endpoints with explicit bounds, '
         'including integral floats that round in opposite directions.'),
        ('scores','Can a one-point lead disappear before target search?',
         'Keep the draws fixed. Change an integer score across a binary64 midpoint, then '
         'reject the earliest tie. Check raw integers separately from displayed arguments. '
         'All 16 generation and replay subsets match.'),
        ('projections','When does a duplicate consume the next choice?',
         'Reject a collision on either component of a key. Check whether the next candidate '
         'can use both components. Compare the value calls and suffix after editing a dictionary '
         'key. Run both collections on the same tape in either order.'),
        ('iterator','Does a reported iterator change after its first item is mutated?',
         'Compare the live representation with the original observation. Replay the actual '
         'hint with a restartable list, a higher threshold and an unchanged first item.'),
        ('accounting','Which event readings count after a rejection?',
         'Reverse two numeric samples, reject before recording, share a label with a frequency '
         'or hide the observations. The summary counts both accepted readings.'),
        ('health','Do overruns and rejections spend the same health budget?',
         'Interleave stack overruns with explicit rejections. Compare successive suppressions, '
         'a single case, unbounded choices and 1,000 versus 1,001 balanced spans.'),
        ('repeat','Can a rejected step cause a later failure?',
         'Let a rejected zero update state, shrink the sequence and replay with a later update '
         'or a higher threshold. Track admitted steps separately. Native Python lacks new_repeat.'),
        ('visibility','Which failure survives an empty observation mask?',
         'Compare all eight selections of explicit, generate and shrink. Even with no phases '
         'visible, the final generated case survives. Its hint can reproduce a different '
         'argument from the reported explicit exception.'),
        ('persistence','Which hidden failures return on reuse?',
         'Cross a byte carry and compare probe order with report order. Change the stopping '
         'rule and let the first recording pass. Empty reuse needs a preceding deletion witness.'),
        ('rounding','Where does a unit target step land at binary32 precision?',
         'Test both directions of ties to even. Compare the recorded choice, delivered argument '
         'and score. Native Python matches the target probes. Replay omits scoring and changes the predicate.'),
        ('edits','What changed when the same failure shrank?',
         'Replay both recordings after changing a duplicate sample or recursive branch. '
         'For Unicode, compare category filtering and an explicit alphabet. Four interrupted '
         'draws differ from four successful calls to a repaired predicate.'),
        ('ties','Signed shrink order and replay of equal magnitudes',
         'For equal failing magnitudes the positive value wins. The negative recording '
         'must still reproduce a negative-only failure, even when the execution cache '
         'suppresses the second observation. Compare both recordings under both predicates.'),
        ('ordinals','Why do candidate numbers skip during shrinking?',
         'Track a failing integer as the shrinker lowers it. Check gaps from cached attempts, '
         'a failing probe that cannot improve the minimum and a new search after replay. '
         'Move the bounds and threshold together and compare the starting draws.'),
        ('journal','Which records can a listener already read from disk?',
         'Use one directory across two failures and two replays. Switch the phase mask, '
         'change the predicate and mutate the features in the listener. Check the saved '
         'records and the number of lines visible during every delivery.'),
        ('handoff','Who receives an observation after a listener changes?',
         'Install a listener from a joined thread before or during the final callback. '
         'Compare the last visit with the summary of the first failure. Let the old '
         'listener raise and check the saved recording on replay.'),
        ('publication','When may a listener see the last failed case?',
         'Change a failure on call five or six, then hide generation observations. '
         'Compare callback numbers, event labels, recorded choices and replay outcomes.'),
        ('restoration','Which pool entries survive a predicate exception?',
         'Borrow one of several equal lists, add another and draw again while the first '
         'entry is unavailable. Change the predicate on replay and check each remaining '
         'object by identity, including a choice that falls in a gap between IDs.'),
        ('pool','When does a rejected step consume a pool item?',
         'Reject in a consuming predicate, just after the draw, or after all candidates fail. '
         'Compare the retry drain and intermediate pool sizes. Both engines restore interrupted borrows.'),
        ('search','Can a rejected score lead the target search?',
         'Disallow the warm-up winner or the first improvement. Check the winner, search direction, '
         'observed scores and budget. Native Python matches all six subsets.'),
        ('database','Can a displaced counterexample come back?',
         'Save a failure, change the bounds and then let the new primary pass. The original '
         'recovers the displaced value. Native reuse made no calls. Silence cannot establish '
         'key isolation or deletion. Recorded and repaired replay the actual saved hint.'),
        ('origins','Can shrinking find a larger failure?',
         'Raise a different exception at each endpoint of an adjacent pair. Compare both '
         'signs and both initial endpoints. A single raise site merges the origins. The '
         'order of final reports can differ from callback order.'),
    ]:
        groups,links = [],[]
        for suffix in ('','-fresh'):
            filename = f'public-{name}{suffix}.json'
            report = json.loads((ROOT/'properties/reports'/filename).read_text())
            require(report['law']==name and report['libhegel']=='0.53.8' and report['hegeltest']=='0.6.1',
                    f'Wrong public history for {name}')
            groups.append(report['subsets'])
            previous = ''
            versions = []
            if name in 'restoration pool workers dispatch rules attempts wire confirmation walks'.split():
                versions.append(('stateful','before pools'))
            if name in ('publication','listeners','confirmation','walks'):
                versions.append(('delivery','before final delivery'))
            if name in ('handoff','listeners','reentrant','wrappers','accounting','wire'):
                versions.append(('summary','before summaries'))
            if name in ('journal','profiles','wire'):
                versions.append(('files','before file output'))
            if name in ('ordinals','ties','wire'):
                versions.append(('steps','before scalar shrink metadata'))
            if name in ('reservations','scores','competition'):
                versions.append(('target','before replay'))
            if name in ('masking','search','scores','competition','frontier','rounding','cadence','octets','suffix'):
                versions.append(('search','before search'))
            for version, caption in versions:
                prior = f'before-{version}-{name}{suffix}.json'
                before = json.loads((ROOT/'properties/reports'/prior).read_text())
                require(all(report[k]==before[k] for k in ('seed','examples','law','hegeltest','libhegel'))
                        and before['subsets'].keys()==report['subsets'].keys(),
                        f'Unmatched target histories for {name}')
                previous += f' · <a href="{BLOB}/properties/reports/{prior}">{caption}</a>'
            links.append(f'<th><a href="{BLOB}/properties/reports/{filename}">{report["seed"]}</a>{previous}</th>')
        require(groups[0].keys()==groups[1].keys(),f'Changed subsets for {name}')
        rows = []
        for step in groups[0]:
            cells = []
            for batch in groups:
                r = batch[step]
                label = f'{r["exact"]}/{r["total"]}'
                if 'same_execution' in r:
                    label += f' ({r["same_execution"]}/{r["total"]} matching calls and exceptions)'
                if 'without_rendering' in r:
                    label += f' ({r["without_rendering"]}/{r["total"]} excluding report text and notes)'
                if 'same_draws' in r:
                    label += f' ({r["same_draws"]}/{r["total"]} excluding terminal exceptions)'
                if 'same_minimum' in r:
                    label += f' ({r["same_minimum"]} final failures, {r["same_blob"]} recordings match)'
                if name in ('listeners','reentrant','wrappers'):
                    label += f' ({r["without_statistics"]}/{r["total"]} without statistics)'
                if r.get('unreached'):
                    label += f' ({r["unreached"]} unreached)'
                if r.get('errors'):
                    label += f' ({r["errors"]} errors)'
                cells.append(f'<td>{label}</td>')
            rows.append(f'<tr><th>{esc(step)}</th>{"".join(cells)}</tr>')
        code = ''.join(excerpt(source.splitlines(keepends=True),blocks[key],key,'public_history.py')
                       for key in (name,{'cadence':'climb','spines':'spine_blob'}.get(name),'verify_'+name) if key in blocks)
        ids = PUBLIC_FINDINGS[name]
        findings = ' · '.join(f'<a href="findings.html#{key}">{key}</a>' for key in ids)
        sections.append(f'''<details class="prose" id="public-{name}"><summary>{" / ".join(ids)} · {title} · {len(rows)} subsets</summary>
        <p>{detail} See {findings}.</p><p>Exact native Python histories against original Python 0.6.1, outside the ranking.
        The seeds share a boundary example.</p>
        <table><thead><tr><th>Subset</th>{''.join(links)}</tr></thead><tbody>{''.join(rows)}</tbody></table>
        {earlier_float_results('public-'+name) if name in ('floors','ceilings') else ''}
        {direct_floor_results(name) if name in ('floors','specials') else ''}
        <details><summary>Read the executable law</summary>{code}</details></details>''')
    return ''.join(sections)


def stacked_replay_law():
    return f'''<details class="prose" id="python-stacked-replay">
    <summary>Which exceptions survive Python blob replay?</summary>
    <p>Replay two saved readings. Reject the first, pass the next, reject again
    and raise KeyError on the fourth visit. The next recording raises ValueError
    immediately. Both failures must keep their own reading, in order. A supplied
    recording should never trigger a new reproduction hint.</p>
    <p>Each cell counts exact public callback and exception traces from native
    Python against the isolated Python 0.6.1 binding with libhegel 0.53.8.
    The fresh run repeats F278. The two current batches cover 121 distinct
    requests. This comparison is separate from the worker ranking.</p>
    {python_replay_table('stacked-replay')}
    <p><a href="{BLOB}/properties/README.md#stacked-python-replay">Subset definitions and commands</a>
    · <a href="{BLOB}/properties/stacked_replay.py">Executable law</a></p></details>'''


def list_shrink_laws(data):
    sections = []
    for name, steps, size, title, description in [
        ('precision', ['raw','rounded','short','filtered','replay','repair'], 66,
         'Can rounding a signed sum change the failure?',
         'Add 288230376151711745 and −576460752303423488. Their sum is one above '
         '−2⁵⁸. Transfer the total to the second coordinate. The recording still fails '
         'at the exact sum, but passes when the target is rounded down to −2⁵⁸. '
         'Rounding inside the reducer changed all twelve full searches on the first seed.'),
        ('passes', ['sign','inspect','replay','repair'], 34,
         'Which coordinate changes first?',
         'A successful sign flip from [−1, 3] to [1, 3] can immediately reduce both '
         'coordinates to [0, 2]. A stalled search at [−5, 8] instead inspects [−4, 8] '
         'before adopting [−4, 7]. Delaying the offset changes one sign trace. '
         'Skipping inspection changes all six inspection traces in the first batch.'),
        ('relax', ['relax','replay','refilter','repair'], 72,
         'Can the same pair fail, be rejected and pass?',
         'Drop the even-sum requirement while failing from −7 through −5. The search '
         'moves from [0, −6] to [0, −5]. Replay the nearer pair, restore the filter, '
         'then require exactly −6 without a filter. The three verdicts use identical choices.'),
        ('signed', ['raw','short','filtered','wide','replay','repair'], 108,
         'Can a negative pair transfer its entire sum?',
         'Draw twice from −9 through 9. At seed 0 the seventh pair [−3, −3] shrinks to '
         '[0, −6]. Keeping even sums and widening failure to −7 through −5 preserves '
         'the attempts because both odd neighbours are rejected. With one extra draw, '
         'target 14 instead. The right bound now stops transfer at [5, 9].'),
        ('singleton', ['scalar','single','unbox','box','repair'], 90,
         'Does wrapping an integer change its recording?',
         'With seed 0, keep even integers from −100 through 100 and fail at −9 or below. '
         'The scalar −32 and the list [−32] take the same steps to −10. Both recordings '
         'contain one integer. Move the cutoff to −11 and the same recording passes.'),
        ('stalled', ['scalar','single','unbox','box','repair','nearer'], 42,
         'Can a smaller failure survive replay?',
         'Seed 134 reaches 483 when only multiples of three count and failure starts at 127. '
         'The search stops there. Record 129 separately, then replay it under the original '
         'bounds. It fails too. Three searches on the first seed and four on the second '
         'show this gap between a search result and the nearest failing multiple.'),
        ('health', ['strict','late','partial','empty','replay','repair','blocked'], 77,
         'Can a health check hide a shrinking failure?',
         'Keep sums divisible by 149. After one valid pair and 50 rejections the default '
         'check stops. Suppression reaches [94, 55] at draw 76 and reduces it to [22, 127]. '
         'With divisor 255, a single valid pair leads to a pass after 560 calls. Raising '
         'the lower bound to one leaves no valid pair and stops after 459 calls. The last '
         'column checks variable lists where the filter rejects every sum in the failure window.'),
        ('pair', ['raw','short','filtered','replay','repair'], 93,
         'How many pairs count toward the failure budget?',
         'Seed 0 reaches [8, 8] on draw eight. Three earlier sums were odd. Keeping only '
         'even sums makes this the fifth valid draw. Four valid draws pass. Both searches '
         'reduce the pair to [7, 9]. Disabling redistribution changed nine of ten searches '
         'in each of the raw and filtered columns.'),
        ('filtered', ['exact','widen','replay','repair'], 58,
         'Which comes first, the sum filter or the failure window?',
         'Keep multiples of three and fail at nine. Widen the window to seven through eleven. '
         'The search still rejects [4, 3, 0, 0]. It shrinks [4, 3, 0, 2] to [2, 7] in both runs. '
         'Checking the window first changed all eight widened searches and left each exact '
         'window unchanged.'),
        ('transfer', ['pair','pair_replay','pair_repair','grow','grow_replay','grow_repair'], 88,
         'Can equal minima hide different interruptions?',
         'Seed 1 starts with [4, 6]. For sums from 9 through 12, both a fixed pair and a list '
         'of two or three elements shrink to [2, 7]. The pair interrupts twice and the list '
         '38 times. Dropping repeated partial callbacks changes all eight variable searches '
         'on the first seed. The pair histories still match.'),
        ('cap', ['interrupt','complete','repair'], 41,
         'What happens when a tape ends just before a forced stop?',
         'After two elements a shrink attempt runs out of choices before the final flag. '
         'Explicit replay of those same choices supplies the forced stop. Raising the '
         'threshold by one makes that recording pass. Supplying the flag during shrinking '
         'changes all eight searches on the first seed.'),
    ]:
        count = {'precision': 6, 'passes': 6, 'relax': 10, 'signed': 10, 'pair': 10, 'health': 6, 'singleton': 10, 'stalled': (3, 4)}.get(name, 8)
        executions = sum(count) if isinstance(count, tuple) else 2*count
        slug = {'precision': 'signed-pair-precision', 'passes': 'signed-pair-passes', 'relax': 'signed-pair-relax', 'signed': 'signed-pair-history', 'filtered': 'filtered-transfer-history', 'pair': 'pair-filter-history',
                'health': 'pair-health-history', 'singleton': 'singleton-history',
                'stalled': 'singleton-stalled'}.get(
            name, f'list-{name}-history')
        earlier = ('C previously returned errors on all three search steps.' if name == 'precision'
                   else 'C previously rejected both searches. Five other paths diverged on '
                   'seven searches.' if name == 'passes'
                   else 'All seven workers expose rejected callbacks on request. '
                   'Public Python reports nonreproduction for both rejection and repair.'
                   if name == 'relax' else 'C and Lua now match all six steps.' if name == 'signed'
                   else 'C, Java and Kotlin rejected singleton searches. Racket stopped early and '
                   'Python added list flags to shrink attempts.' if name in ('singleton', 'stalled')
                   else 'C and Java previously returned errors on empty and blocked runs.' if name == 'health'
                   else 'C previously returned errors on raw, short and filtered runs.' if name == 'pair'
                   else 'Java and Lua previously returned errors on both searches.' if name == 'filtered'
                   else 'Kotlin and Lua previously returned errors on the searches.')
        rerun = '' if name not in ('cap', 'transfer', 'signed') else (
            f' · <a href="{BLOB}/properties/reports/lua-{slug}.json">Lua rerun</a>'
            f' · <a href="{BLOB}/properties/reports/lua-{slug}-fresh.json">Lua fresh</a>')
        if name == 'passes':
            rerun = (f' · <a href="{BLOB}/properties/reports/list-passes-public-before.json">Earlier Python calls</a>'
                     f' · <a href="{BLOB}/properties/reports/signed-pair-pass-recheck.json">Sweep replay</a>')
        if name == 'relax':
            rerun = (f' · <a href="{BLOB}/properties/reports/{slug}-observed.json">Rejection rerun</a>'
                     f' · <a href="{BLOB}/properties/reports/{slug}-observed-fresh.json">Rejection fresh</a>')
        if name in ('passes', 'relax', 'signed'):
            rerun += (f' · <a href="{BLOB}/properties/reports/c-{slug}.json">C rerun</a>'
                      f' · <a href="{BLOB}/properties/reports/c-{slug}-fresh.json">C fresh</a>')
        if name == 'precision':
            rerun = f' · <a href="{BLOB}/properties/reports/signed-pair-precision-recheck.json">Sweep replay</a>'
        if name == 'health':
            rerun = f"""</p><p>Signed windows in C and Java · each path moved from
            <a href="{BLOB}/properties/reports/pair-filter-edges-before.json">0/16</a> to
            <a href="{BLOB}/properties/reports/pair-filter-edges.json">16/16</a> between
            multiples. Including the left or right multiple still gives 16 unsupported
            requests per side and path. <a href="{BLOB}/properties/pair_filter_edges.py">Endpoint law</a>"""
        control_result = ('exposes all ten rejected events mislabeled as passes' if name == 'relax'
                          else 'preserves all replay results')
        matched, rows, code = history_results(data, slug, count, steps)
        headers = ''.join(f'<th>{esc(s.replace("_", " "))}</th>' for s in steps)
        public = []
        for suffix in ('', '-fresh'):
            file = f'properties/reports/list-{name}-public{suffix}.json'
            batch = json.loads((ROOT / file).read_text())
            groups = batch['subsets']
            require(set(groups) == set(steps), f'Missing {name} callbacks')
            cells = ''.join(f'<td>{groups[s]["exact"]}/{groups[s]["total"]}</td>' for s in steps)
            public.append(f'<tr><th><a href="{BLOB}/{file}">{batch["seed"]}</a></th>{cells}</tr>')
        sections.append(f'''<details class="prose" id="{slug}">
        <summary>{title} · {matched} of {len(rows)} paths matched every step</summary>
        <p>{description}</p><h3>Native worker traces</h3>
        <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
        <p>Each column counts {executions} executions. The two batches contain {size} distinct requests per
        path outside the ranking. {earlier} The <a href="{BLOB}/properties/reports/{slug}-control.json">control</a>
        {control_result}.</p><p>{history_links(slug, 'Worker reports')}{rerun}</p>
        <h3>Original and native Python public calls</h3>
        <table><thead><tr><th>Seed</th>{headers}</tr></thead><tbody>{''.join(public)}</tbody></table>
        <p>Compare callback entries, delivered values and exception outcomes on the same inputs.
        Each batch counts repeated requests once.</p>
        <details><summary>Read the executable law</summary>{code}</details></details>''')
    return ''.join(sections)


def nested_marker_law(data):
    steps = ['prefix', 'extended', 'nested', 'replace', 'project', 'repair']
    matched, rows, code = history_results(data, 'nested-marker-history', 10, steps)
    headers = ''.join(f'<th>{s}</th>' for s in steps)
    return f'''<details class="prose" id="nested-marker-history">
    <summary>Does a forced stop consume a slot? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Fill the first row, stop another early and draw an integer after the rows.
    Replace the first required continuation with false and its forced stop with an integer.
    Replay must still reproduce the siblings and the trailing integer. Extract the first
    row and raise its failure threshold by one to check the passing callback.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>Each cell counts exact matches in 20 executions. The two seeds cover 114 distinct
    requests per path outside the ranking. Racket previously rejected all ten edited tapes.
    The <a href="{BLOB}/properties/reports/nested-marker-history-control.json">high byte mutation</a>
    changed both generation schedules and preserved all four replay checks.</p>
    <p>{history_links('nested-marker-history', 'All six paths')}</p>
    <p>On the separate <a href="#variable-markers">single list checks</a>, Kotlin previously
    had 288 differences and 144 untested probes. Both reruns matched 432 of 432.
    {history_links('kotlin-variable-markers', 'Kotlin')}</p>
    <details><summary>Read the executable law</summary>{code}</details></details>'''


def list_filter_laws(data):
    sections = []
    for slug, count, steps, title, description, reports in [
        ('list-total', 6, 'window multiple repair retune oversized cancel marked cut',
         'Does the filter see the whole sum?',
         'Record a wide prefix followed by its inverse. Cut the tape, move the failure window '
         'and change the divisor. Even a prefix of 2⁶⁴ must reject before cancellation. '
         'Seed zero repeats one history. The two main runs cover 96 distinct requests.',
         [('-before','Before'),('-before-fresh','Before second seed'),('-before-edge','Before zero'),
          ('-edge','Seed zero'),('-public-edge','Python zero'),('-control-c','C mutation'),
          ('-control-lua','Lua mutation'),('-replay','Archive replay')]),
        ('list-order', 6, 'grouped paired wide zero repair stop force recover',
         'Can two lists with equal totals disagree after a cut?',
         'Group terms by sign or interleave inverse pairs. After two choices only the paired '
         'tape sums to zero. Raising the minimum can also force a list past a recorded stop. '
         'Recover checks a valid replay on both sides of a short tape in one worker. '
         'This protocol check has no public callback score.',
         [('-edge','Seed zero'),('-public-edge','Python zero'),('-control-c','Reversed C values')]),
        ('list-late-health', 5, 'gate copies suppress early resume tighten',
         'Can rejection fifty occur after the health check ends?',
         'At callback 59 one seed reaches valid case ten and another reaches rejection fifty. '
         'Only the first keeps running without suppression. Two rejected edits must use the '
         'same donor. The batches cover 50 distinct requests. Ada, COBOL and Fortran refused all.',
         [('-control-early','Close at nine'),('-control-late','Close at eleven'),
          ('-control-abort','Abort on rejection')]),
        ('list-copy-budget', 2, 'pair-single pair-ten pair-next pair-extend pair-shadow '
         'four-single four-ten four-next four-extend four-shadow',
         'When can a repeated list count toward the budget?',
         'At ten valid pairs the two elements agree. Copy attempts consume randomness '
         'without issuing a duplicate callback. For four elements, two changes to the '
         'same donor can be followed by a fresh draw repeating one of them. The shadow '
         'filter rejects everything and never reaches ten valid cases. Ada, COBOL and '
         'Fortran refused these programs.',
         [('-before','Before'),('-before-fresh','Before second seed'),('-before-edge','Before zero'),
          ('-edge','Seed zero'),('-public-edge','Python zero'),('-control-disabled','No copies'),
          ('-control-uncached','No cache')]),
        ('list-total-budget', 4, 'health exhaust release',
         'Can the same paths generate wide lists?',
         'An impossible divisor stops generation after 50 rejections or 459 with suppression. '
         'The exact magnitude releases the budget. Ada, Fortran and COBOL refused '
         'all 24 generation requests. Pascal now matches all 24.', []),
    ]:
        steps = steps.split()
        matched, rows, code = history_results(data, slug, count, steps,
                                             has_before=slug in ('list-total','list-copy-budget'))
        headers = ''.join(f'<th>{step}</th>' for step in steps)
        public = [s for s in steps if s != 'recover']
        public_headers = ''.join(f'<th>{step}</th>' for step in public)
        links = ' · '.join(f'<a href="{BLOB}/properties/reports/{slug}{suffix}.json">{label}</a>'
                           for suffix,label in [('', 'First'),('-fresh','Fresh'),*reports])
        if slug=='list-total-budget':
            links += ' · ' + ' · '.join(f'<a href="{BLOB}/properties/reports/pascal-list-{name}.json">{name}</a>'
                                        for name in ('total-budget','total-budget-fresh','random'))
        sections.append(f'''<details class="prose" id="{slug}">
        <summary>{title} · {len(steps)} subsets · {matched} of {len(rows)} paths matched every step</summary>
        <p>{description}</p><p>Exact native results out of {2*count} per step, outside the ranking.</p>
        <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
        <p>{links}</p><p>Original and native Python callback matches out of {count} per seed.</p>
        <table><thead><tr><th>Seed</th>{public_headers}</tr></thead>
        <tbody>{public_product_rows(slug, public, count)}</tbody></table>
        <details><summary>Read the executable law</summary>{code}</details></details>''')
    for slug, steps, title, explanation in [
        ('list-exhaustion', ['health', 'exhaust', 'release'],
         'When should an impossible sum filter stop?',
         'Positive elements cannot sum to a multiple of one more than the maximum possible total. '
         'The health check stops at rejection 50. With suppression the same prefix extends to 459 '
         'rejections. Dividing by one lets every case pass. Two seeds share three requests and '
         'cover 33 distinct inputs. C originally rejected all three operations.'),
        ('list-precision-filter', ['accept', 'thirds'],
         'Can a list sum overflow before the filter runs?',
         'Take the six precision shapes from the matrix and run each for eleven valid cases. '
         'Accept every sum, then require divisibility by three. Four copies of −2⁶² sum to −2⁶⁴. '
         'Wrapping to zero changes rejection to acceptance. C originally rejected three shapes. '
         'Lua returned a different verdict on those three. Two seed schedules cover 24 distinct inputs.'),
    ]:
        matched, rows, code = history_results(data, slug, 6, steps)
        headers = ''.join(f'<th>{step}</th>' for step in steps)
        links = ''.join(f'<a href="{BLOB}/properties/reports/{slug}{suffix}.json">{label}</a> '
                        for suffix, label in [('-before', 'Before'), ('', 'Recheck'), ('-fresh', 'Fresh')])
        sections.append(f'''<details class="prose" id="{slug}">
        <summary>{title} · {matched} of {len(rows)} paths matched every step</summary>
        <p>{explanation}</p>
        <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
        <p>Each cell counts exact matches out of twelve trials against the pinned Python oracle.
        The table covers {len(rows)} measured paths and contributes no ranking points.</p>
        <p>{links} · {history_links("kotlin-"+slug, "Kotlin")} · {history_links("cpp-"+slug,"C++")}
        · {history_links("pascal-"+slug,"Pascal")}
        · <a href="{BLOB}/properties/reports/pascal-{slug}-before-fresh.json">Pascal before second seed</a>
        · <a href="{BLOB}/properties/reports/cpp-{slug}-before-fresh.json">C++ before second seed</a></p>
        <details><summary>Read the executable law</summary>{code}</details></details>''')
    return ''.join(sections)


def list_schedule_law(data):
    steps = 'fixed variable filtered full cut reopen repair omit'.split()
    matched, rows, code = history_results(data, 'list-schedule', 12, steps)
    headers = ''.join(f'<th>{s}</th>' for s in steps)
    return f'''<details class="prose" id="list-schedule">
    <summary>Which list choices consume randomness? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Draw a fixed list and let another grow beyond the required prefix.
    Their first ten prefixes must agree. Reject sums that miss a multiple
    and count only valid cases toward the budget. Compare every subsequent
    callback, including copied spans, against the pinned Python oracle.</p>
    <p>Replay a full list, cut the maximum to the required prefix, then
    reopen it. The recorded stop must survive. Raise the failure threshold
    by one and replay again. Finally omit the forced terminal marker
    and require the worker to reconstruct it.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>Each cell counts exact matches in 24 trials across two seeds.
    The batches share one history and contain 184 distinct requests.
    C originally returned errors throughout. The table includes its later rerun. These checks leave matrix
    scores unchanged. The table covers {len(rows)} paths.</p>
    <p><a href="{BLOB}/properties/reports/list-schedule-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/list-schedule-raw.json">Intermediate Lua writer</a> ·
    <a href="{BLOB}/properties/reports/list-schedule.json">Recheck</a> ·
    <a href="{BLOB}/properties/reports/list-schedule-fresh.json">Fresh</a> ·
    {history_links("kotlin-list-schedule", "Kotlin")} ·
    {history_links("pascal-list-schedule", "Pascal")} ·
    <a href="{BLOB}/properties/reports/pascal-list-schedule-before-fresh.json">Pascal before second seed</a> ·
    <a href="{BLOB}/properties/reports/c-list-schedule.json">C recheck</a> ·
    <a href="{BLOB}/properties/reports/c-list-schedule-fresh.json">C fresh</a> ·
    <a href="{BLOB}/properties/reports/list-matrix-regressions.json">Earlier trace differences</a></p>
    <details><summary>Read the executable law</summary>{code}</details></details>'''


def distant_history_law(data):
    steps = [f'{side}_{bits}{suffix}' for side in ('lower', 'upper')
             for bits in (128, 190) for suffix in ('', '_replay', '_repair')]
    matched, rows, code = history_results(data, 'distant-history', 16, steps)
    headers = ''.join(f'<th>{esc(step.replace("_", " "))}</th>' for step in steps)
    return f'''<details class="prose" id="distant-history">
    <summary>Can a 24-byte choice shrink to distance two? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Move the origin from 2¹²⁸ + 1 to 2¹⁹⁰ + 1. Reflect the interval and repeat.
    The <a href="#anchored-history">distance search</a> must keep every filtered attempt
    in order. The recording must contain the original integer. Raising the threshold
    changes the verdict on the same bytes.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>Each cell counts exact matches in 32 executions. The two seeds cover 372 distinct
    requests per path outside the ranking. Lua returned errors throughout.
    <a href="{BLOB}/properties/reports/distant-history-control.json">Truncating the origin</a>
    changed every search but left 128 replays intact on the first seed.</p>
    <p>{history_links('distant-history', 'All six paths')}</p>
    <details><summary>Read the placement and recording checks</summary>{code}</details></details>'''


def signed_tie_law(data):
    steps = ['positive', 'negative', 'exclude', 'replay', 'repair', 'opposite']
    matched, rows, code = history_results(data, 'signed-tie-history', 12, steps)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    directory = ROOT / 'properties/reports'
    callbacks = []
    for suffix in ('', '-fresh'):
        path = directory / f'signed-tie-public{suffix}.json'
        batch = json.loads(path.read_text())
        groups = batch['subsets']
        require(set(groups) == set(steps) and all(g['total'] == 12 for g in groups.values()),
                'Missing signed tie callbacks')
        cells = ''.join(f'<td>{groups[step]["exact"]}</td>' for step in steps)
        callbacks.append(f'<tr><th><a href="{BLOB}/properties/reports/{path.name}">{batch["seed"]}</a></th>{cells}</tr>')
    return f'''<details class="prose" id="signed-tie-history">
    <summary>Which sign wins a tie? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Keep integers four away from a multiple of eight. Both −4 and 4 fail.
    Starting at −92, the search accepts 92, 28, 12 and 4. Negating the displayed
    reading keeps that sequence. Exclude positive raw choices and the same start
    shrinks to −4. Replaying the earlier 4 must now pass.</p>
    <h3>Native worker traces</h3>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>Each cell counts matches out of 24. The seeds cover 144 distinct requests per
    path outside the ranking. A <a href="{BLOB}/properties/reports/signed-tie-history-control.json">reversed tie preference</a>
    changed all 36 searches and preserved all 36 replays on the first seed.</p>
    <p>{history_links('signed-tie-history', 'Native reports')} ·
    {history_links('cobol-signed-tie-history', 'COBOL')}</p>
    <h3>Original and native Python public calls</h3>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead><tbody>{''.join(callbacks)}</tbody></table>
    <p>Each cell counts matching callback sequences and exception outcomes out of twelve.
    A repaired recording runs four times before the API reports that it could not reproduce
    the failure. These comparisons reuse the same inputs.</p>
    <details><summary>Read the law and independent minimum check</summary>{code}</details></details>'''


def anchored_history_law(data):
    directory = ROOT / 'properties/reports'
    steps = [side + shift + suffix for side in ('lower', 'upper')
             for shift in ('', '_53', '_60') for suffix in ('', '_replay', '_repair')]
    matched, rows, code = history_results(data, 'anchored-history', 16, steps)
    batches = [json.loads((directory / f'anchored-history{s}.json').read_text())
               for s in ('-before', '', '-fresh')]
    for batch, suffix in zip(batches, ('-before', '', '-fresh')):
        for key in ('kotlin', 'cobol'):
            extra = json.loads((directory / f'{key}-anchored-history{suffix}.json').read_text())
            require(extra['sha256'] == batch['sha256'], f'Changed {key} distance inputs')
            batch['workers'].update(extra['workers'])
    labels, profiles = worker_labels(data), profile_links(data)
    def table(key):
        body = []
        for step in steps:
            scores = [batch['workers'][key][step]['counts'].get('exact', 0) for batch in batches]
            cells = ''.join(f'<td>{score}</td>' for score in scores)
            body.append(f'<tr><th>{esc(step)}</th>{cells}</tr>')
        return f'''<details><summary>{esc(labels[key])}</summary>
        <p>{worker_link(labels[key], key, profiles)}</p>
        <table><thead><tr><th>Subset</th><th>Before</th><th>Rechecked</th><th>Fresh</th></tr></thead>
        <tbody>{''.join(body)}</tbody></table></details>'''
    return f'''<details class="prose" id="anchored-history">
    <summary>Can a filter move the smallest failure away from zero? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Draw from 1 through 25 and subtract one. Discard odd distances and fail
    at two or more. Seed zero and four valid cases reach 17. The reducer keeps
    9, 5 and finally 3. Reflect the interval and measure from −1 instead.
    The first failure is −9 and the last is −3.</p>
    <p>Move the bounds by 2⁵³ and then 2⁶⁰. The two distant searches must
    visit identical distances in order, even where a floating point number
    cannot distinguish neighboring integers. Replay each recording, then
    raise the failure threshold and require a passing callback.</p>
    <p>Each cell counts exact matches out of 16 against the pinned Python oracle.
    The current batches share the first history and cover 558 distinct requests.
    A zero here marks a worker error. COBOL can replay the 2⁵³ shifts but cannot generate either distant interval.
    These supplemental checks do not change the ranking.</p>
    {''.join(table(key) for key in batches[1]['workers'])}
    <p><a href="{BLOB}/properties/reports/anchored-history-before.json">Before Lua reduction</a> ·
    <a href="{BLOB}/properties/reports/anchored-history.json">Same inputs</a> ·
    {history_links("kotlin-anchored-history", "Kotlin")} ·
    {history_links("cobol-anchored-history", "COBOL")} ·
    <a href="{BLOB}/properties/reports/anchored-history-fresh.json">Fresh inputs</a></p>
    <details><summary>Read the executable law</summary>{code}</details></details>'''


def product_reports(slug):
    return ' · '.join(
        f'<a href="{BLOB}/properties/reports/go-ts-{slug}{tag}.json">{label}</a>'
        for tag, label in [('-before', 'Go and TypeScript before'), ('', 'rerun'), ('-fresh', 'fresh')])


def product_updates():
    yield 'cpp', {'cpp','cpp-adapted'}, ('list-exhaustion','list-precision-filter')
    retained = ('flag-runs', 'flag-errors', 'forced-product', 'wide-flag-runs',
                'projection-edges', 'projection-release', 'giant-copy', 'giant-copy-edge')
    yield 'kotlin', {'kotlin'}, ('giant-copy','giant-copy-edge','giant-translation','giant-boundary')
    yield 'inner', {'ada','cpp','cpp-adapted'}, retained
    retained += ('inner-prefix','inner-prefix-edge')
    yield 'pascal', {'pascal'}, retained
    yield 'fortran', {'fortran'}, retained+('flag-release','flag-release-edge','flag-chain')


def extend_products(batch, slug, suffix):
    for prefix, paths, laws in product_updates():
        if slug not in laws:
            continue
        path = ROOT / f'properties/reports/{prefix}-{slug}{suffix}.json'
        update = json.loads(path.read_text())
        digest = 'parent_sha256' if slug == 'flag-chain' else 'sha256'
        require(all(batch[k] == update[k] for k in (digest,'examples','seed','hegeltest','libhegel'))
                and set(update['workers']) == paths, f'Changed transfer inputs in {path}')
        overlap = batch['workers'].keys() & paths
        replace = slug.startswith(('giant-','inner-prefix','flag-release','flag-chain'))
        require(overlap == (paths if replace else set()), f'Unexpected overlapping paths for {slug}')
        batch['workers'].update(update['workers'])
    if slug not in ('flag-runs', 'flag-errors', 'forced-product'):
        return
    update = json.loads((ROOT / f'properties/reports/go-ts-{slug}{suffix}.json').read_text())
    require(all(batch[k] == update[k] for k in ('sha256', 'examples', 'seed', 'hegeltest', 'libhegel'))
            and set(update['workers']) == {'go', 'typescript'}
            and not batch['workers'].keys() & update['workers'].keys(),
            f'Changed replay cohort for {slug}')
    batch['workers'].update(update['workers'])


def projection_law(data):
    steps = ['zero', 'borrow', 'plain', 'tag', 'cross', 'carry']
    matched, rows, code = history_results(data, 'projection-edges', 12, steps)
    headers = ''.join(f'<th>{step.title()}</th>' for step in steps)
    calls = public_product_rows('projection-edges', steps, 12)
    generation = public_product_rows('projection-release', ['release'], 12)
    releases = []
    for seed in (1500011, 1500187):
        name = f'projection-release-{seed}.json'
        batch = json.loads((ROOT / 'properties/reports' / name).read_text())
        size = len(batch['examples'])
        total = sum(row['budget'] for row in batch['examples'])
        extend_products(batch, 'projection-release', '' if seed == 1500011 else '-fresh')
        require(batch['seed'] == seed and size == 12 and len(batch['workers']) == len(rows)
                and all(g == {'release': {'counts': {'exact': size}}}
                        for g in batch['workers'].values()), f'Changed release results for {seed}')
        releases.append(f'<a href="{BLOB}/properties/reports/{name}">{total} callbacks</a>')
    return f'''<details class="prose" id="projection-edges">
    <summary>Can a 1,024-bit scale cancel to −1? · {matched} of {len(rows)} paths matched</summary>
    <p>Each cell counts exact events and recording bytes out of 24. Change the offset
    to reach zero, −1, the largest plain positive integer, the first negative tag,
    the first positive tag or a large negative power of two. Borrow and Cross
    lower the upper bound by one, so both must pass.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('projection-edges', 'Native reports')} ·
    <a href="findings.html#F322">One-slot reductions</a> ·
    <a href="{BLOB}/properties/reports/projection-edges-control.json">Carry and tag mutations</a></p>
    <h3>Original and native Python public replay</h3>
    <p>Each cell counts matching callback sequences and outcomes on twelve of the same inputs.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead><tbody>{calls}</tbody></table>
    <h3>Generation with the same maps</h3>
    <p>Each of the {len(rows)} paths matched the two twelve-program runs with
    {' and '.join(releases)}.
    The original and native Python comparison below counts matching callback sequences out of twelve per seed.</p>
    <table><thead><tr><th>Seed</th><th>Release</th></tr></thead><tbody>{generation}</tbody></table>
    <p>In a <a href="{BLOB}/properties/reports/projection-side.json">separate sample</a>
    C matched 319 distinct inputs. COBOL matched 261 and rejected 58 outside its scalar range.</p>
    {code}</details>'''


def wide_flag_law(data):
    steps = ['below', 'positive', 'negative', 'neighbor', 'cancel']
    matched, rows, code = history_results(data, 'wide-flag-runs', 12, steps)
    headers = ''.join(f'<th>{step.title()}</th>' for step in steps)
    calls = public_product_rows('wide-flag-runs', steps, 12)
    updates = ' · '.join(
        f'<a href="{BLOB}/properties/reports/{key}-wide-flag-runs{suffix}.json">{label} {name}</a>'
        for key, label in [('lua', 'Lua'), ('c', 'C'), ('cobol', 'COBOL')]
        for suffix, name in [('', 'first'), ('-fresh', 'fresh')])
    return f'''<details class="prose" id="wide-flag-runs">
    <summary>Does one unit still change the verdict at 2²⁰⁰? · {matched} of {len(rows)} paths matched</summary>
    <p>Keep the raw choices from an <a href="#flag-runs">adjacent flag program</a>.
    Map the integer to one below a power of two, the power itself, then its negative.
    Neighbor lowers the upper limit by one. Cancel multiplies by a large coefficient
    before adding an offset that brings the result back to the campaign seed.</p>
    <p>Each cell counts exact events and bytes out of 24. The
    <a href="{BLOB}/properties/reports/wide-flag-positions-before.json">earlier errors</a>
    included all 200-bit inputs in C. COBOL handled only the 53-bit rows except Cancel.
    The table uses the Lua, C and COBOL reruns after their arithmetic repairs.</p>
    <p>{updates}</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('wide-flag-runs', 'Native reports')} ·
    <a href="{BLOB}/properties/reports/wide-flag-runs-control.json">Rounding and narrowing controls</a> ·
    <a href="{BLOB}/properties/reports/wide-flag-minimum.json">One-slot reductions</a> ·
    <a href="{BLOB}/properties/reports/wide-flag-positions.json">Failure positions</a></p>
    <h3>Original and native Python public replay</h3>
    <p>Each cell counts callback sequences and outcomes out of twelve. These are the same inputs.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead><tbody>{calls}</tbody></table>
    <h3>Generation checks</h3>
    <p>Go, Kotlin and TypeScript matched <a href="{BLOB}/properties/reports/wide-flag-side.json">223 distinct programs</a>.
    The overlapping <a href="{BLOB}/properties/reports/lua-wide-pools.json">Lua comparison</a>
    went from 763 to 791 matches across 790 distinct programs. The
    <a href="{BLOB}/properties/reports/lua-pool-minimum.json">one-draw case</a>
    exposes a duplicated landmark. Lua also matched
    <a href="{BLOB}/properties/reports/lua-pool-fresh.json">96 fresh programs</a>.
    No ranking totals change.</p>
    <details><summary>Read the wide projection law</summary>{code}</details></details>'''


def public_product_rows(slug, steps, count):
    calls = []
    for suffix in ('', '-fresh'):
        name = f'{slug}-public{suffix}.json'
        batch = json.loads((ROOT / 'properties/reports' / name).read_text())
        groups = batch['subsets']
        require(set(groups) == set(steps) and all(g['total'] == count for g in groups.values()),
                f'Incomplete {slug} callbacks')
        cells = ''.join(f'<td>{groups[step]["exact"]}</td>' for step in steps)
        calls.append(f'<tr><th><a href="{BLOB}/properties/reports/{name}">{batch["seed"]}</a></th>{cells}</tr>')
    return ''.join(calls)


def flag_error_table(data):
    steps = ['missing-bit', 'missing-int', 'integer-as-bit', 'bit-as-int']
    labels, profiles = worker_labels(data), profile_links(data)
    runs = []
    for suffix in ('', '-fresh'):
        root = ROOT / 'properties/reports'
        parent = json.loads((root / f'flag-runs{suffix}.json').read_text())
        batch = json.loads((root / f'flag-errors{suffix}.json').read_text())
        extend_products(parent, 'flag-runs', suffix)
        extend_products(batch, 'flag-errors', suffix)
        require(batch['parent_sha256'] == parent['sha256'] and
                batch['workers'].keys() == parent['workers'].keys(), 'Different edited flag cohort')
        runs.append(batch['workers'])
    rows = []
    for key in sorted(runs[0], key=labels.get):
        require(all(set(r[key]) == set(steps) and all(sum(g['counts'].values()) == 12
                    for g in r[key].values()) for r in runs), 'Incomplete edited flag report')
        scores = [sum(r[key][s]['counts'].get('refused', 0) for r in runs) for s in steps]
        cells = ''.join(f'<td>{score}</td>' for score in scores)
        rows.append(f'<tr><th>{worker_link(labels[key], key, profiles)}</th>{cells}</tr>')
    return f'''<h3>Missing or mistyped ordinary slots</h3>
    <p>Each cell counts refusals out of 24. The full recording must first match the expected
    event and bytes. A failed control earns zero. The error text is outside this check.</p>
    <table><thead><tr><th>Path</th><th>Missing flag</th><th>Missing integer</th>
    <th>Integer as flag</th><th>Flag as integer</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/flag_errors.py">Edited recording law</a> ·
    <a href="{BLOB}/properties/reports/flag-errors.json">First seed</a> ·
    <a href="{BLOB}/properties/reports/flag-errors-fresh.json">Fresh seed</a> ·
    <a href="{BLOB}/properties/reports/flag-errors-control.json">Unsupported worker and type mutation</a> ·
    <a href="{BLOB}/properties/reports/go-ts-flag-errors.json">Go and TypeScript</a> ·
    <a href="{BLOB}/properties/reports/go-ts-flag-errors-fresh.json">fresh</a></p>'''


def flag_runs_law(data):
    steps = ['replace', 'append', 'inside', 'prefix', 'longer']
    matched, rows, code = history_results(data, 'flag-runs', 12, steps)
    headers = ''.join(f'<th>{step.title()}</th>' for step in steps)
    calls = public_product_rows('flag-runs', steps, 12)
    return f'''<details class="prose" id="flag-runs">
    <summary>Where does the next ordinary draw land? · {matched} of {len(rows)} paths matched</summary>
    <p>Put a stored Boolean and a mapped integer between two runs of alternating forced flags.
    Replace consumes integers in the first run. Append omits the entire final run.
    Both must return the same choices and recording. Inside lowers an upper bound at the
    mapped integer. Prefix shortens the upper bound. Longer extends the lower bound.</p>
    <p>Each cell counts exact events and bytes out of 24. COBOL originally returned
    errors throughout. These 120 distinct requests add no ranking points.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('flag-runs', 'Native reports')} · {product_reports('flag-runs')}</p>
    <p>The <a href="{BLOB}/properties/reports/flag-runs-initial.json">first four subsets</a>
    <a href="{BLOB}/properties/reports/flag-runs-escape.json">missed a defect</a>.
    Treating a shorter draw as equal to a longer bound changed none of the 48 verdicts.
    Longer caught all twelve in the <a href="{BLOB}/properties/reports/flag-runs-control.json">expanded controls</a>.
    Stopping one forced slot early still breaks Append and Inside.</p>
    <h3>Original and native Python public replay</h3>
    <p>Each cell counts callback sequences and outcomes out of twelve on the same requests.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead><tbody>{calls}</tbody></table>
    {flag_error_table(data)}
    <details><summary>Read the adjacent flag law</summary>{code}</details></details>'''


def forced_product_law(data):
    steps = 'original swap retype cut extend exact repair longer'.split()
    matched, rows, code = history_results(data, 'forced-product', 10, steps)
    headers = ''.join(f'<th>{step.title()}</th>' for step in steps)
    calls = public_product_rows('forced-product', steps, 10)
    return f'''<details class="prose" id="forced-product">
    <summary>Can a forced flag replace a saved integer? · {matched} of {len(rows)} paths matched</summary>
    <p>Replay [5, 6] as a guaranteed true followed by an integer from 1 through 9.
    The second draw must still return 6. With only [5] the second draw fails.
    An absent forced tail, by contrast, can be reconstructed.</p>
    <p>Start with the eleventh tape from a <a href="#diffuse-copy">block transfer</a>.
    Swap reverses both probabilities. Retype puts integers in those slots.
    Cut drops a suffix and Extend supplies a shorter tape for the same projection.
    Exact checks equal bounds. Repair lowers the upper endpoint by one.
    Longer extends the lower bound by an empty tuple.</p>
    <p>Each cell counts exact worker events and canonical bytes out of twenty.
    Originally eight workers matched Original alone. C and COBOL returned errors
    throughout. The table uses the COBOL reruns on the
    <a href="{BLOB}/properties/reports/cobol-forced-product.json">same inputs</a> and
    <a href="{BLOB}/properties/reports/cobol-forced-product-fresh.json">fresh inputs</a>.
    The <a href="{BLOB}/properties/reports/cobol-forced-product-mapped.json">COBOL historical recheck</a>
    also matched all 232 steps.
    These 160 requests add no ranking points.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('forced-product', 'Native reports')} · {product_reports('forced-product')} ·
    <a href="{BLOB}/properties/reports/go-ts-mapped-replay-before.json">Mapped histories before</a> ·
    <a href="{BLOB}/properties/reports/go-ts-mapped-replay.json">after</a> ·
    <a href="{BLOB}/properties/reports/forced-product-control.json">Two C mutations</a> ·
    <a href="{BLOB}/properties/reports/forced-product-mapped.json">29 historical programs</a> ·
    <a href="{BLOB}/properties/reports/forced-side.json">128 generation requests matched on all eight paths</a></p>
    <h3>Original and native Python public replay</h3>
    <p>Each cell counts callback sequences and outcomes out of ten on those same inputs.
    The pinned writer supplies the expected recording separately.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead><tbody>{calls}</tbody></table>
    <details><summary>Read the replay law</summary>{code}</details></details>'''


def diffuse_copy_law(data):
    steps = ['cut', 'copy', 'constant', 'flat']
    matched, rows, code = history_results(data, 'diffuse-copy', 10, steps)
    headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
    calls = []
    for suffix in ('', '-fresh'):
        name = f'diffuse-copy-public{suffix}.json'
        batch = json.loads((ROOT / 'properties/reports' / name).read_text())
        groups = batch['subsets']
        require(set(groups) == set(steps) and all(g['total'] == 10 for g in groups.values()),
                'Incomplete product callbacks')
        cells = ''.join(f'<td>{groups[step]["exact"]}</td>' for step in steps)
        calls.append(f'<tr><th><a href="{BLOB}/properties/reports/{name}">{batch["seed"]}</a></th>{cells}</tr>')
    return f'''<details class="prose" id="diffuse-copy">
    <summary>What survives a whole-block copy? · {matched} of {len(rows)} paths matched</summary>
    <p>At seed 1496002 the tenth case has two raw blocks,
    [65535, true, 23] and [65369, false, 254]. On the next call the second
    block starts with 65535. Its flag must still be false. The copied 23
    falls outside 174 through 261, so the sampler uses 175.</p>
    <p>Cut stops after ten cases. Copy runs through the transfer.
    Constant hides the copied integer behind a constant map. Flat removes
    the enclosing blocks while preserving the first ten tapes.
    Each cell counts exact matches out of twenty. The 80 distinct requests
    carry no ranking points. C previously returned errors on all four subsets.
    Kotlin missed seven transfers in both Copy and Constant on the first seed.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('diffuse-copy', 'Native reports')} ·
    <a href="{BLOB}/properties/reports/diffuse-copy-control.json">Forced flag and interval controls</a> ·
    <a href="{BLOB}/properties/reports/product-copy-minimum-recheck.json">Reduced Kotlin regression</a> ·
    <a href="{BLOB}/properties/reports/product-copy-recheck.json">514 historical cases</a></p>
    <h3>Original and native Python public calls</h3>
    <p>Each cell counts matching callback sequences out of ten on the same programs.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead><tbody>{''.join(calls)}</tbody></table>
    <details><summary>Read the transfer law</summary>{code}</details></details>'''


def diffuse_law(data):
    steps = ['absent'] + [side + suffix for side in ('positive', 'negative')
                          for suffix in ('_short', '', '_replay', '_reject', '_repair')]
    matched, rows, code = history_results(data, 'diffuse-history', 10, steps)
    tuples, paths, source = history_results(data, 'diffuse-tuple', 10, ['following', 'nested'])
    def headers(label):
        return (f'<tr><th rowspan="2">{label}</th><th rowspan="2">Absent</th>'
                '<th colspan="5">Positive scale</th><th colspan="5">Negative scale</th></tr><tr>' +
                '<th>Short</th><th>Full</th><th>Replay</th><th>Reject</th><th>Repair</th>' * 2 + '</tr>')
    calls = []
    for suffix in ('', '-fresh'):
        name = f'diffuse-public{suffix}.json'
        batch = json.loads((ROOT / 'properties/reports' / name).read_text())
        groups = batch['subsets']
        require(set(groups) == set(steps) and all(g['total'] == 10 for g in groups.values()),
                'Incomplete diffuse callbacks')
        cells = ''.join(f'<td>{groups[step]["exact"]}</td>' for step in steps)
        calls.append(f'<tr><th><a href="{BLOB}/properties/reports/{name}">{batch["seed"]}</a></th>{cells}</tr>')
    return f'''<details class="prose" id="diffuse-history">
    <summary>Why does lowering the limit by one change a draw by 2,273? · {matched} of {len(rows)} paths matched</summary>
    <p>Draw from 57,344 through 65,535 with seed 300891. At the tenth call the
    sampler selects 65,535 from its pool of large constants. Lower the maximum
    to 65,534 and the pool is empty. The same decision now gives 63,262.
    The absent column counts every call so rejected draws keep their positions.</p>
    <p>With the pool present, run the <a href="#filtered-precision-history">precision law</a>
    in both directions. The minimum needs a third byte to keep the sign positive.
    Each cell counts exact matches out of 20. The 220 distinct native requests
    carry no ranking credit. COBOL previously returned errors on all generation steps.</p>
    <table><thead>{headers('Path')}</thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('diffuse-history', 'Native reports')} ·
    <a href="{BLOB}/properties/reports/diffuse-history-control.json">Omitting the pool</a>
    changed all 20 full searches on the first seed.</p>
    <h3>Original and native Python public calls</h3>
    <p>Each cell counts matching callbacks and outcomes out of ten on the same requests.</p>
    <table><thead>{headers('Seed')}</thead><tbody>{''.join(calls)}</tbody></table>
    <details><summary>Read the scalar law</summary>{code}</details>
    <h3 id="diffuse-tuple">What comes after 65,535? · {tuples} of {len(paths)} paths matched</h3>
    <p>Seed four gives [65535, 71]. A signed 16-bit slot stores −1 instead.
    Skipping the index draw for the single constant changes 71 to 47.
    Nesting the first choice and changing its units must preserve both raw choices.
    Each cell counts matches out of 20. The two batches share the regression,
    leaving 38 distinct requests. C originally returned errors on both subsets.
    The <a href="{BLOB}/properties/reports/c-diffuse-tuple.json">C recheck</a> and
    <a href="{BLOB}/properties/reports/c-diffuse-tuple-fresh.json">fresh batch</a> matched.</p>
    <table><thead><tr><th>Path</th><th>Following</th><th>Nested</th></tr></thead>
    <tbody>{''.join(paths)}</tbody></table>
    <p>{history_links('diffuse-tuple', 'Tuple reports')} ·
    <a href="{BLOB}/properties/reports/diffuse-tuple-control.json">Two controls</a></p>
    <details><summary>Read the tuple law</summary>{source}</details></details>'''


def filtered_precision_law(data):
    slug = 'filtered-precision-history'
    steps = [side + suffix for side in ('positive', 'negative')
             for suffix in ('_short', '', '_replay', '_reject', '_repair')]
    matched, rows, code = history_results(data, slug, 12, steps)
    headers = ('<tr><th rowspan="2">Path</th><th colspan="5">Positive scale</th>'
               '<th colspan="5">Negative scale</th></tr><tr>' +
               '<th>Short</th><th>Full</th><th>Replay</th><th>Reject</th><th>Repair</th>' * 2 + '</tr>')
    calls = []
    for suffix in ('', '-fresh'):
        name = f'filtered-precision-public{suffix}.json'
        batch = json.loads((ROOT / 'properties/reports' / name).read_text())
        groups = batch['subsets']
        require(set(groups) == set(steps) and all(g['total'] == 12 for g in groups.values()),
                'Incomplete precision callbacks')
        cells = ''.join(f'<td>{groups[step]["exact"]}</td>' for step in steps)
        calls.append(f'<tr><th><a href="{BLOB}/properties/reports/{name}">{batch["seed"]}</a></th>{cells}</tr>')
    return f'''<details class="prose" id="{slug}">
    <summary>Does adding one change which readings survive? · {matched} of {len(rows)} paths matched every step</summary>
    <p>The raw choice 3 gives 36028797018963978. Add one to the offset and both
    failure limits. The same recording still falls inside the window, but its
    new reading is odd. Converting to binary64 would erase that distinction.</p>
    <h3>Native traces</h3>
    <p>Each cell counts matches out of 24. Stop one valid draw early, run through
    shrinking, then replay the failure, reject it by changing parity and move
    the limits to make it pass. The 240 distinct requests carry no ranking points.
    COBOL previously returned errors for both searches and the rejected replays.</p>
    <table><thead>{headers}</thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links(slug, "Native reports")} ·
    <a href="{BLOB}/properties/reports/{slug}-control.json">Filtering the raw choice</a>
    changed 24 generation verdicts.</p>
    <h3>Original and native Python public calls</h3>
    <p>Each cell counts matching callback sequences and exception outcomes out of
    twelve on the same requests. Both rejection and repair cause four attempts
    before the public API reports a missed reproduction.</p>
    <table><thead>{headers.replace('Path', 'Seed')}</thead><tbody>{''.join(calls)}</tbody></table>
    <details><summary>Read the precision extension to the filter law</summary>{code}</details></details>'''


def shifted_tail_law(data):
    labels, profiles = worker_labels(data), profile_links(data)
    directory = ROOT / 'properties/reports'
    steps = ['positive_short', 'negative_short', 'positive_long', 'negative_long']

    def table(slug, names, size, refresh=False):
        report = json.loads((directory / f'{slug}.json').read_text())
        paths = report['workers']
        reruns = ['cobol'] + (['kotlin'] if refresh else [])
        for key in reruns:
            update = json.loads((directory / f'{key}-{slug}.json').read_text())
            require(all(update[k] == report[k] for k in ('sha256', 'seed', 'libhegel', 'hegeltest'))
                    and set(update['workers']) == {key}, f'Different {key} schedules in {slug}')
            paths.update(update['workers'])
        rows = []
        for key, groups in paths.items():
            label = ('Kotlin before' if key == 'kotlin-before'
                     else worker_link(labels[key], key, profiles))
            require(set(groups) == set(names) and all(sum(g['counts'].values()) == size
                    for g in groups.values()), f'Incomplete {key} in {slug}')
            cells = ''.join(f'<td>{groups[n]["counts"].get("exact", 0)}</td>' for n in names)
            rows.append(f'<tr><th>{label}</th>{cells}</tr>')
        headers = ''.join(f'<th>{name.replace("_", " ").title()}</th>' for name in names)
        links = f'<a href="{BLOB}/properties/reports/{slug}.json">Seed {report["seed"]}</a>'
        for key in reruns:
            links += f' · <a href="{BLOB}/properties/reports/{key}-{slug}.json">{labels[key]} rerun</a>'
        return f'''<h4>{links}</h4><table><thead><tr><th>Path</th>{headers}</tr></thead>
        <tbody>{''.join(rows)}</tbody></table>'''

    paired = ''.join(table('shifted-tail'+tag, steps, 12, refresh=True)
                     for tag in ['', '-fresh'])
    wider = ''.join(table(f'tail-sweep-{seed}', ['positive', 'negative'], 126)
                    for seed in [1501777, 1501973])
    headers = ''.join(f'<th>{name.replace("_", " ").title()}</th>' for name in steps)
    code = []
    for filename in ['shifted_tail.py', 'tail_sweep.py']:
        source = (ROOT / 'properties' / filename).read_text()
        lines = source.splitlines(keepends=True)
        code.extend(excerpt(lines, node, node.name, filename)
                    for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f'''<details class="prose" id="shifted-tail">
    <summary>When does a signed interval switch to uniform sampling?</summary>
    <p>At ±2⁴⁷ compare intervals of 1,024 and 65,536 values.
    Each cell counts exact traces out of twelve. The two runs share four
    inputs, leaving 92 distinct programs.
    <a href="findings.html#F324">The reduced counterexamples</a> distinguish
    <a href="{BLOB}/properties/reports/shifted-tail-positions-before.json">earlier</a> and
    <a href="{BLOB}/properties/reports/shifted-tail-positions.json">intermediate differences</a>.
    The <a href="{BLOB}/properties/reports/shifted-tail-current.json">current checks</a>
    include the two historical failures.</p>
    {paired}
    <h3>Original and native Python calls</h3>
    <p>Matching callback sequences out of twelve on the same inputs.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('shifted-tail', steps, 12)}</tbody></table>
    <h3>Exponents 32 through 52</h3>
    <p>Exact traces out of 126 per sign. Two shared inputs leave 502 distinct
    programs. The earlier Kotlin build is a control. See
    <a href="{BLOB}/properties/reports/tail-sweep-positions.json">earlier differences</a>,
    <a href="{BLOB}/properties/reports/tail-sweep-current.json">current differences</a> and the
    <a href="{BLOB}/properties/reports/kotlin-tail-history.json">archived Kotlin runs</a>.</p>
    {wider}{''.join(code)}</details>'''


def float_suffix_law(data):
    steps = 'fixed shorten retain discover trim tighten forced exhaust'.split()
    matched, rows, code = history_results(data, 'float-suffix', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-suffix">
    <summary>F524 · What if a NaN probe consumes fewer choices?</summary>
    <p>Draw one to three Booleans after the float. Compare a fixed schedule
    with <a href="findings.html#F524">skipping the suffix on canonical NaN</a>.
    Change the predicate, disable shrinking, and replay with an optional or forced suffix.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts exact outcomes in 24 trials.
    Both Python paths now match the forced replay and the exhausted tape.
    The third Python cohort is separate from the table.
    These trials do not affect rank.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/float-suffix.json">Seed 1596101</a> ·
    <a href="{BLOB}/properties/reports/float-suffix-fresh.json">Seed 1596259</a> ·
    <a href="{BLOB}/properties/reports/python-float-suffix.json">Python rerun</a> ·
    <a href="{BLOB}/properties/reports/python-float-suffix-fresh.json">Python fresh</a> ·
    <a href="{BLOB}/properties/reports/python-float-suffix-extra.json">Python seed 1596407</a> ·
    <a href="{BLOB}/properties/test_float_shrink.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_nan_tie_law(data):
    steps = 'any payload tighten relax minus canonical'.split()
    matched, rows, code = history_results(data, 'float-nan-tie', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-nan-tie">
    <summary>F523 · Can the recording change with zero accepted improvements?</summary>
    <p>Fail on any NaN, then require the starting payload. Check which
    <a href="findings.html#F523">tied candidate survives</a> and replay each winner
    under the other predicate. Start from both signs of the canonical payload as controls.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts exact outcomes in 24 trials.
    Both Python paths matched all six subsets. Seven other paths matched only the passing replay.
    Ignoring the predicate can give the same outcome.
    These trials do not affect rank.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Python reruns · <a href="{BLOB}/properties/reports/python-float-nan-tie.json">First</a> ·
    <a href="{BLOB}/properties/reports/python-float-nan-tie-fresh.json">Fresh</a> ·
    <a href="{BLOB}/properties/reports/python-float-nan-tie-extra.json">Additional seed outside scores</a>.
    The three runs contain 216 trials and 106 distinct requests per path.</p>
    <p>Original measurements · <a href="{BLOB}/properties/reports/float-nan-tie.json">Seed 1595601</a> ·
    <a href="{BLOB}/properties/reports/float-nan-tie-fresh.json">Seed 1595759</a> ·
    <a href="{BLOB}/properties/test_float_shrink.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_sign_law(data):
    steps = 'either negative positive-zero negative-zero reverse fold'.split()
    matched, rows, code = history_results(data, 'float-sign', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-sign">
    <summary>F522 · Which sign does the next probe use?</summary>
    <p>Start at negative infinity. Let either sign fail, then restrict failure to negative values.
    Compare the <a href="findings.html#F522">raw finite probes</a>, change the sign of a zero
    ceiling and replay both winners with the opposite predicate.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts exact outcomes in 24 trials.
    Both Python paths matched the searches and replays. The other thirteen missed every subset.
    These trials do not affect rank.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Python reruns · <a href="{BLOB}/properties/reports/python-float-sign.json">First</a> ·
    <a href="{BLOB}/properties/reports/python-float-sign-fresh.json">Fresh</a> ·
    <a href="{BLOB}/properties/reports/python-float-sign-extra.json">Additional seed outside scores</a></p>
    <p>Original measurements · <a href="{BLOB}/properties/reports/float-sign.json">Seed 1595101</a> ·
    <a href="{BLOB}/properties/reports/float-sign-fresh.json">Seed 1595259</a> ·
    <a href="{BLOB}/properties/test_float_shrink.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_infinity_law(data):
    steps = 'narrow wide above-narrow above-wide exclude widen cap'.split()
    matched, rows, code = history_results(data, 'float-infinity', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-infinity">
    <summary>F521 · When does infinity survive shrinking?</summary>
    <p>Start at positive infinity. Fail at the largest finite binary32 value,
    then raise the threshold. Compare the first finite improvement and the final tape.
    <a href="findings.html#F521">Widening the replay changes the verdict</a>.
    Cap the window to exclude the raw winner again.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts exact outcomes in 24 trials.
    Ten paths matched replay. Three diverged during generation and ten returned search errors.
    These trials do not affect rank.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Python reruns · <a href="{BLOB}/properties/reports/python-float-infinity.json">First</a> ·
    <a href="{BLOB}/properties/reports/python-float-infinity-fresh.json">Fresh</a> ·
    <a href="{BLOB}/properties/reports/python-float-infinity-extra.json">Additional seed outside scores</a></p>
    <p>Original measurements · <a href="{BLOB}/properties/reports/float-infinity.json">Seed 1594601</a> ·
    <a href="{BLOB}/properties/reports/float-infinity-fresh.json">Seed 1594759</a> ·
    <a href="{BLOB}/properties/test_float_shrink.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_zero_search_law(data):
    steps = 'positive positive-retain positive-exclude negative negative-retain negative-exclude fresh'.split()
    matched, rows, code = history_results(data, 'float-zero-search', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-zero-search">
    <summary>F520 · Can the same failure hide a missing zero probe?</summary>
    <p>Fail on negative fractions. Change the sign of the zero ceiling.
    The winner stays the same but <a href="findings.html#F520">the probe order changes</a>.
    Replay the winner inside and outside the failure window, then vary the seed.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts exact outcomes
    in 24 trials. Eleven paths matched replay. Three diverged during generation and
    seven returned search errors. These scores do not affect rank.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>C shrinker · <a href="{BLOB}/properties/reports/c-float-zero-search.json">First run</a> ·
    <a href="{BLOB}/properties/reports/c-float-zero-search-fresh.json">Fresh run</a></p>
    <p>Kotlin shrinker · <a href="{BLOB}/properties/reports/kotlin-float-zero-search.json">First run</a> ·
    <a href="{BLOB}/properties/reports/kotlin-float-zero-search-fresh.json">Fresh run</a></p>
    <p><a href="{BLOB}/properties/reports/float-zero-search.json">Seed 1594101</a> ·
    <a href="{BLOB}/properties/reports/float-zero-search-fresh.json">Seed 1594259</a> ·
    <a href="{BLOB}/properties/test_float_shrink.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_copy_law(data):
    steps = 'copy split fresh second-hidden second-visible second-changed first-hidden first-visible first-changed'.split()
    matched, rows, code = history_results(data, 'float-copy-repaired', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-copy">
    <summary>F519 · Which float did the runner copy?</summary>
    <p>Two values round to the same binary32 number. Check the
    <a href="findings.html#F519">raw choices behind three equal callbacks</a>.
    Split the widths to prevent copying. Vary the seed and budget in fresh.
    Replay each copy, widen both fields and change the failure threshold.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts exact
    outcomes in 24 trials including repeated controls. Both C++ paths, both Python paths and Lua now match
    after diverging during generation. Kotlin and C now generate and replay the copies. Four paths returned errors
    throughout. These scores do not affect rank.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>C sampling · <a href="{BLOB}/properties/reports/c-float-copy.json">First run</a> ·
    <a href="{BLOB}/properties/reports/c-float-copy-fresh.json">Fresh run</a></p>
    <p>Kotlin sampling · <a href="{BLOB}/properties/reports/kotlin-float-copy.json">First run</a> ·
    <a href="{BLOB}/properties/reports/kotlin-float-copy-fresh.json">Fresh run</a></p>
    <p>After repairs · <a href="{BLOB}/properties/reports/float-copy-repaired.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-copy-repaired-fresh.json">Fresh run</a></p>
    <p>Before repairs · <a href="{BLOB}/properties/reports/float-copy.json">Seed 1593101</a> ·
    <a href="{BLOB}/properties/reports/float-copy-fresh.json">Seed 1593259</a> ·
    <a href="{BLOB}/properties/test_float_copy.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_thirds_law(data):
    steps = [f'{side}-{step}' for side in ('one','two')
             for step in 'left zero alias miss right exact next inward outward'.split()]
    matched, rows, code = history_results(data, 'float-thirds', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-thirds">
    <summary>F518 · Do mirrored float intervals give equal steps around zero?</summary>
    <p>Set a floor at half the negative binary32 extreme (one) or a ceiling at
    half the positive extreme (two). Replay three adjacent overflowing choices
    around one third or two thirds of the fraction range. The steps are
    <a href="findings.html#F518">−6, 0, 5 and −6, 0, 4</a> in units of 2⁷⁴.</p>
    <p>Compare the right steps at 4.5 units, at equality and one integer above.
    Open the next bound to reproduce zero, change the predicate to miss it,
    then move the bound in and out. {matched} of {len(rows)} paths matched all
    24 trials per column. Four returned errors throughout. Replay only.</p>
    <p><a href="{BLOB}/properties/reports/kotlin-floats.json">Kotlin replay results</a>
    replace the original Kotlin row. A separate
    <a href="{BLOB}/properties/reports/kotlin-thirds-extra.json">Kotlin seed</a>
    matched 216 steps outside the table.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/float-thirds.json">Seed 1592101</a> ·
    <a href="{BLOB}/properties/reports/float-thirds-fresh.json">Seed 1592259</a> ·
    <a href="{BLOB}/properties/test_float_shape.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_overflow_law(data):
    order_steps = 'below tie flip above closed open stale'.split()
    exact, order_rows, order_code = history_results(data,'overflow-order',12,order_steps,has_before=False)
    order_headers = ''.join(f'<th>{step}</th>' for step in order_steps)
    steps = [f'{sign}{width}-{step}' for sign in ('negative','positive')
             for width in (32,64) for step in ('below','equal','above')]
    matched, rows, code = history_results(data, 'float-overflow', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-overflow">
    <summary>F517 / F535 · Can narrowing reverse the sign of a finite float?</summary>
    <p>Replay opposite signs with identical fraction bits. At width 64 the signs
    survive. At width 32 both choices overflow. An all-ones fraction sends
    <a href="findings.html#F517">both signs to the positive maximum</a>.
    An all-zero fraction sends both to the negative minimum.</p>
    <p>Each column names the raw sign, width and position of the lower failure
    threshold relative to the projected integer. One below and equal reproduce.
    One above passes. The raw choice stays in the consumed tape.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each column counts
    exact replays in 24 trials including repeated controls. Four paths returned
    errors throughout. This extends <a href="#float-shape">scalar and singleton
    replay</a> without adding ranking points.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <h4>Tuple ordering at the overflow midpoint</h4>
    <p>The first field rounds to the largest finite binary32 number. Moving
    the floor moves the second field below, onto or above the threshold.
    Only a tie lets the final Boolean decide.
    <a href="findings.html#F535">See the adjacent choices</a>.</p>
    <p>{exact} of {len(order_rows)} paths matched all seven subsets.
    Each column counts 24 trials. Stale requires a valid replay before
    and after the interruption.</p>
    <table><thead><tr><th>Native path</th>{order_headers}</tr></thead>
    <tbody>{''.join(order_rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/overflow-order.json">Seed 1607101</a> ·
    <a href="{BLOB}/properties/reports/overflow-order-fresh.json">Seed 1607259</a></p>
    <p><a href="{BLOB}/properties/reports/float-overflow.json">Seed 1591101</a> ·
    <a href="{BLOB}/properties/reports/float-overflow-fresh.json">Seed 1591259</a> ·
    <a href="{BLOB}/properties/test_float_shape.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details><details><summary>Read the tuple checks</summary>{order_code}</details></details>"""


def float_shape_law(data):
    steps = [f'{shape}-{step}' for shape in ('scalar','wrapped')
             for step in 'closed open invalid widen retarget equal neighbour'.split()]
    matched, rows, code = history_results(data, 'float-shape', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-shape">
    <summary>F515 / F516 · Does wrapping a float change replay?</summary>
    <p>Compare a scalar and one to three singleton wrappers on the same tape.
    A raw choice can <a href="findings.html#F515">round into an excluded interval</a>.
    Widen the generator, retarget the predicate and check the consumed prefix.
    At the largest finite value, move an <a href="findings.html#F516">integer threshold</a>
    by one without rounding it.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each column counts exact
    outcomes in 24 trials over 23 parameter sets. Open and invalid require a worker
    error between successful controls. Only the oracle distinguishes exception types.
    No ranking points are added.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Two paths initially matched all steps. Six accepted an inexact binary32
    bound on at least one shape. Standalone C++ also rejected valid scalar
    predicates. Four paths still error on the controls.</p>
    <p>Before scalar and singleton repairs ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-shape.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-shape-fresh.json">Fresh run</a></p>
    <p><a href="{BLOB}/properties/reports/float-shape.json">Seed 1590101</a> ·
    <a href="{BLOB}/properties/reports/float-shape-fresh.json">Seed 1590259</a> ·
    <a href="{BLOB}/properties/test_float_shape.py">Regression checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_product_law(data):
    tie_steps = 'tie flip widen prefix swap'.split()
    ties, tie_rows, tie_code = history_results(data,'tuple-ties',12,tie_steps,has_before=False)
    tie_headers = ''.join(f'<th>{step}</th>' for step in tie_steps)
    c_reports = ' · '.join(
        f'<a href="{BLOB}/properties/reports/c-{slug}{suffix}.json">{label}{batch}</a>'
        for slug,label in [('float-product','Tuple'),('float-product-search','Search'),
                           ('mixed-order','Mixed order'),('tuple-ties','Typed slots')]
        for suffix,batch in [('', ' rerun'),('-fresh', ' fresh')])
    mixed_steps = 'integer lower upper tied tied-upper below above fraction negative-fraction'.split()
    mixed, mixed_rows, mixed_code = history_results(data,'mixed-order',12,mixed_steps,has_before=False)
    mixed_headers = ''.join(f'<th>{step}</th>' for step in mixed_steps)
    complete, searches, source = history_results(data, 'float-product-search', 64,
                                                  ['recorded','flipped'], has_before=False)
    steps = 'tie suffix widen nested prefix zero integer skip lower upper'.split()
    matched, rows, code = history_results(data, 'float-product', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-product">
    <summary>F513 / F514 / F533 / F534 · When does a tuple comparison reach a NaN?</summary>
    <p>Replay the same tape at two widths. A rounding tie lets the
    <a href="findings.html#F513">Boolean suffix</a> decide. Add nesting,
    shorten the bound, compare both zero signs and move the integer threshold
    past binary64 precision. An earlier field can decide both bounds before
    <a href="findings.html#F514">an unordered field</a> is reached.</p>
    <p>{matched} of {len(rows)} paths matched every step. Cells count exact matches in
    24 trials. The initial Java worker mistook a cast exception for the intended
    failure. Its 96 apparent matches receive no credit in the audited results.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <h4>Integer prefixes and floating bounds</h4>
    <p>With a NaN in the second field, only a first field strictly inside the window
    can fail. A tie reaches the unordered comparison. A one-unit difference must
    survive even when the integer rounds to the floating endpoint.
    <a href="findings.html#F533">See the signed boundary case</a>.</p>
    <p>{mixed} of {len(mixed_rows)} paths matched all nine subsets. Each cell counts exact
    replays out of 24. {len(mixed_rows)-mixed} workers returned unsupported-program errors throughout.
    The campaigns share a boundary case and add no ranking points.</p>
    <table><thead><tr><th>Native path</th>{mixed_headers}</tr></thead>
    <tbody>{''.join(mixed_rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/mixed-order.json">Seed 1605101</a> ·
    <a href="{BLOB}/properties/reports/mixed-order-fresh.json">Seed 1605259</a></p>
    <p>Before the comparison repair, Kotlin matched 12 of 108 replays and Lua 54 of 108 per seed.
    <a href="{BLOB}/properties/reports/mixed-order-before.json">Original run</a> ·
    <a href="{BLOB}/properties/reports/mixed-order-before-fresh.json">Fresh run before repair</a></p>
    <h4>Equal zeros in distinct choice slots</h4>
    <p>Compare signed zeros by value. Replay each slot using its recorded type.
    A swap counts only when the valid tape fails before and after the interruption.
    {ties} of {len(tie_rows)} paths matched all five subsets.
    <a href="findings.html#F534">See the four-field example</a>.</p>
    <table><thead><tr><th>Native path</th>{tie_headers}</tr></thead>
    <tbody>{''.join(tie_rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/tuple-ties.json">Seed 1606101</a> ·
    <a href="{BLOB}/properties/reports/tuple-ties-fresh.json">Seed 1606259</a></p>
    <h4>Changing one field of a recorded product</h4>
    <p>Permute a float, an integer and a Boolean. Use the last sample as
    the exact failure window and record its first occurrence. Flip only
    the Boolean threshold. {complete} paths matched all 128 replay pairs
    over 127 distinct tapes. {len(searches)-complete} paths returned errors. Only the pinned
    oracle generated these failures. Shrinking was off.</p>
    <table><thead><tr><th>Native path</th><th>recorded</th><th>flipped</th></tr></thead>
    <tbody>{''.join(searches)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/float-product-search.json">Seed 1589601</a> ·
    <a href="{BLOB}/properties/reports/float-product-search-fresh.json">Seed 1589797</a></p>
    <p>C matched 832 supplied replay checks after adding typed float fields.
    The initial reports retain its unsupported results. The tables use the
    reruns on the same inputs. {c_reports}</p>
    <details><summary>Read the search checks</summary>{source}</details>
    <details><summary>Read the typed slot checks</summary>{tie_code}</details>
    <details><summary>Read the mixed comparison checks</summary>{mixed_code}</details>
    <p>After checking exception identity, before comparison repairs ·
    <a href="{BLOB}/properties/reports/float-product-before/float-product.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-product-before/float-product-fresh.json">Fresh run</a></p>
    <p>Before checking exception identity ·
    <a href="{BLOB}/properties/reports/float-product-observed/float-product.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-product-observed/float-product-fresh.json">Fresh run</a></p>
    <p><a href="{BLOB}/properties/reports/float-product.json">Seed 1589101</a> ·
    <a href="{BLOB}/properties/reports/float-product-fresh.json">Seed 1589259</a> ·
    <a href="{BLOB}/properties/test_float_product.py">Trace checks</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_verdict_law(data):
    complete, winners, source = history_results(data, 'float-winner', (77,66),
                                                 ['winner','successor'], has_before=False)
    steps = 'floor exclude widen cancel endpoint zero strict unordered'.split()
    matched, rows, code = history_results(data, 'float-verdict', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-verdict">
    <summary>F511 / F512 · Which value decides a replayed float failure?</summary>
    <p>A finite overflow can <a href="findings.html#F511">change sign or cancel to zero</a>.
    Change the failure window and widen the draw. Then compare
    <a href="findings.html#F512">signed zero and NaN</a> with numeric bounds.</p>
    <p>{matched} of {len(rows)} paths matched all steps. Each column counts exact
    replays in 24 trials. The oracle checks four callback attempts for a passing
    replay. Workers report one completed event. These columns are unranked.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <h4>Replaying failures from fresh searches</h4>
    <p>Of 256 pinned searches over 255 distinct inputs, 143 failed and 99 improved.
    Replay each final tape, then set the threshold one binary64 step above the
    callback. These 143 histories used 85 distinct tapes. {complete} paths matched
    both columns throughout. Errors score zero. Only the oracle searched.</p>
    <table><thead><tr><th>Native path</th><th>winner</th><th>successor</th></tr></thead>
    <tbody>{''.join(winners)}</tbody></table>
    <p>Before scalar and singleton repairs ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-winner.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-winner-fresh.json">Fresh run</a></p>
    <p><a href="{BLOB}/properties/reports/float-winner.json">Seed 1588691</a> ·
    <a href="{BLOB}/properties/reports/float-winner-fresh.json">Seed 1588817</a></p>
    <details><summary>Read the search and replay checks</summary>{source}</details>
    <p>Before the five replay repairs ·
    <a href="{BLOB}/properties/reports/float-verdict-before/float-verdict.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-verdict-before/float-verdict-fresh.json">Fresh run</a></p>
    <p>Before scalar and singleton repairs ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-verdict.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-verdict-fresh.json">Fresh run</a></p>
    <p><a href="{BLOB}/properties/reports/float-verdict.json">Seed 1588101</a> ·
    <a href="{BLOB}/properties/reports/float-verdict-fresh.json">Seed 1588259</a> ·
    <a href="{BLOB}/properties/test_float_verdict.py">Replay regressions</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_midpoint_law(data):
    steps = 'even even-widen even-restore odd odd-widen odd-restore search'.split()
    matched, rows, code = history_results(data, 'float-midpoint', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-midpoint">
    <summary>F509 / F510 · Can widening a float make a failure disappear?</summary>
    <p>Fail at the upper endpoint between consecutive binary32 values.
    Its last significand bit decides <a href="findings.html#F509">which integer wins</a>.
    Replay at full precision and <a href="findings.html#F510">lower the failure threshold</a>
    to the saved choice. Search varies the inner seed independently.</p>
    <p>{matched} of {len(rows)} paths matched all steps. Each column shows exact matches
    over 24 trials. At exponent 24 the odd winner already equals the endpoint,
    so restore repeats the control. No ranking points are added.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Before the shared Python repair ·
    <a href="{BLOB}/properties/reports/python-shrink-before/float-midpoint.json">First run</a> ·
    <a href="{BLOB}/properties/reports/python-shrink-before/float-midpoint-fresh.json">Fresh run</a></p>
    <p>Before the five replay repairs ·
    <a href="{BLOB}/properties/reports/float-verdict-before/float-midpoint.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-verdict-before/float-midpoint-fresh.json">Fresh run</a></p>
    <p>Before scalar and singleton repairs ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-midpoint.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-midpoint-fresh.json">Fresh run</a></p>
    <p>Kotlin shrinker · <a href="{BLOB}/properties/reports/kotlin-float-midpoint.json">First run</a> ·
    <a href="{BLOB}/properties/reports/kotlin-float-midpoint-fresh.json">Fresh run</a></p>
    <p><a href="{BLOB}/properties/reports/float-midpoint.json">Seed 1587101</a> ·
    <a href="{BLOB}/properties/reports/float-midpoint-fresh.json">Seed 1587259</a> ·
    <a href="{BLOB}/properties/test_float_midpoint.py">Replay regressions</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def subnormal_scores(data,slug,count,steps,before,after):
    steps = steps.split()
    matched,rows,code = history_results(data,slug,count,steps,has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    def links(name):
        return ' · '.join(f'<a href="{BLOB}/properties/reports/{name}{suffix}.json">{seed}</a>'
                          for suffix,seed in [('',1609101),('-fresh',1609259)])
    return f"""<p>{matched} of {len(rows)} paths matched all steps. Each cell counts exact matches
    in {2*count} trials. These subsets carry no additional ranking credit.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>Before repair · {links(before)}. Current · {links(after)}.</p>
    <details><summary>Read the check</summary>{code}</details>"""


def float_shrink_law(data):
    steps = 'inclusive interior negative collision relax threshold zeros replay repair'.split()
    matched, rows, code = history_results(data, 'float-shrink', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step}</th>' for step in steps)
    return f"""<details class="prose" id="float-shrink">
    <summary>F507 / F508 / F537 / F538 · Can a larger float be a simpler failure?</summary>
    <p>Start with a tiny failing float. Exclude one from the failure window
    and follow <a href="findings.html#F507">ten increasing fractions</a>.
    Change the sign, compare signed zeros and vary the threshold and budget.
    Collision and relax distinguish <a href="findings.html#F508">raw choices</a>
    that round to the same callback. Repair changes the predicate on a saved failure.</p>
    <p>{matched} of {len(rows)} paths matched all steps. Cells count exact matches in
    24 trials over 23 distinct parameter sets. Some threshold searches pass
    without shrinking. Errors and ignored predicates score zero.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Kotlin shrinker · <a href="{BLOB}/properties/reports/kotlin-float-shrink.json">First run</a> ·
    <a href="{BLOB}/properties/reports/kotlin-float-shrink-fresh.json">Fresh run</a></p>
    <p>Before Lua shrinking · <a href="{BLOB}/properties/reports/float-shrink-before.json">Seed 1586101</a> ·
    <a href="{BLOB}/properties/reports/float-shrink-before-fresh.json">Seed 1586259</a></p>
    <p>Kotlin, Lua and both Python paths each matched the same 1,280 trials across 1,278 distinct inputs.
    Of 706 searches that found a failure, 426 improved it.
    All 8,709 shrink attempts were compared, including 2,868 accepted steps.
    These samples cover one bounded float at a time.</p>
    <p>Kotlin runs · <a href="{BLOB}/properties/reports/kotlin-float-windows.json">128 initial</a> ·
    <a href="{BLOB}/properties/reports/kotlin-float-windows-fresh.json">128 fresh</a> ·
    <a href="{BLOB}/properties/reports/kotlin-float-windows-expanded.json">1,024 expanded</a>.
    A <a href="{BLOB}/properties/reports/kotlin-float-windows-extra.json">fourth seed</a>
    added 256 trials. Of 136 failures, 83 improved. Kotlin matched 1,688 attempts,
    including 587 accepted steps. Across all four runs 1,533 inputs were distinct.</p>
    <p>The Python engine and adapted frontend also matched
    <a href="{BLOB}/properties/reports/python-float-windows.json">256 additional trials</a>,
    including 1,747 shrink attempts. Both paths use one Python reducer.</p>
    <p>Failure windows · <a href="{BLOB}/properties/reports/lua-float-windows.json">128 trials</a> ·
    <a href="{BLOB}/properties/reports/lua-float-windows-fresh.json">128 fresh trials</a> ·
    <a href="{BLOB}/properties/reports/lua-float-windows-expanded.json">1,024 expanded trials</a></p>
    <p>Before the shared Python repair ·
    <a href="{BLOB}/properties/reports/python-shrink-before/float-shrink.json">First run</a> ·
    <a href="{BLOB}/properties/reports/python-shrink-before/float-shrink-fresh.json">Fresh run</a></p>
    <p>Before the five replay repairs ·
    <a href="{BLOB}/properties/reports/float-verdict-before/float-shrink.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-verdict-before/float-shrink-fresh.json">Fresh run</a></p>
    <p>Before scalar and singleton repairs ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-shrink.json">First run</a> ·
    <a href="{BLOB}/properties/reports/float-shape-before/float-shrink-fresh.json">Fresh run</a></p>
    <p><a href="{BLOB}/properties/reports/float-shrink.json">Seed 1586101</a> ·
    <a href="{BLOB}/properties/reports/float-shrink-fresh.json">Seed 1586259</a> ·
    <a href="{BLOB}/properties/test_float_shrink.py">Signed zero, replay and mutation checks</a></p>
    <p>C matched 1,792 failure-window runs across 1,788 distinct inputs.
    { ' · '.join(f'<a href="{BLOB}/properties/reports/c-float-windows{suffix}.json">{seed}</a>' for suffix,seed in [('',1586501),('-fresh',1586699),('-expanded',1586981),('-extra',1609437),('-varied',1609581)]) }</p>
    <h4>Subnormal midpoint</h4>
    <p>A candidate must preserve failure and improve the raw choice to replace the winner.
    <a href="findings.html#F537">Example with a failing midpoint</a></p>
    {subnormal_scores(data,'subnormal-shrink',12,'single simple relax retain exclude fresh','subnormal-shrink','subnormal-shrink-reduced')}
    <h4>Improvement limit</h4>
    <p>Stop at the 500th improvement even when every accepted choice rounds to the same value.
    Widening the draw exposes the raw winner. Compare with a shorter search.
    <a href="findings.html#F538">Example with 2,689 attempts</a></p>
    <p>Before repair, diagnostic copies of Kotlin, Lua and both Python paths raised an error
    on improvement 501. Only unmodified workers contribute to the current scores.</p>
    {subnormal_scores(data,'subnormal-limit',1,'limit limit-wide limit-restore shorter shorter-wide shorter-restore','subnormal-limit-guard','subnormal-limit')}
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_stream_law(data):
    c_links = []
    distinct = set()
    total = 0
    for suffix in ('','-fresh','-expanded','-varied','-extra'):
        path = f'properties/reports/c-sampling{suffix}.json'
        report = json.loads((ROOT/path).read_text())
        count = 0
        for batch in report['batches']:
            require(not batch['failures'] and len(batch['inputs'])==report['cases'],
                    f'Incomplete C generation campaign in {path}')
            distinct.update(json.dumps(i,sort_keys=True) for i in batch['inputs'])
            count += len(batch['inputs'])
        total += count
        c_links.append(f'<a href="{BLOB}/{path}">Seed {report["seed"]} ({count})</a>')
    require((total,len(distinct))==(2268,2267),'Changed C sampling overlap')
    tiny_steps = 'single longer fresh wide narrow reveal retarget tighten'.split()
    tiny, tiny_rows, tiny_code = history_results(data,'subnormal-stream',12,tiny_steps,has_before=False)
    tiny_headers = ''.join(f'<th>{step}</th>' for step in tiny_steps)
    steps = 'single adjacent longer fresh replay tighten last_half fallback wide'.split()
    matched, rows, code = history_results(data, 'float-stream', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step.replace("_"," ")}</th>' for step in steps)
    return f"""<details class="prose" id="float-stream">
    <summary>F505 / F506 / F536 · Does a fixed float consume randomness?</summary>
    <p>Draw a float, an integer and a Boolean. Widen a
    <a href="findings.html#F505">singleton interval</a> by one step. Compare the
    callback and raw choice at budget one, then locate it after the simplest case.
    Replay the rounded collision and tighten the bound. The last three columns
    cross the <a href="findings.html#F506">half-integer cutoff</a> at seed 109.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts matches
    in 24 trials across 23 distinct rows. A failed control earns no rejection credit.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <h4>Subnormal choices under changed predicates</h4>
    <p>Between adjacent binary32 values, compare the simplest draw with the first random
    choice. Widening the replay reveals the <a href="findings.html#F536">hidden fraction</a>.
    Tightening to the displayed value must interrupt replay and leave the worker usable.</p>
    <p>{tiny} of {len(tiny_rows)} paths matched all eight subsets. The first four columns
    measure generation and the last four measure replay. Each column has 24 checks.</p>
    <table><thead><tr><th>Native path</th>{tiny_headers}</tr></thead>
    <tbody>{''.join(tiny_rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/subnormal-stream.json">Seed 1608101</a> ·
    <a href="{BLOB}/properties/reports/subnormal-stream-fresh.json">Seed 1608259</a></p>
    <p>C originally matched only the replay columns in the subnormal table.
    Both tables now use the same inputs with the native float sampler.
    <a href="{BLOB}/properties/reports/c-float-stream.json">Stream rerun</a> ·
    <a href="{BLOB}/properties/reports/c-float-stream-fresh.json">Fresh stream</a> ·
    <a href="{BLOB}/properties/reports/c-subnormal-stream.json">Subnormal rerun</a> ·
    <a href="{BLOB}/properties/reports/c-subnormal-stream-fresh.json">Fresh subnormals</a></p>
    <p>C also matched {total:,} generation requests across nine families
    with {len(distinct):,} distinct inputs. See <a href="#float-shrink">bounded scalar shrinking</a>.
    {' · '.join(c_links)}</p>
    <p>Kotlin matched <a href="{BLOB}/properties/reports/kotlin-float-stream.json">both</a>
    <a href="{BLOB}/properties/reports/kotlin-float-stream-fresh.json">stream runs</a>.
    Across nine float families it matched 1,404 distinct generation requests at budgets 1–64.
    <a href="{BLOB}/properties/reports/kotlin-sampling.json">108 initial</a> ·
    <a href="{BLOB}/properties/reports/kotlin-sampling-fresh.json">108 fresh</a> ·
    <a href="{BLOB}/properties/reports/kotlin-sampling-expanded.json">900 expanded</a> ·
    <a href="{BLOB}/properties/reports/kotlin-sampling-extra.json">288 additional</a>.
    Of 240 requests in the shrink and midpoint laws, 16 passed without shrinking.
    Kotlin now matches the 224 that found a failure, including the shrink attempts.</p>
    <p>Before Lua sampling · <a href="{BLOB}/properties/reports/float-stream-before.json">Seed 1585101</a> ·
    <a href="{BLOB}/properties/reports/float-stream-before-fresh.json">Seed 1585259</a></p>
    <p>Lua matched 1,116 distinct generation requests across nine float families.
    The <a href="{BLOB}/properties/reports/lua-sampling.json">first 108</a> include the
    <a href="{BLOB}/properties/reports/lua-float-generation.json">48 earlier errors</a>.
    A <a href="{BLOB}/properties/reports/lua-sampling-fresh.json">second 108</a> and
    <a href="{BLOB}/properties/reports/lua-sampling-expanded.json">900 more</a>
    used new seeds. See the <a href="#float-shrink">separate scalar shrinking results</a>.</p>
    <p><a href="{BLOB}/properties/reports/float-stream.json">Seed 1585101</a> ·
    <a href="{BLOB}/properties/reports/float-stream-fresh.json">Seed 1585259</a> ·
    <a href="{BLOB}/properties/test_float_stream.py">Predicate, rejection and mutation tests</a></p>
    <details><summary>Read the property</summary>{code}</details><details><summary>Read the subnormal checks</summary>{tiny_code}</details></details>"""


def float_slots_law(data):
    steps = 'equal adjacent wide as_integer as_float forced reread'.split()
    matched, rows, code = history_results(data, 'float-slots', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step.replace("_"," ")}</th>' for step in steps)
    return f"""<details class="prose" id="float-slots">
    <summary>F503 / F504 · Can two equal numbers exchange recording slots?</summary>
    <p>Pair a float with the same integer. Move the float one binary64 step away from zero.
    <a href="findings.html#F503">Widen the callback</a> to reveal the difference.
    Change either type and check rejection between successful controls.
    Then <a href="findings.html#F504">force a Boolean</a> in the float slot and
    read the rewritten tape with an ordinary Boolean. Keep the final bit intact.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts matches
    in 24 trials across 23 distinct rows. A failed control earns no rejection credit.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    {earlier_float_results('float-slots','Lua')}
    <p>Lua also matched <a href="{BLOB}/properties/reports/lua-float-open.json">72 open-bound replays</a>.
    All <a href="{BLOB}/properties/reports/lua-float-generation.json">48 original generation requests</a>
    initially returned errors. See the <a href="#float-stream">new sampling results</a>.</p>
    <p><a href="{BLOB}/properties/reports/float-slots.json">Seed 1584101</a> ·
    <a href="{BLOB}/properties/reports/float-slots-fresh.json">Seed 1584259</a> ·
    <a href="{BLOB}/properties/test_float_slots.py">Predicate and mutation tests</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_plateau_law(data):
    steps = 'half product below shift_below tie shift_tie above shift_above finite'.split()
    matched, rows, code = history_results(data, 'float-plateau', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step.replace("_"," ")}</th>' for step in steps)
    return f"""<details class="prose" id="float-plateau">
    <summary>F501 / F502 · When does a one-step bound change double the result?</summary>
    <p>Change the ceiling by one binary32 step near a
    <a href="findings.html#F501">rounding tie</a>. Pair even and odd ties,
    then shift the raw mantissa and keep a Boolean suffix. Half and product
    isolate the <a href="findings.html#F502">two rounding operations</a>.
    Finite adds a lower bound and requires recovery after rejection.</p>
    <p>{matched} of {len(rows)} workers matched every step. Each cell counts matches in
    24 trials across 23 distinct parameter sets. Four workers errored on valid controls.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    {earlier_float_results('float-plateau','Lua')}
    {earlier_float_results('float-plateau','endpoint')}
    <p>Go, Java, TypeScript and both C++ frontends also matched
    <a href="{BLOB}/properties/reports/endpoint-varied.json">108 varied-budget inputs</a>
    and <a href="{BLOB}/properties/reports/endpoint-open.json">72 open-bound replays</a>
    per path. Both C++ frontends use the same engine. These checks overlap the guide.</p>
    <p><a href="{BLOB}/properties/reports/float-plateau.json">Seed 1583101</a> ·
    <a href="{BLOB}/properties/reports/float-plateau-fresh.json">Seed 1583259</a> ·
    <a href="{BLOB}/properties/test_float_plateau.py">Predicate and mutation tests</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def zero_projection_law(data):
    steps = 'both neither floor ceiling returned crossed tight_floor tight_ceiling widen'.split()
    matched, rows, code = history_results(data, 'zero-projection', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step.replace("_"," ")}</th>' for step in steps)
    return f"""<details class="prose" id="zero-projection">
    <summary>F499 / F500 · Which endpoint chooses the sign of zero?</summary>
    <p>Replay two finite overflows with a Boolean suffix. Put negative zero
    at both endpoints, neither endpoint, the floor alone or the ceiling alone.
    <a href="findings.html#F499">Compare signs</a> before widening to 64 bits.
    Then <a href="findings.html#F500">record the returned zeros</a> directly.
    Crossed uses a negative floor and a positive ceiling. Tighten one at
    a time and require rejection between two successful controls.</p>
    <p>{matched} of {len(rows)} paths matched every step. Cells count matches in
    24 trials across 23 distinct parameter sets. Direct zero replays reuse inputs.
    Four workers returned errors on valid controls.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    {earlier_float_results('zero-projection','Lua')}
    {earlier_float_results('zero-projection','endpoint')}
    {earlier_float_results('zero-projection','Racket')}
    <p>Racket now retains the sign at both endpoints. Its
    <a href="{BLOB}/implementations/racket/callback-test.rkt">public replay test</a>
    checks a predicate and its inverse on the same tuple.</p>
    <p><a href="{BLOB}/properties/reports/zero-projection.json">Seed 1582101</a> ·
    <a href="{BLOB}/properties/reports/zero-projection-fresh.json">Seed 1582259</a> ·
    <a href="{BLOB}/properties/test_zero_projection.py">Changed predicate and mutations</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_collision_law(data):
    steps = 'raw collision sign clipped clamp scalar minus_zero plus_zero cancel positive negative'.split()
    matched, rows, code = history_results(data, 'float-collision', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step.replace("_"," ")}</th>' for step in steps)
    reports = [json.loads((ROOT/f'properties/reports/float-collision{suffix}.json').read_text())
               for suffix in ('', '-fresh')]
    for batch, suffix in zip(reports, ('','-fresh'), strict=True):
        kotlin_float_scores(batch,'float-collision',suffix)
        c_float_scores(batch,'float-collision',suffix)
    breakdown = []
    for step in ('clamp', 'scalar', 'minus_zero', 'plus_zero'):
        counts = Counter()
        for report in reports:
            for groups in report['workers'].values():
                counts.update(groups[step]['counts'])
        require(set(counts) <= {'exact', 'replay:event', 'replay:error'}, 'Unexpected collision outcome')
        breakdown.append(f'<tr><th>{step.replace("_", " ")}</th><td>{counts["exact"]}</td>'
                         f'<td>{counts["replay:event"]}</td><td>{counts["replay:error"]}</td></tr>')
    return f"""<details class="prose" id="float-collision">
    <summary>F488 / F489 / F490 · When can a negative float replay as positive zero?</summary>
    <p>Two raw values with different signs and exponents can
    <a href="findings.html#F488">return the same number</a>. Change the upper
    bound to <a href="findings.html#F489">a negative integer</a> or
    <a href="findings.html#F490">negative zero</a>. Check the sign after
    rounding and preserve the original recording.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts matches in
    24 trials across 23 distinct parameter sets. Positive and negative reuse
    the same threshold pair in different orders with a Boolean suffix.
    Scalar reduces clamp to one choice. Sign requires recovery after rejection.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    {earlier_float_results('float-collision','Lua')}
    <p>Each row below breaks down the same 360 worker trials for one subset.</p>
    <table><thead><tr><th>Subset</th><th>Exact</th><th>Callback mismatch</th><th>Worker error</th></tr></thead>
    <tbody>{''.join(breakdown)}</tbody></table>
    <p>Both Python paths, Racket, both C++ paths, Java, Go, Lua, Kotlin, C and TypeScript now match. Four paths errored on valid replays.</p>
    {earlier_float_results('float-collision','endpoint')}
    {earlier_float_results('float-collision','Racket')}
    {earlier_float_results('float-collision')}
    <p><a href="{BLOB}/properties/reports/float-collision.json">Seed 1578293</a> ·
    <a href="{BLOB}/properties/reports/float-collision-fresh.json">Seed 1578467</a> ·
    <a href="{BLOB}/properties/test_float_collision.py">Predicate and mutation tests</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def float_transfer_law(data):
    steps = 'scalar tie wide narrow quiet exclude_nan raw_bound large overflow floor overflow_bound'.split()
    matched, rows, code = history_results(data, 'float-transfer', 12, steps, has_before=False)
    headers = ''.join(f'<th>{step.replace("_"," ")}</th>' for step in steps)
    return f"""<details class="prose" id="float-transfer">
    <summary>F485 / F486 / F487 · Can a float change width without changing the recording?</summary>
    <p>Replay a signaling NaN beside a finite number. Exchange their positions and
    keep a Boolean at the end to detect a misplaced read. Check the
    <a href="findings.html#F485">quiet bit</a>,
    <a href="findings.html#F486">midpoint rounding and bounds</a> and
    <a href="findings.html#F487">finite overflow</a>.</p>
    <p>{matched} of {len(rows)} native paths matched every step. Cells count matches
    in 24 trials per column across two seeds with 23 distinct parameter sets.
    Scalar and tie use a single choice. Other columns share tuple recordings.
    Exclude nan, raw bound and overflow bound require successful controls before
    and after rejection. Zeroes include errors on valid inputs.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    {earlier_float_results('float-transfer','Lua')}
    <p><a href="{BLOB}/properties/reports/float-transfer.json">Seed 1578101</a> ·
    <a href="{BLOB}/properties/reports/float-transfer-fresh.json">Seed 1578259</a> ·
    <a href="{BLOB}/properties/test_float_transfer.py">Predicate and mutation tests</a></p>
    <details><summary>Read the property</summary>{code}</details></details>"""


def masked_distance_law(data):
    steps = 'mask mask_replay mask_repair reverse reverse_replay reverse_repair'.split()
    headers = ''.join(f'<th>{s.replace("_", " ").title()}</th>' for s in steps)
    sections = []
    for slug, title in [('masked-distance', 'Wide intervals'), ('masked-compact', 'Narrow intervals')]:
        matched, rows, code = history_results(data, slug, 8, steps)
        sections.append(f"""<h3 id="{slug}">{title}</h3>
        <p>{matched} of {len(rows)} native paths matched every step. Each cell counts
        exact traces out of 16 across two seeds.</p>
        <table><thead><tr><th>Native path</th>{headers}</tr></thead>
        <tbody>{''.join(rows)}</tbody></table>
        <p>{history_links(slug, 'Native evidence')}</p>
        <p>Original and native Python callbacks and outcomes, out of eight per seed</p>
        <table><thead><tr><th>Seed</th>{headers}</tr></thead>
        <tbody>{public_product_rows(slug, steps, 8)}</tbody></table>
        <details><summary>Read the property</summary>{code}</details>""")
    return f"""<details class="prose" id="masked-search">
    <summary>Can shrinking clear the high bits and preserve a residue?</summary>
    <p>Measure distance from the nearest endpoint. Keep only draws whose low
    bits match the first failure. Require a rejection, an accepted high-bit
    removal and the smallest possible distance with those bits. Reverse and
    rescale the projection. The raw search and saved bytes must stay identical.
    Repair moves the failure window off the saved result.</p>
    <p>COBOL refused wide generation near 2⁵³ and 2⁶⁰ in the
    <a href="{BLOB}/properties/reports/masked-distance-intermediate.json">intermediate run</a>
    and its <a href="{BLOB}/properties/reports/masked-distance-intermediate-fresh.json">second seed</a>.
    The <a href="#cdf-distant">distribution repair</a> recovered those sixteen requests.</p>
    {''.join(sections)}
    <h3 id="masked-byte">From 204663 to 119</h3>
    <p>All twelve paths matched six requests each on the fixed regression.
    Omitting the mask changed acceptance on call nine. Reusing a cache entry
    for a different choice changed the tenth call. Both defects survived
    replay-only checks.</p>
    <p><a href="{BLOB}/properties/reports/masked-byte-before.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/masked-byte.json">Current workers</a> ·
    <a href="{BLOB}/properties/reports/masked-byte-public.json">Python API</a> ·
    <a href="{BLOB}/properties/reports/masked-byte-control.json">Mutations</a></p>
    <p>The <a href="{BLOB}/properties/reports/masked-boundary.json">reduced boundaries</a>
    separate seven interval tests from twelve projected endpoint requests.
    COBOL moved from two to five interval matches and from zero to six
    projection matches. It refuses the 513-digit coefficients. Racket matched
    all nineteen. The <a href="{BLOB}/properties/reports/masked-boundary-public.json">Python
    comparison</a> matched all nineteen public calls.</p></details>"""


def extend_modulus(batch,slug,suffix):
    release = slug == 'projected-release'
    stem = slug+'-before' if release else slug
    extra = json.loads((ROOT / f'properties/reports/modulus-{stem}{suffix}.json').read_text())
    new = {'cobol','lua','kotlin','racket'}
    expected = new if release else new | set(batch['workers'])
    require(all(batch[k]==extra[k] for k in ('sha256','examples','seed','hegeltest','libhegel'))
            and set(extra['workers']) == expected and new.isdisjoint(batch['workers']),
            f'Changed divisor inputs for {slug}')
    for path in new:
        batch['workers'][path] = extra['workers'][path]
    update_dependent(batch,slug,suffix,'cobol')


def projected_release_law(data):
    slug = 'projected-release'
    steps = 'generate parity divisor odd_strict odd_empty residue_strict residue_empty'.split()
    matched, rows, code = history_results(data, slug, 4, steps)
    headers = ''.join(f'<th>{s.replace("_", " ").title()}</th>' for s in steps)
    edge = json.loads((ROOT / 'properties/reports/divisor-edge.json').read_text())
    extend_modulus(edge,'divisor-edge','')
    labels, profiles = worker_labels(data), profile_links(data)
    edge_rows = []
    for key, groups in sorted(edge['workers'].items(), key=lambda item: labels[item[0]]):
        cells = []
        for width in (127, 191):
            for side in ('inside', 'outside'):
                names = [f'{sign}_{width}_{side}{op}' for sign in ('zero','negative','positive')
                         for op in ('', '_replay', '_repair', '_strict')]
                require(all(sum(groups[n]['counts'].values()) == 1 for n in names),
                        f'Incomplete divisor boundary for {key}')
                score = sum(groups[n]['counts'].get('exact',0) for n in names)
                cells.append(f'<td>{score}</td>')
        edge_rows.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{"".join(cells)}</tr>')
    return f'''<details class="prose" id="projected-release">
    <summary>Does removing an unreachable failure change the draws?</summary>
    <p>Remove both failure endpoints from the <a href="#projected-health">blocked
    streams</a>. Every rejection and the stopping point must stay the same.
    Then admit all choices, one parity or one residue modulo three.
    Predict the last callback by counting admissible raw choices in the original stream.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell counts
    matches out of eight. Fortran originally refused 28 requests on the first
    seed. C refused one when tripling the divisor exceeded its integer width.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>{history_links(slug, 'Native reports')} ·
    <a href="{BLOB}/properties/reports/projected-release-control.json">Filter omissions</a></p>
    <p>The Python rows compare four original and native calls per subset on each seed.</p>
    <table><thead><tr><th>Public calls by seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows(slug, steps, 4)}</tbody></table>
    <p>Lua, Kotlin, Racket and COBOL ·
    <a href="{BLOB}/properties/reports/modulus-projected-release-before.json">first seed</a> ·
    <a href="{BLOB}/properties/reports/modulus-projected-release-before-fresh.json">fresh seed</a>.
    COBOL after extending generation ·
    <a href="{BLOB}/properties/reports/cobol-projected-release.json">first</a> ·
    <a href="{BLOB}/properties/reports/cobol-projected-release-fresh.json">fresh</a>.</p>
    <h3 id="divisor-edge">Can zero be a multiple of a divisor wider than the sampler?</h3>
    <p>Each cell covers twelve requests. For zero and both signs, generate,
    replay, move the predicate and add one to force rejection. The zero case
    changes only the divisor across each boundary.</p>
    <table><thead><tr><th>Native path</th><th>2¹²⁷ − 1</th><th>2¹²⁷</th>
    <th>2¹⁹¹ − 1</th><th>2¹⁹¹</th></tr></thead><tbody>{''.join(edge_rows)}</tbody></table>
    <p><a href="{BLOB}/properties/divisor_edge.py">Boundary law</a> ·
    <a href="{BLOB}/properties/reports/divisor-edge-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/divisor-edge.json">First eight paths</a> ·
    <a href="{BLOB}/properties/reports/modulus-divisor-edge.json">Twelve paths</a> ·
    <a href="{BLOB}/properties/reports/cobol-divisor-edge.json">COBOL rerun</a> ·
    <a href="{BLOB}/properties/reports/divisor-edge-public.json">Python calls</a> ·
    <a href="findings.html#F331">Divisor regression</a></p>
    <p>Fortran and C matched <a href="{BLOB}/properties/reports/release-history.json">1,362 distinct
    archived requests</a> and <a href="{BLOB}/properties/reports/release-same.json">126 distinct
    fresh requests</a>. The <a href="{BLOB}/properties/reports/release-replay.json">96 failure rows</a>
    also matched on replay and predicate change.</p>{code}</details>'''


def projected_health_law(data):
    slug = 'projected-health'
    steps = 'open replay repair odd_strict odd_empty residue_strict residue_empty'.split()
    matched, rows, code = history_results(data, slug, 4, steps)
    headers = ''.join(f'<th>{s.replace("_", " ").title()}</th>' for s in steps)
    return f'''<details class="prose" id="projected-health">
    <summary>Which assumption stops the search?</summary>
    <p>Multiply each draw by a large even multiple of an odd divisor.
    Shrink a failure, replay it, then move the lower endpoint by one.
    Next shift the image and both endpoints by the divisor or by two.
    The first shift leaves only odd multiples. The second leaves even
    nonmultiples. Both streams still reach the failure window.</p>
    <p>Strict runs stop at 50 rejections. Suppressed runs exhaust the
    budget at 459 with the same first 50 raw choices. {matched} of {len(rows)}
    native paths matched every step. Each cell counts matches out of eight.
    Fortran previously refused all 56 requests. Pascal previously refused the first 28.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>{history_links(slug, 'Native reports')} ·
    <a href="{BLOB}/properties/reports/fortran-projected-health.json">Fortran rerun</a> ·
    <a href="{BLOB}/properties/reports/fortran-projected-health-fresh.json">Second seed</a> ·
    <a href="{BLOB}/properties/reports/projected-health-control.json">Pascal mutations</a> ·
    <a href="findings.html#F330">Divisor regression</a></p>
    <p>Each cell below compares four original and native Python callback
    sequences and outcomes on the same inputs.</p>
    <table><thead><tr><th>Public calls by seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows(slug, steps, 4)}</tbody></table>
    <p>Pascal also matched <a href="{BLOB}/properties/reports/pascal-decimal-history.json">1,234
    distinct archived requests</a> and <a href="{BLOB}/properties/reports/pascal-decimal-fresh.json">128
    fresh programs</a>. All 93 failures matched on <a href="{BLOB}/properties/reports/pascal-decimal-replay.json">replay
    and changed predicates</a>.</p>{code}</details>'''


def cancel_filter_law(data):
    slug = 'cancel-filter'
    steps = ['mapped_short', 'mapped', 'replay', 'repair']
    matched, rows, code = history_results(data, slug, 12, steps)
    headers = ''.join(f'<th>{s.replace("_", " ").title()}</th>' for s in steps)
    labels, profiles = worker_labels(data), profile_links(data)
    limits = json.loads((ROOT / 'properties/reports/cancel-boundary.json').read_text())
    for worker in ('pascal','fortran'):
        update = json.loads((ROOT / f'properties/reports/{worker}-cancel-boundary.json').read_text())
        require(all(limits[k] == update[k] for k in ('sha256','seed','hegeltest','libhegel'))
                and set(update['workers']) == {worker}, f'Different {worker} boundary inputs')
        limits['workers'].update(update['workers'])
    cases = 'small divisor cancel carry image scale offset limb'.split()
    boundary_headers = ''.join(f'<th>{case.title()}</th>' for case in cases)
    boundary_rows = []
    for key, groups in sorted(limits['workers'].items(), key=lambda item: labels[item[0]]):
        cells = []
        for case in cases:
            names = [f'{sign}_{case}{op}' for sign in ('negative', 'positive')
                     for op in ('', '_replay', '_repair')]
            require(all(sum(groups[name]['counts'].values()) == 1 for name in names),
                    f'Incomplete cancellation boundary for {key}')
            score = sum(groups[name]['counts'].get('exact', 0) for name in names)
            cells.append(f'<td>{score}</td>')
        boundary_rows.append(f'<tr><th>{worker_link(labels[key], key, profiles)}</th>{"".join(cells)}</tr>')
    return f'''<details class="prose" id="cancel-filter">
    <summary>Can a small failure hide an overflowing product?</summary>
    <p>Choose an offset that cancels a product wider than 128 bits at the
    reduced choice. Require large rejected draws during generation and shrinking.
    Stop one valid case early, run the whole search, replay the raw choice,
    then move the failure window beyond the recorded result.</p>
    <p>{matched} of {len(rows)} paths matched all four steps on both seeds.
    Each cell counts matches out of 24. Fortran and Pascal originally refused every request.
    C previously handled only the smallest scale group. Ada previously handled
    only replay. The C++ frontends share an engine, as do the Python paths.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>{history_links(slug, 'Earlier native scores')} ·
    <a href="{BLOB}/properties/reports/wide-cancel-filter.json">C and C++ rerun</a> ·
    <a href="{BLOB}/properties/reports/wide-cancel-filter-fresh.json">Second seed</a> ·
    <a href="{BLOB}/properties/reports/pascal-cancel-filter.json">Pascal rerun</a> ·
    <a href="{BLOB}/properties/reports/pascal-cancel-filter-fresh.json">Second seed</a> ·
    <a href="{BLOB}/properties/reports/fortran-cancel-filter.json">Fortran rerun</a> ·
    <a href="{BLOB}/properties/reports/fortran-cancel-filter-fresh.json">Second seed</a> ·
    <a href="{BLOB}/properties/reports/cancel-filter-control.json">Ada mutations</a> ·
    <a href="findings.html#F328">Long replay regression</a></p>
    <p>Original and native Python callbacks and outcomes agree on the same
    inputs. Each cell counts matches out of twelve.</p>
    <table><thead><tr><th>Public calls by seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows(slug, steps, 12)}</tbody></table>
    <h3 id="cancel-boundary">Which operation runs out of digits?</h3>
    <p>Each cell counts six requests for one shape. Generate, replay and move
    the window for both signs. Start with small numbers, widen only the
    divisor, then cancel two 512-digit terms. Carry brings a 513-digit product
    back to 512 digits. Image retains all 513 digits. Scale and offset each
    widen one coefficient. Limb uses a divisor of 2¹⁹¹ − 1.</p>
    <table><thead><tr><th>Native path</th>{boundary_headers}</tr></thead>
    <tbody>{''.join(boundary_rows)}</tbody></table>
    <p><a href="{BLOB}/properties/cancel_boundary.py">Boundary law</a> ·
    <a href="{BLOB}/properties/reports/cancel-boundary-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/cancel-boundary.json">C and C++ rerun</a> ·
    <a href="{BLOB}/properties/reports/pascal-cancel-boundary.json">Pascal rerun</a> ·
    <a href="{BLOB}/properties/reports/fortran-cancel-boundary.json">Fortran rerun</a> ·
    <a href="{BLOB}/properties/reports/cancel-boundary-public.json">48 Python callbacks and outcomes</a> ·
    <a href="{BLOB}/properties/reports/cancel-boundary-control.json">Wrapping remainder</a> ·
    <a href="findings.html#F329">C++ divisor regression</a></p>
    <p>C and C++ matched <a href="{BLOB}/properties/reports/c-wide-history.json">1,108
    distinct archived requests</a> and <a href="{BLOB}/properties/reports/c-wide-comparison.json">126
    distinct fresh requests</a>. The <a href="{BLOB}/properties/reports/c-wide-replay.json">93 failure rows</a>
    also matched after changing the predicate.</p>
    <p>Ada also matched <a href="{BLOB}/properties/reports/ada-scalar-history.json">980
    distinct archived requests</a> and <a href="{BLOB}/properties/reports/ada-scalar-fresh.json">128
    fresh programs</a>. All 91 failures matched on <a href="{BLOB}/properties/reports/ada-scalar-replay.json">replay
    and predicate change</a>.</p>{code}</details>'''


def residue_laws(data):
    sections = []
    for slug, title, names in [
        ('residue-filter', 'Which value is filtered?', 'combined generate split_short split mapped_short mapped replay repair'),
        ('residue-wide', 'What if the result needs more than 64 bits?', 'mapped_short mapped replay repair'),
    ]:
        steps = names.split()
        matched, rows, code = history_results(data, slug, 12, steps)
        headers = ''.join(f'<th>{s.replace("_", " ").title()}</th>' for s in steps)
        sections.append(f'''<h3 id="{slug}">{title}</h3>
        <p>{matched} of {len(rows)} paths matched every step. Each worker cell counts
        exact matches out of 24. The Python public rows compare callbacks and
        outcomes out of twelve for each seed on the same inputs.</p>
        <table><thead><tr><th>Native path</th>{headers}</tr></thead>
        <tbody>{''.join(rows)}</tbody></table>
        <p>{history_links(slug, 'Native reports')}</p>
        <table><thead><tr><th>Python public calls</th>{headers}</tr></thead>
        <tbody>{public_product_rows(slug, steps, 12)}</tbody></table>{code}''')
    links = ' · '.join(
        f'<a href="{BLOB}/properties/reports/pascal-{law}{tag}.json">{law}{tag}</a>'
        for law in ('joint-filter', 'affine-history', 'filtered-history', 'shifted-filter', 'cdf-window')
        for tag in ('', '-fresh'))
    return f'''<details class="prose" id="projected-residues">
    <summary>Can a rejected raw integer become an accepted multiple?</summary>
    <p>Shift the <a href="#joint-filter">two assumptions</a> away from zero.
    Every accepted raw choice is odd and fails the divisor test. Only the
    projected value satisfies both. Change units again so the failure and
    a rejected shrink cross the signed wire boundary. Each projection must
    retain the original tape.</p>
    <p>Pascal initially matched 12 of 96 requests on the first seed.
    It and both C++ paths refused all 48 wide requests.
    <a href="findings.html#F327">One-choice regressions</a> isolate the
    signed boundary. The two C++ frontends share a native engine.</p>
    {''.join(sections)}
    <p><a href="{BLOB}/properties/reports/residue-boundary.json">18 boundary checks</a>
    bring the total to 306 distinct requests. The
    <a href="{BLOB}/properties/reports/residue-wide-control.json">mutations</a>
    distinguish filtering the raw choice, recording the mapped result and
    hiding accepted attempts.</p>
    <p>The <a href="{BLOB}/properties/reports/residue-history.json">archive</a>
    contains 852 distinct requests. The
    <a href="{BLOB}/properties/reports/pascal-scalar-fresh.json">128 fresh Pascal programs</a>
    produced <a href="{BLOB}/properties/reports/residue-replay.json">96 recordings</a>
    checked on all three paths with both predicates.</p>
    <h3>Pascal reruns</h3><p>{links}</p></details>'''


def joint_filter_law(data):
    steps = 'combined generate split_short split mapped_short mapped replay repair'.split()
    matched, rows, code = history_results(data, 'joint-filter', 12, steps)
    headers = ''.join(f'<th>{name.replace("_", " ").title()}</th>' for name in steps)
    links = ' · '.join(
        f'<a href="{BLOB}/properties/reports/fortran-{law}{tag}.json">{law}{tag}</a>'
        for law in ('affine-history', 'filtered-history', 'shifted-filter', 'cdf-window')
        for tag in ('', '-fresh'))
    return f'''<details class="prose" id="joint-filter">
    <summary>Does an even draw still have to satisfy the divisor? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Compare a single divisibility check with two assumptions on the same
    draw. Change units, shorten the valid budget by one, then shrink and
    replay. Each cell counts exact matches out of 24. The 192 requests are
    distinct. Each full run includes rejection during generation and shrinking.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('joint-filter', 'Native comparisons')} ·
    <a href="{BLOB}/properties/reports/joint-filter-control.json">Three mutations</a></p>
    <p><a href="findings.html#F326">Fortran once accepted 2 as a multiple of 3</a>.
    The earlier worker refused 60 failure requests, missed 12 generation
    verdicts and matched all 24 replay requests.
    <a href="{BLOB}/properties/reports/joint-boundary.json">Six one-value checks</a>
    distinguish an immediate pass, a health check at 50 rejections and exhaustion at 459.</p>
    <h3>Original and native Python public calls</h3>
    <p>Each cell counts matching callback sequences and outcomes out of twelve
    on the same requests.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('joint-filter', steps, 12)}</tbody></table>
    <h3>Fortran reruns</h3>
    <p>The <a href="{BLOB}/properties/reports/fortran-scalar-history.json">archive</a>
    contains 739 rows and 725 distinct requests. The
    <a href="{BLOB}/properties/reports/fortran-scalar-fresh.json">fresh campaign</a>
    matched 128 programs. The
    <a href="{BLOB}/properties/reports/fortran-scalar-replay.json">replay pass</a>
    checked 94 failures and their repairs and skipped 34 nonfailures.</p>
    <p>{links}</p>{code}</details>'''


def width_switch_law(data):
    steps = ['touch','cross','replay','repair','far']
    matched, rows, code = history_results(data, 'width-switch', 12, steps)
    headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
    return f"""<details class="prose" id="width-switch">
    <summary>What changes one unit past the signed 128-bit limit?</summary>
    <p>Touch ends at either signed limit. Cross shifts the interval one
    unit outward. Both map the distance, force a Boolean and draw another
    integer. Replay uses an interior choice from Cross. Repair raises
    the last field of its threshold. Far translates Cross beyond 2¹⁹¹
    or farther while preserving the offsets and next draws.</p>
    <p>{matched} of {len(rows)} paths matched all steps. Each cell scores
    24 requests across two seeds. Errors count as misses.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('width-switch','Native results')} ·
    <a href="{BLOB}/properties/reports/width-switch-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/width-switch-control.json">Sampler mutations</a></p>
    <p>Original and native Python callback matches out of twelve per seed</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('width-switch',steps,12)}</tbody></table>
    <p>Kotlin matched <a href="{BLOB}/properties/reports/width-switch-same.json">560 rows</a>
    covering 559 distinct inputs and <a href="{BLOB}/properties/reports/width-switch-replay.json">338 failure replays</a>
    with changed predicates. The other 222 rows produced no failure blob.</p>
    {code}</details>"""


def typed_slot_law(data):
    steps = ['integer','replace','repair','ordinary','append']
    matched, rows, code = history_results(data, 'typed-slot', 12, steps)
    headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
    labels, profiles = worker_labels(data), profile_links(data)
    root = ROOT/'properties/reports'
    edge = json.loads((root/'typed-slot-edge.json').read_text())
    boundary = []
    for key, groups in sorted(edge['workers'].items(), key=lambda it: labels[it[0]]):
        require(set(groups) == set(steps[:-1]) and all(sum(g['counts'].values()) == 1
                for g in groups.values()), f'Incomplete typed slot boundary for {key}')
        cells = ''.join(f'<td>{groups[n]["counts"].get("exact",0)}</td>' for n in steps[:-1])
        boundary.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
    return f"""<details class="prose" id="typed-slot">
    <summary>Does replacing integer zero with false change the recording?</summary>
    <p>Integer saves zero or one. Replace forces the corresponding Boolean.
    Repair changes the predicate. Ordinary reads the rewritten tape with
    the original weight. Append also omits the final forced slot.</p>
    <p>{matched} of {len(rows)} paths matched all steps. Each column scores
    24 requests across two seeds. Including the four singleton checks,
    25 of 124 inputs overlap <a href="#flag-release">flag release</a>
    at the same seeds. The other 99 are distinct additions.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('typed-slot','Native results')} ·
    <a href="{BLOB}/properties/reports/typed-slot-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/typed-slot-control.json">Type mutations</a></p>
    <p>Original and native Python callback matches out of twelve per seed</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('typed-slot',steps,12)}</tbody></table>
    <h3>One saved zero</h3>
    <p>Each cell scores one request. The integer and Boolean compare equal,
    but the V1 record must change type.</p>
    <table><thead><tr><th>Native path</th>{''.join(f'<th>{s.title()}</th>' for s in steps[:-1])}</tr></thead>
    <tbody>{''.join(boundary)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/typed-slot-before-edge.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/typed-slot-edge.json">Current workers</a> ·
    <a href="{BLOB}/properties/reports/typed-slot-public-edge.json">Python comparison</a></p>
    {code}</details>"""


def flag_release_law(data):
    steps = 'generate original force short release stale repair'.split()
    matched, rows, code = history_results(data, 'flag-release', 12, steps)
    headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
    labels, profiles = worker_labels(data), profile_links(data)
    root = ROOT / 'properties/reports'
    edge = json.loads((root/'flag-release-edge.json').read_text())
    extend_products(edge, 'flag-release-edge', '')
    chains = []
    for suffix in ('','-fresh','-edge'):
        parent = json.loads((root/f'flag-release{suffix}.json').read_text())
        run = json.loads((root/f'flag-chain{suffix}.json').read_text())
        extend_products(run, 'flag-chain', suffix)
        require(run['parent_sha256'] == parent['sha256'] and
                run['workers'].keys() == parent['workers'].keys() == edge['workers'].keys(),
                'Changed flag release cohort')
        chains.append(run['workers'])
    boundary = []
    names = ['original','force','release','stale','repair']
    for key, groups in sorted(edge['workers'].items(), key=lambda it: labels[it[0]]):
        require(set(groups) == set(names) and all(sum(groups[n]['counts'].values()) == 1
                for n in names), f'Incomplete flag release boundary for {key}')
        scores = [groups[n]['counts'].get('exact',0) for n in names]
        for step in ('force','short'):
            scores.append(sum(c[key][step]['counts'].get('exact',0) for c in chains[:2]))
        scores.append(chains[2][key]['force']['counts'].get('exact',0))
        cells = ''.join(f'<td>{n}</td>' for n in scores)
        boundary.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
    return f"""<details class="prose" id="flag-release">
    <summary>Which Boolean survives when a forced choice becomes ordinary again?</summary>
    <p>Generate a tuple and save its raw choices. Force one flag to its
    opposite and replay from both a full and a short tape. Release the
    flag and read the rewritten recording. Stale uses the old recording.
    Repair keeps the rewritten one and changes the predicate.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each column scores
    24 requests across two seeds, including refusals.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('flag-release','Native results')} ·
    <a href="{BLOB}/properties/reports/flag-release-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/flag-release-control.json">Tape and predicate mutations</a></p>
    <p>Original and native Python callback matches out of twelve per seed</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('flag-release',steps,12)}</tbody></table>
    <h3 id="flag-release-edge">One flag and two recordings</h3>
    <p>The first five columns score one request each. The last three
    check that the worker can replay its own returned bytes through both
    predicates. These chains reuse the requests above and add no points.</p>
    <table><thead><tr><th>Native path</th>{''.join(f'<th>{s.title()}</th>' for s in names)}
    <th>Full / 24</th><th>Short / 24</th><th>One flag / 1</th></tr></thead>
    <tbody>{''.join(boundary)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/flag-release-edge-before.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/flag-release-edge.json">Current workers</a> ·
    <a href="{BLOB}/properties/reports/flag-release-edge-public.json">Python comparison</a> ·
    <a href="{BLOB}/properties/flag_chain.py">Replay driver</a> ·
    <a href="{BLOB}/properties/reports/flag-chain.json">First seed</a> ·
    <a href="{BLOB}/properties/reports/flag-chain-fresh.json">Second seed</a> ·
    <a href="{BLOB}/properties/reports/flag-chain-edge.json">One flag</a></p>
    {code}</details>"""


def inner_prefix_law(data):
    steps = 'overwrite extend discard inside below above'.split()
    matched, rows, code = history_results(data, 'inner-prefix', 12, steps)
    headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
    labels, profiles = worker_labels(data), profile_links(data)
    edge = json.loads((ROOT/'properties/reports/inner-prefix-edge.json').read_text())
    extend_products(edge, 'inner-prefix-edge', '')
    boundary = []
    names = 'opposite integer empty aligned repair'.split()
    for key, groups in sorted(edge['workers'].items(), key=lambda it: labels[it[0]]):
        require(set(groups) == set(names) and all(sum(groups[n]['counts'].values()) == 1
                for n in names), f'Incomplete forced replay boundary for {key}')
        cells = ''.join(f'<td>{groups[n]["counts"].get("exact",0)}</td>' for n in names)
        boundary.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
    links = []
    for prefix, paths, laws in product_updates():
        names = ', '.join(sorted(labels[p] for p in paths))
        anchors = []
        for slug in laws:
            suffixes = [''] if slug.endswith(('-edge','-boundary')) else ['', '-fresh']
            if slug == 'flag-chain':
                suffixes.append('-edge')
            for suffix in suffixes:
                name = f'{slug}{suffix}'
                anchors.append(f'<a href="{BLOB}/properties/reports/{prefix}-{name}.json">{name}</a>')
        links.append(f'<details><summary>{names}</summary><p>{" · ".join(anchors)}</p></details>')
    return f"""<details class="prose" id="inner-prefix">
    <summary>Can an outer field overturn an earlier tuple prefix?</summary>
    <p>Replace old integers with forced flags. Read an ordinary flag and a
    mapped integer, then restore the forced tail. Overwrite, Extend and
    Discard must return identical bytes even when the input ends early
    or has extra choices. Inside, Below and Above change the inner length
    and give the outer sibling a conflicting value.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell scores
    24 requests across two seeds. Zero includes refusals.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('inner-prefix','Native results')} ·
    <a href="{BLOB}/properties/reports/inner-prefix-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/inner-prefix-control.json">Order and recording mutations</a></p>
    <p>Original and native Python callback matches out of twelve per seed</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('inner-prefix',steps,12)}</tbody></table>
    <h3 id="inner-prefix-edge">Can an empty recording produce a forced false?</h3>
    <p>Each cell scores one request. Change the old slot, then move the
    threshold to true. Only Repair should pass the predicate.</p>
    <table><thead><tr><th>Native path</th>{''.join(f'<th>{s.title()}</th>' for s in names)}</tr></thead>
    <tbody>{''.join(boundary)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/inner-prefix-edge-before.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/inner-prefix-edge.json">Current workers</a> ·
    <a href="{BLOB}/properties/reports/inner-prefix-edge-public.json">Python comparison</a></p>
    <p>Ada, Fortran, Pascal and both C++ paths also reran 877 distinct requests from earlier
    laws. Their scores appear under each original law.</p>{''.join(links)}
    {code}</details>"""


def giant_copy_law(data):
    steps = 'identity mapped short replay repair longer'.split()
    matched, rows, code = history_results(data, 'giant-copy', 16, steps)
    headers = ''.join(f'<th>{s.title()}</th>' for s in steps)
    labels, profiles = worker_labels(data), profile_links(data)
    edge = json.loads((ROOT/'properties/reports/giant-copy-edge.json').read_text())
    extend_products(edge, 'giant-copy-edge', '')
    boundary = []
    for key, groups in sorted(edge['workers'].items(), key=lambda it: labels[it[0]]):
        names = ['cancel','inclusive','excluded']
        require(set(groups) == set(names) and all(sum(groups[n]['counts'].values()) == 7
                for n in names), f'Incomplete cancellation boundary for {key}')
        cells = ''.join(f'<td>{groups[n]["counts"].get("exact",0)}</td>' for n in names)
        boundary.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{cells}</tr>')
    return f"""<details class="prose" id="giant-copy">
    <summary>Can two wide integers move together while opposite flags stay fixed?</summary>
    <p>Callback eleven copies both raw choices between sibling tuples. Change
    both maps and check the same tape. Short stops at ten. Replay uses the
    projected value as its lower bound. Repair raises the last leaf by one.
    Longer extends the bound by one field. Only replay should fail.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each column scores
    32 inputs over two seeds, including worker refusals in the denominator.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('giant-copy','Native results')} ·
    <a href="{BLOB}/properties/reports/giant-copy-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/giant-copy-control.json">Width and prefix mutations</a></p>
    <p>Original and native Python callbacks on the same inputs, out of sixteen per seed</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('giant-copy',steps,16)}</tbody></table>
    <h3 id="giant-copy-edge">Does a one-field tuple respect the upper limit?</h3>
    <p>Map each of seven singletons to zero, replay inside [−1, 0],
    then exclude zero. Each cell scores seven requests.</p>
    <table><thead><tr><th>Native path</th><th>Cancel</th><th>Inclusive</th><th>Excluded</th></tr></thead>
    <tbody>{''.join(boundary)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/giant-copy-edge-before.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/giant-copy-edge.json">Current workers</a> ·
    <a href="{BLOB}/properties/reports/giant-copy-edge-public.json">Python comparison</a></p>
    {code}</details>"""


def giant_translation_law(data):
    slug = 'giant-translation'
    steps = [f'{side}_{step}' for side in ('near','far')
             for step in ('raw','short','mapped','replay','repair')] + ['span']
    matched, rows, code = history_results(data, slug, 12, steps)
    headers = ''.join(f'<th>{s.replace("_", " ").title()}</th>' for s in steps)
    labels, profiles = worker_labels(data), profile_links(data)
    edge = json.loads((ROOT/'properties/reports/giant-boundary.json').read_text())
    extend_products(edge, 'giant-boundary', '')
    edge_rows = []
    for key, groups in sorted(edge['workers'].items(), key=lambda it: labels[it[0]]):
        cells = []
        for width in (192,1088):
            for side in ('inside','outside'):
                names = [f'{sign}_{width}_{side}{op}' for sign in ('low','high')
                         for op in ('','_replay','_repair')]
                require(all(sum(groups[n]['counts'].values()) == 1 for n in names),
                        f'Incomplete raw boundary for {key}')
                score = sum(groups[n]['counts'].get('exact',0) for n in names)
                cells.append(f'<td>{score}</td>')
        edge_rows.append(f'<tr><th>{worker_link(labels[key],key,profiles)}</th>{"".join(cells)}</tr>')
    return f"""<details class="prose" id="giant-translation">
    <summary>Does moving a narrow interval beyond 2¹⁰²⁴ change the shrink search?</summary>
    <p>Move the origin from near 2¹⁶⁰ to a power between 2¹⁹⁰ and 2¹⁰⁸⁶.
    Preserve every attempted distance, rejection-free verdict and adoption.
    Short stops one callback before failure. Mapped cancels the large origin.
    Span widens the interval and requires a multibyte interior offset.</p>
    <p>{matched} of {len(rows)} paths matched every step. Each cell scores 24
    trials over two seeds. The 264 requests include eleven repeats, leaving
    253 distinct inputs. Zero includes explicit worker refusals.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links(slug,'Native results')} ·
    <a href="{BLOB}/properties/reports/giant-translation-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/giant-translation-intermediate.json">Before C++ changes</a> ·
    <a href="{BLOB}/properties/reports/giant-translation-intermediate-fresh.json">Before C++ changes, second seed</a> ·
    <a href="{BLOB}/properties/reports/giant-translation-control.json">Byte and sign mutations</a></p>
    <p>Original and native Python callback matches out of twelve per seed</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows(slug,steps,12)}</tbody></table>
    <h3 id="giant-boundary">Can a predicate exceed the raw signed limit?</h3>
    <p>Each cell counts six requests. Test both extrema or their first
    out-of-range neighbors, replay the failure and raise the threshold by one.</p>
    <table><thead><tr><th>Native path</th><th>192 inside</th><th>192 outside</th>
    <th>1088 inside</th><th>1088 outside</th></tr></thead><tbody>{''.join(edge_rows)}</tbody></table>
    <p><a href="{BLOB}/properties/giant_boundary.py">Boundary law</a> ·
    <a href="{BLOB}/properties/reports/giant-boundary-before.json">Earlier workers</a> ·
    <a href="{BLOB}/properties/reports/giant-boundary.json">Current workers</a> ·
    <a href="{BLOB}/properties/reports/giant-boundary-public.json">Python comparison</a></p>
    {code}</details>"""


def distant_cutoff_law(data):
    steps = 'uniform translated control raw short mapped replay repair'.split()
    matched, rows, code = history_results(data, 'cdf-distant', 14, steps)
    headers = ''.join(f'<th>{name.title()}</th>' for name in steps)
    return f"""<details class="prose" id="cdf-distant">
    <summary>Can an integer shrink land between binary64 values?</summary>
    <p>Repeat the <a href="#cdf-window">cutoff experiment</a> on both sides
    of zero near 2⁵³ through 2⁵⁹. The last inverse draw must be an interior
    integer representable in binary64. Shift the failure window by one
    to four units so its closest endpoint falls between representable
    values. Require the reducer to reach that exact integer.</p>
    <p>{matched} of {len(rows)} native paths matched every step. Each cell
    counts matches out of 28. The two seeds add 224 distinct inputs.</p>
    <table><thead><tr><th>Native path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('cdf-distant', 'Native comparisons')} ·
    <a href="{BLOB}/properties/reports/cdf-distant-before-fresh.json">Earlier second seed</a> ·
    <a href="{BLOB}/properties/reports/cdf-distant-control.json">Uniform shortcut and prefix mutations</a></p>
    <p>Original and native Python callback matches out of fourteen per seed</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('cdf-distant', steps, 14)}</tbody></table>
    <p><a href="{BLOB}/properties/cdf_window.py">Shared generator and cutoff constraints</a></p>
    {code}</details>"""


def cdf_window_law(data):
    steps = 'uniform translated control raw short mapped replay repair'.split()
    matched, rows, code = history_results(data, 'cdf-window', 14, steps)
    headers = ''.join(f'<th>{name.title()}</th>' for name in steps)
    return f'''<details class="prose" id="cdf-window">
    <summary>Which side of the cutoff produced this draw? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Move each interval to a region where sampling is uniform. Offsets
    must agree below the cutoff and the last offset must differ above it.
    Change the units and stop one case early, then restore the full budget,
    shrink and replay with both predicates. Each cell counts exact matches
    out of 28. The 224 requests are distinct.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('cdf-window', 'Native comparisons')} ·
    <a href="{BLOB}/properties/reports/cdf-window-control.json">Three mutations</a> ·
    <a href="{BLOB}/properties/reports/cdf-boundary.json">Six boundary checks</a></p>
    <p>The two C++ frontends share one native engine. See
    <a href="{BLOB}/properties/reports/cpp-cdf-window.json">C++</a>,
    <a href="{BLOB}/properties/reports/cpp-cdf-window-fresh.json">fresh</a>,
    <a href="{BLOB}/properties/reports/cpp-cdf-boundary.json">boundary</a> and
    <a href="{BLOB}/properties/reports/cpp-adapted-cdf-window.json">adapted headers</a>,
    <a href="{BLOB}/properties/reports/cpp-adapted-cdf-window-fresh.json">fresh</a>,
    <a href="{BLOB}/properties/reports/cpp-adapted-cdf-boundary.json">boundary</a>.</p>
    <p><a href="findings.html#F325">COBOL previously missed 42 of 112 requests</a>.
    See the <a href="{BLOB}/properties/reports/cobol-cdf-history.json">historical rerun</a>,
    <a href="{BLOB}/properties/reports/cdf-fresh.json">96 varied budgets</a> and
    <a href="{BLOB}/properties/reports/cdf-replay.json">89 replay pairs</a>.</p>
    <h3>Original and native Python public calls</h3>
    <p>Matching callbacks and outcomes out of fourteen on the same inputs.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead>
    <tbody>{public_product_rows('cdf-window', steps, 14)}</tbody></table>
    {code}</details>'''


def shifted_filter_law(data):
    steps = ('base', 'positive_short', 'positive', 'positive_replay', 'positive_repair',
             'negative_short', 'negative', 'negative_replay', 'negative_repair')
    matched, rows, code = history_results(data, 'shifted-filter', 12, steps)
    headers = ''.join(f'<th>{label}</th>' for label in
                      ('Base', '+ short', '+ full', '+ replay', '+ repair',
                       '− short', '− full', '− replay', '− repair'))
    calls = public_product_rows('shifted-filter', steps, 12)
    return f'''<details class="prose" id="shifted-filter">
    <summary>Can a filter shrink near ±2⁶²? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Move the <a href="#filtered-history">parity filter</a> across positive
    and negative powers of two. An odd scale preserves parity. Reversing
    the sign swaps the ends of the failure window. The short budget must
    stop one valid case before failure. Full runs must reject choices
    during generation and shrinking and accept a smaller failure.</p>
    <p>Each cell counts exact traces or exact replay events and bytes out of 24.</p>
    <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{history_links('shifted-filter', 'Native comparisons')} ·
    <a href="{BLOB}/properties/reports/shifted-filter-control.json">Stream and recording mutations</a> ·
    <a href="{BLOB}/properties/reports/shifted-limits.json">Signed limits</a></p>
    <h3>Original and native Python public calls</h3>
    <p>Each cell counts matching callbacks and outcomes on twelve of the same inputs.</p>
    <table><thead><tr><th>Seed</th>{headers}</tr></thead><tbody>{calls}</tbody></table>
    <h3>COBOL verdicts</h3>
    <p>At −2³¹ a correct draw could produce a wrong verdict.
    <a href="findings.html#F323">The one-choice regression</a> compares
    an integer and its identity map. All
    <a href="{BLOB}/properties/reports/signed-conversion-positions.json">17 discrepancies</a>
    disappeared on the <a href="{BLOB}/properties/reports/shifted-generation-fixed.json">96 inputs</a>.
    A separate <a href="{BLOB}/properties/reports/shifted-generation-replay.json">replay pass</a>
    checked 133 failures and their repairs and skipped 155 nonfailures.</p>
    {code}</details>'''


def filtered_history_law(data):
    slug = 'filtered-history'
    steps = ('base', 'positive_short', 'positive', 'positive_replay', 'positive_repair',
             'negative_short', 'negative', 'negative_replay', 'negative_repair')
    matched, rows, code = history_results(data, slug, 12, steps)
    directory = ROOT / 'baselines/samples' / slug
    report = json.loads((ROOT / 'properties/reports/filtered-history.json').read_text())
    groups = {item['family'] for item in report['inputs']}
    report['upstream'] = [
        (f'<a href="{BLOB}/baselines/samples/{slug}/{key}.json">{esc(key)}</a>',
         upstream_sample(port, report, groups, directory))
        for key, port in sorted({p['baseline']: p for p in data if p.get('baseline')}.items())]
    originals = ''.join(
        f'<details><summary>{esc(group.removeprefix("filtered-").replace("_", " ").title())}</summary>'
        f'{upstream_results(group, report)}</details>' for group in sorted(groups))
    return f'''<details class="prose" id="filtered-history">
    <summary>Does a filter change when a failure shrinks? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Draw from −63 through 63. Keep only even numbers and fail from 31 through 63.
    With seed 306251199 the first eight draws are 0, −6, −43, −3, 31, 27, 2 and 52.
    The filter discards four, including 31. Three valid cases stop at 2.
    A fourth reaches 52 and the smallest failing input is 32.</p>
    <p>Now display <code>6 − x</code> and reverse the limits. The same input becomes −26.
    Every accepted reduction, rejected candidate, confirmation and raw choice should stay
    in the same order. We enumerate the small domain to check the minimum independently.</p>
    <details><summary>Compare native paths</summary>
    <p>Each column counts exact matches out of 24 histories. Short stops one valid case early.
    Full includes shrinking and the final recording. Replay repeats the failure.
    Repair moves the window and requires a passing event. A zero means the worker
    returned an error on these inputs. The supplemental scores do not affect ranking.</p>
    <table><thead><tr><th rowspan="2">Path</th><th rowspan="2">Base</th>
    <th colspan="4">Positive scale</th><th colspan="4">Negative scale</th></tr>
    <tr>{'<th>Short</th><th>Full</th><th>Replay</th><th>Repair</th>' * 2}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/filtered-history-before.json">Before C reduction</a> ·
    <a href="{BLOB}/properties/reports/filtered-history.json">Same inputs</a> ·
    <a href="{BLOB}/properties/reports/filtered-history-fresh.json">Fresh inputs</a> ·
    {history_links("kotlin-filtered-history", "Kotlin")} ·
    {history_links("cobol-filtered-history", "COBOL")} ·
    <a href="{BLOB}/properties/reports/lua-filtered-history.json">Lua recheck</a> ·
    <a href="{BLOB}/properties/reports/lua-filtered-history-fresh.json">Lua fresh</a></p></details>
    <details><summary>Compare original bindings</summary>
    <p>These use the 60 original search requests from the first batch.
    Failed searches also supply an unchanged recording. The changed predicate
    is checked separately on native paths.</p>{originals}</details>
    <details><summary>Read the executable property</summary>{code}</details></details>'''


def affine_history_law(data):
    matched, rows, code = history_results(data, 'affine-history', 17,
                                          ('raw', 'short', 'mapped', 'replay', 'repair'))
    return f'''<details class="prose" id="affine-history">
    <summary>Does changing units change the smallest failure? · {matched} of {len(rows)} paths matched every step</summary>
    <p>A sensor reports <code>7 − 2x</code>. A reading of 10 or higher breaks the limit.
    On the display, that means −13 or lower. Which number should we save?</p>
    <p>With seed 42, the first two readings pass. The third, 61, displays as −115.
    The shrinker accepts −51, −19, −15 and finally <strong>−13</strong>.
    The recording still holds <strong>10</strong>. Only the displayed values should
    change, even on unsuccessful attempts. <a href="implementation-smalltalk.html#guide-shrink-a-reading-after-changing-units">Try it in Pharo</a>.</p>
    <details><summary>Compare paths · 34 runs per column</summary>
    <p>Run the raw property, stop one draw early in the new units, then run the full
    mapped property. Replay the saved minimum twice. It must fail the original check
    and pass after the failure interval moves away.</p>
    <table><thead><tr><th>Path</th><th>Raw</th><th>Short</th><th>Mapped</th><th>Replay</th><th>Changed limit</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Each cell counts exact matches. Both batches include the sensor example and
    16 generated cases. Unsupported requests count as misses. These checks carry no ranking points.</p>
    <p><a href="{BLOB}/properties/reports/affine-history-before.json">Before the Pharo change</a> ·
    <a href="{BLOB}/properties/reports/affine-history.json">Same inputs</a> ·
    <a href="{BLOB}/properties/reports/affine-history-fresh.json">Fresh inputs</a> ·
    {history_links("kotlin-affine-history", "Kotlin")} ·
    {history_links("cobol-affine-history", "COBOL")} ·
    <a href="{BLOB}/properties/reports/lua-affine-history.json">Lua recheck</a> ·
    <a href="{BLOB}/properties/reports/lua-affine-history-fresh.json">Lua fresh</a></p></details>
    <details><summary>Read the executable property</summary>{code}</details></details>'''


def count_results(data, stem, script, steps, size, rerun=None):
    directory = ROOT / 'properties/reports'
    reports = [json.loads((directory / f'{stem}{suffix}.json').read_text())
               for suffix in ('', '-fresh')]
    if rerun:
        for suffix, report in zip(('', '-fresh'), reports):
            patch = json.loads((directory / f'{rerun}{suffix}.json').read_text())
            require(all(report[k] == patch[k] for k in ('seed', 'sha256', 'hegeltest', 'libhegel'))
                    and patch['workers'].keys() <= report['workers'].keys(), 'Different replay inputs')
            report['workers'].update(patch['workers'])
    labels, profiles = worker_labels(data), profile_links(data)
    keys = reports[0]['workers'].keys()
    require(keys == reports[1]['workers'].keys() <= labels.keys(), 'Missing count chain comparison')
    rows, matched = [], 0
    for key in sorted(keys, key=labels.get):
        groups = [report['workers'][key]['counts'] for report in reports]
        require(all(tuple(group) == steps and all(sum(g.values()) == size for g in group.values())
                    for group in groups), f'Incomplete counted replay for {key}')
        counts = [sum(group[step].get('exact', 0) for group in groups) for step in steps]
        matched += min(counts) == 2 * size
        cells = ''
        for step, exact in zip(steps, counts):
            skipped = sum(group[step].get('untested', 0) for group in groups)
            missed = 2 * size - skipped - exact
            note = (f'<br><small>{skipped} untested</small>' if skipped else '')
            if missed:
                note += f'<br><small>{missed} missed</small>'
            cells += f'<td>{exact}{note}</td>'
        name = worker_link(labels[key], key, profiles)
        rows.append(f'<tr><th>{name}</th>{cells}</tr>')
    code = ''
    for filename in (script, 'marker_chain.py'):
        source = (ROOT / 'properties' / filename).read_text()
        lines = source.splitlines(keepends=True)
        code += ''.join(excerpt(lines, node, node.name, filename)
                        for node in ast.parse(source).body if isinstance(node, ast.FunctionDef)
                        and (filename == script or node.name == 'compare'))
    return matched, rows, code


def count_comparison(data, stem, extra=None):
    def load(suffix):
        path = ROOT / f'properties/reports/{stem}{suffix}.json'
        return json.loads(path.read_text())

    before, repeat, fresh = (load(s) for s in ('-before', '', '-fresh'))
    require(before['inputs'] == repeat['inputs'] and before['sha256'] == repeat['sha256']
            and repeat['seed'] != fresh['seed'], 'Count schedules do not align')
    labels, profiles = worker_labels(data), profile_links(data)
    require(before['workers'].keys() <= repeat['workers'].keys()
            == fresh['workers'].keys() <= labels.keys(), 'Missing counted generator')

    def score(batch, key):
        if key not in batch['workers']:
            return '<td>Unmeasured</td>', False
        groups = Counter(case['family'] for case in batch['inputs'])
        row = batch['workers'][key]
        require(groups.keys() == row.keys(), 'Missing schedule group')
        details = []
        for family, n in groups.items():
            r = row[family]
            require(r['matched'] + r['errors'] + r['differences'] == n, 'Incomplete schedule')
            if r['matched'] != n:
                details.append(f'{esc(family)} · {r["errors"]} errors · {r["differences"]} differences')
        total = sum(r['matched'] for r in row.values())
        if sum(r['errors'] for r in row.values()) == len(batch['inputs']):
            return f'<td>0 / {len(batch["inputs"])}<br><small>All requests returned errors</small></td>', False
        issues = '<br><small>' + '<br>'.join(details) + '</small>' if details else ''
        return f'<td>{total} / {len(batch["inputs"])}{issues}</td>', not details

    batches = [before, repeat, fresh]
    heading = ''
    if extra:
        title, report = extra
        supplemental = json.loads((ROOT / f'properties/reports/{report}.json').read_text())
        require(supplemental['workers'].keys() == repeat['workers'].keys(),
                f'Missing supplemental results for {stem}')
        heading = f'<th>{esc(title)}</th>'
        batches.append(supplemental)
    rows, matched = [], 0
    for key in sorted(repeat['workers'], key=lambda k: (k not in before['workers'], labels[k])):
        cells, exact = zip(*(score(batch, key) for batch in batches))
        matched += all(exact[1:])
        rows.append(f'<tr><th>{worker_link(labels[key], key, profiles)}</th>{"".join(cells)}</tr>')
    filename = stem.replace('-', '_') + '.py'

    def snippets(path, names):
        source = (ROOT / 'properties' / path).read_text()
        return ''.join(excerpt(source.splitlines(keepends=True), node, node.name, path)
                       for node in ast.parse(source).body if isinstance(node, ast.FunctionDef)
                       and node.name in names)
    if stem == 'total-lower':
        code = (snippets(filename, ('programs', 'examples'))
                + snippets('total_unit.py', ('validate', 'cycle'))
                + snippets('total_values.py', ('programs', 'examples')))
    else:
        code = snippets(filename, ('programs', 'validate', 'schedule', 'cycle'))
    summary = f'{matched} of {len(rows)} paths matched every step'
    return summary, f'''
    <table><thead><tr><th>Path</th><th>Before</th><th>First run</th><th>Fresh seed</th>{heading}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/{stem}-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/{stem}.json">First run</a> ·
    <a href="{BLOB}/properties/reports/{stem}-fresh.json">Fresh seed</a></p>
    {code}'''


def packet_histories(data):
    sections = []
    for slug, title, count, distinct, steps, explanation in [
        ('count-copy-history', 'Can a copied count change the length of a packet?', 6, 138,
         [side+'_'+step for side in ('grow', 'trim')
          for step in ('prefix', 'extended', 'sized', 'filtered', 'replay', 'repair')],
         'At seed zero the tenth packet contains a count of two and readings 1 and 3. '
         'The next count is three. The callback keeps both readings and draws 2. '
         'A shorter count instead leaves an unused suffix. Check the consumed recording '
         'under two thresholds. '
         f'The <a href="{BLOB}/properties/reports/count-copy-history-limits.json">first fresh run</a> '
         'exposed eight errors each in Java and Racket for counts above ten.'),
        ('count-total-history', 'Which packet first reaches a new total?', 8, 75,
         ['scan', 'stop', 'fail', 'replay', 'repair'],
         'Choose a sum unseen in the first ten accepted packets. Stop one accepted case '
         'early, then let exactly that total fail with shrinking disabled. Four confirmation '
         'calls must precede the final callback. Dropping one changed all eight failure traces.')]:
        matched, rows, code = history_results(data, slug, count, steps)
        headers = ''.join(f'<th>{esc(step.replace("_", " "))}</th>' for step in steps)
        sections.append(f'''<details class="prose" id="{slug}">
        <summary>{title} · {matched} of {len(rows)} paths matched every step</summary>
        <p>{explanation}</p>
        <table><thead><tr><th>Path</th>{headers}</tr></thead><tbody>{''.join(rows)}</tbody></table>
        <p>Each cell counts exact matches in {2*count} executions. The two batches include
        {distinct} distinct requests per path outside the ranked matrix.</p>
        <p>{history_links(slug, 'All six paths')} ·
        <a href="{BLOB}/properties/reports/{slug}-control.json">Mutation results</a></p>
        <details><summary>Read the executable law</summary>{code}</details></details>''')
    return ''.join(sections)


def count_schedule_law(data):
    summary, comparison = count_comparison(data, 'count-schedule')
    return f'''<details class="prose" id="count-schedule">
    <summary>What changes after ten passing samples? · {summary}</summary>
    <p>A meter can send up to eight readings. With seed 0, the tenth sample contains four.
    Hegel copies the third reading into the count. Now the meter needs eight readings.
    Where do the extra four come from?</p>
    <table><thead><tr><th>Sample</th><th>Count</th><th>Readings</th></tr></thead><tbody>
    <tr><th>10</th><td>4</td><td>3, 7, <strong>8</strong>, 2</td></tr>
    <tr><th>11</th><td><strong>8</strong></td><td>3, 7, 8, 2, <strong>5, 2, 8, 3</strong></td></tr>
    </tbody></table>
    <p>The runner keeps the four saved readings and draws four fresh ones. Try it in
    <a href="implementation-dart.html#guide-what-happens-when-the-count-changes">Dart</a> or
    <a href="implementation-lira.html#guide-what-happens-when-the-count-changes">Lira</a>.
    Give the readings a shared allowance of eight and the eleventh sample changes to
    <code>[2, 2, 2, 0]</code>. Its count stays at four.</p>
    <ol><li>Ask for one passing sample. Check that the first random draw matches the one
    after the opening zero of a longer run.</li>
    <li>Ask for ten. Change the allowance and check that the counts agree through
    the tenth pass or an early health check. Rejections consume draws and leave the budget intact.</li>
    <li>Raise the budget again. Keep the entire earlier history, then compare each
    additional choice, bound and verdict with the reference.</li></ol>
    <details><summary>Try the property in six more languages</summary>
    <ul><li>Follow a meter from one reading to four in
    <a href="implementation-ada.html#guide-how-can-one-reading-turn-into-four">Ada</a> or
    <a href="implementation-cobol.html#guide-how-can-one-reading-turn-into-four">COBOL</a>.</li>
    <li>Check the length and each reading in
    <a href="implementation-fortran.html#guide-what-happens-when-the-count-changes">Fortran</a> or
    <a href="implementation-pascal.html#guide-what-happens-when-the-count-changes">Pascal</a>.</li>
    <li>Check a total in
    <a href="implementation-prolog.html#guide-can-the-readings-add-up-to-more-than-ten">SWI-Prolog</a>
    or a receipt in
    <a href="implementation-logtalk.html#guide-can-a-generated-receipt-exceed-the-budget">Logtalk</a>.</li></ul></details>
    <details><summary>Compare paths and inspect the test</summary>
    <p>Each cell counts complete histories. Only the eight newer generators have a before run.
    Both batches include the same three fixed examples. These checks add no ranking points.</p>
    {comparison}</details></details>'''


def count_empty_law(data):
    summary, comparison = count_comparison(data, 'count-empty')
    return f'''<details class="prose" id="count-empty">
    <summary>Why does a shrink attempt stop at sixteen readings? · {summary}</summary>
    <p>An empty sample already breaks the rule “send at least one reading.”
    The runner still tries larger counts to see how the program behaves.
    With only the count in the saved sample, the
    <a href="https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/index_passes.rs#L265-L270">Rust shrinker</a>
    allows this attempt sixteen extra draws.</p>
    <table><thead><tr><th>Requested</th><th>Received</th><th>What happens</th></tr></thead><tbody>
    <tr><th>16</th><td>16</td><td>The sample is complete. The property can run.</td></tr>
    <tr><th>17</th><td>16</td><td>The attempt stops before the property sees a sample.</td></tr>
    <tr><th>0</th><td>0</td><td>The final sample is complete and still fails.</td></tr></tbody></table>
    <p>Watch the interruption in
    <a href="implementation-ada.html#guide-why-does-the-seventeenth-reading-go-missing">Ada</a>,
    <a href="implementation-cobol.html#guide-why-does-the-seventeenth-reading-go-missing">COBOL</a> or
    <a href="implementation-dart.html#guide-why-does-the-seventeenth-reading-go-missing">Dart</a>.
    Try a different first sample in
    <a href="implementation-fortran.html#guide-can-the-failure-survive-an-empty-sample">Fortran</a> or
    <a href="implementation-pascal.html#guide-can-the-failure-survive-an-empty-sample">Pascal</a>.</p>
    <p>Follow an incomplete delivery in
    <a href="implementation-prolog.html#guide-shrink-an-incomplete-delivery">SWI-Prolog</a>,
    empty a basket in <a href="implementation-logtalk.html#guide-shrink-a-basket-to-zero">Logtalk</a>
    or <a href="implementation-lira.html#guide-does-an-empty-sample-count-as-a-pair">replay the empty recording in Lira</a>.
    The last example caught a <a href="findings.html#F272">filter bug</a>.</p>
    <details><summary>Compare paths and inspect the test</summary>
    <p>Each run pairs a one-case budget with a larger budget and changes the
    failure interval. The empty start also gets a divisibility filter.
    Across both runs, 128 comparisons cover 95 distinct requests. The fixed examples
    repeat, and the two windows coincide when the maximum is zero.
    The eight newer paths have a before run. These checks add no ranking points.</p>
    {comparison}</details></details>'''


def count_single_law(data):
    summary, comparison = count_comparison(data, 'count-single')
    return f'''<details class="prose" id="count-single">
    <summary>Is a zero reading the same as no readings? · {summary}</summary>
    <p>A silent meter passes. A batch of one to four readings fails.
    The first number on the tape is the count. <code>[0]</code> means silence.
    <code>[1, 0]</code> means the meter sent one reading of zero.</p>
    <p>Try seed 2 with a budget of two cases. Both runs below fail on the same
    two readings and shrink to the same single reading. Only the bounds differ.</p>
    <table><thead><tr><th>Limit</th><th>First failure</th><th>Interrupted attempts</th>
    <th>Smallest failure</th></tr></thead><tbody>
    <tr><th>Four per reading</th><td><code>[2, 0, 0]</code></td><td>6</td><td><code>[1, 0]</code></td></tr>
    <tr><th>Four shared</th><td><code>[2, 0, 0]</code></td><td>96</td><td><code>[1, 0]</code></td></tr>
    </tbody></table>
    <p><strong>Where do the extra 90 attempts come from?</strong> With a shared allowance,
    raising the count from one to two halves the reading limit. The
    <a href="https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mutation.rs#L89-L112">reference shrinker</a>
    tries fresh values when the range changes. Only two choices fit, the count and one reading.
    Each larger batch needs more. The runner stops after five consecutive interruptions
    for each of three larger counts. Six rounds give 5 × 3 × 6 = 90.</p>
    <p>Count the attempts in
    <a href="implementation-dart.html#guide-is-a-zero-reading-the-same-as-no-readings">Dart</a>
    or <a href="implementation-lira.html#guide-why-does-a-shared-limit-add-retries">Lira</a>.
    Compare the smallest failure in
    <a href="implementation-ada.html#guide-what-if-the-empty-sample-passes">Ada</a>,
    <a href="implementation-cobol.html#guide-what-if-the-empty-sample-passes">COBOL</a>,
    <a href="implementation-fortran.html#guide-what-if-an-empty-sample-passes">Fortran</a>,
    <a href="implementation-pascal.html#guide-what-if-an-empty-sample-passes">Pascal</a> or
    <a href="implementation-prolog.html#guide-is-a-zero-reading-the-same-as-no-readings">SWI-Prolog</a>.
    For a shopping example, try <a href="implementation-logtalk.html#guide-does-a-free-item-make-a-basket-empty">Logtalk</a>.</p>
    <details><summary>Compare paths and inspect the test</summary>
    <p>Each program runs with fixed and shared limits. One rule fails on any
    positive count. The other fails only at one. Each cell counts complete histories.
    The two batches share 16 requests and cover 80 distinct requests.
    The eight newer paths have a before run. These checks add no ranking points.</p>
    {comparison}</details></details>'''


def total_lower_law(data):
    summary, comparison = count_comparison(data, 'total-lower', ('Values 2–10', 'total-values'))
    return f'''<details class="prose" id="total-lower">
    <summary>Can seven shrink to one? · {summary}</summary>
    <p>With seed 275, a maximum of ten and a budget of one, a silent meter
    reports three readings. Even a single positive reading breaks the rule.
    Watch the runner simplify the packet in two steps.</p>
    <table><thead><tr><th>Readings</th><th>Recorded choices</th><th>Why it fails</th></tr></thead>
    <tbody><tr><td>7, 3, 3</td><td>[3, 7, 3, 3]</td><td>The total is thirteen</td></tr>
    <tr><td>7</td><td>[1, 7]</td><td>The first reading alone is positive</td></tr>
    <tr><td>1</td><td>[1, 1]</td><td>One is the smallest positive reading</td></tr></tbody></table>
    <p>Between the two improvements the runner tries <code>[7]</code> twice.
    Without the original count, seven becomes the count. Both attempts
    run out of input before the first reading. Try seed 8423675
    with the same settings. The original count is seven, so the runner can
    predict that outcome and skip both attempts.</p>
    <p>Print each improvement in <a href="implementation-dart.html#guide-can-seven-shrink-to-one">Dart</a>
    or compare the first and last failures in <a href="implementation-python.html#guide-can-seven-shrink-to-one">Python</a>.</p>
    <details><summary>Compare paths and inspect the test</summary>
    <p>The two batches cover 50 distinct requests. A separate
    <a href="{BLOB}/properties/reports/total-values.json">comparison of all nine starting readings</a>
    pairs each value from two through ten with equal and unequal counts.
    The <a href="{BLOB}/properties/reports/total-lower-replay.json">replay check</a>
    requires exact failure bytes and a passing callback after changing the rule.
    A zero first reading with a positive total still needs a different reduction.
    These checks add no ranking points.</p>
    {comparison}</details></details>'''


def total_unit_law(data):
    summary, comparison = count_comparison(data, 'total-unit', ('Holdout', 'total-unit-holdout'))
    return f'''<details class="prose" id="total-unit">
    <summary>Which reading broke the silence? · {summary}</summary>
    <p>A disconnected meter should report only zeros. With seed 42 and a budget
    of 16, the first signal is a one followed by a zero. The count comes first
    on the tape, so the packet reads <code>[2, 1, 0]</code>.</p>
    <table><thead><tr><th>Attempt</th><th>Fail above zero</th><th>Fail only at one</th><th>Keep it?</th></tr></thead>
    <tbody><tr><th>[0]</th><td>Pass</td><td>Pass</td><td>No signal</td></tr>
    <tr><th>[1, 1]</th><td>Fail</td><td>Fail</td><td>Yes, shorter</td></tr>
    <tr><th>[1, 0]</th><td>Pass</td><td>Pass</td><td>No signal</td></tr>
    <tr><th>[2, 1, 0]</th><td>Fail</td><td>Fail</td><td>Too long</td></tr>
    <tr><th>[1, 2]</th><td>Fail</td><td>Pass</td><td>Reading increased</td></tr></tbody></table>
    <p>Print the attempts in <a href="implementation-dart.html#guide-which-reading-broke-the-silence">Dart</a>,
    run the property in <a href="implementation-python.html#guide-which-reading-broke-the-silence">Python</a>
    or try the same idea with <a href="implementation-racket.html#guide-keep-one-price">a basket of free samples in Racket</a>.</p>
    <details><summary>Compare paths and inspect the test</summary>
    <p>We select seeds whose first failing packet begins with a reading of one.
    The second rule caps the failure window at the initial sum. Throughout both
    batches, 66 probe verdicts change while the choices and accepted steps stay
    fixed. The 64 runs cover 50 distinct requests, including shared limits.</p>
    <p>A <a href="{BLOB}/properties/reports/total-unit-holdout.json">third batch</a>
    used a seed drawn after the code was committed. All 42 paths matched
    20 new requests and 12 repeated examples.</p>
    <p>The <a href="{BLOB}/properties/reports/total-unit-replay.json">replay report</a>
    checks the same failure bytes against both the original rule and a new rule
    that passes. This subset adds no ranking points. See <a href="#total-lower">how larger readings shrink</a>.</p>
    {comparison}</details></details>'''


def total_empty_law(data):
    summary, comparison = count_comparison(data, 'total-empty')
    return f'''<details class="prose" id="total-empty">
    <summary>Why keep searching after reaching zero? · {summary}</summary>
    <p>Suppose a meter must report a positive total. An empty packet fails immediately.
    The runner still tries nearby counts. If a probe asks for more readings than
    the tape can provide, we should see how far it got.</p>
    <table><thead><tr><th>Draws</th><th>Meaning</th><th>Require a positive total</th>
    <th>Also filter out totals indivisible by three</th></tr></thead>
    <tbody><tr><th>[1, 4]</th><td>One reading totaling four</td><td>Pass</td><td>Reject</td></tr>
    <tr><th>[5, 2, 3, 0, 4, 5]</th><td>Five readings totaling fourteen</td><td>Pass</td><td>Reject</td></tr>
    <tr><th>[2]</th><td>Count only, both readings missing</td><td>Interrupted</td><td>Interrupted</td></tr></tbody></table>
    <p>Run <a href="implementation-dart.html#guide-why-try-a-larger-packet-after-reaching-zero">the meter example in Dart</a>
    or <a href="implementation-python.html#guide-why-try-a-larger-packet-after-reaching-zero">Python</a>.
    You can also start from <a href="implementation-go.html#guide-what-if-an-empty-packet-fails">a nonempty packet in Go</a>.
    All three examples end at <code>[0]</code>. The zero encodes the count.</p>
    <details><summary>Compare paths and inspect the test</summary>
    <p>The two batches cover 94 distinct requests. They include 2,358 interrupted probes.
    The <a href="{BLOB}/properties/reports/total-empty-replay.json">replay check</a>
    requires identical failure bytes and a passing callback after moving the failure window to one.
    See <a href="#total-unit">the one-reading comparison</a> for a positive minimum. This comparison adds no ranking points.</p>
    {comparison}</details></details>'''


def projection_replay_law(data, family='projection-replay'):
    directory = ROOT / 'properties/reports'
    before, current, fresh = [
        json.loads((directory / f'{family}{suffix}.json').read_text())
        for suffix in ('-before', '', '-fresh')]
    require(before['examples'] == current['examples'] and current['seed'] != fresh['seed']
            and before['workers'].keys() == current['workers'].keys() == fresh['workers'].keys(),
            'Mismatched projection replay reports')
    labels, links = worker_labels(data), profile_links(data)
    rows = []
    groups = list(next(iter(current['workers'].values()))['groups'])
    complete = 0
    for key in sorted(current['workers'], key=labels.get):
        cells = []
        for report in (before, current, fresh):
            n = len(report['examples'])
            result = report['workers'][key]
            require(set(result['groups']) == set(groups), 'Missing projection replay group')
            issues = []
            for name, score in result['groups'].items():
                require(score['matched'] + score['differences'] + score['untested'] == n,
                        'Incomplete projection replay')
                if score['matched'] < n:
                    issues.append(f"{esc(name)} · {score['differences']} differed · {score['untested']} untested")
            require((result['matched'] == n) == (not issues), 'Incorrect complete history count')
            notes = '<br><small>' + '<br>'.join(issues) + '</small>' if issues else ''
            cells.append(f'<td>{result["matched"]} / {n}{notes}</td>')
        complete += all(r['workers'][key]['matched'] == len(r['examples']) for r in (current, fresh))
        rows.append(f'<tr><th>{worker_link(labels[key], key, links)}</th>{"".join(cells)}</tr>')

    source = (ROOT / 'properties/projection_replay.py').read_text()
    functions = {
        'projection-replay': ('history', 'variants', 'probes'),
        'projection-tails': ('tails', 'probes'),
        'projection-frames': ('frames', 'probes'),
    }[family]
    code = ''.join(excerpt(source.splitlines(keepends=True), node, node.name, 'projection_replay.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef)
                   and node.name in functions)
    if family in ('projection-tails', 'projection-frames'):
        finding, label = ('F275', 'Why three paths differed') if family == 'projection-tails' else ('F276', 'Why C differed')
        evidence = f'''<p><a href="findings.html#{finding}">{label}</a> ·
        <a href="{BLOB}/properties/reports/{family}-before.json">Before</a> ·
        <a href="{BLOB}/properties/reports/{family}.json">Repeat</a> ·
        <a href="{BLOB}/properties/reports/{family}-fresh.json">Fresh seed</a></p>
        <table><thead><tr><th>Path</th><th>Before</th><th>Repeat</th><th>Fresh seed</th></tr></thead>
        <tbody>{''.join(rows)}</tbody></table>{code}'''
    if family == 'projection-frames':
        return f'''<details class="prose" id="projection-frames">
        <summary>Can a second compressed stream change the result? · {complete} of {len(rows)} paths matched every replay</summary>
        <p>Compress the recording of −1, then append a compressed recording of zero.
        Reading the first stream gives four under 5x + 9. Reading the second gives nine,
        which fails the filter for multiples of four. The first stream alone determines replay.</p>
        <table><thead><tr><th>First stream</th><th>What follows</th><th>Expected</th></tr></thead>
        <tbody><tr><td>Complete</td><td>Nothing, one byte, a recording of zero or a damaged stream</td>
        <td>Fail at four. Pass when the failure window moves to five through six.</td></tr>
        <tr><td>Bad checksum</td><td>A complete copy</td><td>Invalid</td></tr>
        <tr><td>Missing checksum byte</td><td>Nothing</td><td>Invalid</td></tr>
        <tr><td>Valid compression, missing the last choice byte</td><td>The missing byte, compressed separately</td>
        <td>Invalid</td></tr></tbody></table>
        <p>The reference rejects invalid inputs before the callback. Native workers must return an error.
        A history counts only when all eleven checks agree, including the consumed choice bytes.
        Some recordings include an unread nested group. The two batches cover 143 distinct requests
        across 19 reference histories.</p>
        <p>Counting shared controls once across the <a href="#projection-replay">formula</a>,
        <a href="#projection-tails">unread choice</a> and compressed stream checks gives 323 distinct
        native replay requests from 55 reference histories. These checks do not affect ranking.</p>
        {evidence}</details>'''

    if family == 'projection-tails':
        return f'''<details class="prose" id="projection-tails">
        <summary>When does an unread choice matter? · {complete} of {len(rows)} paths matched every replay</summary>
        <p>A recording starts with −1. The formula 5x + 9 gives four, which passes the filter
        for multiples of four. The callback stops after this draw. Append a nested group of choices
        and remove its final byte. Change only the number of declared choices.</p>
        <table><thead><tr><th>Declared</th><th>Second choice</th><th>Fail at four</th><th>Fail at five or six</th></tr></thead>
        <tbody><tr><td>Two</td><td>Complete</td><td>Fail</td><td>Pass</td></tr>
        <tr><td>Two</td><td>Truncated</td><td>Invalid before the callback</td><td>Untested</td></tr>
        <tr><td>One</td><td>Truncated, outside the count</td><td>Fail</td><td>Pass</td></tr></tbody></table>
        <p>Both valid cases must return only the consumed −1 in its shortest signed encoding.
        Each history includes a control without the extra bytes. The two batches cover 90 distinct
        requests across 19 reference search histories. Each cell counts histories matching all six
        checks. A decoder that rejects both complete and broken groups earns no history credit.
        The first run checked the filter before testing truncation. The runner now requires a
        successful replay with a complete group first. Both controls passed on the repeat and fresh runs.
        These checks cover native replay only and do not affect ranking.</p>
        {evidence}</details>'''

    folder = ROOT / 'baselines/samples' / family
    current['upstream'] = [
        (f'<a href="{BLOB}/baselines/samples/{family}/{key}.json">{esc(key)}</a>',
         upstream_sample(port, current, {family}, folder))
        for key, port in sorted({p['baseline']: p for p in data if p.get('baseline')}.items())]
    return f'''<details class="prose" id="projection-replay">
    <summary>What survives a changed formula? · {complete} of {len(rows)} paths matched every replay</summary>
    <p>Draw an integer from −9 through 9. Fail when −5 times that integer reaches five.
    At seed 0 the smallest failure uses −1. The recording <code>AAEAAAAACgEAAAD/</code>
    stores −1, even though the callback saw five.</p>
    <table><thead><tr><th>Replay the same −1</th><th>Callback</th><th>Outcome</th></tr></thead>
    <tbody><tr><td>Require multiples of four and fail at four. Use 5x + 9.</td><td>4</td><td>Fail</td></tr>
    <tr><td>Move the failure window to 5…6 or 2…3.</td><td>4</td><td>Pass</td></tr>
    <tr><td>Use 5x + 10 and fail at five. Keep the filter.</td><td>5</td><td>Rejected before the assertion</td></tr>
    <tr><td>Allow only four as a source integer.</td><td>No draw</td><td>Choice outside the domain</td></tr></tbody></table>
    <p>The <a href="https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L233-L270">Rust runner</a>
    retries up to four times. The native protocol compares one final event and its consumed tape.
    Filtered and incompatible inputs must return an error. A worker earns credit for these only
    after reproducing the filtered control.</p>
    <h4>Native replay</h4>
    <p>Each score counts histories that matched all eight variants, including a constant map
    and a singleton domain. Across both batches there are 19 distinct search histories
    and 111 distinct replay requests. The reference performed the searches and shrinking.
    This comparison contributes no additional ranking points.</p>
    <table><thead><tr><th>Path</th><th>Before</th><th>Repeat</th><th>Fresh seed</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/projection-replay-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/projection-replay.json">Repeat</a> ·
    <a href="{BLOB}/properties/reports/projection-replay-fresh.json">Fresh seed</a></p>
    <p>The original bindings use the ten initial searches and the unchanged failure recordings.
    The changed predicates above are tested only on the native paths.</p>
    {upstream_results(family, current)}
    {code}</details>'''


def affine_filter_law(data):
    summary, comparison = count_comparison(data, 'affine-filter')
    inputs = json.loads((ROOT / 'properties/reports/affine-filter.json').read_text())['inputs']
    return f'''<details class="prose" id="affine-filter">
    <summary>Which value does a filter see? · {summary}</summary>
    <p>Draw 3 and multiply by −4. The choice node records 3. The property sees −12,
    which passes a filter for multiples of six. Filtering the raw draw would reject it.</p>
    <h4>Three transformations of one stream</h4>
    <p>For each raw draw <var>x</var>, compute <var>y = ax</var> and keep multiples of
    <var>d</var>. Run the same seed with <var>d − y</var>. Every acceptance decision,
    underlying choice and stopping point must stay the same. Then try <var>y + 1</var>.
    At least one verdict must change, and the choices must agree until one run stops.</p>
    <p>When the scale is zero, the three maps always return 0, 2 and 1 for divisor 2.
    The first two finish after two valid trials. The third triggers the warning after 50
    rejections or runs out of attempts after 459 when the warning is suppressed.
    See <a href="#filter-budget">how rejection budgets work</a>.</p>
    <h4>Native traces</h4>
    <p>Two batches cover 90 distinct requests. Each repeats 18 fixed requests and
    adds 36 generated ones. The first seven paths tested included C and Dart,
    which initially rejected all 54 requests. Unmeasured cells mark paths added
    after that first comparison. The <a href="{BLOB}/properties/reports/affine-filter-expanded.json">expanded run</a>
    and <a href="{BLOB}/properties/reports/affine-filter-expanded-fresh.json">second seed</a>
    exposed five more gaps before the final two runs. This supplemental law contributes no extra rank points.</p>
    {comparison}
    {original_inputs(data, inputs, 'affine-filter')}
    </details>'''


def filter_budget_law(data):
    summary, comparison = count_comparison(data, 'filter-budget')
    inputs = json.loads((ROOT / 'properties/reports/filter-budget.json').read_text())['inputs']
    return f'''<details class="prose" id="filter-budget">
    <summary>Did eleven cases really pass? · {summary}</summary>
    <p>A passing result can hide a shortfall. Draw from 1 through 1,000 with seed 7,
    accept only multiples of 1,000 and suppress the filter warning. Ask for eleven cases.
    Two pass. The 659th rejection ends the search with a pass. Reject every input instead
    and the 459th rejection ends it as unsatisfiable.</p>
    <p>Try counting the accepted cases in
    <a href="implementation-c.html#guide-did-eleven-cases-really-pass">C</a> or
    <a href="implementation-dart.html#guide-did-eleven-cases-really-pass">Dart</a>.</p>
    <h4>What happens on attempt 59?</h4>
    <p>Draw from −100 through 100 with a budget of eleven.
    The <a href="https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L165-L195">runner</a>
    checks for 50 rejections only while fewer than ten cases have passed.</p>
    <table><thead><tr><th>Accept</th><th>Seed</th><th>Passed / rejected</th>
    <th>Warning enabled</th><th>Warning suppressed</th></tr></thead>
    <tbody><tr><td>Multiples of 6</td><td>12</td><td>9 / 50</td>
    <td>Health check at 59</td><td>Pass at 62</td></tr>
    <tr><td>Multiples of 21</td><td>28</td><td>10 / 49</td>
    <td>Pass at 69</td><td>Pass at 69</td></tr></tbody></table>
    <h4>Native traces</h4>
    <p>Each batch checks 80 requests across four budgets and both settings.
    The two batches share 32 boundary cases and cover 128 distinct requests.
    We compare every draw, choice node, verdict and final result. This supplemental
    check leaves the property rankings unchanged.</p>
    {comparison}
    {original_inputs(data, inputs, 'filter-budget')}
    </details>'''


def total_schedule_law(data):
    summary, comparison = count_comparison(data, 'total-schedule')
    return f'''<details class="prose" id="total-schedule">
    <summary>Which packet first crosses the limit? · {summary}</summary>
    <p>The meter sends up to five readings. An alarm sounds when their sum
    is exactly ten. With seed 42 and a budget of 16 packets, the first failure
    occurs on packet eleven. The runner copied packet ten and changed a zero to a one.</p>
    <table><thead><tr><th>Packet</th><th>Count</th><th>Readings</th><th>Total</th><th>Result</th></tr></thead>
    <tbody><tr><th>10</th><td>5</td><td>4, 1, <strong>0</strong>, 3, 1</td><td>9</td><td>Pass</td></tr>
    <tr><th>11</th><td>5</td><td>4, 1, <strong>1</strong>, 3, 1</td><td>10</td><td>Fail</td></tr></tbody></table>
    <p>Change the rule to “more than ten” and the alarm sounds earlier.
    Packet eight contains 5, 5, 2 and 0. Its total of twelve passed the
    exact-ten test. Both runs must agree on every choice up to that point.</p>
    <p>Try one packet in <a href="implementation-python.html#guide-keep-the-first-failing-total">Python</a>,
    <a href="implementation-racket.html#guide-keep-the-first-failing-total">Racket</a> or
    <a href="implementation-prolog.html#guide-keep-the-first-failing-total">SWI-Prolog</a>.
    Change the limit in <a href="implementation-dart.html#guide-can-a-shared-limit-silence-the-alarm">Dart</a>,
    <a href="implementation-ada.html#guide-why-does-sharing-the-limit-change-the-result">Ada</a> or
    <a href="implementation-lira.html#guide-can-the-same-packet-trip-the-alarm">Lira</a>.</p>
    <details><summary>Compare paths and inspect the test</summary>
    <p>We first scan for totals with an unreachable threshold. Then we test an exact total
    and a threshold one higher, with individual and shared limits. The
    <a href="https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L635-L677">reference runner</a>
    counts passing packets toward the budget. Rejecting 50 before ten pass trips a health check.
    When a packet fails with shrinking off, four confirmations precede the final callback.</p>
    <p>The batches cover 113 distinct requests. Each includes 28 failures, 40 passes and
    four health checks. The <a href="{BLOB}/properties/reports/total-schedule-replay.json">replay report</a>
    checks the failure bytes again after moving the threshold above the recorded sum.
    This comparison adds no ranking points and covers generation without shrinking.</p>
    {comparison}</details></details>'''


def count_totals_law(data):
    steps = ('restore', 'switch', 'exact', 'raise', 'share', 'multiple', 'filter', 'restart')
    matched, rows, code = count_results(data, 'count-totals', 'count_totals.py', steps, 16)
    return f'''<details class="prose" id="count-totals">
    <summary>Does the count belong in the total? · {matched} of {len(rows)} paths matched every step</summary>
    <p>A receipt stores <code>[2, 3, 4, 8]</code>. The first number asks for two prices.
    The cashier reads 3 and 4, then stops. The bill is <strong>7</strong>. The 8 goes unread.</p>
    <table><thead><tr><th>Step</th><th>Rule</th><th>Result for this receipt</th></tr></thead><tbody>
    <tr><th>1 · Restore</th><td>Fail at exactly two items</td><td>Fail. Save <code>[2, 3, 4]</code>.</td></tr>
    <tr><th>2 · Switch</th><td>Fail at a total of two</td><td>Pass. The two prices add up to seven.</td></tr>
    <tr><th>3 · Exact</th><td>Fail at a total of seven</td><td>Fail. The count contributes nothing.</td></tr>
    <tr><th>4 · Raise</th><td>Fail at a total of eight</td><td>Pass. Keep the same recording.</td></tr>
    <tr><th>5 · Share</th><td>Split the maximum of eight between the two items</td><td>Both prices fit. Seven still fails.</td></tr>
    <tr><th>6 · Multiple</th><td>Only test multiples of seven</td><td>Fail. The total passes the filter.</td></tr>
    <tr><th>7 · Filter</th><td>Only test multiples of eight</td><td>Reject. No failure can be replayed.</td></tr>
    <tr><th>8 · Restart</th><td>Reopen the original tape without the filter</td><td>Fail at seven. Drop the spare 8 again.</td></tr>
    </tbody></table>
    <p>Follow the receipt in <a href="implementation-python.html#guide-what-does-a-two-item-receipt-cost">Python</a>,
    <a href="implementation-typescript.html#guide-which-prices-belong-to-the-receipt">TypeScript</a> or
    <a href="implementation-logtalk.html#guide-what-is-the-total-on-this-receipt">Logtalk</a>.
    Try a meter in <a href="implementation-dart.html#guide-what-does-the-packet-add-up-to">Dart</a> or
    <a href="implementation-racket.html#guide-which-readings-count-toward-the-total">Racket</a>.</p>
    <details><summary>Compare paths · 32 runs per step</summary>
    <p>Steps two through seven reuse each worker’s last saved bytes. Each run checks
    the verdict, the consumed choices, their bounds and the exact saved bytes.
    A rejected filter must return a replay error. The
    <a href="https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L249-L275">reference runner</a>
    also reports a missing failure when the callback passes. We check that the
    callback actually finished before accepting a pass.</p>
    <table><thead><tr><th>Path</th>{''.join(f'<th>{i}</th>' for i in range(1, 9))}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>The two batches overlap and cover 26 distinct inputs. These checks cover
    replay only and add no ranking points.
    <a href="{BLOB}/properties/reports/count-totals-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/count-totals.json">First batch</a> ·
    <a href="{BLOB}/properties/reports/count-totals-fresh.json">Second batch</a></p></details>
    <details><summary>Read the executable checks</summary>{code}</details></details>'''


def count_groups_law(data):
    summary, comparison = count_comparison(data, 'count-groups')
    return f'''<details class="prose" id="count-groups">
    <summary>Which threes can disappear? · {summary}</summary>
    <p>A meter drops packets with exactly three readings. The first number
    tells us how many readings follow. Seed 275 gives us three copies of
    the number 3, but only two are measurements.</p>
    <table><thead><tr><th>Attempt</th><th>Count</th><th>Readings</th><th>Outcome</th></tr></thead>
    <tbody><tr><th>First packet</th><td>3</td><td>7, 3, 3</td><td>Fails</td></tr>
    <tr><th>Drop the last reading</th><td>2</td><td>7, 3</td><td>Passes</td></tr>
    <tr><th>Clear both matching readings</th><td>3</td><td>7, 0, 0</td><td>Still fails</td></tr>
    <tr><th>Clear the remaining reading</th><td>3</td><td>0, 0, 0</td><td>Smallest failure</td></tr></tbody></table>
    <p>These are four of the 110 callbacks. The
    <a href="https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L469-L536">reference shrinker</a>
    tries equal integers together. The count must stay at three for the bug to survive.</p>
    <p>Run this example in <a href="implementation-dart.html#guide-which-threes-can-disappear">Dart</a> or
    <a href="implementation-lira.html#guide-can-two-readings-shrink-together">Lira</a>. Try different inputs in
    <a href="implementation-pascal.html#guide-what-if-exactly-three-readings-cause-a-failure">Pascal</a>,
    <a href="implementation-fortran.html#guide-what-if-exactly-three-readings-cause-a-failure">Fortran</a> or
    <a href="implementation-prolog.html#guide-keep-exactly-three-readings">SWI-Prolog</a>.
    See what happens when the matches are separated in
    <a href="implementation-ada.html#guide-why-did-two-readings-change-together">Ada</a> and
    <a href="implementation-cobol.html#guide-why-did-two-readings-change-together">COBOL</a>,
    or try a <a href="implementation-logtalk.html#guide-reproduce-a-three-item-checkout-bug">three-item checkout in Logtalk</a>.</p>
    <details><summary>Compare paths and inspect the test</summary>
    <p>Require batches in multiples of three and the two-reading packet gets rejected.
    Then divide the maximum of ten among the readings. The first packet now holds
    2, 1 and 1. Every reading must fit its new range as the count changes.
    The run takes 388 callbacks and reaches the same smallest failure.</p>
    <p>We check the complete history for each rule, from three through ten retained readings.
    The two sets share 24 fixed requests and add 48 generated ones. These checks overlap
    ten ranked families and add no points. See the
    <a href="{BLOB}/properties/reports/count-groups-replay.json">64 saved histories</a> and
    <a href="{BLOB}/properties/reports/count-groups-exact.json">41 exact replays with changed predicates</a>
    for each of the eight updated paths. Seven requests in the first run produced no failure to replay.</p>
    {comparison}</details></details>'''


def count_pairs_law(data):
    summary, comparison = count_comparison(data, 'count-pairs')
    return f'''<details class="prose" id="count-pairs">
    <summary>Did one reading pass, or did the filter skip it? · {summary}</summary>
    <p>A meter sends readings of 3 and 4. The property fails on batches of two
    to four readings. The runner tries dropping the second reading.
    With seed 1 and eight cases, the same probe now has two possible outcomes.</p>
    <table><thead><tr><th>Rule</th><th>First shorter sample</th><th>Verdict</th>
    <th>Smallest failure</th></tr></thead><tbody>
    <tr><th>Accept every count</th><td><code>[1, 3]</code></td><td>Pass</td><td><code>[2, 0, 0]</code></td></tr>
    <tr><th>Require pairs</th><td><code>[1, 3]</code></td><td>Reject</td><td><code>[2, 0, 0]</code></td></tr>
    </tbody></table>
    <p>The first number is the count. In the first run, the property sees a
    single reading of 3 and passes. In the second, the filter rejects the
    sample before the property runs. In both runs the
    <a href="https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/coarse.rs#L84-L102">reference shrinker</a>
    tries three fresh continuations after the shorter sample. Even an identical
    retry counts as a callback.</p>
    <p>Follow the shorter batch in
    <a href="implementation-dart.html#guide-what-happens-to-a-single-reading">Dart</a>,
    <a href="implementation-fortran.html#guide-what-if-the-meter-reads-in-pairs">Fortran</a>,
    <a href="implementation-pascal.html#guide-what-if-the-meter-reads-in-pairs">Pascal</a> or
    <a href="implementation-prolog.html#guide-what-if-readings-come-in-pairs">SWI-Prolog</a>.
    Try selling items in pairs in <a href="implementation-logtalk.html#guide-sell-items-in-pairs">Logtalk</a>.</p>
    <p><strong>What if only one reading can fail?</strong> Keep the even filter.
    Now no sample can reach the failure rule with a count of one. The same seed
    produces eight passes and twelve rejections. Try this in
    <a href="implementation-ada.html#guide-can-a-filter-rule-out-every-failure">Ada</a>,
    <a href="implementation-cobol.html#guide-can-a-filter-rule-out-every-failure">COBOL</a> or
    <a href="implementation-lira.html#guide-why-can-a-failing-count-never-occur">Lira</a>.</p>
    <details><summary>Compare paths and inspect the test</summary>
    <p>Each example runs under four rules. With an even filter, moving the lower
    threshold from two to one must leave every callback unchanged. Restricting
    the failure interval to one removes all possible failures. Each cell counts
    complete histories. The two batches share 16 requests, covering 80 distinct
    requests. The eight newer paths have a before run. No ranking points are added.</p>
    <p>Replay and history checks for <a href="{BLOB}/properties/reports/count-pairs-replay-1.json">one reading</a>
    and <a href="{BLOB}/properties/reports/count-pairs-replay-2.json">two readings</a>.</p>
    {comparison}</details></details>'''


def count_span_law(data):
    directory = ROOT / 'properties/reports'

    def read(stem):
        return json.loads((directory / (stem + '.json')).read_text())

    baseline, other, current, fresh, distance = map(read, (
        'count-span-before', 'count-span-other', 'count-span', 'count-span-fresh', 'count-distance'))
    require(baseline['sha256'] == other['sha256'] == current['sha256']
            and baseline['workers'].keys().isdisjoint(other['workers']), 'Mismatched original recordings')
    earlier = {**baseline['workers'], **other['workers']}
    labels, profiles = worker_labels(data), profile_links(data)
    require(earlier.keys() == current['workers'].keys() == fresh['workers'].keys()
            == distance['workers'].keys() <= labels.keys(), 'Incomplete long recording comparison')
    steps = ('restore', 'raise', 'narrow', 'restart', 'trim')

    def score(row, size):
        groups = row['counts']
        require(tuple(groups) == steps and all(sum(g.values()) == size for g in groups.values()),
                'Missing long recording steps')
        exact = sum(g.get('exact', 0) for g in groups.values())
        issues = []
        for name in steps:
            for category, n in groups[name].items():
                if category != 'exact':
                    issues.append(f'{name} · {n} {category.removeprefix("replay:")}')
        note = '<br><small>' + '<br>'.join(map(esc, issues)) + '</small>' if issues else ''
        return (f'<td>{exact} / {size * len(steps)}{note}</td>', not issues)

    rows, original, matched = [], 0, 0
    for key in sorted(earlier, key=labels.get):
        cells, complete = zip(*(score(group[key], size) for group, size in (
            (earlier, 10), (current['workers'], 10), (fresh['workers'], 10), (distance['workers'], 2))))
        original += complete[0]
        matched += all(complete[1:])
        name = worker_link(labels[key], key, profiles)
        rows.append(f'<tr><th>{name}</th>{"".join(cells)}</tr>')
    code = ''
    for filename in ('count_span.py', 'count_distance.py'):
        source = (ROOT / 'properties' / filename).read_text()
        code += ''.join(excerpt(source.splitlines(keepends=True), node, node.name, filename)
                        for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f'''<details class="prose" id="count-span">
    <summary>Do long recordings survive a change of limits? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Two meters save the same number of readings. One keeps returning 127.
    The other sometimes returns 128. Each 128 needs an extra byte to keep its sign.
    That difference can push a recording past the writer’s compression limit.
    Try saving 1,024 readings in
    <a href="implementation-python.html#guide-will-saving-the-same-readings-produce-the-same-bytes">Python</a>
    or <a href="implementation-racket.html#guide-will-saving-the-same-readings-produce-the-same-bytes">Racket</a>.</p>
    <ol><li><b>Restore</b> a plain recording. Compare its readings, bounds and compressed bytes.</li>
    <li><b>Raise</b> the failure threshold. A passing replay should return the same bytes.</li>
    <li><b>Narrow</b> the shared maximum by one. The largest reading no longer fits.</li>
    <li><b>Restart</b> with the original readings and a count of one. Keep only the first reading.</li>
    <li><b>Trim</b> the maximum to fit that reading and reopen the two saved choices.</li></ol>
    <details><summary>Compare paths · {original} matched the original batch before repairs</summary>
    <p>Each cell counts matching steps. An envelope difference means the choices match but the
    bytes differ. An error means the worker refused a valid replay. Missing recordings leave
    dependent steps untested. The last column repeats a value after 5,579 or 8,171 bytes.
    The batches overlap and add no ranking points.</p>
    <table><thead><tr><th>Path</th><th>Before</th><th>Same inputs</th><th>Fresh seed</th>
    <th>Distant repeats</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/count-span-before.json">First eight paths</a> ·
    <a href="{BLOB}/properties/reports/count-span-other.json">Other paths</a> ·
    <a href="{BLOB}/properties/reports/count-span.json">Same inputs</a> ·
    <a href="{BLOB}/properties/reports/count-span-fresh.json">Fresh seed</a> ·
    <a href="{BLOB}/properties/reports/count-distance.json">Distant repeats</a></p></details>
    <details><summary>Read the executable checks</summary>{code}</details></details>'''


def count_edit_law(data):
    steps = ('restore', 'lower', 'restart', 'extend', 'fit', 'share')
    matched, rows, code = count_results(data, 'count-edit', 'count_edit.py', steps, 16)
    capacity = json.loads((ROOT / 'properties/reports/count-capacity-expanded.json').read_text())
    sizes = [req['program']['fail_at'] for req in capacity['requests']]
    labels, profiles = worker_labels(data), profile_links(data)
    results = {'exact': '✓', 'replay:error': 'Error', 'replay:envelope': 'Bytes'}
    limits = []
    for key, probes in sorted(capacity['workers'].items(), key=lambda row: labels[row[0]]):
        require(list(probes) == list(map(str, sizes)), f'Missing recorded lengths for {key}')
        name = worker_link(labels[key], key, profiles)
        cells = ''.join(f'<td>{results[value]}</td>' for value in probes.values())
        limits.append(f'<tr><th>{name}</th>{cells}</tr>')
    source = (ROOT / 'properties/count_capacity.py').read_text()
    code += ''.join(excerpt(source.splitlines(keepends=True), node, node.name, 'count_capacity.py')
                    for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f'''<details class="prose" id="count-edit">
    <summary>Can adding a reading invalidate an earlier one? · {matched} of {len(rows)} paths matched every step</summary>
    <p>A meter has ten units to share. Two readings can each use five.
    Three readings can use only three apiece, even when the third is zero.
    Try it in <a href="implementation-dart.html#guide-can-one-extra-reading-change-the-first-two">Dart</a>
    or <a href="implementation-lira.html#guide-why-does-a-third-reading-invalidate-the-second">Lira</a>.</p>
    <table><thead><tr><th>Step</th><th>Recording</th><th>Expected result</th></tr></thead><tbody>
    <tr><th>1</th><td>2, 1, 5, 0</td><td>Fail at exactly two readings. Drop the spare zero.</td></tr>
    <tr><th>2</th><td>2, 1, 5</td><td>Pass when failures stop at one reading.</td></tr>
    <tr><th>3</th><td>3, 1, 5, 0</td><td>Edit only the original count. Give each reading ten units. Pass at three.</td></tr>
    <tr><th>4</th><td>3, 1, 5, 0</td><td>Extend the failure window through three. Fail.</td></tr>
    <tr><th>5</th><td>3, 1, 5, 0</td><td>Share fifteen units. Five fits exactly.</td></tr>
    <tr><th>6</th><td>3, 1, 5, 0</td><td>Share ten units. Reject five before reaching the zero.</td></tr>
    </tbody></table>
    <details><summary>Compare paths · 32 runs per step</summary>
    <table><thead><tr><th>Path</th>{''.join(f'<th>{i}</th>' for i in range(1, 7))}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Steps use the preceding worker recording except at the explicit edit in step three.
    Batches overlap and add no ranking points.
    <a href="{BLOB}/properties/reports/count-edit.json">First batch</a> ·
    <a href="{BLOB}/properties/reports/count-edit-fresh.json">Second batch</a></p></details>
    <details id="count-capacity"><summary>How many readings fit? · {len(limits)} newly supported paths</summary>
    <p>Keep the maximum at 1,024. Each column gives the actual number of readings, all set to one.
    A tick means the entire event and recording matched. Error means the worker refused a valid recording.
    Bytes means only the compression differed. These samples do not affect rankings.</p>
    <table><thead><tr><th>Path</th>{''.join(f'<th>{n}</th>' for n in sizes)}</tr></thead>
    <tbody>{''.join(limits)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/count-capacity.json">Before compression changes</a> ·
    <a href="{BLOB}/properties/reports/count-capacity-current.json">After Dart and Pascal</a> ·
    <a href="{BLOB}/properties/reports/count-capacity-expanded.json">After six more updates</a></p></details>
    <details><summary>Read the executable checks</summary>{code}</details></details>'''


def count_limits_law(data):
    steps = ('restore', 'share', 'floor', 'raise', 'unshare', 'narrow', 'restart', 'cut', 'missing')
    matched, rows, code = count_results(data, 'count-limits', 'count_limits.py', steps, 20, 'count-limits-eight')
    return f'''<details class="prose" id="count-limits">
    <summary>Can a short recording outlive the generation limit? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Read <code>[2, 1, 33, 66]</code>. The first number asks for two readings.
    The maximum controls which values are legal. The count tells us how many to read.
    Try the example in <a href="implementation-cpp.html#guide-why-does-changing-the-maximum-break-replay">C++</a>
    or <a href="implementation-haskell.html#guide-why-does-changing-the-maximum-break-replay">Haskell</a>.</p>
    <table><thead><tr><th>Step</th><th>Change</th><th>Expected result</th></tr></thead><tbody>
    <tr><th>1</th><td>Allow 66 per reading</td><td>Save only 2, 1, 33</td></tr>
    <tr><th>2</th><td>Share 66 across two readings</td><td>33 still fits exactly</td></tr>
    <tr><th>3</th><td>Remove any remainder after division</td><td>Same limit per reading. A maximum of 67 would also give 33.</td></tr>
    <tr><th>4</th><td>Fail only at three readings or more</td><td>Pass with two and keep the recording</td></tr>
    <tr><th>5</th><td>Allow 65 per reading</td><td>Both readings still fit</td></tr>
    <tr><th>6</th><td>Share 65</td><td>Reject 33 because the limit fell to 32</td></tr>
    <tr><th>7</th><td>Restart with the original shared maximum</td><td>Recover 2, 1, 33</td></tr>
    <tr><th>8</th><td>Read a fixed pair</td><td>Save only 2, 1</td></tr>
    <tr><th>9</th><td>Read the count again</td><td>Reject the missing second reading</td></tr>
    </tbody></table>
    <details><summary>Compare paths · 40 runs per step</summary>
    <table><thead><tr><th>Path</th>{''.join(f'<th>{i}</th>' for i in range(1, 10))}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Each cell counts exact matches. A failed read leaves dependent steps untested.
    Two batches share six examples and contribute no ranking points.
    <a href="{BLOB}/properties/reports/count-limits.json">First batch</a> ·
    <a href="{BLOB}/properties/reports/count-limits-fresh.json">Second batch</a> ·
    Eight updated paths in <a href="{BLOB}/properties/reports/count-limits-eight.json">batch one</a>
    and <a href="{BLOB}/properties/reports/count-limits-eight-fresh.json">batch two</a></p></details>
    <details><summary>Read the executable property</summary>{code}</details></details>'''


def count_chain_law(data):
    steps = ('restore', 'sized', 'plain', 'raise', 'cut', 'missing', 'restart', 'narrow')
    matched, rows, code = count_results(data, 'count-chain-wide', 'count_chain.py', steps, 16, 'count-chain-eight')
    return f'''<details class="prose" id="count-chain">
    <summary>When does a reading become a count? · {matched} of {len(rows)} paths matched every step</summary>
    <p>Save <code>[2, 1, 5, 10]</code> as a list. Now let the first number tell
    the reader how many values follow. It reads one and five. The ten drops
    out of the new recording. <a href="implementation-smalltalk.html#guide-when-is-a-reading-a-count">Try it in Pharo</a>.</p>
    <table><thead><tr><th>Step</th><th>Change</th><th>Expected result</th></tr></thead><tbody>
    <tr><th>1</th><td>Read a fixed list</td><td>One list with all four numbers</td></tr>
    <tr><th>2</th><td>Share ten units across two readings</td><td>Save 2, 1, 5. Each reading can reach five.</td></tr>
    <tr><th>3</th><td>Give each reading ten units</td><td>Same values and bytes, different bounds</td></tr>
    <tr><th>4</th><td>Share again, fail only at three or more readings</td><td>Pass with two</td></tr>
    <tr><th>5</th><td>Read a fixed pair</td><td>Save only 2, 1</td></tr>
    <tr><th>6</th><td>Use two as the count again</td><td>Reject the missing reading</td></tr>
    <tr><th>7</th><td>Start again from the original recording</td><td>Recover 2, 1, 5</td></tr>
    <tr><th>8</th><td>Share nine units instead of ten</td><td>Reject five. Each reading can reach only four.</td></tr>
    </tbody></table>
    <details><summary>Compare paths · 32 runs per step</summary>
    <table><thead><tr><th>Path</th>{''.join(f'<th>{i}</th>' for i in range(1, 9))}</tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Each cell counts exact matches. Steps use the preceding worker recording
    until the explicit restart. A missing recording leaves dependent steps untested.
    The two batches overlap and carry no ranking points.</p>
    <p>See how the allowed maximum changes replay in
    <a href="implementation-java.html#guide-can-two-items-fit-under-a-limit-of-256">Java</a> and
    <a href="implementation-typescript.html#guide-why-does-66-work-when-65-fails">TypeScript</a>.</p>
    <p><a href="{BLOB}/properties/reports/count-chain-before.json">Earlier Pharo and Python results</a> ·
    <a href="{BLOB}/properties/reports/count-chain.json">Before the replay fixes</a> ·
    <a href="{BLOB}/properties/reports/count-chain-wide.json">First batch</a> ·
    <a href="{BLOB}/properties/reports/count-chain-wide-fresh.json">Second batch</a> ·
    Eight updated paths in <a href="{BLOB}/properties/reports/count-chain-eight.json">batch one</a>
    and <a href="{BLOB}/properties/reports/count-chain-eight-fresh.json">batch two</a></p></details>
    <details><summary>Read the executable property</summary>{code}</details></details>'''


def marker_chain_law(data):
    latest = json.loads((ROOT / 'properties/reports/marker-chain.json').read_text())
    history = json.loads((ROOT / 'properties/reports/marker-recheck.json').read_text())
    labels, profiles = worker_labels(data), profile_links(data)
    require(latest['workers'].keys() == history['workers'].keys() <= labels.keys(),
            'Missing chain comparison')
    steps = ('restore', 'cut', 'reopen', 'one', 'reopen-one', 'missing', 'restart')
    rows, matched = [], 0
    for key in sorted(latest['workers'], key=labels.get):
        groups = latest['workers'][key]['counts']
        require(set(groups) == set(steps) and all(sum(g.values()) == 12 for g in groups.values()),
                f'Incomplete recording chain for {key}')
        cells = [f'<td>{groups[name].get("exact", 0)}</td>' for name in steps]
        matched += all(groups[name].get('exact') == 12 for name in steps)
        name = worker_link(labels[key], key, profiles)
        rows.append(f'<tr><th>{name}</th>{"".join(cells)}</tr>')
    source = (ROOT / 'properties/marker_chain.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'marker_chain.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f'''<details class="prose" id="marker-chain">
    <summary>Can discarded readings come back? · {matched} of {len(rows)} paths matched all 84 checks</summary>
    <p>A meter repeats its first four readings at the end of the day. Trim those four
    readings and save the result. If you raise the limit tomorrow, the missing readings
    should stay gone. Only the original recording can recover them.</p>
    <p>The first six steps use the recording saved by the previous step, starting with
    either a raw or a compressed input. The last step starts over in the same worker.</p>
    <table><thead><tr><th>Step</th><th>Change</th><th>Expected result</th></tr></thead><tbody>
    <tr><th>1</th><td>Require the first reading despite a stop</td><td>Read the full list and save a corrected start</td></tr>
    <tr><th>2</th><td>Lower the maximum by four</td><td>Save the shorter list with a forced stop</td></tr>
    <tr><th>3</th><td>Restore the maximum and raise the failure threshold</td><td>Pass with the same shorter list and an ordinary stop</td></tr>
    <tr><th>4</th><td>Keep one reading</td><td>Save it uncompressed</td></tr>
    <tr><th>5</th><td>Allow three readings and raise the threshold</td><td>Pass with one reading</td></tr>
    <tr><th>6</th><td>Require two readings</td><td>Reject the missing second value</td></tr>
    <tr><th>7</th><td>Replay the original recording</td><td>Recover every reading after the error</td></tr>
    </tbody></table>
    <details><summary>Compare paths · 12 recordings per step</summary>
    <table><thead><tr><th>Path</th><th>1</th><th>2</th><th>3</th><th>4</th><th>5</th><th>6</th><th>7</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>Each column counts exact results. An alternative encoding can feed the next step.
    A missing or incorrect recording leaves dependent steps untested. These checks carry no ranking points.</p>
    <p><a href="{BLOB}/properties/reports/marker-chain-before.json">Original Lean and Python results</a> ·
    <a href="{BLOB}/properties/reports/marker-chain.json">All paths at {latest['revision'][:8]}</a></p></details>
    <p>Explore the saved bytes in <a href="implementation-lean.html#guide-can-a-larger-number-take-less-space">Lean</a>,
    <a href="implementation-haskell.html#guide-can-different-recordings-contain-the-same-choice">Haskell</a>
    and <a href="implementation-swift-semantical.html#guide-can-different-recordings-contain-the-same-choice">Swift</a>.
    Try distant copies in <a href="implementation-odin.html#guide-how-far-apart-are-the-two-copies">Odin</a>,
    <a href="implementation-nim.html#guide-how-far-apart-are-the-two-copies">Nim</a>,
    <a href="implementation-v.html#guide-how-far-apart-are-the-two-copies">V</a>,
    <a href="implementation-blood.html#guide-how-far-back-can-a-recording-copy">Blood</a>,
    <a href="implementation-clever.html#guide-how-far-back-can-a-recording-copy">Clever</a>
    or <a href="implementation-smalltalk.html#guide-how-far-back-can-a-recording-copy">Smalltalk</a>.</p>
    <details><summary>Read the replay loop and checks</summary>{code}</details></details>'''


def variable_marker_law(data):
    def load(name):
        return json.loads((ROOT / 'properties/reports' / f'{name}.json').read_text())

    batches = [load('variable-markers' + suffix) for suffix in ('', '-fresh')]
    previous = load('list-markers-expanded')['workers']
    sizes, retry = load('marker-sizes'), load('marker-sizes-recheck')
    require(sizes['sha256'] == retry['sha256'], 'Changed marker boundary inputs')
    latest = load('marker-recheck')
    distance_rows, distance_complete = [], 0
    require(latest['sha256']['size'] == sizes['sha256'], 'Missing historical marker sizes')
    edges = latest['workers']
    capacity_rows, capacity_complete = [], 0
    labels, profiles = worker_labels(data), profile_links(data)
    require(edges.keys() == previous.keys() <= labels.keys(), 'Missing marker path')
    rows, complete = [], 0
    for key in sorted(edges, key=labels.get):
        name = worker_link(labels[key], key, profiles)
        cells = [f'<td>{previous[key]["matched"]} / 21</td>']
        for batch in batches:
            groups = batch['workers'][key].values()
            require(sum(sum(g.values()) for g in groups) == 432, 'Incomplete marker report')
            cells.append(f'<td>{sum(g["matched"] for g in groups)} / 432</td>')
        def results(prefix):
            return Counter(v for case, pair in edges[key].items()
                           if case.startswith(prefix + '/') for v in pair.values())

        capacity = []
        passed = True
        for label, n in [('reduced', 4), ('8423151', 36), ('8423159', 36)]:
            tally = results(label)
            require(sum(tally.values()) == n, 'Incomplete count controls')
            capacity.append(f'<td>{tally["exact"]} / {n}</td>')
            passed &= tally['exact'] == n
        counts = results('size')
        passed &= counts['exact'] == 16
        capacity_complete += passed
        gaps = []
        for distance in (1023, 1024, 1025, 1404):
            tally = Counter(v for case, pair in edges[key].items()
                            if case.startswith(('8423161/', '8423169/')) and case.endswith(f'-{distance}')
                            for v in pair.values())
            require(sum(tally.values()) == 18, 'Incomplete distance controls')
            gaps.append(f'<td>{tally["exact"]} / 18</td>')
            passed &= tally['exact'] == 18
        distance_complete += passed
        distance_rows.append(f'<tr><th>{name}</th>{"".join(gaps)}</tr>')
        capacity_rows.append(f'<tr><th>{name}</th><td>{counts["exact"]} / 16</td>{"".join(capacity)}</tr>')
        require(sum(counts.values()) == 16, 'Incomplete marker size report')
        complete += counts['exact'] == 16
        cells.extend(f'<td>{counts[k]}</td>' for k in ('exact', 'replay:envelope', 'replay:error'))
        rows.append(f'<tr><th>{name}</th>{"".join(cells)}</tr>')
    code = []
    for filename in ('variable_markers.py', 'marker_sizes.py', 'marker_distances.py'):
        source = (ROOT / 'properties' / filename).read_text()
        lines = source.splitlines(keepends=True)
        code.extend(excerpt(lines, node, node.name, filename) for node in ast.parse(source).body
                    if isinstance(node, ast.FunctionDef))
    links = ' · '.join(f'<a href="{BLOB}/properties/reports/{file}.json">{label}</a>'
                       for file, label in [('list-markers-expanded', 'Earlier cases'),
                                           ('variable-markers', 'A'), ('variable-markers-fresh', 'B'),
                                           ('marker-sizes', 'Size checks'), ('marker-sizes-recheck', 'Six reruns'),
                                           ('marker-recheck', 'Current results')])
    return f'''<details class="prose" id="variable-markers">
    <summary>When can a list ignore a stop? · {complete} of {len(edges)} paths also match every size check</summary>
    <p>A statement records a debit of 3 and a deposit of 5. Before each entry the recording
    says to stop. Ask for at least one entry and you see a balance of −3. Ask for at least
    two and you see +2. Each required entry overrides one stop. An optional entry must respect it.</p>
    <p>Try this in <a href="implementation-prolog.html#guide-when-does-a-stop-become-a-required-item">SWI-Prolog</a>,
    <a href="implementation-logtalk.html#guide-when-does-a-stop-become-a-required-item">Logtalk</a>,
    <a href="implementation-sbcl.html#guide-when-does-a-stop-become-a-required-item">SBCL</a>
    or <a href="implementation-lira.html#guide-when-does-a-stop-become-a-required-item">Lira</a>.</p>
    <details><summary>Compare the two batches and the recording sizes</summary>
    <p>Each batch uses 24 lists, nine checks and two encodings. We change required choices,
    omit the last forced stop, stop early, move the failure limit and resume. Three invalid
    inputs test missing or mistyped choices. A and B use seeds 8423141 and 8423149.</p>
    <p>The last three columns count 16 separate requests. Read 96 or 102 entries from bodies
    of 1,023 to 1,026 bytes, then read one fewer. “Bytes differ” means the choices and verdict
    matched but the saved encoding differed. An error yielded no matching replay.
    These checks do not change the rankings.</p>
    <table><thead><tr><th>Path</th><th>Earlier</th><th>A</th><th>B</th><th>Exact</th>
    <th>Bytes differ</th><th>Error</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>{links}</p></details>
    <details id="marker-counts"><summary>How many entries fit in the same space? · {capacity_complete} of {len(edges)} paths matched all 92 checks</summary>
    <p>At 1,024 bytes we can fit 95, 96 or 97 readings by changing how many bytes each
    integer needs. At 1,158 bytes we can fit 96 four-byte readings or 128 one-byte readings.
    Every entry adds a continue decision and a number. The final stop takes one more slot,
    bringing a 128-entry list to 257 choices.</p>
    <p>Try <a href="implementation-zig.html#guide-skip-the-last-meter-reading">dropping the last reading in Zig</a>,
    <a href="implementation-cobol.html#guide-what-changes-at-the-128th-reading">counting the choices in COBOL</a>
    or <a href="implementation-lira.html#guide-does-the-last-reading-trip-the-alarm">setting an alarm in Lira</a>.</p>
    <p>The size column repeats the 16 checks above. Four all-zero recordings isolate the
    limits at 66 and 96 entries. Seeds 8423151 and 8423159 each test nine lists four ways.
    Read every entry, skip the last, require the first part, then lower the failure limit by one.
    Counts show exact matches and leave the ranking unchanged.</p>
    <table><thead><tr><th>Path</th><th>Size</th><th>Zeros</th><th>8423151</th><th>8423159</th></tr></thead>
    <tbody>{''.join(capacity_rows)}</tbody></table>
    <p><a href="findings.html#F263">Why these counts?</a> · <a href="{BLOB}/properties/reports/marker-recheck.json">Results at {latest['revision'][:8]}</a></p></details>
    <details id="marker-distances"><summary>How far back can a recording copy? · {distance_complete} of {len(edges)} paths matched all 164 checks</summary>
    <p>Four signed readings occur twice in a long list. A compressor can save space by
    pointing back to the first copy. At 1,025 bytes that pointer needs a different code.
    The oracle reads the compressed data to verify that Rust used the requested distance.</p>
    <p>Each column shows 18 checks. Two seeds each generate three patterns. For each pattern,
    read the entire list, drop the repeated ending, then read everything again with a higher
    failure threshold. The summary includes the earlier 92 size and count checks once.</p>
    <table><thead><tr><th>Path</th><th>1,023 bytes</th><th>1,024 bytes</th>
    <th>1,025 bytes</th><th>1,404 bytes</th></tr></thead><tbody>{''.join(distance_rows)}</tbody></table>
    <p>Compare two encodings of one number in
    <a href="implementation-typescript.html#guide-can-two-recordings-hold-the-same-number">TypeScript</a>,
    <a href="implementation-erlang.html#guide-can-different-recordings-contain-the-same-choice">Erlang</a>
    or <a href="implementation-elixir.html#guide-can-different-recordings-contain-the-same-choice">Elixir</a>.
    Inspect a longer copy in <a href="implementation-ada.html#guide-how-many-digits-fit-in-a-short-recording">Ada</a>,
    <a href="implementation-fortran.html#guide-how-many-digits-fit-in-a-short-recording">Fortran</a>
    or <a href="implementation-pascal.html#guide-how-many-digits-fit-in-a-short-recording">Free Pascal</a>.</p>
    <p><a href="{BLOB}/properties/reports/marker-distance-before.json">Initial comparison</a> ·
    <a href="{BLOB}/properties/reports/marker-recheck.json">Both seeds and historical checks</a></p></details>
    <details><summary>Read the generated checks</summary>{''.join(code)}</details></details>'''


def signed_battery_law(data):
    report = json.loads((ROOT / 'properties/reports/signed-battery.json').read_text())
    labels, profiles = worker_labels(data), profile_links(data)
    workers = report['workers']
    require(workers.keys() <= labels.keys(), 'Unknown signed replay worker')
    rows = []
    matched = 0
    columns = [('historical', 1), ('signed-8423121/', 171), ('signed-8423129/', 171),
               ('prefix-8423121/', 228), ('prefix-8423129/', 228), ('reduced-prefix', 3)]
    for key in sorted(workers, key=labels.get):
        cells = []
        passed = True
        for prefix, n in columns:
            counts = sum((Counter(row['counts']) for name, changes in workers[key].items()
                          if name.startswith(prefix) for row in changes.values()), Counter())
            require(sum(counts.values()) == n, f'Incomplete signed replay for {key} / {prefix}')
            passed &= counts['exact'] == n
            cells.append(f'<td>{counts["exact"]} / {n}</td>')
        matched += passed
        name = worker_link(labels[key], key, profiles)
        rows.append(f'<tr><th>{name}</th>{"".join(cells)}</tr>')
    code = []
    for filename in ('signed_prefix.py', 'signed_battery.py'):
        source = (ROOT / 'properties' / filename).read_text()
        lines = source.splitlines(keepends=True)
        code.extend(excerpt(lines, node, node.name, filename) for node in ast.parse(source).body
                    if isinstance(node, ast.FunctionDef))
    return f'''<details class="prose" id="signed-prefix">
    <summary>What if a property reads only 50 of 93 readings? · {matched} of {len(workers)} paths matched</summary>
    <p>A meter records a day of signed readings. A revised check stops partway through.
    It must save just the readings it used, even if the old recording ends with a value
    outside the new bounds. Changing the upper limit by one can make that same check pass.</p>
    <p>One recording worked at full length but exposed a compression bug at 50 readings.
    <a href="findings.html#F260">See the 36-item reduction</a> or run it in
    <a href="implementation-blood.html#guide-why-can-a-shorter-list-be-harder-to-save">Blood</a>
    and <a href="implementation-clever.html#guide-keep-the-same-recording-after-replay">Clever</a>.</p>
    <details><summary>Compare current results · 802 requests per path</summary>
    <p>The original test keeps its original threshold. A and B use seeds 8423121 and 8423129.
    The signed batches repeat the earlier checks. The prefix batches append a negative endpoint,
    then read the complete list, the original list and a shorter prefix with two different limits.
    The last column tests the reduced example three ways. These overlapping checks carry no ranking points.</p>
    <table><thead><tr><th>Path</th><th>Original</th><th>Signed A</th><th>Signed B</th>
    <th>Prefix A</th><th>Prefix B</th><th>Reduced</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/signed-battery.json">Report at {report["revision"][:8]}</a>
    · <a href="#signed-lists">Compare earlier results</a></p></details>
    <details><summary>Read the prefix checks and comparison</summary>{''.join(code)}</details></details>'''


def signed_list_law(data):
    def load(suffix):
        return json.loads((ROOT / f'properties/reports/signed-lists{suffix}.json').read_text())

    before, first, after, other = map(load, ('-before', '', '-recheck', '-alternate'))
    labels, profiles = worker_labels(data), profile_links(data)
    keys = after['workers'].keys()
    require(keys == first['workers'].keys() == other['workers'].keys() and
            before['workers'].keys() <= keys <= labels.keys(), 'Signed replay paths differ')
    require(before['sha256'] == first['sha256'] == after['sha256'] and
            after['examples'][:33] == other['examples'][:33], 'Signed replay controls changed')

    def totals(report, key):
        return sum((Counter(row['counts']) for group in report['workers'][key].values()
                    for row in group.values()), Counter())

    def cell(report, key):
        if key not in report['workers']:
            return '<td>—</td>'
        counts = totals(report, key)
        require(sum(counts.values()) == 171, 'Incomplete signed replay')
        require(counts.keys() <= {'exact', 'replay:envelope', 'replay:error'}, 'Unknown signed replay outcome')
        return f'<td>{counts["exact"]} / {counts["replay:envelope"]} / {counts["replay:error"]}</td>'

    rows = []
    matched = 0
    for key in sorted(keys, key=lambda k: (totals(after, k)['exact'], labels[k])):
        name = worker_link(labels[key], key, profiles)
        cells = ''.join(cell(report, key) for report in (before, first, after, other))
        matched += all(totals(r, key)['exact'] == 171 for r in (after, other))
        rows.append(f'<tr><th>{name}</th>{cells}</tr>')
    source = (ROOT / 'properties/signed_lists.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'signed_lists.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    links = ' · '.join(f'<a href="{BLOB}/properties/reports/signed-lists{s}.json">{r["revision"][:8]}{tag}</a>'
                       for s, r, tag in [('-before', before, ''), ('', first, ''),
                                         ('-recheck', after, ''), ('-alternate', other, ' alternate')])
    return f'''<details class="prose" id="signed-lists">
    <summary>Earlier signed-list results · {matched} of {len(keys)} paths matched both batches at {after["revision"][:8]}</summary>
    <p>Start with 64 signed numbers. Deleting 33 left a 31-item example that still produced different
    bytes on some paths. <a href="#signed-prefix">Check the current results</a>. Remove <em>any one more</em> and the difference disappears on
    the six paths tested before the repair. <a href="findings.html#F258">See why seven bits matter</a>.</p>
    <p>Each batch includes the original, the reduction, all 31 single deletions and 24 generated
    lists. For each list we replay the saved bytes, raise the threshold by one to make it pass,
    then try an extra unread zero with the original threshold. Only the consumed choices should
    come back. The two batches share 34 lists, leaving 80 distinct inputs. These checks are unranked.</p>
    <details><summary>Compare paths · 171 requests per column</summary>
    <p>Each cell shows exact matches / different bytes with identical choices / errors.
    A dash means the path was absent from the early sample. The alternate batch changes
    the generation seed. <a href="findings.html#F259">Read about the length and range limits</a>.</p>
    <table><thead><tr><th>Path</th><th>Early sample</th><th>First full run</th><th>Rerun</th>
    <th>Alternate</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>Reports · {links}</p></details>
    <details><summary>Read the signed-list checks</summary>{code}</details></details>'''


def list_prefix_law(data):
    def report(name):
        return json.loads((ROOT / f'properties/reports/{name}.json').read_text())

    old, main, fresh = (report('list-prefix-' + s) for s in ('before', 'main', 'fresh'))
    long, retry = (report('long-list-recording' + s) for s in ('', '-recheck'))
    labels, profiles = worker_labels(data), profile_links(data)
    keys = old['workers'].keys()
    require(old['sha256'] == main['sha256'] and all(r['workers'].keys() == keys
            for r in (main, fresh, long)) and retry['workers'].keys() <= keys <= labels.keys(),
            'List replay samples or paths changed')
    require(all(long[k] == retry[k] for k in ('program', 'seed', 'result')), 'Signed list changed')
    historical = report('long-list-recording-final')
    require(all(historical[k] == long[k] for k in ('program', 'seed', 'result')),
            'Original signed list replay changed')
    signed = report('signed-battery')['workers']
    require(signed.keys() == keys, 'Missing signed replay path')
    outcomes = {'exact': 'Exact', 'replay:envelope': 'Encoding differs', 'replay:error': 'Error'}
    rows = []
    for key in sorted(keys, key=labels.get):
        name = worker_link(labels[key], key, profiles)
        cells = ''
        for r in (old, main, fresh):
            groups = r['workers'][key]
            matched, different, missing = (sum(g[k] for g in groups.values())
                                           for k in ('matched', 'different', 'untested'))
            require(matched + different + missing == len(r['cases']) * 18, 'Incomplete replay sample')
            cells += f'<td>{matched} / {different} / {missing}</td>'
        category, = signed[key]['historical']['original']['counts']
        rows.append(f'<tr><th>{name}</th>{cells}<td>{outcomes[category]}</td></tr>')
    source = (ROOT / 'properties/list_prefix.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'list_prefix.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    links = ' · '.join(f'<a href="{BLOB}/properties/reports/list-prefix-{s}.json">{s}</a>'
                       for s in ('before', 'main', 'fresh'))
    return f'''<details class="prose" id="list-prefix">
    <summary>Replay only the part of a list the property reads</summary>
    <p>A receipt contains three prices, <code>[2, 3, 7]</code>. A new rule checks only the first
    two. With a limit of 5, their sum reaches the limit and the failure comes back.
    Raise the limit to 6 and the same recording passes.</p>
    <p>The new recording of the failure contains just <code>[2, 3]</code>.
    Even replacing the third price with a Boolean is harmless until the property asks for it.
    Read the example in <a href="implementation-sbcl.html#guide-replay-a-shorter-shopping-list">Common Lisp</a>,
    <a href="implementation-lira.html#guide-can-the-receipt-stop-at-two-items">Lira</a> or
    <a href="implementation-dart.html#guide-read-just-the-first-two-prices">Dart</a>.</p>
    <p>Each batch uses 24 lists, nine changes per list and both raw and compressed input.
    We count a rejection only after the full valid list worked in that form.
    See <a href="findings.html#F257">why pairs alone were misleading</a>.</p>
    <details><summary>Compare {len(keys)} paths · 432 checks per batch</summary>
    <p>Each cell shows matches / differences / untested. The last column is a separate
    <a href="findings.html#F258">64-item recording</a>. These checks carry no ranking points.</p>
    <div class="scroll"><table><thead><tr><th>Path</th><th>Before</th><th>Same inputs</th>
    <th>Fresh inputs</th><th>Signed list</th></tr></thead><tbody>{''.join(rows)}</tbody></table></div>
    <p>Reports · {links}</p></details>
    <details><summary>Read the generator and replay checks</summary>{code}</details></details>'''


def recording_width_law(data):
    directory = ROOT / 'properties/reports'
    before, after, far = [json.loads((directory / f'recording-widths{suffix}.json').read_text())
                          for suffix in ('-before', '', '-distance')]
    require(before['sha256'] == after['sha256'] and before['counts'] == after['counts'],
            'Recording samples changed')
    labels, profiles = worker_labels(data), profile_links(data)
    require(far['workers'].keys() <= after['workers'].keys() <= labels.keys(),
            'Unknown recording worker')
    decimal = json.loads((directory / 'recording-widths-decimal.json').read_text())
    for target, suffix in ((after, 'all'), (far, 'distances'), (decimal, 'decimal')):
        retry = json.loads((directory / f'recording-widths-recheck-{suffix}.json').read_text())
        require(retry['sha256'] == target['sha256'] and set(retry['workers']) == {'clever', 'odin'},
                'Recording recheck sample changed')
        target['workers'].update(retry['workers'])
    signs = json.loads((directory / 'recording-widths-signed-before.json').read_text())
    updated = None
    for target, suffix in ((after, 'all'), (far, 'distances'), (decimal, 'decimal'),
                           (signs, 'signed-distances')):
        retry = json.loads((directory / f'recording-widths-extended-{suffix}.json').read_text())
        require(retry['sha256'] == target['sha256'] and retry['counts'] == target['counts'],
                'Extended recording sample changed')
        if updated is None:
            updated = retry['workers'].keys()
        require(retry['workers'].keys() == updated <= after['workers'].keys(),
                'Extended recording workers changed')
        target['workers'].update(retry['workers'])
    require(signs['workers'].keys() == after['workers'].keys(), 'Missing signed distance worker')
    signed_rows = []
    markers = signs['counts']['signed-distance']
    for key in sorted(signs['workers'], key=labels.get):
        result = signs['workers'][key]['signed-distance']
        require(result['exact'] + result['envelope'] == markers, 'Signed replay changed choices')
        name = worker_link(labels[key], key, profiles)
        signed_rows.append((result['exact'], f'<tr><th>{name}</th><td>{result["exact"]}</td>'
                                             f'<td>{result["envelope"]}</td></tr>'))
    signed_table = ''.join(row for _, row in sorted(signed_rows, key=lambda row: row[0]))
    matches = sum(score == markers for score, _ in signed_rows)
    require(decimal['workers'].keys() == after['workers'].keys(), 'Missing decimal worker')
    size, extra, digits = (sum(report['counts'].values()) for report in (after, far, decimal))
    rows = []
    for key, groups in after['workers'].items():
        exact, envelope, event, error = (sum(row[k] for row in groups.values())
                                         for k in ('exact', 'envelope', 'event', 'error'))
        require(exact + envelope + event + error == size, 'Incomplete recording comparison')
        previous = before['matched'].get(key, 'Blocked' if key in before['blocked'] else '—')
        bonus = sum(r['exact'] for r in far['workers'][key].values()) if key in far['workers'] else '—'
        name = worker_link(labels[key], key, profiles)
        signed = decimal['workers'][key]['decimal']['exact']
        rows.append((exact, labels[key], f'<tr><th>{name}</th><td>{previous}</td><td>{exact}</td>'
                     f'<td>{envelope}</td><td>{event}</td><td>{error}</td><td>{bonus}</td><td>{signed}</td></tr>'))
    table = ''.join(row for _, _, row in sorted(rows))
    complete = sum(n == size for n, _, _ in rows)
    suite = json.loads((directory / 'recording-widths-suite.json').read_text())
    edges = json.loads((directory / 'recording-widths-edges-before.json').read_text())
    require(suite['workers'].keys() == edges['workers'].keys() == after['workers'].keys(),
            'Combined replay paths changed')
    require(suite['counts'] == {**after['counts'], **far['counts'], **decimal['counts'],
                                **signs['counts'], **edges['counts']}, 'Missing replay subset')
    raised = json.loads((directory / 'recording-widths-raised.json').read_text())
    require(raised['workers'].keys() == suite['workers'].keys() and
            raised['counts']['raised'] == suite['counts']['compression-edge'],
            'Raised threshold sample changed')
    total = sum(suite['counts'].values())
    winners = 0
    results = []
    for key in sorted(suite['workers'], key=labels.get):
        groups = suite['workers'][key]
        widths = sum(groups[k]['exact'] for k in after['counts'])
        counts = [widths] + [groups[k]['exact'] for k in
                             ('distance', 'decimal', 'signed-distance', 'compression-edge')]
        winners += sum(counts) == total
        name = worker_link(labels[key], key, profiles)
        cells = ''.join(f'<td>{n}</td>' for n in counts)
        passed = raised['workers'][key]['raised']['exact']
        results.append(f'<tr><th>{name}</th>{cells}<td>{passed}</td></tr>')
    edge_count = edges['counts']['compression-edge']
    source = (ROOT / 'properties/recording_widths.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'recording_widths.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="recording-widths"><summary>Can the same number produce two different recordings?</summary>
    <p>Shift a single bit eight places to the left. The integer needs one more byte.
    At 48 bytes the reference switches from a fixed table of codes to a table
    built from the recording itself. That table also takes space.</p>
    <table><thead><tr><th>Integer</th><th>Body</th><th>Saved recording</th></tr></thead>
    <tbody><tr><th>2<sup>288</sup></th><td>47 bytes</td><td><code>AXicY2QAAi5VBuIAIwAH8AAy</code></td></tr>
    <tr><th>2<sup>296</sup></th><td>48 bytes</td><td><code>AXicjcAxAQAAAAFBvwqif0QiODSOThQISwAz</code></td></tr></tbody></table>
    <p>Try this in <a href="implementation-prolog.html#guide-what-changes-at-48-bytes">Prolog</a>
    or <a href="implementation-logtalk.html#guide-what-changes-at-48-bytes">Logtalk</a>.
    Each worker gets the reference recording and the same choices packed the other way.
    It must return the same callback, signed integer bytes and reference recording both times.</p>
    <h3>How much does a single zero save?</h3>
    <p>Keep the body at 47 bytes. Start the integer with a run of zeros,
    then fill the remaining space with a sequence of different bytes.
    A tie keeps the raw body. Saving just one byte changes the flag.</p>
    <table><thead><tr><th>Low zero bytes</th><th>Compressed size</th><th>Saved form</th></tr></thead>
    <tbody><tr><th>6</th><td>48 bytes</td><td>Raw</td></tr>
    <tr><th>7</th><td>47 bytes</td><td>Raw</td></tr>
    <tr><th>8</th><td>46 bytes</td><td>Compressed</td></tr></tbody></table>
    <p>Run the example in <a href="implementation-pascal.html#guide-when-does-one-byte-matter">Pascal</a>
    or <a href="implementation-fortran.html#guide-when-does-one-byte-matter">Fortran</a>.
    Explore ties in <a href="implementation-ada.html#guide-when-does-compression-win">Ada</a>,
    <a href="implementation-cobol.html#guide-which-recording-should-i-keep">COBOL</a>,
    <a href="implementation-lira.html#guide-what-does-the-saved-length-include">Lira</a>
    and <a href="implementation-smalltalk.html#guide-when-does-compression-pay-off">Smalltalk</a>.</p>
    <details><summary>{winners} of {len(results)} paths matched all {total} recordings byte for byte</summary>
    <p>Each cell counts integers where both input forms produced the reference event,
    decoded choices and exact recording. The first five columns use distinct integers.
    Edges includes eight ties, six shorter compressed bodies and 26 larger ones.
    Raised reuses those same inputs and moves the failure threshold up by one.
    The reference can no longer reproduce the failure. A worker must report a pass
    and preserve the recording. These checks cover single integers through 1,024
    body bytes and do not affect rankings.</p>
    <table><thead><tr><th>Path</th><th>Widths / {size}</th><th>Distance / {extra}</th>
    <th>Decimal / {digits}</th><th>Sign / {markers}</th><th>Edges / {edge_count}</th><th>Raised / {edge_count}</th></tr></thead>
    <tbody>{''.join(results)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/recording-widths-suite.json">Combined results</a> ·
    <a href="{BLOB}/properties/reports/recording-widths-edges-before.json">Earlier edge results</a> ·
    <a href="{BLOB}/properties/reports/recording-widths-raised.json">Raised thresholds</a></p></details>
    <details><summary>Earlier runs and repaired differences</summary>
    <details><summary>{complete} of {len(rows)} paths matched all {size} recordings byte for byte</summary>
    <p>Before and exact count full matches out of {size}. Bytes only means the value, constraints
    and decoded choices agree. Event covers wrong callbacks or payloads. Error means the worker
    rejected at least one input. The final columns count exact matches on two separate samples.
    Distance tests {extra} gaps between repeated bytes. Decimal tests {digits} integers
    around powers of ten. A minus sign costs one character in the request and can
    leave the recorded width unchanged. See <a href="findings.html#F254">the Clever example</a> and <a href="findings.html#F255">Odin’s sign change</a>.
    A dash means unmeasured. The first run stalled on an Ada line and left two later totals
    unavailable. These supplemental results do not affect rankings.</p>
    <table><thead><tr><th>Path</th><th>Before</th><th>Exact</th><th>Bytes only</th>
    <th>Event</th><th>Error</th><th>Distance / {extra}</th><th>Decimal / {digits}</th></tr></thead><tbody>{table}</tbody></table>
    <p><a href="{BLOB}/properties/reports/recording-widths-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/recording-widths.json">Recheck and witnesses</a> ·
    <a href="{BLOB}/properties/reports/recording-widths-distance.json">Distance checks</a> ·
    <a href="{BLOB}/properties/reports/recording-widths-recheck-all.json">Clever and Odin recheck</a> ·
    <a href="{BLOB}/properties/reports/recording-widths-recheck-distances.json">Distance recheck</a> ·
    <a href="{BLOB}/properties/reports/recording-widths-decimal.json">Decimal results</a> ·
    <a href="{BLOB}/properties/reports/recording-widths-recheck-decimal.json">Decimal recheck</a></p>
    <p>Ten more paths were rerun on the same
    <a href="{BLOB}/properties/reports/recording-widths-extended-all.json">widths</a>,
    <a href="{BLOB}/properties/reports/recording-widths-extended-distances.json">distances</a> and
    <a href="{BLOB}/properties/reports/recording-widths-extended-decimal.json">decimal inputs</a>.</p></details>
    <details><summary>Sign and distance · {matches} of {len(signed_rows)} paths matched all {markers} recordings</summary>
    <p>Repeat a 14-byte pattern with the copies starting 999 bytes apart. Change the
    last byte from <code>7f</code> to <code>80</code>. A positive integer now needs
    a zero after the second copy. The compressor can copy that zero from the gap,
    so the match grows to 15 bytes. Flip every bit and the extra byte becomes
    <code>ff</code>. <a href="implementation-nim.html#guide-why-does-the-sign-need-its-own-byte">Try it in Nim</a>.</p>
    <p>Each of nine distances has four cases. The two columns count recordings
    that match exactly and recordings that differ only in compression.
    See the <a href="{BLOB}/properties/reports/recording-widths-signed-before.json">initial results</a>
    and the <a href="{BLOB}/properties/reports/recording-widths-extended-signed-distances.json">ten reruns</a>.</p>
    <table><thead><tr><th>Path</th><th>Exact</th><th>Bytes only</th></tr></thead>
    <tbody>{signed_table}</tbody></table></details>
    </details>
    <details><summary>Read the executable checks</summary>{code}</details></details>"""


def unequal_pair_law():
    directory = ROOT / 'properties/reports'
    before, after = [json.loads((directory / f'unequal-pairs{suffix}.json').read_text())
                     for suffix in ('-before', '')]
    cases = after['cases']
    inputs = json.dumps([r['case'] for r in cases], sort_keys=True).encode()
    require(hashlib.sha256(inputs).hexdigest() == before['inputs_sha256'], 'Unequal pair samples differ')
    totals = Counter(r['group'] for r in cases)
    failures = Counter(r['group'] for r in cases if r['status'] == 'fail')
    rows = []
    for key, name, scope in [('python', 'Python engine', 'Run and replay'),
                             ('python-frontend', 'Python frontend', 'Run and replay'),
                             ('original', 'Original Python wheel', 'Run only'),
                             ('dart', 'Dart', 'Replay only')]:
        sizes = failures if key == 'dart' else totals
        old = before['workers'].get(key)
        previous = f'{sum(r["matched"] for r in old.values())} / {sum(sizes.values())}' if old else '—'
        current = after['workers'][key]
        cells = ''.join(f'<td>{current[k]["matched"]} / {sizes[k]}</td>' for k in ('initial', 'fresh'))
        rows.append(f'<tr><th>{name}</th><td>{scope}</td><td>{previous}</td>{cells}</tr>')
    source = (ROOT / 'properties/unequal_pairs.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'unequal_pairs.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="unequal-pairs"><summary>Can eleven items fit in a basket of five?</summary>
    <p>Start with two baskets holding 11 and 5 items. Empty the smaller one.
    Swapping the quantities would put 11 in a basket that holds only five.
    During shrinking the runner tries one item there. During replay the saved
    quantity has to fit exactly.</p>
    <p><a href="implementation-python.html#guide-swap-items-between-two-baskets">Follow four attempts in Python</a>
    or <a href="implementation-dart.html#guide-why-two-equal-quantities-take-fewer-bytes">inspect the saved bytes in Dart</a>.</p>
    <details><summary>{len(cases)} programs · five replay checks per failure</summary>
    <p>Run comparisons include every callback and {sum(r['attempts'] for r in cases):,} shrink attempts.
    {len(cases) - sum(failures.values())} programs passed within budget. Each of the remaining {sum(failures.values())} recordings
    must reproduce, pass after a threshold change, and reproduce with both ranges narrowed
    to the saved quantities. Then exclude the first or second quantity separately.
    Each exclusion must be refused. All five checks must match to count the recording.</p>
    <table><thead><tr><th>Path</th><th>Scope</th><th>Before</th><th>Initial</th><th>Fresh</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p>The original wheel shares the reference core and has no earlier comparison here.
    Dart’s earlier writer returned uncompressed bytes for
    {sum(failures.values()) - sum(r["matched"] for r in before["workers"]["dart"].values())} repeated pairs.
    These checks are separate from the rankings.</p>
    <p><a href="{BLOB}/properties/reports/unequal-pairs-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/unequal-pairs.json">Recheck</a></p></details>
    <details><summary>Read the executable checks</summary>{code}</details></details>"""


def pair_shrink_law():
    directory = ROOT / 'properties/reports'
    before, after = [json.loads((directory / f'pair-shrink{suffix}.json').read_text())
                     for suffix in ('-before', '')]
    cases = after['cases']
    inputs = json.dumps([r['case'] for r in cases], sort_keys=True).encode()
    require(hashlib.sha256(inputs).hexdigest() == before['inputs_sha256'], 'Pair shrink inputs differ')
    groups = Counter(r['group'] for r in cases)
    rows = []
    for key, name in [('python', 'Python engine'), ('python-frontend', 'Python frontend'),
                      ('original', 'Original Python wheel')]:
        old = before['workers'].get(key)
        previous = sum(row['matched'] for row in old.values()) if old else '—'
        scores = after['workers'][key]
        cells = ''.join(f'<td>{scores[k]["matched"]} / {n}</td>' for k,n in groups.items())
        rows.append(f'<tr><th>{name}</th><td>{previous}</td>{cells}</tr>')
    filename = 'pair_shrink.py'
    source = (ROOT / 'properties' / filename).read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, filename)
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="pair-shrink"><summary>How do two prices shrink from (13, −1) to (5, 3)?</summary>
    <p>Reject price pairs at or above (5, 3), breaking ties with the second price.
    Seed 42 finds a failure on the third draw. Of 45 attempts to simplify it, three succeed.</p>
    <table><thead><tr><th>Step</th><th>Raw quantities</th><th>Prices · 2x + 1</th></tr></thead>
    <tbody><tr><th>First failure</th><td>6, −1</td><td>13, −1</td></tr>
    <tr><th>Clear the return</th><td>6, 0</td><td>13, 1</td></tr>
    <tr><th>Halve the quantity</th><td>3, 0</td><td>7, 1</td></tr>
    <tr><th>Move one item across</th><td>2, 1</td><td>5, 3</td></tr></tbody></table>
    <p>Change the cutoff to (5, 4). The runner stops at (7, 1), even though (5, 5) would
    also fail. <a href="implementation-python.html#guide-shrink-two-prices-to-the-first-failing-pair">Try both in Python →</a></p>
    <details><summary>Compare {len(cases)} distinct histories · {sum(r['attempts'] for r in cases):,} shrink attempts</summary>
    <p>Seven programs passed within budget. Both native paths replayed every failure,
    then checked that raising the threshold made it pass. The original wheel checks
    generation and shrinking only. It shares the reference engine and had no earlier
    comparison in this campaign. These supplemental checks leave rankings unchanged.</p>
    <table><thead><tr><th>Path</th><th>Before / {len(cases)}</th><th>Historical</th><th>Extended</th>
    <th>Fresh</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/pair-shrink-before.json">Before</a> ·
    <a href="{BLOB}/properties/reports/pair-shrink.json">Recheck</a></p></details>
    <details><summary>Read the executable checks</summary>{code}</details></details>"""


def mapped_pair_replay():
    directory = ROOT / 'properties/reports'
    before, after = [json.loads((directory / f'tuple-replay-{name}.json').read_text())
                     for name in ('before', 'after')]
    initial, total = len(before['histories']), len(after['histories'])
    require(0 < initial < total and before['histories'] == after['histories'][:initial],
            'Mapped replay lost an original recording')
    labels = {'original': 'Original failure', 'reverse': 'Reverse both formulas',
              'compressed': 'Compress the tape', 'raised': 'Raise the lower bound',
              'below': 'Lower the upper bound', 'window': 'Include the upper endpoint',
              'constant': 'Hide both inputs', 'short': 'Remove the last choice'}
    rows = []
    for key, name in [('python', 'Python engine'), ('python-frontend', 'Python frontend'), ('dart', 'Dart')]:
        old, new = (report['workers'][key] for report in (before, after))
        require(old.keys() == new.keys() == labels.keys(), 'Missing replay variant')
        for variant, label in labels.items():
            rows.append(f'<tr><th scope="row">{name}</th><td>{label}</td>'
                        f'<td>{old[variant]["matched"]}</td><td>{new[variant]["matched"]}</td></tr>')
    filename = 'mapped_replay.py'
    source = (ROOT / 'properties' / filename).read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, filename)
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="mapped-replay"><summary>What survives a change to the pricing rule?</summary>
    <p>At seed 42, the reference shrinks a failing pair of prices to <b>(5, 3)</b>.
    Each price is twice a quantity plus one. The recording stores the quantities <b>(2, 1)</b>.</p>
    <p>Change the formula to 2 − 2x. The same recording now gives <b>(−2, 0)</b>.
    If failure starts at (−2, 1), the first numbers tie and zero is smaller than one.
    The property passes. Both Python paths used to report failure here.</p>
    <p><a href="implementation-dart.html#guide-change-a-formula-on-a-saved-pair">Read the quantities in Dart</a>
    or <a href="implementation-python.html#guide-can-a-failure-come-back-on-the-third-try">try a third-call failure in Python</a>.</p>
    <details><summary>Compare eight replay checks across three paths</summary>
    <p>The recheck includes the original {initial} recordings plus {total-initial} fresh ones.
    A worker gets credit for refusing a short tape only if it reads the complete one.
    The reference performed the shrinking. These checks measure replay and do not affect rank.</p>
    <table><thead><tr><th>Path</th><th>Check</th><th>Before / {initial}</th><th>After / {total}</th></tr></thead>
    <tbody>{''.join(rows)}</tbody></table>
    <p><a href="{BLOB}/properties/reports/tuple-replay-before.json">Original results</a> ·
    <a href="{BLOB}/properties/reports/tuple-replay-after.json">Recheck</a></p></details>
    <details><summary>Read the executable checks</summary>{code}</details></details>"""


def mapped_product_law(data):
    directory = ROOT / 'properties/reports'
    links = []
    rechecks = {}

    def read(name, label):
        filename = f'mapped-{name}.json'
        report = json.loads((directory / filename).read_text())
        links.append(f'<a href="{BLOB}/properties/reports/{filename}">{label} · {report["revision"][:7]}</a>')
        if name == 'seven':
            for k, rows in report['workers'].items():
                rechecks[k] = sum(row['matched'] for source, row in rows.items()
                                  if source.startswith('mapped-first-'))
        return supplemental_data(report, directory)

    initial, before = read('before', 'Original run')
    fresh, repeat = read('repeat', 'Fresh inputs')
    cases, fixed = read('seven', 'Seven updated ports')
    other, compat = read('compat', 'Compatibility')
    require(cases == other == initial + fresh and compat.keys() == {'rattle-compat'}
            and repeat.keys().isdisjoint(fixed) and repeat.keys() | fixed.keys() == before.keys(),
            'Mapped product samples or workers differ')
    labels, profiles = worker_labels(data), profile_links(data)
    rows = []
    for k in sorted(before, key=lambda k: (before[k]['matched'], labels[k])):
        original = before[k]['matched']
        if k in fixed:
            recheck = rechecks[k]
            new = fixed[k]['matched'] - recheck
        else:
            recheck, new = '—', repeat[k]['matched']
        rows.append(f'<tr><th scope="row">{worker_link(labels[k], k, profiles)}</th>'
                    f'<td>{original}</td><td>{recheck}</td><td>{new}</td></tr>')
    source = (ROOT / 'properties/mapped_products.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'mapped_products.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="mapped-products"><summary>What gets copied when two fields use different formulas?</summary>
    <p>Draw four numbers from −11 through 53. Multiply the first by five and add six.
    For the third, subtract five times the number from seven. Leave the others alone.
    With seed 1468936, watch what happens when the third number moves into the first slot.</p>
    <table><thead><tr><th>Callback</th><th>Raw choices</th><th>What the property sees</th></tr></thead>
    <tbody><tr><th>10</th><td>47, −8, 51, 5</td><td>241, −8, −248, 5</td></tr>
    <tr><th>11</th><td>51, −8, 51, 5</td><td>261, −8, −248, 5</td></tr></tbody></table>
    <p>The first field gets 51 and runs its own formula, 5 × 51 + 6 = 261.
    A constant formula can hide the copy entirely. That’s why the check compares
    both the raw choices and the values passed to the property.</p>
    <p>Try the example in <a href="implementation-lira.html#guide-apply-a-formula-after-copying-a-choice">Lira</a>,
    price the same quantity in <a href="implementation-cobol.html#guide-two-prices-from-the-same-quantity">COBOL</a>
    or generate even and odd numbers in <a href="implementation-dart.html#guide-turn-two-digits-into-an-even-and-an-odd-number">Dart</a>
    and <a href="implementation-smalltalk.html#guide-turn-two-digits-into-an-even-and-an-odd-number">Smalltalk</a>.</p>
    <p>Even wrapping a number in <code>x → x</code> can change which fields get copied.
    The first ten callbacks agreed with plain draws. Later choices changed on 17 of 24
    initial schedules and 13 of 16 fresh ones. See the structure in
    <a href="implementation-ada.html#guide-why-two-identical-tuples-can-be-different-tests">Ada</a>,
    <a href="implementation-fortran.html#guide-why-two-identical-tuples-can-be-different-tests">Fortran</a>
    or <a href="implementation-pascal.html#guide-why-two-identical-tuples-can-be-different-tests">Pascal</a>.</p>
    <details><summary>Generation traces · {len(before)} native paths</summary>
    <p>Each schedule runs plain, identity, two different formulas and two constants.
    Seven ports initially accepted only the plain version. A dash means we didn’t
    repeat the original inputs. These checks add no points to the rankings.</p>
    <table><thead><tr><th>Worker</th><th>Initial / {len(initial)}</th><th>Recheck / {len(initial)}</th>
    <th>Fresh / {len(fresh)}</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
    <p>Rattle’s separate compatibility worker matched {compat['rattle-compat']['matched']} of {len(other)}.
    Native Rattle was untested here.</p><p>{' · '.join(links)}</p></details>
    <details><summary>Read the executable checks</summary>{code}</details></details>"""


def mixed_block_law(data):
    directory = ROOT / 'properties/reports'
    links = []
    def read(name, label):
        filename = f'mixed-{name}.json'
        report = json.loads((directory / filename).read_text())
        links.append(f'<a href="{BLOB}/properties/reports/{filename}">{label} · {report["revision"][:7]}</a>')
        return supplemental_data(report, directory)

    cases, first = read('block-matrix', 'First group')
    repeated, added = read('block-new', 'Second group')
    fresh, final = read('next-matrix', 'Fresh schedules')
    require(cases == repeated and first.keys().isdisjoint(added),
            'Mixed block groups must partition the same sample')
    require(first.keys() | added.keys() == final.keys(), 'Mixed block recheck changed workers')
    native_cases, native = read('block-rattle', 'Rattle')
    native_fresh, native_final = read('next-rattle', 'Rattle fresh')
    require(native_cases == cases and native_fresh == fresh and
            native.keys() == native_final.keys() == {'rattle'} and 'rattle' not in final,
            'Different Rattle mixed block sample')
    labels = worker_labels(data)
    profiles = profile_links(data)
    tables = []
    for name, inputs, results in [('mixed-block', cases, first | added | native),
                                  ('mixed-next', fresh, final | native_final)]:
        require(results.keys() <= labels.keys(), 'Unknown mixed block worker')
        sample = dict(inputs=inputs, count=len(inputs), workers={k: {name: v} for k,v in results.items()})
        names = {k: worker_link(v, k, profiles) for k,v in labels.items()}
        tables.append(matrix(name, names, sample, sample_kind='mixed histories'))
    source = (ROOT / 'properties/mixed_blocks.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'mixed_blocks.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="mixed-blocks"><summary>Copying a pair · what if the number doesn’t fit?</summary>
    <p>Give two players a flag and a number. One player can draw 33–36 and the other
    65–68. With seed 1, the runner tries to copy the first player’s pair to the second.
    The flag fits. What should happen to 35?</p>
    <table><thead><tr><th>Case</th><th>First player</th><th>Second player</th></tr></thead>
    <tbody><tr><th>10 · fresh</th><td>false, 35</td><td>true, 68</td></tr>
    <tr><th>11 · copied</th><td>false, 35</td><td>false, 66</td></tr></tbody></table>
    <p>The destination starts at the legal value closest to zero and steps one unit
    into the interval. That gives 66. Change the second range to −68 through −65
    and the answer becomes −66. <a href="implementation-dart.html#guide-give-each-pair-its-own-range">Try it in Dart →</a></p>
    <p>Each schedule tests both signs, then puts the integer first and tries a
    nested pair with another flag. The last two layouts check whether the engine
    chooses the right groups to copy. The tables count whole histories, including
    the order, constraints and values of individual choices.</p>
    <h3>32 schedules × four layouts</h3>{tables[0]}
    <h3>16 fresh schedules × four layouts</h3>{tables[1]}
    <p>Reports · {" · ".join(links)}</p>{code}</details>"""


def boolean_stream_law(data):
    directory = ROOT / 'properties/reports'
    results = {}
    links = profile_links(data)
    labels = worker_labels(data)
    reports = []

    def load(name, title):
        filename = f'boolean-{name}.json'
        report = json.loads((directory / filename).read_text())
        cases, workers = supplemental_data(report, directory)
        revision = report['revision']
        reports.append(f'<a href="{BLOB}/properties/reports/{filename}">{title} at {revision[:7]}</a>')
        for worker, rows in report['workers'].items():
            results.setdefault(worker, {}).update(rows)
        return cases, workers

    inputs, paths = load('stream-matrix', 'Initial streams')
    repeated, updates = load('stream-recheck', 'Stream repairs')
    require(inputs == repeated and updates.keys() <= paths.keys(), 'Different Boolean stream cohort')
    blocks, first = load('block-matrix', 'Initial blocks')
    rechecked, fixed = load('block-recheck', 'Block and stream repairs')
    require(inputs + blocks == rechecked and first.keys() | fixed.keys() == paths.keys(),
            'Different repeated Boolean blocks')
    long_cases, fresh = load('long-matrix', 'Fresh blocks')
    require(fresh.keys() == paths.keys(), 'Incomplete long Boolean runs')
    native_cases, native = load('rattle', 'Rattle streams and blocks')
    require(native_cases == rechecked + long_cases and native.keys() == {'rattle'} and
            'rattle' not in paths, 'Different Rattle Boolean samples')
    rows = []
    variants = ('plain', 'forced', 'fair', 'weighted')
    shapes = ('flat', 'grouped', 'nested')
    columns = [('stream', variants), ('copy', variants), ('block', shapes), ('long', shapes)]
    for worker in sorted(results, key=lambda key: labels[key].lower()):
        cells = []
        for group, names in columns:
            counts = Counter()
            for variant in names:
                row = results[worker][f'boolean-{group}-{variant}.json']
                counts.update({key: row[key] for key in ('matched', 'differences', 'errors')})
            cells.append(f'<td>{counts["matched"]} matched'
                         + (f' · {counts["differences"]} differed' if counts["differences"] else '')
                         + (f' · {counts["errors"]} incomplete' if counts["errors"] else '') + '</td>')
        rows.append(f'<tr><th scope="row">{worker_link(labels[worker], worker, links)}</th>{"".join(cells)}</tr>')
    code = ''
    for filename in ('boolean_streams.py', 'boolean_blocks.py'):
        source = (ROOT / 'properties' / filename).read_text()
        lines = source.splitlines(keepends=True)
        code += ''.join(excerpt(lines, node, node.name, filename)
                        for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="boolean-streams"><summary>Boolean sequences · which draw changes the next one?</summary>
    <p>Start with a tuple of fair draws. Insert two forced values anywhere
    before the last three fields. Remove those two values from the result
    and the original sequence should reappear.</p>
    <p>Now insert one weighted draw instead. Even the smallest positive
    probability consumes a random word. The remaining fields must match
    the sequence after inserting one fair draw. In 44 of 48 schedules,
    at least one later field visibly changes when the sampler skips a word.</p>
    <p>At 24 cases, earlier choices can be copied. Compare each history
    directly with the reference because inserting a field changes the
    available copies. See <a href="findings.html#F231">the two-field counterexample</a>.</p>
    <h3>What changes when you group the fields?</h3>
    <p>Draw four flags. Now group them into two pairs without changing their
    order or weights. Through case ten the values must agree. On case eleven
    the engine can copy a whole pair, so the two runs can diverge.
    <a href="findings.html#F232">See the two pairs side by side</a>.</p>
    <p>Each block schedule runs flat, grouped and nested versions.
    The first two columns cover 192 histories each, the third covers 96,
    and the last adds 48 fresh histories. Reruns replace only the measured
    subsets. Rattle ran the same four groups separately. These checks do not affect rank.</p>
    <div style="overflow-x:auto"><table><thead><tr><th>Implementation</th>
    <th>1–10 cases</th><th>24 cases</th><th>Blocks · 11–32</th><th>Fresh · 33–64</th></tr></thead><tbody>{''.join(rows)}</tbody></table></div>
    <p>{' · '.join(reports)}</p>{code}</details>"""


def boolean_law():
    source = (ROOT / 'properties/boolean_boundaries.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'boolean_boundaries.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef))
    return f"""<details class="prose" id="boolean-boundaries"><summary>Weighted Booleans · find the first true draw</summary>
    <p>Keep the seed and case budget fixed. Raise the probability until the final
    draw changes from false to true. Can the implementation tell those two
    neighboring probabilities apart?</p>
    <p>For every callback, increasing the probability must never turn true into false.
    A fair draw must match a weight of ½. Only zero and one force the result.
    Compare every choice and its constraints with the reference.</p>
    <p><a href="findings.html#F229">See the COBOL counterexample and all before and after results</a>.
    <a href="findings.html#F230">Compare original bindings</a>. These extra checks do not change the rankings.</p>
    {code}</details>"""


def interval_law(ranked):
    from historical_workers import workers_33
    from interval_replay import FAMILIES, intervals

    directory = ROOT / 'properties/reports'
    data = json.loads((directory / 'interval-replay.json').read_text())
    compat = json.loads((directory / 'interval-compat.json').read_text())
    require(all(data[k] == compat[k] for k in ('inputs', 'seed', 'cases', 'revision', 'hegeltest', 'libhegel')),
            'Different interval replay campaigns')
    require(data['workers'].keys() == workers_33(ranked) and compat['workers'].keys() == {'rattle-compat'},
            'Wrong interval replay cohort')
    native = json.loads((directory / 'rattle-interval.json').read_text())
    require(native['workers'].keys() == {'rattle'} and
            native['inputs'].keys() == native['workers']['rattle'].keys() == data['inputs'].keys() and
            all(data['inputs'].get(k) == v for k,v in native['inputs'].items()) and
            all(data[k] == native[k] for k in ('seed', 'cases', 'hegeltest', 'libhegel')),
            'Different native Rattle inputs')
    workers = data['workers'] | compat['workers']
    families = set(FAMILIES)
    require(data['inputs'].keys() == families and all(w.keys() == families for w in workers.values()),
            'Missing interval replay subset')
    variants = {label for label, *_ in intervals(0)}
    rows = []
    generated = exercised = 0
    for family in FAMILIES:
        cases = data['inputs'][family]
        active = {i for i, case in enumerate(cases) if case['exercised']}
        require(active and len(cases) == data['cases'], 'Unexercised replay subset')
        generated += len(cases)
        exercised += len(active)
        size = len(active)*len(variants)
        scores = {}
        paths = workers | native['workers'] if family in native['inputs'] else workers
        for name, group in paths.items():
            subset = group[family]
            require(subset.keys() == variants, 'Missing interval boundary')
            for row in subset.values():
                counts = [row['matched'], row['differences']]
                require(all(type(n) is int and n >= 0 for n in counts) and sum(counts) == len(active),
                        'Invalid interval replay counts')
                require(('first' in row) == bool(row['differences']) and
                        ('first' not in row or row['first']['index'] in active), 'Missing interval witness')
            scores[name] = sum(row['matched'] for row in subset.values())
        other = scores.pop('rattle-compat')
        rattle = scores.pop('rattle', None)
        checked = 'Untested' if rattle is None else f'{rattle} / {size}'
        complete = sum(n == size for n in scores.values())
        rows.append(f'<tr><th scope="row"><a href="#{family}">{family}</a></th>'
                    f'<td>{len(active)} / {len(cases)}</td><td>{size}</td>'
                    f'<td>{complete} / {len(scores)}</td><td>{checked}</td><td>{other} / {size}</td></tr>')
    source = (ROOT / 'properties/interval_replay.py').read_text()
    lines = source.splitlines(keepends=True)
    code = ''.join(excerpt(lines, node, node.name, 'interval_replay.py')
                   for node in ast.parse(source).body if isinstance(node, ast.FunctionDef)
                   and node.name in ('score', 'intervals', 'probes'))
    return f"""<details class="prose" id="interval-replay"><summary>Shared replay law · closed intervals</summary>
    <p>Keep the recorded choices fixed. If a pair sums to 7, replay must fail for
    [7, 7], [7, 8] and [6, 7]. It must pass for [8, 9] and [5, 6].
    Every replay must preserve the draws, choice nodes and exact blob.</p>
    <p>{exercised} of {generated} generated programs produced a failure tape.
    Each tape supplies five probes. These checks are separate from the rankings.
    The Rattle compatibility build uses Rust and skips contract checking.
    The <a href="{BLOB}/properties/reports/rattle-interval.json">native Rattle run</a> covers all seven subsets.</p>
    <div style="overflow-x:auto"><table><thead><tr><th>Subset</th><th>Tapes / inputs</th>
    <th>Probes per path</th><th>Original 33 paths passing all</th><th>Native Rattle</th><th>Rattle compatibility matches</th>
    </tr></thead><tbody>{''.join(rows)}</tbody></table></div>
    <p><a href="{BLOB}/properties/reports/interval-replay.json">Native results</a> ·
    <a href="{BLOB}/properties/reports/interval-compat.json">Compatibility results</a></p>
    {code}</details>"""


# Keep a worked example subordinate to the invariant it illustrates.
ILLUSTRATED_PROPERTIES = {
    'pair-shrink': 'The sequence of shrink attempts must match the reference after mapping both fields. '
                   'Replaying the saved raw pair must reproduce the failure under the original cutoff.',
    'unequal-pairs': 'Each recorded value must fit its own field. Excluding either value from its '
                     'field must invalidate replay, even when it fits the other field.',
    'signed-prefix': 'Replay must save exactly the prefix consumed by the revised property. '
                     'The bounds on unused choices cannot affect the result.',
    'total-lower': 'For a positive-total failure, every accepted reduction must still have a positive total. '
                   'Interrupted attempts must appear in the same order as in the reference trace.',
    'diffuse-history': 'Changing an endpoint can change the pool of available constants. '
                       'For each interval, the draw sequence must agree with the reference at the same seed.',
}


def index_sections(html, families):
    """Match named checks to complete sections. Nested reports stay with their parent."""
    catalog = json.loads((DOCS/'property-headings.json').read_text())
    require(set(catalog)=={'Supplemental checks','Follow-ups'}, 'Unknown guide category')
    entries = {}
    for group,titles in catalog.items():
        for slug,title in titles.items():
            require(slug not in entries and slug not in families, f'Duplicate property ID {slug}')
            require(title.strip() and '?' not in title, f'Expected a property name for {slug}')
            entries[slug] = group,title
    require(ILLUSTRATED_PROPERTIES.keys() <= entries.keys(), 'Unknown illustrated property')
    grouped = {group:[] for group in catalog}
    depth = start = 0
    for tag in re.finditer(r'<details\b[^>]*>|</details>',html):
        if tag[0]!='</details>':
            if not depth:
                require(not html[start:tag.start()].strip(), 'Content outside a guide section')
                start = tag.start()
            depth += 1
            continue
        depth -= 1
        require(depth>=0, 'Unmatched guide section')
        if depth:
            continue
        section = html[start:tag.end()]
        start = tag.end()
        header = re.match(r'(<details\b[^>]*>)\s*<summary>(.*?)</summary>',section,re.S)
        require(header, 'Expected a guide section summary')
        anchor = re.search(r'\bid="([a-z0-9-]+)"',header[1])
        require(anchor, f'Missing guide ID in {header[1]}')
        slug = anchor[1]
        require(slug in entries, f'Unregistered or repeated property ID {slug}')
        group,title = entries.pop(slug)
        opening = header[1].replace('<details ',f'<details data-group="{group}" data-section="{slug}" ',1)
        scope = ['Python API' if slug.startswith('public-') else group.removesuffix('s')]
        scenario = header[2].strip()
        if re.match(r'F[0-9]+ ',scenario):
            findings,_,scenario = scenario.partition(' · ')
            scope.append(findings)
        suffix = re.search(r' · \d+ (?:subsets|of ).*$',scenario)
        if suffix:
            scope.append(suffix[0][3:])
            scenario = scenario[:suffix.start()]
        summary = f'<summary><span class="topic">{" · ".join(scope)}</span>{esc(title)}</summary>'
        example = ''
        if scenario and scenario != title:
            label = 'Test question' if '?' in scenario else 'Test scenario'
            if slug in ILLUSTRATED_PROPERTIES:
                example = f'<p class="invariant">{esc(ILLUSTRATED_PROPERTIES[slug])}</p>'
                label = 'Example'
            example += f'<p class="scenario"><b>{label}</b> {scenario}</p>'
        grouped[group].append(opening+summary+example+section[header.end():])
    require(depth==0 and not html[start:].strip(),'Unclosed guide section')
    require(not entries, f'Missing checks in property guide {sorted(entries)}')
    return grouped,Counter({group:len(rows) for group,rows in grouped.items()})


def property_group(name, description, rows, style='law-sections'):
    return f'''<section class="property-group" aria-label="{name}">
    <h2>{name}</h2>
    <p class="note">{description}</p><div class="{style}">{''.join(rows)}</div></section>'''


def guide(items, branches, source, data):
    labels,report = matrix_data(data,{i['id'] for i in items})
    links = profile_links(data)
    labels = {key:worker_link(label,key,links) for key,label in labels.items()}
    for p in data:
        profile(p, data, report, items)
    rows = [row for worker in report['workers'].values() for row in worker.values()]
    matched, different, errors = (sum(row[field] for row in rows)
                                  for field in ('matched','differences','errors'))
    complete = sum(all(report['workers'].get(key, {}).get(item['id'], {}).get('matched') == report['count']
                       for key in labels) for item in items)
    lines = source.splitlines(keepends=True)
    cards = []
    for item in items:
        key = item['id']
        block, *helpers = branches[key]
        label = esc(item['group']) + (' · Opt-in' if key in differential.EXPERIMENTAL else '')
        extra = ''.join(excerpt(lines,h,h.name) for h in sorted(helpers,key=lambda h:h.lineno))
        cards.append(f'''<details id="{key}" data-group="{esc(item['group'])}">
        <summary><span class="topic">{label}</span><strong>{key}</strong>
        <span class="desc">{esc(item["description"])}</span></summary>
        <div class="excerpt"><a class="perma" href="#{key}">Link to this property #</a>
        {matrix(key,labels,report)}
        {excerpt(lines,block,'Program generator')}
        {f'<details class="helpers"><summary>Shared helpers</summary>{extra}</details>' if helpers else ''}
        </div></details>''')
    sections,counts = index_sections(f'''
    {boolean_law()}
    {boolean_stream_law(data)}
    {mixed_block_law(data)}
    {mapped_product_law(data)}
    {pair_shrink_law()}
    {unequal_pair_law()}
    {recording_width_law(data)}
    {list_prefix_law(data)}
    {pair_windows_law(data)}
    {affine_history_law(data)}
    {replay_divergence_law()}
    {public_history_laws()}
    {stacked_replay_law()}
    {list_filter_laws(data)}
    {list_schedule_law(data)}
    {list_shrink_laws(data)}
    {nested_marker_law(data)}
    {signed_tie_law(data)}
    {anchored_history_law(data)}
    {distant_history_law(data)}
    {filtered_history_law(data)}
    {shifted_filter_law(data)}
    {shifted_tail_law(data)}
    {width_switch_law(data)}
    {typed_slot_law(data)}
    {flag_release_law(data)}
    {inner_prefix_law(data)}
    {giant_copy_law(data)}
    {giant_translation_law(data)}
    {distant_cutoff_law(data)}
    {cdf_window_law(data)}
    {joint_filter_law(data)}
    {float_suffix_law(data)}
    {float_nan_tie_law(data)}
    {float_sign_law(data)}
    {float_infinity_law(data)}
    {float_zero_search_law(data)}
    {float_copy_law(data)}
    {float_thirds_law(data)}
    {float_overflow_law(data)}
    {float_shape_law(data)}
    {float_product_law(data)}
    {float_verdict_law(data)}
    {float_midpoint_law(data)}
    {float_shrink_law(data)}
    {float_stream_law(data)}
    {float_slots_law(data)}
    {float_plateau_law(data)}
    {zero_projection_law(data)}
    {float_collision_law(data)}
    {float_transfer_law(data)}
    {masked_distance_law(data)}
    {projected_release_law(data)}
    {projected_health_law(data)}
    {cancel_filter_law(data)}
    {residue_laws(data)}
    {filtered_precision_law(data)}
    {diffuse_law(data)}
    {diffuse_copy_law(data)}
    {forced_product_law(data)}
    {flag_runs_law(data)}
    {wide_flag_law(data)}
    {projection_law(data)}
    <details id="stream-witnesses"><summary>Where does a copied stream resume?</summary>
    <p>Copy a generator, then interleave draws from the original and its copy.
    Each branch should pick up at the copy point, even when we shrink a failure.
    This comparison keeps all 24 earlier examples and adds four reduced requests
    from the Pharo survey. It carries no ranking points.</p>
    {supplemental_table('stream-witnesses', 'stream-28.json', data,
                        {'stream-witnesses-28.json': 'Copied streams and smaller failures'})}
    <p>The <a href="{BLOB}/properties/reports/stream-witnesses-29.json">next set</a>
    adds an interrupted Python child draw. Two Clojure reports share a request,
    giving 28 distinct inputs in 29 records. Both Python paths and Racket
    <a href="{BLOB}/properties/reports/stream-29.json">matched all 29 records</a>.
    The table above retains the earlier comparison across ports.</p>
    </details>
    {packet_histories(data)}
    {count_schedule_law(data)}
    {count_empty_law(data)}
    {count_single_law(data)}
    {count_pairs_law(data)}
    {count_groups_law(data)}
    {count_totals_law(data)}
    {projection_replay_law(data)}
    {projection_replay_law(data, 'projection-tails')}
    {projection_replay_law(data, 'projection-frames')}
    {affine_filter_law(data)}
    {filter_budget_law(data)}
    {total_schedule_law(data)}
    {total_empty_law(data)}
    {total_unit_law(data)}
    {total_lower_law(data)}
    {count_span_law(data)}
    {count_edit_law(data)}
    {count_limits_law(data)}
    {count_chain_law(data)}
    {marker_chain_law(data)}
    {variable_marker_law(data)}
    {signed_battery_law(data)}
    {signed_list_law(data)}
    {mapped_pair_replay()}
    {address_law(data)}
    {translated_law(data)}
    {wide_replay_law(data)}
    {legacy_sign_law(data)}
    {choice_kind_law(data)}
    {dependent_law(data)}
    {dependent_history_law(data)}
    {dependent_switch_law(data)}
    {dependent_health_law(data)}
    {dependent_failure_law(data)}
    {dependent_gate_law(data)}
    {dependent_numeric_laws(data)}
    {word_history_laws(data)}
    {float_interval_law(data)}
    {interval_law(report)}
    ''',{item['id'] for item in items})
    total = len(items)+sum(counts.values())
    page('properties.html','Property guide',f'''<section class="sub"><div class="kicker">02 / Executable specification</div>
    <h1>Property guide<span>.</span></h1>
    <p class="intro">The {len(items)} ranked families compare worker traces with the pinned reference.
    The {counts["Supplemental checks"]} supplemental checks and {counts["Follow-ups"]} follow-ups explore specific behaviors and API paths.
    They can overlap. Examples illustrate the checks and carry no points.</p>
    <p class="note">Only the matrix determines rank and the totals below. Use <code>--family</code> with one of its
    {len(differential.FAMILIES)} default or {len(differential.EXPERIMENTAL)} opt-in IDs. Expand a check for its test scenario, source and results.</p>
    <dl class="sample" aria-label="Results across the full sample">
    <div><dt>Exact matches</dt><dd class="s2">{matched:,}</dd></div>
    <div><dt>Trace differences</dt><dd>{different:,}</dd></div>
    <div><dt>Unsupported or errors</dt><dd class="s1">{errors:,}</dd></div>
    </dl>
    <p class="note"><b>{complete} of {len(items)} matrix families matched on every input across all {len(labels)} worker paths.</b>
    For the same program, seed and budget, the <a href="{BLOB}/properties/conformance.py">shared comparison</a> checks choices, rejections, shrink attempts and final results against the <a href="{BLOB}/properties/oracle.py">oracle</a>.
    The <a href="{BLOB}/properties/reports/matrix.json">comparison sample</a> measures these inputs only.
    An error means the worker could not provide a comparable trace. Logtalk uses the SWI-Prolog engine. The Ruby adaptation exercises meganemura generators on the same engine as the shared Ruby worker.
    <a href="{BLOB}/properties/README.md#property-matrix">Method and limits ↗</a></p>
    {history_entries(json.loads((ROOT/"properties/reports/python-history-surface.json").read_text()))}
    {cumulative(items, labels, report)}
    {toolbar('properties', ['Ranked families',*counts]+sorted({i['group'] for i in items}), total)}
    {property_group('Ranked families','Each ID selects a runnable family with --family. The matrix records exact matches, differences and unsupported paths.',cards,'cards')}
    {property_group('Supplemental checks','These checks compare particular behaviors across the paths listed in each report. They do not change the ranking.',sections['Supplemental checks'])}
    {property_group('Follow-ups','Regression runs and mutation controls revisit earlier checks without adding to their scores.',sections['Follow-ups'])}</section>''')

    return counts


def supplemental_data(report, directory):
    """Reconstruct the ordered witness inputs from the exact saved campaigns."""
    inputs = []
    require(re.fullmatch('[0-9a-f]{40}', report['revision']), 'Invalid supplemental revision')
    sources = report['sources']
    require(sources and report['workers'], 'Empty supplemental matrix')
    for name, source in sorted(sources.items(), key=lambda pair: pair[1]['start']):
        require(re.fullmatch(r'[a-z0-9-]+\.json', name), 'Invalid campaign name')
        raw = (directory / name).read_bytes()
        require(hashlib.sha256(raw).hexdigest() == source['sha256'], f'Stale campaign {name}')
        start = len(inputs)
        campaign = json.loads(raw)
        require(all(campaign.get(k) == report[k] for k in ('hegeltest', 'libhegel')),
                f'Oracle version mismatch for {name}')
        if 'examples' in campaign:
            inputs.extend(item['case'] for item in campaign['examples'])
        else:
            for batch in campaign['batches']:
                inputs.extend(f['reduced'] for f in batch['findings'])
                inputs.extend(batch['inputs'])
        require(source['start'] == start and len(inputs) - start == source['count'] > 0,
                f'Wrong sample size for {name}')
    workers = {}
    for worker, rows in report['workers'].items():
        require(rows.keys() == sources.keys(), f'Missing campaign for {worker}')
        total = dict(matched=0, differences=0, errors=0)
        for name, row in rows.items():
            source = sources[name]
            counts = [row[k] for k in ('matched', 'differences', 'errors')]
            require(all(type(n) is int and n >= 0 for n in counts) and sum(counts) == source['count'],
                    f'Bad counts for {worker}/{name}')
            for field in ('matched', 'differences', 'errors'):
                total[field] += row[field]
            for count, field in zip(counts[1:], ('difference', 'error')):
                require(bool(count) == (field in row), f'Missing evidence for {worker}/{name}')
                if count:
                    idx = row[field]['index']
                    require(source['start'] <= idx < source['start'] + source['count'],
                            f'Wrong witness for {worker}/{name}')
                    if field not in total or idx < total[field]['index']:
                        total[field] = row[field]
        workers[worker] = total
    return inputs, workers


def supplemental_table(key, filename, data, campaigns=None):
    directory = ROOT / 'properties/reports'
    require(re.fullmatch(r'[a-z0-9-]+\.json', filename), 'Invalid matrix name')
    report = json.loads((directory / filename).read_text())
    inputs, workers = supplemental_data(report, directory)
    links = profile_links(data)
    labels = {k: worker_link(label, k, links) for k, label in worker_labels(data).items()}
    require(workers.keys() <= labels.keys(), 'Unknown supplemental worker')
    sample = dict(inputs=inputs, count=len(inputs), workers={k: {key: v} for k, v in workers.items()})
    revision = report['revision']
    evidence = (f'<p>Tested at <a href="{REPO}/commit/{revision}"><code>{revision[:7]}</code></a>'
                f' · <a href="{BLOB}/properties/reports/{filename}">View JSON report</a></p>')
    if campaigns is not None:
        require(campaigns.keys() == report['sources'].keys(), f'Stale campaign descriptions for {key}')
        rows = []
        for name, source in sorted(report['sources'].items(), key=lambda item: item[1]['start']):
            require(campaigns[name].strip(), f'Missing description for {name}')
            count = source['count']
            matches = sum(row[name]['matched'] == count for row in report['workers'].values())
            url = f'{BLOB}/properties/reports/{name}'
            rows.append(f'<tr><th scope="row"><a href="{url}">{esc(campaigns[name])}</a></th>'
                        f'<td>{count}</td><td>{matches} / {len(workers)}</td></tr>')
        evidence += ('<div class="prose"><table><thead><tr><th>Campaign</th><th>Inputs</th>'
                     '<th>Workers matching every input</th></tr></thead>'
                     f'<tbody>{"".join(rows)}</tbody></table></div>')
    return evidence + matrix(key, labels, sample, sample_kind='saved examples including reductions')


def original_workers(ranked):
    """Keep the original 30-path campaigns independent of later registrations."""
    source = ROOT / 'properties/reports/list-minima-matrix.json'
    keys = json.loads(source.read_text())['workers'].keys()
    require(len(keys) == 30 and keys <= ranked['workers'].keys(), 'Missing historical worker')
    return {key: ranked['workers'][key] for key in keys}


def strict_replay_summary(directory, matrix_name, filename, family=None):
    require(re.fullmatch(r'[a-z0-9-]+\.json', filename), 'Invalid replay report name')
    generation = json.loads((directory / matrix_name).read_text())
    replay = json.loads((directory / filename).read_text())
    revision = replay['revision']
    require(re.fullmatch('[0-9a-f]{40}', revision) and
            all(replay[k] == generation[k] for k in ('hegeltest', 'libhegel')), 'Bad replay metadata')
    ranked = json.loads((directory / 'matrix.json').read_text())
    workers = original_workers(ranked)
    if family:
        require(family in {row['family'] for row in ranked['inputs']}, 'Unknown replay family')
        workers = {k: rows for k, rows in workers.items() if rows[family]['matched'] == ranked['count']}
    require(workers.keys() == generation['workers'].keys() == replay['workers'].keys(),
            'Missing strict replay worker')
    sources = replay['sources']
    require(sources and sources.keys() <= generation['sources'].keys() and
            all(generation['sources'][name]['sha256'] == digest for name, digest in sources.items()),
            'Stale replay input')
    size = sum(generation['sources'][name]['count'] for name in sources)
    counts = next(iter(replay['workers'].values()))
    n = counts['replays']
    require(all(type(x) is int and x >= 0 for x in counts.values()) and
            0 < n == counts['changed'] and n + counts['skipped'] == size and
            all(row == counts for row in replay['workers'].values()), 'Inconsistent strict replay counts')
    return (f'<p><a href="{BLOB}/properties/reports/{filename}">Strict replay results</a> at '
            f'<a href="{REPO}/commit/{revision}">{revision[:7]}</a>. Each of the {len(workers)} paths '
            f'matched {n} failures and {n} changed predicates. The other {size-n} inputs produced no '
            'failure tape.</p>')


def expanded_float_summary(directory, filename='float-expanded-matrix.json'):
    require(re.fullmatch(r'float-[a-z]+-matrix\.json', filename), 'Invalid float matrix name')
    group = filename.removesuffix('-matrix.json')

    def read(name):
        return json.loads((directory / name).read_text())

    generation = read(filename)
    replay = read(f'{group}-replay.json')
    bounds = read(f'{group}-bounds.json')
    added = generation['workers'].keys()
    if group == 'float-expanded':
        old = read('float-joint-matrix.json')['workers'].keys()
        require(old < added, 'Missing historical float paths')
        added = added - old
    require(added == replay['workers'].keys() == bounds['workers'].keys(),
            'Incomplete expansion of float coverage')
    require(all(report[key] == generation[key] for report in (replay, bounds)
                for key in ('revision', 'hegeltest', 'libhegel')), 'Different expanded float revision or oracle')
    source = generation['sources']['rust-floats.json']
    require(replay['sources'] == {'rust-floats.json': source} and source['start'] == 0 and
            all(row == {'matched': source['count']} for row in replay['workers'].values()),
            'Incomplete expanded float replay')
    require(bounds['examples'] == read('float-bounds-replay.json')['examples'] and
            all(row == {} for row in bounds['workers'].values()), 'Different float boundary probes')
    return (f'<p>Each of the {len(added)} additional paths passed '
            f'<a href="{BLOB}/properties/reports/{group}-replay.json">{source["count"]} replay probes</a> '
            f'and <a href="{BLOB}/properties/reports/{group}-bounds.json">'
            f'{len(bounds["examples"])} changed-bound checks</a>.</p>')


def scalar_tape_table(directory, data):
    labels, links = worker_labels(data), profile_links(data)
    headers, columns = [], []
    cohort = json.loads((directory / 'clever-original-matrix.json').read_text())['workers'].keys()
    require(cohort <= labels.keys(), 'Missing scalar replay path')
    for suffix, title in [('before', 'Before'), ('after', 'After'), ('fresh', 'Fresh seed')]:
        filename = f'scalar-tapes-{suffix}.json'
        report = json.loads((directory / filename).read_text())
        require(report['workers'].keys() == cohort, 'Incomplete scalar replay comparison')
        if suffix == 'before':
            baseline = report
        else:
            require(all(report[k] == baseline[k] for k in ('hegeltest', 'libhegel', 'cases')),
                    'Different scalar replay oracle or sample size')
            repeat = suffix == 'after'
            require(all((report[k] == baseline[k]) == repeat for k in ('seed', 'sha256')),
                    'Wrong scalar replay sample')
        totals = Counter(report['counts'])
        require(set(totals) == {'failure', 'invalid', 'repaired'} and
                totals['failure'] == totals['repaired'] and min(totals.values()) > 0,
                'Missing scalar predicate controls')
        column = {}
        for key, row in report['workers'].items():
            counts = Counter(row['matched'])
            for variant, diff in row['differences'].items():
                counts[variant.split('/')[0]] += diff['count']
            require(counts == totals, f'Incomplete scalar replay counts for {key}')
            column[key] = sum(row['matched'].values())
        columns.append((column, sum(totals.values())))
        headers.append(f'<th scope="col"><a href="{BLOB}/properties/reports/{filename}">{title}</a></th>')
    rows = []
    for key in sorted(cohort, key=lambda k: (columns[0][0][k], labels[k], k)):
        cells = ''.join(f'<td>{column[key]} / {total}</td>' for column, total in columns)
        rows.append(f'<tr><th scope="row">{worker_link(labels[key], key, links)}</th>{cells}</tr>')
    return (f'<details><summary>Compare {len(rows)} paths across three replay runs</summary>'
            '<div class="prose"><table><thead><tr><th scope="col">Native path</th>'
            f'{"".join(headers)}</tr></thead><tbody>{"".join(rows)}</tbody></table></div></details>')


def address_replay_table(directory, data):
    return replay_table(directory, data, 'addresses', ('lean-addresses.json', 'ipv4-prefixes.json'))


def replay_table(directory, data, group, inputs):
    subject = 'address' if group == 'addresses' else group
    generation = json.loads((directory / f'{group}-joint-matrix.json').read_text())
    _, workers = supplemental_data(generation, directory)
    labels = worker_labels(data)
    links = profile_links(data)
    measured = original_workers(json.loads((directory / 'matrix.json').read_text()))
    if group == 'float':
        # This historical cohort includes only paths with all float families
        # at the time of the campaign. Additional ports can qualify later.
        require(len(workers) == 16 and workers.keys() <= measured.keys() <= labels.keys(),
                'Incomplete float comparison')
    else:
        require(workers.keys() == measured.keys() <= labels.keys(), f'Incomplete {subject} comparison')
    counts, headers = [], []
    expected = {}
    size = 0
    for name in inputs:
        source = generation['sources'][name]
        expected[name] = dict(source, start=size)
        size += source['count']
    for stage, label in [('before', 'Before'), ('current', 'After')]:
        filename = f'{group}-replay-{stage}.json'
        replay = json.loads((directory / filename).read_text())
        revision = replay['revision']
        require(re.fullmatch('[0-9a-f]{40}', revision) and
                all(replay[k] == generation[k] for k in ('hegeltest', 'libhegel')),
                f'Bad {subject} replay metadata')
        require(replay['sources'] == expected, f'Different {subject} replay inputs')
        require(replay['workers'].keys() == workers.keys(), f'Missing {subject} replay worker')
        stage_counts = {}
        for key, row in replay['workers'].items():
            n = row['matched']
            require(type(n) is int and 0 <= n <= size and ('first' in row) == (n < size),
                    f'Invalid {subject} replay count')
            if n < size:
                first = row['first']
                require(type(first['index']) is int and 0 <= first['index'] <= n and first['error'],
                        f'Invalid {subject} replay witness')
            stage_counts[key] = n
        counts.append(stage_counts)
        headers.append(f'<th><a href="{BLOB}/properties/reports/{filename}">{label}</a> · '
                       f'<a href="{REPO}/commit/{revision}">{revision[:7]}</a></th>')
    intro = ''
    if group == 'float':
        bounds = json.loads((directory / 'float-bounds-replay.json').read_text())
        require(all(bounds[k] == replay[k] for k in ('revision', 'hegeltest', 'libhegel')),
                'Different float boundary revision or oracle')
        require(bounds['workers'] == dict.fromkeys(workers, {}), 'Incomplete float boundary checks')
        require(len(bounds['examples']) == len({x['name'] for x in bounds['examples']}) == 36,
                'Missing float boundary')
        intro = (f'<p>All {len(workers)} paths also passed the '
                 f'<a href="{BLOB}/properties/reports/float-bounds-replay.json">36 boundary checks</a>. '
                 'Each reproduced the original choice and rejected it after a bound changed.</p>')
    if group == 'addresses':
        bounds = json.loads((directory / 'address-bounds.json').read_text())
        require(all(bounds[k] == replay[k] for k in ('revision', 'hegeltest', 'libhegel')),
                'Different address boundary revision or oracle')
        require(bounds['workers'].keys() == workers.keys() and
                all(row == {} for row in bounds['workers'].values()), 'Incomplete address boundary checks')
        require(len(bounds['examples']) == len({x['network'] for x in bounds['examples']}) == 44,
                'Missing special network')
        intro = (f'<p>All {len(workers)} paths also passed the '
                f'<a href="{BLOB}/properties/reports/address-bounds.json">44 special network checks</a>. '
                'Each path reproduced the final address in each range and rejected the next offset.</p>')
    rows = []
    for key in sorted(workers, key=lambda k: (counts[0][k], labels[k])):
        title = worker_link(labels[key], key, links)
        rows.append(f'<tr><th scope="row">{title}</th><td>{counts[0][key]} / {size}</td>'
                    f'<td>{counts[1][key]} / {size}</td></tr>')
    return (intro +
            '<div class="prose"><table><thead><tr><th>Native path</th>'
            f'{"".join(headers)}</tr></thead><tbody>{"".join(rows)}</tbody></table></div>')


def tree_marker_table(directory):
    generation = json.loads((directory / 'tree-native-matrix.json').read_text())
    rows, sample = [], None
    for stage in ('before', 'current'):
        filename = f'tree-markers-{stage}.json'
        data = json.loads((directory / filename).read_text())
        revision = data['revision']
        require(re.fullmatch('[0-9a-f]{40}', revision), 'Invalid tree replay revision')
        require(all(data[k] == generation[k] for k in ('hegeltest', 'libhegel')), 'Tree oracle mismatch')
        cases, workers = data['cases'], data['workers']
        if sample is None:
            sample = data['program'], cases
        require(sample == (data['program'], cases) and cases, 'Different tree replay inputs')
        require(workers.keys() == generation['workers'].keys(), 'Missing tree replay worker')
        require(all(row.keys() <= cases.keys() for row in workers.values()), 'Unknown tree replay case')
        total = len(cases) * len(workers)
        failed = sum(map(len, workers.values()))
        rows.append(f'<tr><th scope="row"><a href="{REPO}/commit/{revision}">{revision[:7]}</a></th>'
                    f'<td>{len(cases)}</td><td>{total-failed} / {total}</td>'
                    f'<td><a href="{BLOB}/properties/reports/{filename}">Replay report</a></td></tr>')
    return ('<div class="prose"><table><thead><tr><th>Revision</th><th>Tapes per worker</th>'
            '<th>Matching tree replays</th><th>Evidence</th></tr></thead>'
            f'<tbody>{"".join(rows)}</tbody></table></div>')


def signed_tree_table(directory):
    def read(name):
        return json.loads((directory / name).read_text())

    generation = read('tree-signed-matrix.json')
    workers = original_workers(read('matrix.json')).keys()
    require(generation['workers'].keys() == workers, 'Missing signed tree worker')
    replay = read('tree-signed-replay.json')
    source = generation['sources']['cpp-tree-integers-before.json']
    n = source['count']
    require(replay['source'] == 'cpp-tree-integers-before.json' and replay['sha256'] == source['sha256']
            and replay['programs'] == n and 0 <= replay['forced_stops'] <= n
            and replay['workers'] == dict.fromkeys(workers, n), 'Stale signed tree replay')
    markers = read('tree-markers-all.json')
    original = read('tree-markers-before.json')
    require(markers['cases'] and all(markers[k] == original[k] for k in ('program', 'cases'))
            and markers['workers'].keys() == workers
            and all(errors.keys() <= markers['cases'].keys() for errors in markers['workers'].values()),
            'Invalid tree marker results')
    rows = []
    for label, filename, data, count, failures in (
            ('Signed leaves', 'tree-signed-replay.json', replay, n, 0),
            ('Forced decisions', 'tree-markers-all.json', markers, len(markers['cases']),
             sum(map(len, markers['workers'].values())))):
        revision = data['revision']
        require(re.fullmatch('[0-9a-f]{40}', revision) and
                all(data[k] == generation[k] for k in ('hegeltest', 'libhegel')), 'Invalid replay metadata')
        total = count * len(workers)
        rows.append(f'<tr><th scope="row"><a href="{BLOB}/properties/reports/{filename}">{label}</a></th>'
                    f'<td><a href="{REPO}/commit/{revision}">{revision[:7]}</a></td>'
                    f'<td>{count}</td><td>{total-failures:,} / {total:,}</td></tr>')
    return ('<div class="prose"><table><thead><tr><th>Replay report</th><th>Revision</th>'
            f'<th>Cases per worker</th><th>Matched</th></tr></thead><tbody>{"".join(rows)}</tbody></table></div>')


def list_replay_table(directory):
    generation = json.loads((directory / 'list-multiple-high-matrix.json').read_text())
    sources = generation['sources']
    names = sorted(sources, key=lambda name: sources[name]['start'])
    rows = []
    reference = None
    for stage in ('before', 'after', 'current'):
        filename = f'list-replay-{stage}.json'
        report = json.loads((directory / filename).read_text())
        revision = report['revision']
        require(re.fullmatch('[0-9a-f]{40}', revision), 'Invalid replay revision')
        require(report['inputs'] == names and report['failures'] + report['nonfailures'] ==
                sum(item['count'] for item in sources.values()), 'Different replay inputs')
        require(all(report[k] == generation[k] for k in ('hegeltest', 'libhegel')), 'Different replay oracle')
        sample = report['failures'], report['request']
        if reference is None:
            reference = sample
        require(sample == reference and report['failures'] > 0, 'Different replay sample')
        callbacks, errors = report['passing_callbacks'], report['errors']
        require(sorted(callbacks + list(errors)) == sorted(generation['workers']), 'Missing or repeated replay workers')
        require(all(e['count'] == report['failures'] for e in errors.values()), 'Partial replay result')
        if stage == 'current':
            require(report['sha256'] == {n: sources[n]['sha256'] for n in names}, 'Stale replay inputs')
        rows.append(f'<tr><th scope="row"><a href="{REPO}/commit/{revision}">{revision[:7]}</a></th>'
                    f'<td>{report["failures"]}</td><td>{len(callbacks)} / {len(generation["workers"])}</td>'
                    f'<td><a href="{BLOB}/properties/reports/{filename}">Report</a></td></tr>')
    return ('<div class="prose"><table><thead><tr><th>Revision</th><th>Tapes per worker</th>'
            '<th>Workers showing every passing callback</th><th>Evidence</th></tr></thead>'
            f'<tbody>{"".join(rows)}</tbody></table></div>')


def findings():
    data = json.loads((DOCS/'findings.json').read_text())
    entries = data['findings']
    ids = {e['id'] for e in entries}
    require(len(ids) == len(entries) and ids == {f'F{i:02d}' for i in range(1, len(entries)+1)},
            'Duplicate or missing finding ID')

    md = MarkdownIt('commonmark', {'html': False, 'highlight': colored}).enable('table')

    def render(text):
        tokens = md.parse(text)
        for token in tokens:
            for child in token.children or []:
                if child.type != 'link_open':
                    continue
                url = child.attrGet('href')
                if url.startswith('https://'):
                    continue
                if url.startswith('#'):
                    key = url[1:].partition('-')[0].upper()
                    require(key in ids, f'Missing finding {key}')
                    child.attrSet('href', '#'+key)
                else:
                    path = ROOT / url.partition('#')[0]
                    require(path.is_file() and path.resolve().is_relative_to(ROOT), f'Bad evidence link {url}')
                    guide = re.fullmatch(r'implementations/([a-z]+)/(?:README|EXAMPLES).md(?:#([a-z0-9-]+))?', url)
                    if guide:
                        anchor = 'guide' + (f'-{guide[2]}' if guide[2] else '')
                        child.attrSet('href', f'implementation-{guide[1]}.html#{anchor}')
                    else:
                        child.attrSet('href', BLOB+'/'+url)
        return md.renderer.render(tokens,md.options,{})

    implementations = ports(json.loads((DOCS/'ports.json').read_text()))
    cards = []
    for e in reversed(entries):
        extra = supplemental_table(e['id'], e['matrix'], implementations, e.get('campaigns')) if 'matrix' in e else ''
        if e['id'] == 'F524':
            extra += '<p><a href="properties.html#float-suffix">See shortened tapes and subset scores</a></p>'
        if e['id'] == 'F523':
            extra += '<p><a href="properties.html#float-nan-tie">See NaN ties and subset scores</a></p>'
        if e['id'] == 'F522':
            extra += '<p><a href="properties.html#float-sign">See sign changes and subset scores</a></p>'
        if e['id'] == 'F521':
            extra += '<p><a href="properties.html#float-infinity">See infinity searches and subset scores</a></p>'
        if e['id'] == 'F520':
            extra += '<p><a href="properties.html#float-zero-search">See signed ceilings and subset scores</a></p>'
        if e['id'] == 'F519':
            extra += '<p><a href="properties.html#float-copy">See the donor law and subset scores</a></p>'
        if e['id'] == 'F518':
            extra += '<p><a href="properties.html#float-thirds">See the cancellation law and subset scores</a></p>'
        if e['id'] in ('F517','F535'):
            extra += '<p><a href="properties.html#float-overflow">See the signed overflow law and subset scores</a></p>'
        if e['id'] in ('F515', 'F516'):
            extra += '<p><a href="properties.html#float-shape">See the shape law and subset scores</a></p>'
        if e['id'] in ('F513', 'F514', 'F533', 'F534'):
            extra += '<p><a href="properties.html#float-product">See the tuple replay law and subset scores</a></p>'
        if e['id'] in ('F511', 'F512'):
            extra += '<p><a href="properties.html#float-verdict">See the replay law and subset scores</a></p>'
        if e['id'] in ('F509', 'F510'):
            extra += '<p><a href="properties.html#float-midpoint">See the shrink law and subset scores</a></p>'
        if e['id'] in ('F507', 'F508', 'F537', 'F538'):
            extra += '<p><a href="properties.html#float-shrink">See the shrink law and subset scores</a></p>'
        if e['id'] in ('F505', 'F506', 'F536'):
            extra += '<p><a href="properties.html#float-stream">See the stream law and subset scores</a></p>'
        if e['id'] in ('F503', 'F504'):
            extra += '<p><a href="properties.html#float-slots">See the slot law and subset scores</a></p>'
        if e['id'] in ('F501', 'F502'):
            extra += '<p><a href="properties.html#float-plateau">See the rounding law and subset scores</a></p>'
        if e['id'] in ('F499', 'F500'):
            extra += '<p><a href="properties.html#zero-projection">See the signed-zero law and subset scores</a></p>'
        if e['id'] in ('F488', 'F489', 'F490'):
            extra += '<p><a href="properties.html#float-collision">See the float collision law and subset scores</a></p>'
        if e['id'] in ('F485', 'F486', 'F487'):
            extra += '<p><a href="properties.html#float-transfer">See the float replay law and subset scores</a></p>'
        for name,keys in PUBLIC_FINDINGS.items():
            if e['id'] in keys:
                extra += f'<p><a href="properties.html#public-{name}">See the executable law and subset scores</a></p>'
        if 'followup' in e:
            followup = e['followup']
            extra += '<h4>Follow-up comparison</h4>' + supplemental_table(
                e['id'] + '-followup', followup['matrix'], implementations, followup['campaigns'])
        if e.get('original_booleans'):
            extra += original_booleans(implementations)
        if e.get('strict_replay'):
            extra = strict_replay_summary(ROOT / 'properties/reports', e['matrix'], e['strict_replay'],
                                          e.get('replay_family')) + extra
        if e.get('expanded_float_replay'):
            extra = expanded_float_summary(ROOT / 'properties/reports', e['matrix']) + extra
        if e.get('scalar_tapes'):
            extra += scalar_tape_table(ROOT / 'properties/reports', implementations)
        if e.get('address_replay'):
            extra += address_replay_table(ROOT / 'properties/reports', implementations)
        if e.get('float_replay'):
            extra += replay_table(ROOT / 'properties/reports', implementations, 'float', ('rust-floats.json',))
        if e.get('sized_replay'):
            extra += replay_table(ROOT / 'properties/reports', implementations, 'sized', ('clojure-sized.json',))
        if e.get('tree_replay'):
            extra = tree_marker_table(ROOT / 'properties/reports') + extra
        if e.get('signed_tree_replay'):
            extra = signed_tree_table(ROOT / 'properties/reports') + extra
        if e.get('list_replay'):
            extra += list_replay_table(ROOT / 'properties/reports')
        key = e['id']
        require(all(e[k].strip() for k in ['category','title','case','body']), f'Incomplete {key}')
        cards.append(f'''<details id="{key}" data-group="{esc(e['category'])}">
        <summary><span class="topic">{key} · {esc(e['category'])}</span>
        <strong>{esc(e['title'])}</strong><span class="desc">{esc(e['case'])}</span></summary>
        <div class="excerpt prose"><a class="perma" href="#{key}">Link to {key} #</a>
        {render(e['body'])}</div>{extra}</details>''')
    page('findings.html','Findings',f'''<section class="sub"><div class="kicker">04 / Case studies</div>
    <h1>Findings<span>.</span></h1>
    <p class="intro">The same seed can lead to different choices. Explore {len(entries)} cases, from
    <a href="#F01">one lost integer</a> to <a href="#F126">two encodings of the same failure</a>.</p>
    <details class="methods"><summary>How to read the evidence</summary>
    <div class="prose">{render(data['introduction'])}</div></details>
    {toolbar('findings',sorted({e['category'] for e in entries}),len(entries))}
    <div class="cards findings">{''.join(cards)}</div></section>''')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--review', nargs='+', default=[], metavar='ID')
    args = parser.parse_args()
    path = DOCS/'properties.json'
    items = json.loads(path.read_text())
    source = SOURCE.read_text()
    branches = catalog(items,source,args.review)
    data = ports(json.loads((DOCS/'ports.json').read_text()))
    if args.review:
        path.write_text(json.dumps(items,indent=2,ensure_ascii=False)+'\n')
    SITE.mkdir(exist_ok=True)
    shutil.copytree(DOCS/"fonts", SITE/"fonts", dirs_exist_ok=True)
    for asset in ('site.js','style.css','favicon.svg'):
        shutil.copyfile(DOCS/asset, SITE/asset)
    counts = guide(items,branches,source,data)
    home(data,items,counts)
    baselines(data)
    findings()
    print(f"Published locally to {SITE}: {len(data)} APIs, {len(items)} matrix families, {dict(counts)} guide sections, {sum('report' in p for p in data)} baselines")


if __name__ == '__main__':
    main()
