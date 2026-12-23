# Binding manual template

Edition 2

This file is the contract for every public API in [the catalog](../docs/ports.json).
Its level-two headings are the required README sections, in order. The line
after each heading declares the ordered code blocks. The site reads these
rules directly. A second independent list of headings would drift.

Write for a programmer who knows this language and is deciding whether a
property is strong enough to trust. Start with a level-one title naming the
language and, where needed, the API variant. Follow it with a concrete
question about a program. Show the cost of getting it wrong. Keep the
examples small enough to type. Use one idea per paragraph, meaningful names,
the language's formatting conventions and exact outputs. Avoid a tour of
the repository.

Use the public interface a programmer would use in a project. For a logic
language that can mean a predicate. For a procedural language it might mean
a subroutine with an output parameter. Each example must run using its own
language's tools. A test driver that understands only the conformance
protocol cannot stand in for a property API.

Every native code block needs a comment at the API decision that matters.
Explain why a bound depends on an earlier draw, which values are rejected,
who owns the case, or what gets replayed when a predicate changes. Use
ordinary comments in that language. A line such as “draw an integer” adds
nothing to an integer draw. Keep the comments in the runnable file too.

## Set up

Blocks: sh

Name the compiler or runtime, minimum known version if relevant, extra
libraries, platform restrictions and package installation steps. Begin at
the checkout root. Make the first command change into this API's directory.
Keep subsequent commands in that shell. Explain file placement when package
resolution depends on it. Protect existing source files before editing.

## Write a property

Blocks: native

Tell readers which file to open or create. Show a complete test, including
imports, entry point, data generation, assertion or verdict, and invocation.
If the language discovers tests, use its normal test form. Include the
surrounding definitions or identify the exact insertion point in an existing
file. Explain how the generated domain relates to the claim. Explain any
rejection and whether rejected inputs consume the case budget. A useful
first example might draw a length, then draw an index within that length.

## Run it

Blocks: sh

Compile and invoke the example. Include flags, paths and a test selector
when needed. Describe the observable success signal, even when success is a
quiet exit. Distinguish a passing test from a test that found no valid cases.

## See it fail

Blocks: none

Give a one-line mutation, the command to repeat or a reference to the command
above, a specific witness and an explanation of the failure. Separate an
illustrative witness from the input the runner actually prints. Say how to
undo the mutation. Distinguish a failing predicate from an assertion that
terminates the process.

## Try it yourself

Blocks: none

Vary one assumption. Ask the reader to predict what changes before rerunning.
Prefer a boundary, a dependent draw or a changed input distribution to an
arbitrary increase in the number of trials.

## Test a function

Blocks: native sh

Test a named operation a reader could replace with production code. Include
a complete second program and command. Explain the law independently of the
algorithm. For example, a packing function must provide enough capacity and
one fewer box must be insufficient. Recomputing the same ceiling division
in the assertion would duplicate the bug. Include a plausible defect and
a concrete input that distinguishes it. Tell the reader what output to expect.

## What could still pass?

Blocks: none

Challenge the second property. Identify a plausible wrong implementation,
input outside the domain, or missing interaction. Give an additional
assertion, constructed input, model or sequence of operations that would
expose it. If the law fully characterizes the result on its domain, explain
why and test a boundary outside the assumptions. Separate finite sampling
from proof.

## Repeat a failure

Blocks: none

Describe what to save and how to run again. Include the relevant seed,
trial count and draw order, or a specific replay call and its input. Explain
whether the API stops at first failure, shrinks, or can replay an individual
case. Describe any settings or stored examples that affect reproducibility.
End with the repair or a durable regression test. A deterministic rerun can
exercise many examples. Replaying recorded choices exercises one particular
path. A permanent test can name the actual failing input.

---

### Maintaining this contract

Use `README.md` in each API directory. Ruby and Swift also have a short
directory index to help readers choose an API. Put optional worked examples
in `examples/README.md`. Keep source ancestry, licenses and revision history in
`NATIVE.md`, and internal commands, test reports and investigation notes in
`MAINTENANCE.md`. Keep the reader's path free of commit hashes, scores,
fixture commands, worker protocols and links to verification logs.

The first line after the title in each manual is a hidden edition marker
such as `<!-- manual:2 -->`. When changing this contract, increment the
edition, run `python docs/manuals.py` from the repository root with the
docs requirements installed, and work through every reported API. Each
edition is a review of the examples and behavior. Updating a marker alone
is insufficient. Use `python docs/manuals.py --json` for a machine-readable
work list. A structural failure blocks publication.

When an example reveals a missing interface, implement it and test the
public call. If that requires further work, describe the limitation in
the affected section and add a line starting with `**API gap**` followed
by the missing behavior. Give a working alternative where one exists.
The alignment report lists these separately from structural errors.
Never label a private driver as a supported user API. Register each missing capability with
`"open": true` in [manual-tasks.json](manual-tasks.json). Each open task
needs its own gap paragraph. Keep the task when it is resolved. Replace
the open flag with `example` (the public call shown in the manual), `test`
(a regression file relative to the API directory) and `assertion` (a
distinctive fragment exercised there). Use a new task for a narrower
remaining gap. The build checks that both the public example and the
regression still exist. A task is complete only after running both.
A matching witness alone says nothing about the shrink schedule.

Run both examples, introduce the described defect and confirm that the
failure is informative. Restore the passing example. Keep checked-in
examples synchronized with their snippets. Record commands and any
unavailable toolchain in maintenance notes. Run the Pages checks before
publishing. Structural validation cannot establish that an example runs.

### Editorial sources

- David MacIver's [Hypothesis, Antithesis, synthesis](https://antithesis.com/blog/2026/hegel/)
  pairs a composite decimal generator with a serialization round trip. Use
  the same separation of input design from the claim about behavior.
- [How Hegel works](https://hegel.dev/explanation/how-hegel-works) distinguishes
  completion, rejection, failure and running out of input. Readers need to
  know which of these outcomes a command reports.
- [Why Hegel?](https://hegel.dev/explanation/why-hegel) motivates shrinking.
  Explain the actual reduction available through the public API.
- The Python tutorials on [composite generators](https://hegel.readthedocs.io/en/latest/tutorial/custom-generators.html)
  and [stateful testing](https://hegel.readthedocs.io/en/latest/tutorial/stateful.html)
  show how dependent inputs and histories reach cases independent draws miss.
- [Understanding failures](https://hegel.readthedocs.io/en/latest/tutorial/failures.html)
  and [settings](https://hegel.readthedocs.io/en/latest/tutorial/settings.html)
  distinguish saved examples, replay and configuration. Check each local
  implementation before claiming any of these facilities.
