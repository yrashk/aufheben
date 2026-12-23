# Working on Aufheben

Before changing an implementation or a public API, read
[the binding manual contract](implementations/MANUAL.md). Apply its current
edition to each affected API. Run both tasks, demonstrate that the suggested
mistakes fail, and record any limitations in the API's maintenance file.
Keep verification commands, evidence and provenance out of the user manual.
Use the example to drive the public interface when a task cannot be expressed.
Treat every gap as implementation work. Track it in
[manual-tasks.json](implementations/manual-tasks.json) until the public
call, changed-predicate replay and regression have been demonstrated.
Keep exact trace differences on the conformance work list.

When revising the template, increment its edition and realign every API
listed by `python docs/manuals.py --json`. Run the Pages tests and site
build in [.github/workflows/pages.yml](.github/workflows/pages.yml).

For every new or revised More examples lesson follow
[the advanced example contract](implementations/EXAMPLE-TEMPLATE.md).
Reuse topic IDs across APIs. Run the example and its mutation and check
`python docs/examples.py`. Keep the migration backlog shrinking.

Keep runnable examples in each API's `examples/` directory beside
`examples/README.md`. Use a language-level directory for shared lessons
and the frontend directory for examples specific to an adaptation.
Run commands from the API directory after manual setup. Link source files
relative to the guide. Keep regression suites and workers separate.
