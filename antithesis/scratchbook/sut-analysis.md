# Wide list replay at 7bf04c28

The JSON-lines client sends one request at a time to each persistent native
worker. A list program selects bounds, size, divisibility and an inclusive
failure window. Each recording is immutable. Fixed sizes consume integer
choices. Variable lengths also consume continuation flags and can synthesize
a forced stop. The worker must return the consumed recording with its final
event. Rejecting a filter can hide assertion errors. See properties/list_total.py,
variable_markers.py, affine_history.py and baselines/python_replay.py.

Scope is local serialized replay, including the next request on the same
process. No concurrency, distributed coordination, authentication, durable
storage or mixed-version negotiation is involved. The Python reference
is pinned to hegeltest 0.6.1 and libhegel 0.53.8 for oracle production.

## Fixed-list generation at 6f639236

F351 isolates four generation refusals. Scope this pass to Pascal's
JSON-lines worker. Signed lists share a case stream. After ten valid cases
the pinned runner may propose a span copy. Check valid budgets, cumulative
rejections and subsequent random choices even if proposals repeat old tapes.

## Rejected copies at 20a85a84

Study generation in a single request after a fresh tenth valid list.
The pinned runner tries up to five copies and charges only accepted
callbacks toward the budget. The Fortran worker currently refuses list
generation. Check an invalid copy followed by another edit of the donor.

## Discovery queue at 20a85a84

Before any more port work, examine the pinned Python original and core
for uncovered interactions across settings, database reuse, failure
origins, observation and search. Focus on deterministic local experiments
with a separate score for each supported capability. No port edits.

## Public streams at 38177546

The original Python API exposes callbacks, observation phases, ordered
exceptions and reproducer blobs. Probe integer histories across adjacent
signed domains and reuse keys. Next inspect stateful generation, target
search and observation reach with time-dependent metrics excluded.

## Further generator boundaries at 31a1b3b9

Look beyond integers and list schedules at numeric distributions, Unicode
and recursive draws. Study replay or rejection interactions involving
multiple settings. Compare pinned API tests with the open matrix, avoiding
time-dependent outcomes and duplicate claims. No implementation edits.

## Interaction review at 32125f28

Search for missed combinations of previously independent public laws.
Use pinned local histories. Prioritize a distinct observable rather than
another seed or size in an existing class. Check for competing explanations
using paired controls. Keep any port repairs out of the discovery phase.

## Public control flow at c0b96e64

The pinned Python TestCase.repeat (test_case.py 409–460) treats rejected
steps, failed steps, nested control flow and explicit cases differently.
Look for observable histories that distinguish counters, callback state,
and block boundaries. Check health limits and event accounting across
rejection, replay and suppression. Omit nondeterministic timing.

## Collection projection at d347243f

Python collections.py 173–213 commits each unique projection only after
all keys pass. Lines 397–427 draw a value only after accepting its key.
Lines 357–378 promise a one-shot iterator with preserved presentation.
Probe interrupted draws, edited recordings and consumer state, including
a suffix draw. Keep pairing deterministic and check actual paths.

## Missing bounds and numeric conversion at 1613ebcd

Python numeric.py 38–93 computes a finite range when an endpoint is
missing. The negative side includes -2**127 even when the upper bound
is zero. Look at omitted versus explicit limits, converted endpoints,
nested/dependent calls and interactions with shrinking and replay.
Distinguish public errors from core range behavior and independent models.

## Failure identity at 5ba713ce

Pinned Python runner.py 173–193 traverses cause, context and nested
exception groups for origin identity. Lines 257–295 handle groups of
control signals. Probe replay, shrinking and confirmation with changed
failure identity. Focus on single-process deterministic callback schedules.
Exclude timing, thread interleavings and platform-dependent traceback text.

## Exact graph addressing at 8df6cf15

Pinned native/graph.rs lines 1–26 and 89–167 describe edge addresses,
sibling ordinals and recombination. Native/test_runner.rs 277–313
walks a graph on exact replay. Produce a real graph by switching
exception class after callback one under quiet confirmation. Compare
with ordinary hints and use edited predicates to expose interrupted
versus passing callbacks. No port repairs in this pass.

## Sequential rule selection at e644ab78

