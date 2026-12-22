# Conformance findings

[Read and search the findings](https://yrashk.com/aufheben/findings.html)
or inspect the [JSON source](docs/findings.json).

## Maintaining the register


Append a record with a stable ID, category, short case, title and Markdown body for each new finding. Include a concrete
input, observed values on both paths, engine versions, evidence, analysis
and a next check or verified fix. Link to original reports even after a fix.
Use a same-core peer when available. Label hypotheses and keep reporting
conventions separate from generation errors. The [conformance history](CONFORMANCE.md)
and [campaign log](properties/DIFFERENTIAL.md) retain earlier port regressions.

Run `python -m unittest test_baseline test_battery` from `baselines/`.
Review new witness categories before updating the coverage check.
