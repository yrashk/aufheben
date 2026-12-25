---
commit: 7b5fa3de
updated: 2026-12-24
---

# Property discovery catalog

## Wide list replay

Targeted pass using [Antithesis Property Discovery](../../.agents/skills/aufheben-property-discovery/SKILL.md).
Three independent reviews yielded three safety obligations under one
[list-order law](../../properties/list_order.py). Local assertions run on every
history. See the [assertion scan](existing-assertions.md) and [scope](sut-analysis.md).
Lifecycle, protocol and idempotency overlap recovery. Resource limits are
tracked by list-total-budget. The remaining fixed focuses have no separate
observable in this serial, single-version protocol. No hosted workload ran.

### list-integrity — Equal sums preserve order

| Field | Evidence |
|---|---|
| Priority and type | High, safety |
| Property | Permuting a cancelling list preserves its total while changing the consumed choices. |
| Invariant | Always compare the full traces and canonical blobs. Cutting to two elements must distinguish the wide sum from zero. |
| Fault | [Reverse the returned elements](../../properties/reports/list-order-control-c.json) without changing the verdict. |
| Impact | A replay can show the wrong counterexample while appearing to reproduce the failure. [Evidence](properties/list-integrity.md) |
| Open questions | None |

### list-wildcard — Force an interior stop

| Field | Evidence |
|---|---|
| Priority and type | High, safety |
| Property | Raising only the minimum past the false marker must expose the cancelling suffix. |
| Invariant | Always check the marker value, forced bit, total, verdict and assertion reach on both sides. |
| Fault | Honoring an optional stop after it becomes forced would hide the failure. |
| Impact | A settings change can expose or conceal a counterexample. [Evidence](properties/list-wildcard.md) |
| Open questions | None |

### list-recovery — A short tape leaves the next replay intact

| Field | Evidence |
|---|---|
| Priority and type | High, safety |
| Property | A short tape must give an error without an event between two identical successful replays. |
| Invariant | Require exact valid controls before and after the error in the same worker. |
| Fault | Inject a rejected retry in test_stale_retry_detection. |
| Impact | A partial sum could leak into the next example. [Evidence](properties/list-recovery.md) |
| Open questions | None |