Python stateful.py 295–455 declares rules and invariants then checks
initial, intermediate and final state. Assumption failure in a rule
notifies the underlying machine before retry. Seek exact deterministic
paths through relative weights, rejection limits, repeated checks and
changed-predicate replay. Separate scheduler behavior from elapsed time.

### Observer registration lifetimes
Pinned hegeltest 0.6.1 observability.py:124–196 wraps native listeners with local or all-thread scope. Probe duplicate registrations, removal priority, exceptional context exit, same-thread and joined producer delivery without comparing thread IDs. Focus on integrity, concurrency, recovery, protocol, lifecycle and replay. No distributed or security claims.

The same thread can reenter runner.py:572–667 during observability.py:134–139.
Observe exception ownership when that callback generates and replays its own
failure before returning to the suspended runner.

### Competing target labels
Python test_case.py:354–383 accepts multiple distinct labels. Screen label
identity, order, ties, independent best examples, work sharing, rejected
probes and replay after changing scores. Single-thread generation only.

The same targeting scheduler switches at 1000 valid cases. Probe
the halfway pass, interleaving, strict record interrupts and quarter
allocation with a wide integer whose optimum remains distant.

### Byte target arithmetic
Pinned targeting.rs:480–497 increments big-endian byte strings, retaining
the current width. Check overflow, padding and zero representation under
exact length edits. Keep input bytes separate from reported bytes.

### Changing target shape
Pinned targeting.rs:252–266, 317–429 extends trial prefixes and decides
ties by realized length. Focus on growth, loss of suffixes, kind changes,
rejected candidates, equal scores and subsequent replay. Exclude races.

### Shrinking competing paths
Pinned graph_shrink.rs:1–37 reduces values through repeated graph
judgments. Contrast a shared integer draw with distinct local draws in
two alternating paths that need different minima. Control flat replay
and compare callback phases, graph identity and per-path repairs.

### Recursive shrink and continuation
Pinned Python generators/recursive.py:41–126 constructs trees and retries
over-budget branches. Check matching visible minima with different raw
choices, dropped attempts, leaf budget changes and continuation replay.

### Grammar, explicit terminals and continuations
Pinned Python generators/grammar.py:67–118,130–184 delegates grammar
generation to the engine, calling back into generators for explicit
terminal text. Probe changes to grammar, Unicode size, terminal mapping
and subsequent draws. Focus on data integrity, retry, protocol, lifecycle
and replay. No parallel callers or filesystem imports.

### Temporal replay
Pinned Python temporal.py:1151–1176,1274–1318,1408–1508 distinguishes
wall times from moments. Probe fold, gap, precision and an adjacent choice
under deterministic zone rules. Exclude host database drift and timing.

### Registered types and deferred replay

Pinned Python generators/from_type.py:57–84,252–304,436–443 and
composite.py:177–184 resolve registrations and inferred arguments.
recursive.py:148–213 can force the generator on label access, follow
a deferred chain and retry failed resolution. Examine registration order,
aliasing, invalid definitions, callback counts and recording ownership.
Scope one process, fresh local classes per step, no shared threads,
external services, security boundary or version variation.

### Selection aliases and continuations

Python 0.6.1 generators/collections.py:624–687 samples remaining positions.
A permutation returns draw order, a subsequence restores source order.
Probe equal but distinct objects, shallow snapshots, changed population
length or bounds, and continuation consumption on replay. Focus on
integrity, lifecycle, protocol, finite resource boundaries and recovery.
Single process with local lists. No version changes or parallel clients.

### Optional fields and observation keys

Pinned Python generators/collections.py:477–547 walks required fields,
then optional presence bits and selected values in insertion order.
Cross optional values and optional keys. Test typed keys that print
alike in observations. Focus on data integrity, failure recovery,
observation protocol, lifecycle and replay. Bound nesting and exclude
parallel clients, host version changes and external state.

### Set representatives and finite populations

Python 0.6.1 generators/collections.py:72–166,282–316 tests capacity
before sampling and tracks positions across map and filter layers.
Check representatives equal under Python equality but distinguishable
by type, and exhaustion after projected collisions. Focus on integrity,
protocol, lifecycle, finite resources and replay. Exclude hash-dependent
display order, parallel mutation, external services and version changes.

### Decorated call sites and replay precedence

