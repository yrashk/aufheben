# Assertion scan at 7bf04c28 plus the budget campaign

- properties/list_total.py checks a wide prefix, changed window and divisor,
  exact cancellation, forced markers, cut and canonical tape.
- properties/test_list_total.py checks error responses after rejection and
  replays historical reports. No successful reply is required immediately
  after a malformed recording in the same history.
- properties/list_total_budget.py checks generation retries, health, suppressed
  exhaustion and release. It cannot establish replay state isolation.
- properties/list_schedule.py checks reopening a cut. No SDK workload is
  involved. Exact JSON events and public callback reach are observable locally.

At 6f639236 list-total-budget has constant elements. list-precision-filter
checks length and precision with budget 11. Neither proves which copied
choices are suppressed as duplicates across budgets in Pascal.

F352 covers duplicate proposals with no callback and accepted edits with
no rejection. Its pair filter cannot reject a copy because equal elements
are already required. No named check in list_copy_budget.py exercises a
rejected copy followed by another edit of that same fresh donor.

The conformance matrix leaves discovery of multiple failures in generation,
database replay and richer settings open. Verify proposed experiments
against existing reports and pinned tests, independent of live port support.

The health boundary pass stops at ordinary generation. A distinct stream
of final failure observations can differ in order from callback execution.
Existing stacked replay starts from recordings and cannot exercise this.

The scalar laws check signed and wide intervals and filters. The tree
campaign fixes binary structure. The list and search checks leave
recursive failure replay, weighted distributions, text normalization
and exceptional floating boundaries open. Check existing probes before
selecting each new interaction.

The new public runner separates callbacks, phase-filtered observations,
final reports and blobs. It checks one primary with a displaced secondary
and two generated origins independently. It does not establish selective
phase visibility, persistence across multiple origins, or float targeting.

F361–363 now exercise mask selection, persisted origins and precision
during targeting. The public histories have no repeat body, event_value
or size suppression. Check pinned tests and the broader matrix for
overlap before admitting candidates. Require an observed path and a
distinguishing counterfactual.

The matrix differential.py 883–921 covers position duplicates in
permutation and subsequence, distinct dictionary key capacity, integer
precision and minimum unique count. Python test_generators_collections.py
checks accepted values and without-replacement behavior. Look beyond
those guarantees for noninjective edits affecting a later draw, distinct
key acceptance and one-shot reporting. No implementation changes.

test_generators_numeric.py 42–73 checks spread, minima and internal bounds.
The giant translation law moves an explicit narrow interval across
several widths. Mixed replay and the matrix include large signed ranges.
Find distinct implications of endpoint omission, conversion, domain
edits and search. Do not repeat simple bound validation.

F355 separates endpoint exceptions. F361 covers phase selection and
explicit origins. Public history currently flattens top-level groups.
Check retained runner and explicit tests before claiming new coverage.
Seek causal, structural and confirmation transitions that would survive
simple value-only and class-only comparisons.

F376 checks 29 attempts on singleton graphs and an extra trailing draw.
Existing clone laws vary stream addresses. The graph law still needs
independent checks of address edits, branches and whether omitted or
forced nodes consume replay state. Avoid repeating flat blob edits.

F356 requires pool conservation for one rule, including side effects from
a rejected step. Retained Python tests cover basic invariants, failures,
overrides and filtering separately. Check decisions when several rules
reject and the live state differs at retry. Look for nonduplicated
control-flow, scheduling and output guarantees.

### Observer registration lifetimes
baselines/python_history.py:399–434 compares emissions to one observer per step. A second observer with overlapping scope, or a different producer thread before and after removal, can reveal listener leaks and missed events that this cannot detect.

F387 throws a listener exception directly. It cannot distinguish one saved
failure from two byte-identical failures saved by nested runners.

### Competing target labels
F357, F371–373 track one label. Retained test_test_case.py:225–226 calls
two labels but does not compare the resulting phase schedule.

F389–391 share the valid-case budget within one pass. They cannot
detect a shifted generation stream after an interleaved pass, missing
early restarts or rounding the remaining allowance up.

The integer competition and cadence laws cannot distinguish ff from
00ff. Binary draws and blob checks do not alone drive the target optimizer.

F389–395 vary schedules and byte widths within one node. They cannot
detect reuse of a stale downstream choice after a controlling draw changes
the number or kinds of nodes.

Walks F378–381 train exclusively on generation. Their shared spans and
recombination probes do not require a nontrivial value reduction.

F359 checks a discarded branch moving a Boolean. Retained
test_generators_recursive.py:66–90 checks minimum examples and retries,
without comparing minimum recordings after shrinking a nested tree with
an independently constrained continuation.

