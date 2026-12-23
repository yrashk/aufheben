# More examples

Edition 2

A reader should be able to open any example after completing **Set up**.
Use one level-two question per example. Put a stable topic ID and the
edition immediately below it, for example `<!-- example:dependent-index:2 -->`.
Reuse the ID across languages when they teach the same lesson. The seven
level-three headings below and their ordered fences are the contract.
Write in the language's own idiom. A logic query, a test method and a
callback can express the same law.

Every native code block needs a comment at the API decision that matters.
Explain why a bound depends on an earlier draw, which values are rejected,
who owns the case, or what gets replayed when a predicate changes. Use
ordinary comments in that language. A line such as “draw an integer” adds
nothing to an integer draw. Keep the comments in the runnable file too.

### Motivation

Blocks: none

Describe a real operation and the bug someone might ship. Choose one
technical difficulty that the introductory manual leaves open.

### The property

Blocks: none

State the quantified claim, its domain and any preconditions. Explain how
one draw constrains another. Identify an independent way to tell whether
the result is correct. Label intentionally false conjectures.

### Implementation

Blocks: native

Name the file. Give one complete runnable example with imports, entry point
and public property invocation. Use the checked-in file verbatim, including comments.
If setup differs from the manual, say exactly how.

### Run it

Blocks: sh

Include the exact commands from the directory reached in setup. Give the
observable outcome and explain a quiet exit. Fix the seed for any quoted
counterexample. Distinguish the first input from the final witness.

### Break it

Blocks: none

Specify one precise edit and predict its effect. Tell the reader to rerun
the command. If the property already fails, change the generator or the
claim to make the failure disappear. Restore the original after the experiment.

### Understand the result

Blocks: none

Work through one concrete case. Explain which choices matter and why the
observed verdict changes. Describe limits on shrinking or replay if relevant.
Avoid universal claims of minimality from a particular search.

### Explore further

Blocks: none

Offer a second experiment that distinguishes two plausible implementations.
Ask what the first check would miss. Give a hint or an expected observation
that lets the reader check their reasoning.

---

Keep transcripts of internal comparisons, revisions, test commands and known
implementation gaps in MAINTENANCE.md. Register the ID in example-topics.json
with its learning objective. Map each topic to its runnable file under
`files` in the corresponding guide entry. Run `python docs/examples.py --json` to see the
remaining migrations. The legacy list preserves existing headings during
conversion. Remove a heading only when its replacement is registered in
the same API. Never add a new example to that list. When revising this
contract, bump its edition and recheck every registered example. Rerun
both versions of the code before marking a lesson current.