Pinned Python runner.py:640–676,767–839,1038–1084 copies decorator
lists onto the wrapper and supplies test case arguments for free
functions and methods. Test siblings built from one function under
different phases, explicit cases on either side and stacked recordings.
Focus lifecycle, integrity, failure recovery, protocol and replay.
Single process and synchronous callbacks. No external database,
concurrency, security boundary or version changes.

### Decorated machine dispatch

Pinned Python stateful.py:792–914 gathers decorated methods in reverse
MRO, binds by attribute, constructs with an optional test case, applies
overrides, then starts a Machine. Check whether shadowing methods changes
the slots replayed, whether a method can occupy two roles, and how
constructor errors and settings affect execution. Sequential only.
Focus integrity, dispatch protocol, failure recovery, lifecycle, replay
and finite step limits. No shared services, threads or version changes.

### Character, text and pattern replay

Python generators/strings.py:335–347,408–492 treats a character as a
one-scalar string. Regex uses a pattern engine and bytes patterns pass
through Latin-1. Check actual representation, template boundaries and
changed acceptance for identical or distinct outputs. Focus on integrity,
recovery, protocol, replay and input size. Fixed Unicode scalars only,
no host database comparisons, concurrency or unbounded inputs.

### Signed temporal grids

Python generators/temporal.py:231–263,1551–1758 converts time,
instant, duration and offset bounds across precision grids. Check
the meaning of recorded integers on either side of zero and when
precision changes. Focus integrity, protocol, recovery and resource
boundaries on replay. No system clock, tz database, parallel clients
or version changes.

### Calendar adjustment and silent zones

Python generators/temporal.py:149–311 delegates date adjustment to
the engine and draws time zones silently after local time. Test
weekdays across month boundaries and local time with removable
zone draws. Focus integrity, lifecycle, replay, resource limits and
validation before generation. Fixed dates and offsets, no host zone
database or concurrency.

### Generator printing and replay

Python generators/base.py:90–115,223–297 and composite.py:27–48
route draws through silent and reporting paths. Compare method
dispatch, values, choices, observation text and failure reports
when wrappers or predicates change. Focus lifecycle, integrity,
protocol, recovery and replay. Bound nesting and width. No concurrency
or host rendering dependencies.

### Branch normalization and rejection

Pinned Python generators/combinators.py:78–94,233–261,303–337
constructs and consumes alternative branches. Focus on integrity,
recovery, validation and replay across nested unions, wrappers and
empty inputs. Check branch entry, rejection and suffix choices using
small digit recordings. No concurrency or durable database state.

### Public IP and UUID replay

Pinned Python generators/strings.py:564–576,613–682 chooses between
unrestricted IP generation, integer network bounds and UUID generation.
Study typed values, representation and failure recordings across versions,
prefixes, masks and changed predicates. Focus integrity, boundaries,
recovery and replay. No external network, timing or durable state.

### Domain length, email and URL replay

Pinned generators/strings.py:521–560 delegates to internet.rs:135–169,
239–301. Examine label omission when length is tight, TLD selection,
local parts and optional URL components. Focus on integrity, replay,
failure recovery and boundary conditions. Generate strings only,
with no external traffic or host-specific resolution.

### Calendar spans and zone selection

Pinned Python generators/temporal.py:930–947,1020–1110,1837–1902.
Vary sign policy, unit order, bounds and zone selection across replay.
Focus integrity, recovery, lifecycle, replay, resource boundaries and
protocol. Use bundled or fixed names rather than host-specific zone data.

### Zone source snapshots and zoned replay

Audit temporal.py:692–815,923–947,1509–1549 for setup, source identity,
version, explicit overrides, failure recovery and lifetime of existing
generators. Vary when a default changes and which zone keys are present.
Keep mutations inside the isolated worker and restore process defaults.

### Pool access and worker attribution

Pinned stateful.py:976–1125 and test_case.py:505–526. Exercise
deterministic schedules using clones with explicit worker indices.
Check pool conservation, reuse before consumption, validation, ordering
and output attribution on replay. Separate elapsed time from stable
worker identity. No claims about racing threads.

### Command-line settings, failure replay and rendered calls

Pinned runner.py:856–1004, generators/base.py:189–204, pretty.py:314–317
and __init__.py:142–144. Study CLI options over decorator settings,
engine version, replay precedence, command errors and custom printer
dispatch. Exercise only in-process argument lists with fixed program
names, isolated database and synthetic local data.