Retained test_generators_grammar.py exercises size caps, explicit
terminals and shrinking. No grammar findings or public histories
compare edited grammar recordings and continuations.

The retained test_generators_temporal.py checks both folds and imaginary
times in generation, without replay after changing ambiguity policy or
checking the next Boolean. No temporal public history exists at 491ca47e.

### Public Python history entry audit through F409

The primary seeds for 32 laws exercised 520 named steps on four examples each.
Of 100 indexed Python bodies per path, 46 had original entries and 43 native.
Pool.add, Pool.values_consumed and TestCase.note had only original entries.
Neither path entered from_type, register_type_generator, builds, deferred,
one_of or from_regex here. Check registry resolution against deferred draws
and changed replay next. Other suites may exercise these independently.
See properties/history_surface.py and properties/reports/python-history-surface.json.

tests/test_generators_from_type.py:159–193,234–250,292–353 checks inferred
arguments, registered generics, invalid results, subclasses and forward
references. Look for changes across deferred first use, registry updates
and replay that leave the final value or continuation ambiguous.

Through F412 the entry index contains no permutations or subsequences
calls in public histories. tests/test_generators_collections.py:258–290
covers size, order and minima. properties/oracle.py validate_selection
already models repeated positions and exact decreasing bounds in ordinary
generation. Probe identity under equal values and changed-shape replay
with observable progress after selection.

Through F415 public histories have no fixed_dicts or optional entries.
tests/test_generators_collections.py:212–240 covers key overlap, optional
presence and validation. Ordinary sampled dictionaries and repeated
position histories do not settle typed key collisions in observations
or distinguish a missing key from an explicit null during replay.

Through F418 neither sets nor frozensets is entered by public histories.
tests/test_generators_collections.py:62–133 covers type, capacity and
drawing the full population. F367–368 project independent list keys and
dict keys, F413–415 replay selections of equal lists. None measures
which equal set representative survives a changed filter on replay.

Through F421 the public entry matrix contains no calls to test,
explicit_test_case or reproduce_failure. Baseline runner tests
test_runner.py:102–257,986,1216–1299 cover decorated failure replay
and explicit cases separately. F374 and other public histories use
run directly. Check stacked precedence and sibling isolation in the
presence of bound methods and post-construction decorator changes.

Through F424 test_stateful.py covers class validation, constructor arity
and concurrent rules. F382–384 cover native registration errors and raw
Machine histories. The public entry matrix has no state_machine_test,
rule, invariant, build_machine or run_state_machine calls. Probe inherited
metadata and bound bodies using the same recordings across entry points.

Through F427 the history index has no characters or from_regex entries.
F360 compared plain text categories and alphabets, and F404–406 cover
grammar templates. test_generators_strings.py:167–212 checks compiled
patterns and flags. Probe changed patterns, flags, bytes and character
versus text replay, including interruption before the suffix.

Through F430 temporal histories cover wall time gaps and folds in
datetimes. No public entries for instants, durations, offsets or
times. test_generators_temporal.py covers precision, bounds and
duration minima individually. Probe identical tapes with revised
signed grids, suffix positions and exact microsecond observations.

Through F433 the entry matrix lacks dates and times. Pinned
test_generators_temporal.py:489–542 checks allowed days, impossible
filters and time precision. F407–409 test datetime transitions and
F431–433 compare signed grids. Probe day projection ties, original
candidate choices and silent zone removal on identical recordings.

Through F436 public histories have no entries for composite, print_with,
print_as_call, print_as_repr and base do_draw methods. Pinned
test_printing.py:169–225 checks map and composite rendering and
observation arguments. Probe changed wrappers under real replay and
printer exceptions after partial consumption. Keep Java and Racket
composite grouping checks separate.

### Branch normalization and rejection

The Python entry matrix through rendering has definitions but no
history calls for nothing. test_generators_combinators.py:112–135
checks flattening, invalid arguments, first-branch shrinking and
printing. No existing public history changes empty-branch placement
on the same saved tape to test suffix consumption or exhaustion.

### Public IP and UUID replay

At ddafd392 neither public constructor has a Python history entry.
test_generators_strings.py:241 onward covers version and network validity.
The address law compares raw UUID words and worker masks. Focusing on
typed cross-generator replay adds coverage beyond those worker results.

### Domain length, email and URL replay

The entry audit through addresses lacks all three public generators.
test_generators_strings.py:230–238 checks punctuation, a length bound
and validation. There are no typed histories for the effect on the
suffix of changing a domain length, local part or URL option.

### Calendar spans and zone selection

