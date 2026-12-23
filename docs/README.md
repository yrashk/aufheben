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
The build reads the implementation's README and NATIVE notes directly.
For projects sharing a folder, use a level-two heading with the language
and project name in NATIVE.md. Each page includes that project's notes
and shared sections. A project subdirectory's README, if present, appears
before the shared guide.

Start the first README with the package title, a level-two heading naming
a property and one paragraph explaining the experiment. Include one fenced
example in the language of the implementation. Before the example, link
to a setup or usage heading below the horizontal rule so a new reader
can get the example running. Follow the example with a level-three
heading `What to expect`, the expected result and a horizontal rule (`---`).
Where possible, show a small change that breaks the property. Put setup,
API details, limitations and longer experiments below the rule.

The page renders the example next to its explanation and links directly
to the source lines. Keep the example runnable. When the code is also
checked into a source file, add the path to `test_guide_lexers.py` so
the build will catch changes to either copy.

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