### Document lifetime and speculative output

Pinned pretty.py:45–301 exposes layout, speculation, deferred output
and resolution. Expand the function inventory to public class methods,
static methods and property accessors. Check nested rollback, output
width, replay and stale writes with no wall-clock assertions.

### Profile resolution across replay

Settings.from_profile, register_profile and set_default_profile are absent
from the primary entry sets through layout. Check process defaults, derived
settings, replacement by name, explicit snapshots and exceptions across
generation and replay. Isolate changes from unrelated histories.

### Observation metadata on the wire

ObservationMetadata.to_json still has no primary entry after profiles.
Pinned observability.py lines 38–65 rename process fields, convert
predicate counters, omit absent shrink records and keep nullable choices.
Explore callback and file equivalence through rejection, shrink and replay.

### Splitting failures returned by replay

MultipleFailures.derive remains outside primary histories through wire.
The Python replay loop collects each reproduced error. Inspect partition
order, note retention, nested failures and catchability as Exception
after changing which saved failures reproduce.

### Yearly rules across a leap boundary

All three RuleDate constructors, ZoneSource.resolve and offset_at
remain unentered in the primary Python histories through partitions.
Probe Julian versus zero-based leap counting, last weekday, signed
transition clocks and which offset reads a skipped or repeated time.

### Lazy zone lookup and recovery

ZoneSource.declare and set_loader have no primary entries through annual.
Separate positive and negative caching, alias traversal, loader replacement,
retry after a raised error and direct installation. Check the same names
and instants across equivalent zone data representations.

### Conditional sequence output

Five unentered PrettyPrinter bodies through loading concern sequences,
comments, break-only text, indentation changes and noop. Check which
groups break, callback traversal and choice consumption after changing
the sink or retracting a comment inside a group.

### Phase and health complements

HealthCheck.all and Phase.all are the two remaining original API bodies
outside primary Python histories through sequences. Check removing a
single phase or suppression around explicit inputs, rejected generation,
recording replay and a subsequent call on the same wrapper.

### Replay across float widths and payload classes

Pinned libhegel native/draws.rs:156–193 narrows finite width-32
values only. V1 records carry raw binary64 bits, including NaN
payloads. Probe when changing the callback width preserves the tape
but changes a public value or the permissibility of the same choice.
Keep a boolean suffix and a bounded sibling to detect misalignment.

### Finite overflow and cancellation

Pinned state.rs:1326–1338 uses magnitude mantissa over 2^52−1,
adds the clipped minimum after multiplication, then clamps. Check sign
and exponent erasure in callbacks against raw node and packet retention.

### Exclusive ceilings and public replay

Pinned draws.rs:112–176 adjusts exclusive bounds before narrowing.
Compare a closed ceiling to its open successor at subnormal and
normal transitions after cancellation in state.rs:1326–1338.

### Lower bounds and infinity policy

draws.rs:124–150 clips width-32 domains only when infinities are
disabled. Check raw finite overflow, actual infinity, subnormal
rerouting and the lower bound after exclusion on the same generator.

### Clipping with NaNs admitted

Pinned draws.rs:138–148 clips binary32 inputs when infinity is
forbidden. Compare with unbounded Python under both NaN policies
and width 64. Verify signed zero when remapping lands on an endpoint.

### Signed-zero projections on both sides

Pinned state.rs:1326–1338 clamps after remapping. Reuse the same
binary64 choice with opposite zero endpoints on either side, then
replay the projection directly. Check sign-aware raw admissibility.

### ULP boundaries after cancellation

Pinned state.rs:1326–1338 rounds the product before addition, then
clamps. Move a negative ceiling through half an ulp of f32::MAX in
binary64 and verify the first nonzero result, plateau and next step.

F503–504 examine float and integer replay positions under a width change
and forced replacement. The Lua decoder skipped tag 2 and its JSON
writer preserved extra precision only for probabilities. Binary64 values
one step apart can print identically with default dkjson.

F505–506 inspect per-case weights and category fallback. A float consumes
stream words even at equal bounds. Lua currently samples and discards the
Dirichlet weights, then refuses generation at the public float draw.

F507–508 inspect the single-float shrink lifecycle. Raw indices are
ordered separately from callback values. The final candidate probes
can fail without improving. Lua currently refuses this shape.