At 5351da95 the history entry matrix lacks spans and zone_names.
F434–436 exercise date adjustment and fixed offsets. Pinned Python
temporal tests at 826–869 and 1055–1106 check names and span signs.
No history transfers a recorded signed unit into another calendar field
or compares a changed name list on the same recording.

### Zone source snapshots and zoned replay

F407–409 cover synthetic wall time transitions. F449–451 cover explicit
zone keys and span signs. Neither exercises set_default_zone_source,
tzdb_version or zoned_datetimes. Pinned source tests at 297–366 check
construction-time snapshots and at 411–453 check missing keys. Look for
changes of source between construction and actual replay.

### Pool access and worker attribution

At bce37e65 the history matrix lacks ConcurrentPool.add,
Pool.values_reusable and TestCase.set_worker on both paths. F356 covers
filter rollback within a state machine. test_stateful.py:733–801 uses
concurrent rules without same-recording replay under schedule changes.
test_test_case.py:626 checks index validation.

### Command-line settings, failure replay and rendered calls

The matrix through workers lacks main, engine_version, pretty_print
and the base print_as_call error path. F437–439 use the mapped override.
test_main.py:42–197 checks option overrides and basic reproduction.
No public history combines CLI and decorator recordings with changed
predicates and printer dispatch.

### Document lifetime and speculative output

The matrix through command reaches all 100 selected original entries,
excluding many public classes and properties. test_printing.py:453–477
checks deferred death and test_pretty.py:127–155 covers commit and abort.
F437–439 and F460 test call wrappers. No history combines nested decisions,
late writes and a width boundary on the same recording.

### Profile resolution across replay

Python test_settings.py checks custom inheritance, unknown names and reset.
F458–460 exercises CLI overrides on a wrapper. Neither establishes the
interaction of profile replacement and an existing wrapper or saved tape.

### Observation metadata on the wire

Existing histories project choice nodes, status and phase in callbacks.
test_generators_combinators.py checks empty predicates on filtered draws.
The profile law counts printer effects but never calls metadata.to_json.
Check real serialized fields and separate process identity from semantics.

### Splitting failures returned by replay

test_explicit_and_errors.py checks split and suppress on hand-constructed
pairs. Command and wrapper histories check replay order and duplication
but do not partition groups returned from a sequence of real replays.

### Yearly rules across a leap boundary

test_zone_sources.py checks several 2030 structured rules, invalid
fields and limit clocks. F449–454 cover civil draws and default-source
replacement. Compare actual annual-rule queries with independent
calendar arithmetic at the exact edges and on changed-input replay.

### Lazy zone lookup and recovery

test_zone_sources.py checks lazy entries, a missing name twice, drop of a
loader and failures. Annual uses eager structured zones. Probe positive
and negative answers across replacement and replay, including retries
after a failed lookup through an alias.

### Conditional sequence output

test_pretty.py exercises simple sequences and final comments. F461–463
check deferred slots, filter rejection and post-finish writes. No earlier
history combines nested sequence comments with conditional text, indent
changes or a disabled sink.

### Phase and health complements

F365 tests ordered size and filtering checks. F353 checks late exhaustion
of generated collections. Wrapper histories exercise explicit cases and
blob order. Check phase complements and suppression with a common program
where the first acceptable draw comes just after the filter cutoff.

### Replay across float widths and payload classes

float_nan.py checks 39 generated payloads at both widths. Mixed campaigns
include seed 84 with a suffix. float_open_replay.py checks raw open
endpoints. Check signaling and quiet twins, ties and overflow under
a changed width, both record orders, bounded rejections and recovery.

F487 uses zero mantissas and positive inputs only. validate_float
checks individual draws. Neither forces cancellation across adjacent
mantissas nor contrasts sign reversal with asymmetric clipping.

F489 and F490 use closed endpoints. float_open_replay.py stays near
the endpoint. Neither crosses overflow cancellation with a one-sided
open ceiling or validates the equivalent surface through public calls.

Public ceilings F491–493 cover upper bounds only. F487 tests positive
overflow with a closed floor of one. Neither toggles infinity admission
around finite overflow nor checks the positive exclusion band.

F485–496 separate open bounds and finite overflow. The floors law
always disables NaN via the lower bound. No same-tape crossover yet
checks unbounded NaN admission when infinity is forbidden.

F490 compares negative overflow at a signed ceiling. F494 checks a
floor only in Python. Neither pairs both endpoint projections with
raw zero admission and tuple position across native workers.

F489 covers integer bounds through 2^24. F499 covers exact zeros.
Neither crosses the half-ulp boundary where simple endpoint replacement
can be wrong nor tests adjacent mantissas around that transition.