[Results](../../properties/reports/list-order.json) and [fresh histories](../../properties/reports/list-order-fresh.json)
cover twelve paths. The [public comparison](../../properties/reports/list-order-public.json)
excludes worker recovery. The [law index](../../properties/README.md#wide-list-totals-and-replay-order)
maps the three obligations to independently runnable subsets.

## List generation at 6f639236

A second targeted pass covers scheduling and data integrity. The
[copy budget law](../../properties/list_copy_budget.py) groups two distinct
obligations. The health cutoff bounds the rejecting control. Replay and
recovery are scored separately above. Concurrency, service boundaries,
upgrades and distributed coordination remain outside this serial protocol.

### list-budget-wildcard — An invisible copy can advance randomness

| Field | Evidence |
|---|---|
| Priority and type | High, safety |
| Property | Duplicate proposals on equal pairs do not issue a callback but affect the next fresh draw. |
| Invariant | Require identical choices through valid case ten under the shadow filter, then check a different next pair. |
| Fault | [Removing proposal attempts](../../properties/reports/list-copy-budget-control-disabled.json) changes the next callback. |
| Impact | A longer run diverges even when all earlier callbacks match. [Witness](properties/list-budget-wildcard.md) |
| Open questions | None |

### list-budget-integrity — A fresh draw may repeat a copied row

| Field | Evidence |
|---|---|
| Priority and type | High, safety |
| Property | Copy attempts share one donor and fresh draws can repeat a cached list. |
| Invariant | Require distinct one-position edits followed by repetition. Verify copied flags in the native regression. |
| Fault | [Accepting duplicate proposals](../../properties/reports/list-copy-budget-control-uncached.json) changes both longer histories. |
| Impact | Suppressing every duplicate would remove a valid callback. [Witness](properties/list-budget-integrity.md) |
| Open questions | None |

[Campaign](../../properties/reports/list-copy-budget.json) and
[boundary](../../properties/reports/list-copy-budget-edge.json) include the
Pascal repair. [Source tests](../../implementations/pascal/tests.pas) verify
the internal copy path only for Pascal. Other results compare observable traces.

### list-late-health — Rejected edits after the tenth valid case

High priority, safety. Across the two [paired seeds](properties/list-late-health.md)
require rejection fifty to stop generation only while fewer than ten
valid examples have run. Require a second rejected edit of the donor.
Changing the gate or abandoning the donor changes coverage and the
case budget. The [six subsets](../../properties/README.md#list-health-boundary)
isolate those faults. No open questions for this boundary.

### database-reuse — Displaced failures survive a passing primary

High priority, safety. Require secondary retrieval after narrowing and
reopening an interval. With only the primary the failure disappears.
[Evidence](properties/database-reuse.md) and [F354 reports](../../properties/reports/public-database.json)
separate the absent native retrieval from direct replay. Isolation and
deletion need a working retrieval control.

### generated-origins — Shrink discovers another failure

High priority, reachability and safety. A one-case budget can still expose
a second exception during shrinking. Require ordered reports and saved
choices from both sites. Merging sites eliminates the second origin.
[Evidence](properties/generated-origins.md) and [F355 reports](../../properties/reports/public-origins.json)
show why checking calls alone can miss a reporting difference.

### stateful-boundary — Consumption survives rejection only after return

High priority, safety. Require conservation when rejection crosses the
draw boundary. Switching from consuming to reusable draws duplicates
a candidate and leaves the pool too large. [Evidence](properties/stateful-boundary.md).
Native execution is blocked by missing new_pool support.

### target-search — Ignore rejected maxima

High priority, safety and reachability. Check score registration before
rejection, the valid warm-up budget and the next probe's direction.
Promoting a rejected candidate changes the budget. [Evidence](properties/target-search.md).
Native execution is blocked by missing target support.

### weight-boundary — Equal values conceal distinct indices

Safety. Keep both sample positions when shrinking. Splitting their
values makes a substituted recording observable. [Witness](properties/weight-boundary.md).
Explicit integer weights remain a separate capability.

### recursive-boundary — A discarded attempt shifts the suffix

Safety. Require both leaf retry and suffix outcomes after arity changes.
Replacing the smaller tape with the original loses the unary replay.
[Witness](properties/recursive-boundary.md). Native shrink attempts differ.

### unicode-boundary — A decomposed accent survives shrinking

Safety. Verify the shortest counterexample by enumeration. Normalizing
the callback input hides it. [Witness](properties/unicode-boundary.md).
Category generation and explicit alphabet shrink remain open natively.

### Public history interactions, F361–F363

High priority safety and reachability. [Scores and open gaps](../../CONFORMANCE.md#phase-masks-database-order-and-float-targets).

* [phase-visibility](properties/phase-visibility.md) tracks the generated
  hint independently of explicit origin deduplication and phase visibility.
* [origin-persistence](properties/origin-persistence.md) tracks a hidden
  shrink discovery across a byte carry and a change in stopping rule.
* [float-boundary](properties/float-boundary.md) separates a binary64
  search proposal from the binary32 argument and score at a midpoint.

### Rejection and accounting, F364–F366

High priority safety and reachability. [Reports](../../CONFORMANCE.md#rejection-and-accounting).

* [event-accounting](properties/event-accounting.md) separates rejected
  features, last-write behavior and aggregate numeric samples.
* [size-health](properties/size-health.md) distinguishes overrun and
  invalid counts even when both observations report abandonment.
* [repeated-steps](properties/repeated-steps.md) requires both the attempted
  and admitted histories. An assumption edit can preserve the failure.

### Collection consumption, F367–F369

High priority safety and reachability. [Reports](../../CONFORMANCE.md#collection-consumption).

* [unique-commit](properties/unique-commit.md) and
  [dictionary-collision](properties/dictionary-collision.md) share a law
  for projecting accepted values and locating the next choice. Keep both
  orders of composition.
* [iterator-observation](properties/iterator-observation.md) checks
  draw-time snapshots against the mutated live iterator. Matching replay
  leaves differences in the shrink schedule open.

### Missing endpoints and score conversion, F370–F372

High priority safety and reachability. [Reports](../../CONFORMANCE.md#missing-endpoints-and-score-conversion).

* [omitted-bounds](properties/omitted-bounds.md) distinguishes a failed
  range check during retry from successful delivery to the suffix.
* [number-conversion](properties/number-conversion.md) and
  [giant-search](properties/giant-search.md) share the score conversion
  model. Keep exact leads, ties, disqualification and overflow distinct.

### Target search frontier, F373

High priority regression and reachability. [Five discovery seeds](properties/target-frontier.md)
distinguish an initial upper bound, an improvement reaching the bound
and a failure before search. [Native evidence](../../CONFORMANCE.md#target-search-at-the-upper-bound).

### Failure identity, F374–F377

High priority safety and reachability. [Evidence](../../CONFORMANCE.md#failure-identity-and-confirmation).

* [Causal origins](properties/causal-origin.md) and nested group edits
  share a law. Same messages, reordering, repeated leaves, nesting and
  explicit causes have separate controls. Capturing two hints requires
  native discovery of both exceptions.
* [Confirmation identity](properties/confirmation-identity.md) separates
  strict origin changes, quiet confirmation and graph replay. Keep
  deterministic schedules distinct from uncontrolled flakiness.
* [Control groups](properties/group-control.md) require actual control
  order and nested user exceptions to survive replay.

### Graph replay, F378–F381

High priority safety and reachability. The walks law pairs a graph and
an ordinary recording for each source. [Results](../../CONFORMANCE.md#graph-replay-paths).

* [Branches](properties/graph-branches.md) require a common span to
  recombine suffixes after a fork.
* [Ordinals](properties/graph-ordinal.md) separate empty, discarded,
  different-label and nested span edits.
* [Forced choices](properties/graph-forced.md) affect addresses even
  when omitted from the graph edges.
* [Clones](properties/graph-wildcard.md) expose the remaining child
  draws after an extra clone diverges from the parent's recording.

### Sequential machines, F382–F384

High priority safety and reachability. [Results](../../CONFORMANCE.md#sequential-machine-replay).

* [Weights](properties/rule-weights.md) and
  [invariants](properties/rule-invariants.md) share the rules law.
  Distinguish selected indices, accepted steps, final checks and
  interruptions after the machine returns.
* [Retry limits](properties/rule-retries.md) count discharged attempts
  and discarded spans separately. A late first success can immediately
  end a run before the requested number of steps.
* [F385–387 listener lifetimes](properties/listeners.md) share one high-priority
  law covering cross-thread cleanup, replacement and exception isolation.
* [F388 nested replay](properties/listeners.md#nested-replay) extends the
  recovery review to recording ownership across reentrant calls.
* [F389–391 competing objectives](properties/competition.md) test cross-label
  updates, Unicode label identity and shared search budgets. High priority.
* [F392–393 interleaved optimization](properties/cadence.md) check large
  budget scheduling, early restarts and a failure on the last probe of a
  larger first pass. High priority.
* [F394–395 byte targeting](properties/octets.md) trace carry, zero and
  fixed-width search through changed-predicate and changed-bound replay.
* [F396–398 changing draw sequences](properties/suffix.md) cover tied score
  acceptance, rejected probes and strict replay after replacing a choice.
* [F399–400 alternating minima](properties/minima.md) shrink real
  graphs and distinguish shared constraints from path-local predicates.
* [F401–403 recursive minima](properties/spines.md) distinguish printed
  values, recording contents, forced decisions and progress on repair.
* [F404–406 explicit terminals](properties/grammar.md) check retry
  exhaustion, Unicode length, template validation and silent draws.
* [F407–409 wall times and UTC windows](properties/clocks.md) distinguish
  fold consumption, skipped times, local precision and replay progress.
* [F410–412 deferred type registration](properties/registry.md) cover
  alias cache ownership, failed label retries and constructor inference.
* [F413–415 selection identity](properties/picks.md) distinguish shallow
  snapshots, changed bounds and equal-count shrink divergence.
* [F416–418 optional fields](properties/fields.md) track typed key
  collisions, nullable decisions and suffix exhaustion during shrinking.
* [F419–421 set representatives](properties/representatives.md) distinguish
  equal typed elements, sample replacement and interrupted shrink probes.
* [F422–424 decorated methods](properties/wrappers.md) check sibling
  snapshots, changes during replay and keyword receiver binding.
* [F425–427 decorated machines](properties/dispatch.md) check inherited
  rule and invariant slots, reported names and retry after invalid settings.
* [F428–430 pattern replay](properties/patterns.md) check Latin-1
  conversion, word classes, case-insensitive search and character draws.
* [F431–433 signed temporal grids](properties/ticks.md) compare
  duration and instant origins, offset recovery and exact wide ticks.
* [F434–436 calendar replay](properties/calendar.md) check nearest-date
  ties, silent offset consumption and when zone validation runs.
* [F437–439 rendering](properties/rendering.md) check map dispatch,
  missing suffix reports and nested printability on replay.
* [F440–442 alternatives](properties/alternatives.md) check selection,
  replay and rejection with empty, wrapped and deferred branches.
* [F443–445 public address replay](properties/addresses.md) distinguish
  nil from zero words, IP suffix positions and version diagnostics.
* [F446–448 internet strings](properties/internet.md) check domain
  omission, total email length and per-character fragment flags.
* [F449–451 civil time](properties/civil.md) check span magnitudes,
  sign selection and zone replay after a completed span.
* [F452–454 zone sources](properties/sources.md) check snapshots, live
  updates, version identity and link policy after a default change.
* [F455–457 workers](properties/workers.md) compare clone choice
  exhaustion, pool restoration and inherited worker labels.
* [F458–460 command line](properties/command.md) cover decorator and
  CLI ordering, settings lifetime and custom printer dispatch.
* [F461–463 filtered documents](properties/layout.md) distinguish
  filter retries, nested cancellation and writes after completion.
* [F464–466 profiles](properties/profiles.md) compare replacement,
  failed settings updates and printer effects under quiet replay.
* [F467–469 observation metadata](properties/wire.md) compare ordered
  callback and file records, observation phases and discarded probe replay.
* [F470–472 replay partitions](properties/partitions.md) compare
  suppression with predicate repair, duplicate leaf identities and
  nested groups containing real rejection signals.
* [F473–475 yearly rules](properties/annual.md) check leap counting,
  signed clock changes, gap and fold edges and failed zone updates.
* [F476–478 zone loading](properties/loading.md) compare cached
  outcomes, alias retries and eager and lazy source preparation.
* [F479–481 sequence output](properties/sequences.md) compare nested
  width thresholds, speculative comments and disabled printer dispatch.
* [F482–484 phase and health settings](properties/gates.md) compare
  the rejection cutoff, health causes and explicit failure precedence
  with replay after all phases are removed.
* [F485–487 float transfer](properties/float-transfer.md) (high priority)
  separates raw choice admissibility, bit identity and finite narrowing.
  Seven valid-control failures and other unmeasured workers remain open.
* [F488–490 overflow collisions](properties/float-collision.md) (high
  priority) expose a lost upper bound and signed zero. Native repairs
  and checks on remaining frontends are open.
* [F491–493 public float ceilings](properties/ceilings.md) (high
  priority) distinguish an upstream subnormal inconsistency from a
  lost native ceiling. Other bindings and host float modes remain open.
* [F494–496 float floors](properties/floors.md) (high priority)
  separate raw admission, subnormal rerouting and constructor errors.
  Both Python paths now match. Other languages remain open.
* [F497–498 independent float flags](properties/specials.md) (high
  priority) separate payload preservation and width-dependent clipping.
  Other ports and non-default host float modes remain open.
* [F499–500 paired zero projections](properties/zero-projection.md)
  (high priority) separate sign loss at either endpoint from direct
  exclusion. Seven paths cannot handle valid controls.
* [F501–502 cancellation plateaus](properties/float-plateau.md) (high
  priority) distinguish an endpoint clamp from separate rounding and
  from unconditional endpoint substitution. Seven worker errors remain.
* [F503–504 mixed numeric slots](properties/float-slots.md) (high priority)
  check raw precision, incompatible positions and forced rewriting.
* [F505–506 float stream](properties/float-stream.md) (high priority)
  measures hidden consumption through suffixes and a failed category.
* [F507–508 scalar float shrinking](properties/float-shrink.md) (high
  priority) distinguishes callback failures from improvements.
* [F509–510 midpoint shrink and replay](properties/float-midpoint.md)
  (high priority) checks ties and changed predicates after widening.
* [F511–512 scalar float verdicts](properties/float-verdict.md)
  (high priority) distinguish raw sign, projected sign and unordered callbacks.
* [F513–514 float tuple replay](properties/float-product.md)
  (high priority) checks which field decides and which failure occurred.
* [F515–516 scalar and singleton replay](properties/float-shape.md)
  (high priority) separates invalid arguments, incompatible raw choices
  and a changed exact threshold.
* [F517 signed overflow](properties/float-overflow.md) (high priority)
  pairs opposite raw signs with exact lower-only predicate edits.
* [F518 interior cancellation](properties/float-thirds.md) (high priority)
  compares adjacent fractions after opposite edits to a finite endpoint.
* [F519 float span copies](properties/float-copy.md) (high priority)
  checks donor order, incompatible domains and raw cache identity.
* [F520 signed ceilings](properties/float-zero-search.md) (high priority)
  checks which raw zero is revisited while shrinking a negative fraction.
* [F521 infinity entry](properties/float-infinity.md) (high priority)
  checks the first finite improvement and the width-dependent raw winner.
* [F522 negative infinity](properties/float-sign.md) (high priority)
  follows accepted and refused sign changes into finite projections and tape reuse.
* [F523 NaN ties](properties/float-nan-tie.md) (high priority)
  separates losing a payload from reporting an accepted improvement.
* [F524 conditional suffix](properties/float-suffix.md) (high priority)
  compares tied and shorter NaN recordings and forced replay after exhaustion.
* [F525 target reservations](properties/target-reservations.md) (high priority)
  tests caught nonfinite scores and duplicate precedence across clone and replay boundaries.
* [F526 feature collisions](properties/feature-collisions.md) (high priority)
  distinguishes score reservations from visible events across generation and confirmation.
* [F527 pool restoration](properties/pool-restoration.md) (high priority)
  follows equal objects through a throwing filter, new entries and replay gaps.
* [F528 final case delivery](properties/final-delivery.md) (high priority)
  separates confirmed failures from strict aborts under an empty observation mask.
* [F529 listener handoff](properties/listener-handoff.md) (high priority)
  distinguishes case capture, routing, handler failure and statistics.
* [F530 observation append order](properties/append-order.md) (high priority)
  checks the prefix visible during callback delivery across runs and replay.
* [F531 shrink candidate ordinals](properties/shrink-ordinals.md) (high priority)
  checks gaps, verdicts and run boundaries across translated intervals.
* [F532 signed shrink order](properties/signed-ties.md) (high priority)
  distinguishes a cached sign tie from an executed failing probe.
* [F533 mixed tuple order](properties/mixed-order.md) (high priority)
  checks signed integer precision before a projected NaN.
* [F534 typed zero slots](properties/tuple-ties.md) (high priority)
* [F535 overflow order](properties/overflow-order.md) (high priority)
* [F536 subnormal streams](properties/subnormal-stream.md) (high priority)
* [F537–538 subnormal shrinking](properties/subnormal-shrink.md) (high priority)
