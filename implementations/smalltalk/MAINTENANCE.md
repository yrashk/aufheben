# Maintenance

## Draw several values

Use `sample boolean: 0.25` for a biased Boolean. Calling a stream several
times advances its choices in order.

## Replay a recorded integer

Run this in the implementation directory with the Pharo environment below.

```sh
echo '{"op":"replay","program":{"kind":"integer","lo":-256,"hi":0,"fail_at":-129,"fail_through":-129},"blob":"AXicY2QAAi4mIFH/HwACZwGM"}' | ./worker.sh
```

The compressed tape contains −129. Both ends of the failure interval
are inclusive, so the final event says `fail`. Move both predicate bounds
to −130 and the same draw passes. Raising `lo` to −128 makes the choice
invalid and returns an error without a callback.

The reply uses an uncompressed tape with minimal signed bytes. Inspect
the same choice directly from a Playground with
`AufhebenIntegerTape decode: 'AAEAAAAACgIAAAB//w=='`.

## Read only the first two prices

A receipt records three prices in cents, 7, 128 and 255. The rule now
applies to the first two. Load [Aufheben.st](Aufheben.st) and inspect
this expression in a Playground.

```smalltalk
| prices total |
prices := AufhebenIntegerTape
    decode: 'AXicY2YAAi5GIMHOwMUEpBoYIPR/BgAJ1gGt'
    taking: 2.
total := prices sum.
{prices. total. total >= 135. AufhebenIntegerTape encodeAll: prices}
```

The prices are `#(7 128)`. They total `135`, so the comparison returns
`true`. Try a threshold of 136. The comparison changes but the shorter
recording stays `AAIAAAAACgEAAAAHAAoCAAAAgAA=`. The worker reports
one list draw and two integer choices. Set `taking:` to 3 to include
the third price and bring the total to 390.

## Can a shared limit silence the alarm?

A meter sends up to ten readings and raises an alarm if they add up
to 13 or more. Run the same seed twice after building the worker.

```sh
./worker.sh <<'END'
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

Send the request below to the worker. Look for the first failure
and the two attempts marked `"accepted": true`.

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

## Running the port

Tested on x86-64 Linux with Pharo 13.1.0 snapshot 471805b and VM
10.3.13. Set `PHARO` to the absolute path to the headless launcher
and `PHARO_IMAGE` to the image. In this directory run

```sh
./test.sh
./worker.sh
```

The [test script](test.sh) runs the examples and the [verifier](Verify.st).
Expect 739 histories, 25,261 callbacks, 198 failure replays and zero skips.
The [worker](worker.sh) waits for one JSON request per line. Press Ctrl-D
to finish. See [run.sh](run.sh) for the module load order.

The basic block runner returns the first failure. Use the shrinkers
above for integer intervals, linear maps and variable-length lists of
digits starting at zero. Pairs of digits also support fixed length. Other fixed lengths, signed list shrinking and
arbitrary changes to a generator during shrinking are still open.

## Callback recording

Run `./run.sh CallbackTests.st` for the recorded predicate tests. The
capture API records integers, Booleans and branches before applying a
projection. Replay rebuilds the input, checks the consumed prefix and
returns the current predicate's Boolean. The compressed recording
rules are shared with the branch runner. An arbitrary block is not
automatically shrunk. Use the scalar reducer for a bounded integer.

`./test.sh` exposed that the counted reducer read a missing kind field
even though generation accepts an omitted kind. Both lookups now use
the same counted default. The suite passed 739 histories, 25,261
callbacks and 198 replays with no skips.