Choice-kind rejects floats at integer positions. Float transfer preserves
payloads across widths. Neither exposes a one-bit difference alongside an
equal integer and then forces and rereads a replacement in the same slot.

Open endpoints compare equivalent domains and numeric slots test typed
replay. Neither equates the first callback across distinct raw choices
and observes subsequent draws when an entire category becomes unavailable.

Float streams checked sampling and narrowing without shrink attempts.
The scalar integer search does not cover reversed fractional bits,
signed zero ranks or binary32 collisions in accepted raw tapes.

F508 tests a collision after accepting the low endpoint. F509–510
instead require the high endpoint and replay its raw preimage.

F510 widened finite midpoint tapes. Signed endpoint pairs checked the
projected words without applying a changed scalar predicate to them.
Neither rules out a comparison that treats unordered values as inside.

F511–512 covered scalar NaNs. F503–504 checked slot types and forced
flags without applying ordered tuple bounds. Neither checks whether a
prefix legally prevents a comparison with an unordered field.

F513–514 tested tuple order after projection. Open-bound probes tested
stale scalar tapes. Neither compared both shapes across a width change,
a nonrepresentable argument and an exact large integer threshold.

F516 moved both bounds together for positive maxima. Float transfer
tested zero fraction with a fixed suffix. Neither rules out saturation
by sign under a one-sided predicate on a negative overflowing choice.

F517 tests endpoint fractions. The collision and plateau laws exercise
halves and near-full fractions. None retarget a zero reached by opening
a finite bound while keeping an overflowing choice valid.

F518 supplies tapes. The earlier stream law generates one float per
tuple. Neither makes the runner select donors among hidden raw collisions.

F507–508 check negative winners and zero-only intervals separately.
They leave the order of both zero probes around an accepted nonzero
fraction untested.

F494–498 cover infinity permission. F520 starts with finite negative
fractions. Neither requires accepting a finite candidate from infinity.

F521 starts positive. Ordered finite thresholds cannot isolate negative
infinity or accept both infinities while rejecting all finite values.

The scalar window validator requires the last accepted choice to equal
the final tape. F521–522 visit NaNs during mutations but never start
from a failing NaN. A raw-payload predicate tests the tie separately.

F523 checks a fixed scalar. It cannot tell an equal-rank replacement
from an improvement when canonicalization suppresses later draws.

F363 drops scoring at replay. F389–391 include uncaught collision and
scored replay, but no caught collision followed by reuse of a label.

F525 covers replay only. F357 and F389 exercise target search but
do not deliberately collide feature keys across event and target maps.
Python tests/test_test_case.py checks ordinary target and event calls.

F356 checks conservation after retry. F455–457 cover worker routing.
Neither pins how entries added by a filter and newly restored entries
compete for the next recorded index when equal objects coexist.

F375 varies exception chains on calls two through seven. The native trace publishes a second event on call six even though strictness aborts. Audit passes, rejections and listener visibility separately.

F528 tests final masks with a fixed listener. F385–387 leave 0/40 exact on each seed, including 24/40 matching without statistics. Probe mid-confirmation changes and ensure a missing delivery cannot masquerade as a missing registration.

F467–469 retain four exact wire steps of 44. Current law reads a fresh directory only after a run with a listener. Probe repeated runs, file-only delivery, callback timing and changes to the phase mask.

F531 scan. The wire law exercises 0..3 with initial failure 3 and fixed pass IDs. public-wire.json matches 28/44. Missing checks include wider starts, relocated bounds, gaps within a pass and ordinal resets across runs.

F532 scan. F531 constrains positive intervals. The wire assertion x>0 would reject negative ties. Require signed failure status separately from strict rank descent.

F533 scan. float_product.py compares a float with a wide bound but never draws a wide integer alongside it. A tied integer prefix can expose an unordered field. Check exact transport and rank separately.

F534 scan. F533 exercises an integer before a quiet NaN, while F513 covers independent float and Boolean fields. Test whether the integer tie and a projected float tie together expose signed zero and a deciding Boolean.

F517 checks extreme fractions and F518 checks cancellation near thirds.
F534 checks mixed ties. Check whether values between FLT_MAX and the
first overflow tie can be distinguished from remapped choices.

F505–506 observe positive adjacent endpoints and half-integer fallback.
Check mirrored or subnormal intervals, signed zero, simplest cases,
and predicates distinguishing raw choices from projected callbacks.

F507–510 cover fractions and integer midpoint ties. F536 supplies
adjacent subnormals but omits reduction. Probe the first accepted
subnormal, rejected alternatives and indistinguishable projections.
