# Working on Aufheben

Before changing an implementation or a public API, read
[the binding manual contract](implementations/MANUAL.md). Apply its current
edition to each affected API. Run both tasks, demonstrate that the suggested
mistakes fail, and record any limitations in the API's maintenance file.
Keep verification commands, evidence and provenance out of the user manual.
Use the example to drive the public interface when a task cannot be expressed.

When revising the template, increment its edition and realign every API
listed by `python docs/manuals.py --json`. Run the Pages tests and site
build in [.github/workflows/pages.yml](.github/workflows/pages.yml).
