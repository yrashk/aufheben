# Building the Aufheben field guide

[GitHub Actions](../.github/workflows/pages.yml) builds on pull requests and pushes
to master. Only master can deploy. In repository settings select GitHub Actions
as the Pages source. The published artifact contains only local fonts, licenses, generated HTML, CSS
and JavaScript. There is no Jekyll step or custom domain override.

From the repository root with Python 3.12, run

```sh
python -m venv /tmp/aufheben-pages
. /tmp/aufheben-pages/bin/activate
python -m pip install -r docs/requirements.txt
python -m unittest discover -s docs
python docs/build.py
python -m http.server --directory docs/_site
```

## Maintaining the catalogs

* Add an implementation to [ports.json](ports.json) and its local NATIVE.md.
  Keep distinct entries for each upstream project sharing a language.
  The generator checks the directories, source paths, origins, baseline pins
  and project names. Results come from the checked-in baseline reports.
* Each [property record](properties.json) describes a family in
  [the differential generator](../properties/differential.py). Use its
  `--family` string as the stable ID. The top-level `if family == "…"` or
  `if family in (…)` inside `program` is its source reference. Multiple
  IDs can share a block. The builder resolves exact line ranges from the
  Python syntax tree and follows calls to local generator helpers.
* Write or revise the explanation when changing a family. After reading the
  affected code and description, run `python docs/build.py --review ID`
  with all affected IDs separated by spaces. Commit the updated JSON.
  Each reviewed digest covers the generator branch and its local helpers.
  Moving code without changing its syntax preserves the digest. Changes to
  the shared comparator, oracle or native implementations require separate
  review. The checks cannot prove a prose description is correct.

A direct link such as [counted-seven](https://yrashk.com/aufheben/properties.html#counted-seven)
opens the named source excerpt. This catalog covers registered differential
families. Standalone port tests and historical witnesses are tracked separately.

## Typography

The site serves Latin WOFF2 files locally from Fontsource. Newsreader
5.3.1 is the display serif, Source Sans 3 5.3.2 is the text face and IBM
Plex Mono 5.3.2 is the code face. Each [font](fonts/) ships with its license.

## Findings

[findings.json](findings.json) is the source for the searchable case studies.
Append a unique sequential ID, a title, a topic in `category`, a plain-language
`case` and a Markdown `body` with inputs, observed outcomes, comparison,
evidence and analysis. Use repository-relative paths from the project root.
Use `#F01` for a cross-reference. Raw HTML is disabled. The publisher checks
IDs and local evidence links. The baseline witness test checks the reports.

### Property results

The property guide builds both views from `properties/reports/matrix.json`.
Use `properties.html#results` for totals across the full sample. A nonzero
property count lists links to individual rows. For example,
`properties.html#result-rust--counted-filter` opens the Rust row and its
first available witness. Counts stay fixed when the property search changes.

Each worker and property contributes once. A trace difference takes
priority over an unsupported input or error. Otherwise all inputs must
match for a property to count as matched. A missing row is untested.
The exact-input fraction uses only recorded runs, including partial matches.

### Implementation pages

Each row of `ports.json` generates `implementation-LANGUAGE[-PROJECT].html`.
Follow the [binding manual template](../implementations/MANUAL.md).
Run `python docs/manuals.py` to check every API, including the variants
with separate subdirectories. The first part of each page is the
corresponding README. The optional examples and technical results open
separately. Keep provenance in NATIVE.md, with a level-two heading for
each variant, and agent instructions in MAINTENANCE.md.

When a runnable example also lives in the tree, add its path to
`test_guide_lexers.py` to prevent drift between source and prose.

Write headings around a question the reader can answer by running the
example. Mention the public function in the text or code. The guide
searches both and shows the matching phrase beside the heading. For
example, enter `checkReadingCount` in the [Dart guide](https://yrashk.com/aufheben/implementation-dart.html)
to find examples of empty samples and repeated readings. Press Enter to
open the first match. Clear the search to restore the chapter list.

Property totals and links come from the same worker report as the property
guide. Both Python workers link to a single API page. The shared Ruby
worker links to both Ruby API pages. Original binding results use the
separately pinned baseline reports. The site tests check local links and
fragments across the generated pages.

### Upstream samples

Only original bindings have an `upstream_bridge`. An adapted sibling
links to the same upstream comparison. An optional `sample` in ports.json
names a report in `baselines/samples/`. Regenerate it with the
[upstream comparator](../baselines/README.md#generated-property-sample)
after changing matrix inputs. The site checks the input digest, versions,
family counts and evidence indices. Upstream callback metrics stay separate
from native exact-trace totals.

The overview derives **Adapted from** or **API inspired by** from frontend
origin and the pinned GitHub source in the corresponding NATIVE.md section.
A port with no upstream target shows **New API**. For languages with
multiple public APIs, `api_example` identifies an example call. The build
checks that the named symbol occurs in the entry file.

### More examples

Use [the lesson template](../implementations/EXAMPLE-TEMPLATE.md) for
one question at a time. Register each question in the
[topic catalog](../implementations/example-topics.json). The same ID can
describe zero-based C positions and one-based Lua positions. The site
lists each question once in its chapter menu. Run
`python docs/examples.py --json` to see current topics and the unconverted
sections in each guide. Only the registered examples satisfy the new
structural check. A passing check does not establish runtime behavior.

### Guide entries and ranking

The home page and search counter use the same index. Each matrix family,
top-level law section and follow-up appears once. Nested evidence, repeated
seeds, controls and individual subsets add no entries. Section IDs and
table headings are searchable. The worker breakdown uses matrix families
only. A section may test behavior shared by several families. Its own
subset results remain separate from the worker rank.
