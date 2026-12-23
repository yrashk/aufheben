# Pure Ruby Hegel subsets

The meganemura API has two frontends, one written from scratch and one
[adapted from upstream](meganemura-adapted/README.md). The hiasinho
frontend also adapts upstream code.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

All three entry points use the same Ruby engine, targeting the portable
libhegel 0.53.8 observations. Select one load path per process because
both projects define Hegel. The engine and verifier run with gems disabled.
The API tests use Minitest. Tested with CRuby 3.4.6.

```sh
./test.sh
ruby --disable-gems verify.rb
ruby -Imeganemura/lib -rhegel -e 'Hegel.test(seed: 7) { |tc| tc.draw_integer(1, 9) }'
ruby -Ihiasinho/lib -rhegel -e 'Hegel.test(seed: 7) { |tc| tc.draw(Hegel.integers(min_value: 1, max_value: 9)) }'
```

## API and source boundaries

* [meganemura](https://github.com/meganemura/hegel-ruby/tree/cdf4dccd8ffa33e53d7c1241d9fe64cd36c9cd0c)
  supplies the modern API target. The subset includes Hegel.test,
  Generators, draw, assume, reject, map, filter, flat_map, tuples,
  sampling, alternatives and unique arrays. Derandomization uses seed
  zero. Reporting and settings are partial. The generator tests adapt
  selected examples from test/hegel/test_generators.rb, test_generator.rb
  and test/support/conformance.rb under [MIT](meganemura/LICENSE.txt).
* [hiasinho](https://github.com/hiasinho/hegel-ruby/tree/35927a2f4bde5af2de485ad9b4495ba6da108e6d)
  supplies the earlier API target. Includes signed 64-bit integer and
  array generators, Runner, TestResult and FailureReport. Native::Error
  is a compatibility exception. The public API and runner tests are
  adapted under [MIT](hiasinho/LICENSE). The engine identity assertion
  uses aufheben-ruby. Only the [original baseline](../../baselines/)
  targets this binding's libhegel 0.44.0.
* See [engine attribution](LICENSE.hegel) and [expm1 attribution](LICENSE.expm1).
  No entry point loads an upstream binding or worker.

The standalone verifier compares callbacks, exact choices, verdicts,
results and re-execution of real failure blobs. The JSON-lines worker
uses the same engine through portable.rb. Run from properties with
the pinned Python oracle environment to reproduce comparisons.

```sh
for report in ruby-before ruby-core ruby-holdout ruby-addresses; do
  for mode in --replay --replay-all; do
    python differential.py "$mode" "reports/$report.json" --worker ruby --disable-gems ../implementations/ruby/worker.rb
  done
done
python differential.py --family integer --cases 12 --vary-budget --seed 4628297716282153373 --control --out /tmp/control.json --worker ruby --disable-gems ../implementations/ruby/worker.rb
```

The control should exit nonzero. It altered forced flags in 9 of 12 cases.
The [historical audit](../../properties/reports/ruby-audit.json) covers
3,224 generated inputs and 12 reduced cases across six campaigns,
with 3,208 distinct comparisons.

## Limits

Shrinking specializes in scalar integers and sums of nonnegative integer
lists. Other failures can replay without minimization. Replay currently
accepts raw and zlib integer, boolean, float, text and byte tapes. Output
uses the native [short-block writer](lib/short_deflate.rb) with a level-six zlib fallback. Stateful testing, database
persistence, multiple failures, target search, comprehensive health checks,
reporting and framework integrations remain open. The two public API
suites cover only selected behavior. The portable worker exercises the
shared engine independently of those entry points.

## Address and UUID traces

These portable generators use raw integer choices. Their internal
components do not create separate mutable spans. The first
[192 inputs](../../properties/reports/ruby-addresses.json) exposed 74
differences, all resolved on replay alongside three reduced witnesses.
A [fresh campaign](../../properties/reports/ruby-addresses-fresh.json)
matched 150 more inputs. The native tests independently check UUID
version and variant fields and IPv4 subnet membership.

The shared checker accepts replay probes that fail after one complete
IPv4, IPv6 or UUID draw. Both Ruby paths matched all 289 replay cases
from the Lean campaign and IPv4 prefix sweep. The checks compare raw
and compressed envelopes and require rejection when the last field is
missing. These probes cover unshrunk failures only.

Run from `properties/` with the pinned oracle environment

```bash
python address_replay.py reports/{lean-addresses,ipv4-prefixes}.json \
  --worker ruby 'ruby --disable-gems ../implementations/ruby/worker.rb' \
  --worker ruby-meganemura-adapted 'ruby --disable-gems ../implementations/ruby/meganemura-adapted/worker.rb' \
  --out /tmp/ruby-address-replay.json
```

## Recursive generation

The modern recursive builder supports depth limits, an adaptive leaf
budget, per-draw retries and child lifetime checks. Tests adapted from
test/hegel/test_recursive_engine.rb and test/hegel/test_recursive.rb
cover binary trees, variable-width branches, nested arrays, rejection
and argument checks. A zero leaf limit is valid for this Ruby API.
Python requires a positive limit, so leafless cases stay in the native
suite. The portable comparisons cover integer binary trees. General
recursive shrinking, stream exhaustion and deferred generators remain
open.

The shared worker accepts `op: "replay"` for a tree and fails immediately
after a complete draw, as it does for a tuple. Both Ruby paths matched
[96 tree programs](../../properties/reports/tree-varied.json) at a
one-example budget, including reverse replay by the reference core.
Both accepted the raw and compressed forms and rejected missing ordinary
retry markers. At the depth limit and after two completed retries the
engine records a forced false decision. It consumes a supplied slot
regardless of its value, or supplies the decision at the end of the tape.
Run from `properties/` in the oracle environment.

```bash
python tree_replay.py reports/tree-varied.json \
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb' \
  --worker 'ruby --disable-gems ../implementations/ruby/meganemura-adapted/worker.rb'
```

## Text and bytes

The [240 generated programs](../../properties/reports/ruby-strings.json)
cover arbitrary bytes, explicit alphabets, Unicode scalars and size
boundaries. The portable layer follows Python's empty alphabet shortcut.
The Ruby builder additionally accepts ASCII, Latin-1 and UTF-8 codec
limits and code point bounds. Category filters and general shrinking
of strings are pending. Binary strings use Encoding::BINARY throughout.

## Floating point and full corpus

The verifier checks all 763 runs in the selected frozen files, including 26,554 callbacks
and 220 failure replays. The [float campaign](../../properties/reports/ruby-floats.json)
matched 256 inputs including adjacent bounds, one-sided bounds and
widths 32 and 64. Width 32 is a portable extension. The original modern
Ruby API uses binary64. The engine keeps the binary64 choice before
rounding a width-32 draw. Native tests also exercise signed zero, NaN
payloads, and both raw and compressed Rust mixed-type blobs.

Recheck the original 52-family sample from properties with the pinned oracle.

```sh
python recheck.py reports/ruby-all.json --worker 'ruby --disable-gems ../implementations/ruby/worker.rb'
```

These checks do not cover every option combination, general shrinking,
or all upstream APIs. The modern suite runs 68 selected tests and the
legacy suite runs 23. The engine suite runs 15 more.

### Mixed tuple worker

After building, run from `properties/` to check generation, native
replay, consumed choice bytes and three incompatible-program controls.

```sh
for campaign in campaign unbounded repeated seams; do
  python -S mixed_campaign.py --offline "reports/mixed-$campaign.json" --worker 'ruby --disable-gems ../implementations/ruby/worker.rb'
done
```

The [live campaign](../../properties/README.md#signed-integer-boundaries-in-mixed-tuples)
also sends re-encoded tapes back through the Rust reference.

The [fixed pair checks](../../properties/README.md#fixed-pair-worker-rechecks)
cover two equally bounded integers in 0…hi with a positive sum threshold,
including interrupted attempts, redistribution and prefix replay.

## Cloned test cases

Both APIs expose the local `TestCase#branch` extension. A branch has its own
random stream, inherits the parent's distribution parameters and closes when
the callback ends. For example, with `meganemura/lib` on the load path,

```ruby
require "hegel"
Hegel.test(seed: 1, test_cases: 20) do |tc|
  left, right = tc.branch, tc.branch
  y = right.draw_integer(0, 10)
  x = left.draw_integer(0, 10)
  raise "out of bounds" unless (0..20).cover?(x + y)
end
```

With `hiasinho/lib`, use `left.draw(Hegel.integers(min_value: 0, max_value: 10))`.
The [API test](test/branch_api_test.rb) checks both schedules against
[the threaded Python baseline](../../baselines/reports/python-clones.json).
Ruby runs these callbacks sequentially. Concurrent access is untested.

The shared worker handles integer and Boolean child draws, nested clone
records and explicit replay. Both APIs automatically shrink a chain of
branches ending in one integer. For example, a failure at four or above
on a draw from `tc.branch.branch` in 0…100 with seed one and 20 cases
takes 118 calls to reach and confirm four. Replaying the resulting blob
takes one callback. The hiasinho API retains its signed 64-bit bounds.
The shared engine can use wider bounds in the portable worker.

The worker honors generation-only schedules. Public callbacks with more
than two choices in a branch use generation-only confirmation and replay.
The worker declines explicit reduction for those shapes. See the
[nested shrink checks](../../properties/README.md#nested-scalar-shrinking).
Count-dependent integer generation supports fixed and scaled
element bounds. The counted helper also reduces failures on the length.
See the [interleaving campaign](../../properties/README.md#interleaved-clone-schedules).

### Replaying a child prefix

Each branch consumes its own prefix. For example, if one child recorded
`[9, true]` and a sibling recorded `[1, 2]`, a replay can draw just `9`
from the first and both integers from the second. A third draw from
the sibling still fails. Both workers report the consumed tree even
when the edited threshold passes. Public `Engine#replay` still requires
a failure.

On Ruby 3.4.6, each worker matched 30 shortened or complete replays
and rejected all 12 overruns. To repeat from `properties/`, run

```bash
python clone_prefix.py --out /tmp/ruby-prefix.json \
  --worker ruby 'ruby --disable-gems ../implementations/ruby/worker.rb' \
  --worker ruby-meganemura-adapted 'ruby --disable-gems ../implementations/ruby/meganemura-adapted/worker.rb'
```

## Sibling reduction

Create both children before drawing one integer from each. The reducer
tries dropping and emptying branches, then shrinks each value in creation
order. For example, with the hiasinho API,

```ruby
require "hegel"
Hegel.test(seed: 1, test_cases: 1) do |tc|
  left, right = tc.branch, tc.branch
  gen = Hegel.integers(min_value: 0, max_value: 100)
  y = right.draw(gen)
  x = left.draw(gen)
  raise "sum reached four" if x + y >= 4
end
```

The example deliberately fails. In callback order the final draws are
`[4, 0]`. Drawing left first gives `[0, 4]` and the same replay blob.
Both public APIs check both orders in [the API tests](test/branch_api_test.rb).
The [standalone verifier](verify.rb) includes the two frozen clone corpora.
It now checks all 24 clone examples. See the
[wide sibling campaign](../../properties/README.md#opposite-sibling-offsets)
for additional bounds checked through the shared engine.

## Two integers in one branch

The [pair reducer](lib/branch_pair.rb) supports two draws with equal
integer bounds or with both lower bounds zero. Create a chain of branches,
then make both draws on its last child. For example, using the meganemura API,

```ruby
require "hegel"
Hegel.test(seed: 1, test_cases: 1) do |tc|
  child = tc.branch
  x = child.draw_integer(0, 10)
  y = child.draw_integer(0, 3)
  raise "sum reached seven" if x + y >= 7
end
```

The example fails and shrinks to `[4, 3]`. The second value cannot exceed
three, so reducing the first below four would lose the failure. Reversing
the two upper bounds gives `[0, 7]`. The [public tests](test/branch_api_test.rb)
check the callback counts and replay the failures under both APIs.
The [nested window campaign](../../properties/README.md#nested-pair-limits)
also checks partial draws when a deletion leaves the second choice missing.
Unequal lower bounds and arbitrary multi-branch shapes remain outside
the reduction claim.

## Counted integer sequences

Both Ruby entry points expose the local `TestCase#draw_counted` helper.
It draws the count and each element separately and returns the elements
as an array. The count ranges from zero to `max_count`. With `sized: true`
the upper element bound is the maximum divided by the count, rounded down.

```ruby
require "hegel"
Hegel.test(seed: 42, test_cases: 32) do |tc|
  xs = tc.draw_counted(max_count: 10, sized: true)
  tc.assume(xs.size.even?)
  raise "nonempty even sequence" if xs.size >= 2
end
```

The example fails on two zeroes after shrinking. The replay tape starts
with the count, so the recorded draws are `[2, 0, 0]`. The [public tests](test/counted_api_test.rb)
exercise both APIs with the same seeds and callback counts.

The [reducer](lib/counted.rb) targets standalone sequences with failures
determined by the count. Positive minima are tested through maximum ten.
For larger maxima the exact trace claim is limited to generation, filtering
and failures that reduce to zero. General predicates over elements and
arbitrary loops remain outside that scope. See the
[continuation checks](../../properties/README.md#counted-continuation-limit).

### Required list elements

The shared Ruby engine confirms an integer list failure five times before
shrinking, including when three or more elements are required. Repeated
windows use the type of each choice and the forced status of list markers.
Distinct cuts can produce identical interruptions. See the
[larger minimum checks](../../properties/README.md#required-list-elements-and-repeated-choices)
for the two workers. The hiasinho API uses the same engine and has
separate native API tests.

To check post-deletion pass order on both workers, run from
`properties/` after generating `/tmp/after190.json` with the
[40-case campaign](../../properties/README.md#list-order-checks-after-the-scheduler-change).

```bash
ruby_workers=(--worker "ruby --disable-gems ../implementations/ruby/worker.rb"
              --worker "ruby --disable-gems ../implementations/ruby/meganemura-adapted/worker.rb")
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple}.json /tmp/after190.json --replay --check-fixed "${ruby_workers[@]}"
python recheck.py reports/{pair-limit,pair-cache,fixed-pair-wide,nim-redistribution-before}.json --replay --check-fixed "${ruby_workers[@]}"
```

On CRuby 3.4.6 each worker matched 196 generated list inputs and four
reductions, with 188 independent replays and 188 changed predicates.
The second command matched 132 generated inputs, one reduction and
19 witnesses, with 68 replays and 68 changed predicates per worker.
These checks cover bounded integer lists and fixed pairs.

For explicit list replay with a threshold, both workers expose the final
callback even when a raised threshold makes it pass. They return the
actual choices and encode only the consumed prefix. The public
`Engine#replay` still requires a failure. With the same workers, run

```bash
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --replay-only --check-fixed "${ruby_workers[@]}"
```

Each path matched 55 failure replays and 55 passing callbacks after the
threshold changed. The 59 inputs without failures supplied no replay tape.

### Non-scalar text in replay suffixes

A V1 text field contains a count followed by that many little-endian
32-bit words. The decoder preserves a complete field with a surrogate
or an out-of-range value as opaque data. A callback can stop before
that field, but cannot consume it as Unicode text. A missing word still
invalidates the whole tape. At seed 1452225 the scalar replay matrix
matched all 1,296 probes, including 484 changed predicates.

## Which prices belong to the receipt?

The tape below contains `[2, 3, 4, 8]`. A cashier scans two prices.
Would an alarm set at seven ring? Try this inside your property.

```ruby
prices = tc.draw_counted(max_count: 8, sized: true)
raise "over budget" if prices.sum >= 7
```

Use `reproduce_failure: "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="` with
`Hegel.test`. You get `[3, 4]`, and the alarm rings. The first number
sets the length, and the 8 stays unread. See the
[replay test](test/counted_api_test.rb) for the complete callback.

## Can a shared limit silence the alarm?

A meter sends up to ten readings and raises an alarm if they add up
to 13 or more. Run the same seed twice after building the worker.

```sh
ruby --disable-gems worker.rb <<'END'
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":13,"shrink":false},"seed":275,"budget":1}
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":true,"fail_at":13,"shrink":false},"seed":275,"budget":1}
END
```

The first number in each tape tells you how many readings to expect.

| Limit | First tape | Total | Result |
| --- | --- | ---: | --- |
| Ten per reading | `[3, 7, 3, 3]` | 13 | Fail |
| Ten shared | `[3, 2, 1, 1]` | 4 | Pass |

Sharing gives each reading at most three units. Lower `fail_at` to
four to see both packets trigger the alarm. With shrinking off, the
runner keeps the packet that first triggered it.

## Why try a larger packet after reaching zero?

Suppose a meter must report a positive total. An empty packet already
breaks that rule. The shrinker still checks nearby counts. Watch the
first three probes by sending this line to the worker.

```json
{"seed":0,"budget":2,"program":{"kind":"counted-sum","lo":0,"hi":5,"sized":false,"fail_at":0,"fail_through":0,"shrink":true}}
```

| Draws | What the meter received | Verdict |
| --- | --- | --- |
| `[1, 4]` | One reading of four | Pass |
| `[5, 2, 3, 0, 4, 5]` | Five readings totaling fourteen | Pass |
| `[2]` | A count of two with no readings available | Interrupted |

Add `"multiple_of": 3` inside `program`. The first two totals now
get rejected. The third probe still runs out of readings. The final
tape stays `[0]`, the count followed by no readings.

## Which reading broke the silence?

A disconnected meter should report only zeros. The first packet to
break that rule contains a one and a zero. Can we drop either reading?

Send this request to the worker.

```json
{"seed":42,"budget":16,"program":{"kind":"counted-sum","lo":0,"hi":2,"sized":false,"fail_at":1,"shrink":true}}
```

The runner tries an empty packet. It passes. Keeping just the first
reading still exposes the signal, so the runner accepts `[1, 1]`.
The first one is the count. Replacing the remaining reading with
zero makes the test pass again.

Add `"fail_through": 1` inside `program`. The last probe, `[1, 2]`,
now passes. The smallest failure stays the same under both rules.

## Can seven shrink to one?

Try the worker request below on either Ruby frontend. Follow the
entries whose `accepted` field is true to see the two improvements.

```json
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":1,"shrink":true}}
```

| Readings | Tape | What changed |
| --- | --- | --- |
| 7, 3, 3 | `[3, 7, 3, 3]` | First signal |
| 7 | `[1, 7]` | Dropped the last two readings |
| 1 | `[1, 1]` | Lowered the remaining reading |

Why does `[7]` appear twice in the trace? Removing the count leaves
seven in the count position. Each attempt now asks for seven readings
and has none left. Both are interrupted. A single reading of seven
needs **two** choices, `[1, 7]`.