F509–510 follow the raw winning tape across a precision change.
Both Python workers force failure for scalar float replay, even when
the widened callback is outside the original failure window.

F511–512 follow the direct scalar float projection through a predicate
change. After a0bd4734 five other workers still force failure even when
a callback returned normally. Seven paths reject every replay here.

F513–514 trace projected tuple leaves into a lexicographic window.
The worker must distinguish wire pairs from nested products. Java
initially accepted any failure after recording a completed draw.

F515–516 isolate the scalar and tuple predicate paths. The standalone
C++ worker accepts a bare float and a bounded tuple but validates the
entire scalar predicate as if it were part of the generator.

F517 follows finite overflow through draws.rs 169–193 and state.rs
1326–1338. The absolute fraction determines the remapped endpoint.
The replay blob retains the signed input even when both callbacks agree.

F518 follows overflow into an asymmetric finite interval. At one third
and two thirds the rounded product cancels the floor. Rounding happens
before addition, so reflecting the domain need not reflect the residual.

F519 follows repeated float spans at the tenth valid callback. The cache
uses serialized choices. Equal projected tuples can consume separate slots.

F520 follows the simplest and nonzero passes into rank bisection.
A positive zero ceiling allows both signed zeros. Starting with a
negative zero ceiling removes the later negative zero probe from the cache.

Infinity entry follows the special ±MAX probes before the large finite
pass in floats.rs. A predicate on the projected value may see a different
endpoint from the raw candidate.

Negative infinity can first improve to positive infinity. The pinned
shrinker rereads the current sign before proposing binary64 maximum.

NaN payloads tie in float sort order. Pinned floats.rs 122–159 can
replace a failing NaN with a canonical NaN without an improvement.

A NaN replacement can change the remaining draw schedule. Pinned
floats.rs 134–154 compares actual consumed nodes, including the suffix.

Target scores cross Python type validation (test_case.py 354–377)
and per-family finite and duplicate checks (native/data_source.rs
557–578). Scope this pass to callbacks on actual replay tapes.

F526 scope is generation-time observation of labels across clones.
Pinned data_source.rs 557–590 stores targets and events by family.
test_runner.rs 3155–3157 limits learning to valid or interesting cases,
while 3284–3314 passes recorded targets to observation independently.

F527 scope is restoring borrowed pool entries after a failed filter.
Python stateful.py 1030–1081 delegates selection and restoration to
the handle. Pinned native/data_source.rs 510–554 selects active IDs.

F528 discovery scope. A strict confirmation can change on its last callback. Trace the publication boundary between failure evaluation and final listener delivery across changed predicates and observation masks. See pinned test_runner.rs and Python runner.py.

F529 scope. At d5c3c738 observability.py 124–196 an observer has local or all-thread registration. Distinguish capture at callback entry, delivery after the body, and the terminal summary listener set.

F530 scope. Observe file output in one directory across generation, confirmation and blob repair. Audit when data becomes visible and whether listener and storage destinations are independent. Source d5c3c738 observability.rs and settings.py 264–274.

F531 scope. Follow a single bounded integer through shrink observation, candidate cache gaps and changed-predicate replay. See d5c3c738 shrinking.rs 65–122 and scheduling.rs 150–201.

F532 scope. Extend F531 to observed signed scalar search and predicate reversal on actual winner and tied probe blobs. See d5c3c738 shrinking.rs 4–122.

F533 scope. Cross mixed numeric tuple replay with wide integral fields, midpoint projection, nested NaN, and changed predicates. Pinned database.rs 327–374, F513–514.

F534 scope. C and peers replay a typed integer/float product through proper prefixes and unordered suffixes. Rebind to a different width and vary the position of a tied signed zero.

After F534 C accepts typed tuple floats but rejects any finite raw
magnitude above FLT_MAX at width 32. Audit the transition from IEEE
rounding to finite overflow remapping with edited bounds and suffixes.

C after F535 consumes the float sampler parameters but discards them.
Audit how raw generation, projection and downstream draws interact at
width changes, including changed-predicate replay from public callbacks.

After F536 C saves raw scalar float failures but has no shrink path.
Check raw candidate order at subnormal boundaries and winner replay
with a changed width or predicate. Scope serial single-choice runs.
