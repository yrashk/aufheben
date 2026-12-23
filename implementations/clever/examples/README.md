# More examples

## Find and shrink a failure

Use `Integers(lo,hi,scale,offset)` to draw an integer and test
`scale*x + offset`. The callback returns `true` for a failure, `false` for
a pass or `null` to reject a draw. Here the predicate fails at 17.
The smallest failing raw choice is 8. Raising the threshold to 18
repairs the counterexample.

```clever
fun shrinkExample(): Bool {
    val g = Integers(0,20,2,1)
    val r = g.check(42,128,false) { y -> y >= 17 } ?: return false
    val x = r.failure ?: return false
    x == 8 && g.replay(rawBlob(x)) { y -> y >= 17 } && !g.replay(rawBlob(x)) { y -> y >= 18 }
}
law affineShrink(): shrinkExample()
```

The arguments to `check` are the seed, valid-case budget and whether to
suppress the filter health check. An unsupported configuration or a
non-reproducible failure returns `null`. A report retains all callbacks
in `trace`. Its optional `failure` is the minimized raw choice. Use
`canonicalBlob` to serialize the choice for another run.

```sh
clever test worker.clvr --law affineShrink --n 12 --seed 42
clever test worker.clvr --law shortCompression --n 12 --seed 42
```

## Replay an affine failure

The tape records the choice 8. The map `2*x + 1` turns that into
17 for the callback. Raising the threshold to 18 makes the old
counterexample pass.

```clever
fun repaired(): Bool {
    val g = Integers(0,20,2,1)
    val blob = rawBlob(8)
    g.replay(blob) { y -> y >= 17 } && !g.replay(blob) { y -> y >= 18 }
}
law affineReplay(): repaired()
```

Run both replay laws from the package directory.

```sh
clever test worker.clvr --law affineReplay --n 12 --seed 42
clever test worker.clvr --law signedTape --n 12 --seed 42
```

The affine example passed. The signed tape law checked 248 inputs.
`Integers.replay` returns true only if the recorded choice is valid
and still fails. Use `Integers.inspect` to get the choice and the
mapped value independently of the predicate.

## Check dependent bounds

The first two choices are independent integers in the original domain.
The third must stay between them, even if the runner copies a previous
choice and the interval collapses. The small domain and 24 callbacks
exercise the copy attempts that start after ten valid cases.

```clever
fun betweenParents(seed: U64): Bool {
    val g = Series(Shape.Dependent,-3,3,0,0,1)
    val run = g.generate(seed,24,false) ?: return false
    for (i in 0u64 until run.rows.len) {
        val xs = run.rows[i].words.share()
        if (xs.len != 3) { return false }
        if (xs[2] < xs[0] && xs[2] < xs[1]) { return false }
        if (xs[2] > xs[0] && xs[2] > xs[1]) { return false }
    }
    run.rows.len == 24
}
law dependentBounds(seed: U64): betweenParents(seed)
```

Use `Shape.Numbers` or `Shape.Flags` for lists, `Shape.FlatMap` for an
integer followed by that many Booleans, and `Shape.Filter` for a
bounded integer excluding multiples of the divisor. The raw choices
remain in `Row.words` even when a filter only returns its last draw.
For permutations, subsequences and dictionaries, `Series.positions`
converts each choice among the remaining positions into an index in
the original population. Equal values can occupy different positions.

## Does a minus sign cost a byte?

Compare 10¹⁰²³ with −10¹⁰²³. On the wire the positive number takes 1,024
decimal characters. The minus sign adds one character. In a saved test
both numbers fit in 425 signed bytes. Add the ten bytes that describe the
choice and each recording has a 435-byte body before compression.

Look for `clever 16`. Each case must replay twice, once from raw bytes
and once from compressed bytes. An error means the worker rejected a
request. An envelope difference means both forms produced the right
choices but saving them again changed the recording.

## Replay an integer list

The saved choices encode a variable list containing 1 and 3. Its sum
fails a threshold of four. Changing the threshold to five makes
the original example pass.

```clever
fun listPredicates(): Bool {
    val g = Series(Shape.Numbers,0,9,1,3,1)
    val blob = "AAUAAAABAQAKAQAAAAEBAQAKAQAAAAMBAA=="
    val row = g.inspectList(blob) ?: return false
    if ((decodeTape(g.listBlob(row)) ?: return false) != (decodeTape(blob) ?: return false)) { return false }
    val fails = g.replayList(blob) { xs -> xs.len == 2 && xs[0]+xs[1] >= 4 }
    fails && !g.replayList(blob) { xs -> xs.len == 2 && xs[0]+xs[1] >= 5 }
}
law listReplay(): listPredicates()
```

The `forcedListMarkers` law checks replay at both length bounds
(F220). Before the minimum, the list must continue. At the maximum it
must stop even when the tape ends immediately after the last element.
A supplied forced slot consumes one record, including a nested stream,
and the output contains the canonical Boolean. Between those bounds a
missing or non-Boolean marker invalidates the tape.

For a counted sequence, the first draw is the count. It selects the
number of elements that follow. Here a count of two gives each
element an upper bound of 8 / 2. Lowering the original bound to
seven makes the first element, four, invalid.

```clever
fun countedBounds(): Bool {
    val blob = "AAMAAAAACgEAAAACAAoBAAAABAAKAQAAAAE="
    val g = Series(Shape.SizedCounted,0,8,0,0,1)
    val narrowed = g.copy(hi = 7)
    val fails = g.replayList(blob) { xs -> xs.len == 3 && xs[0] == 2 && xs[1] == 4 }
    fails && narrowed.inspectList(blob) == null
}
law countedReplay(): countedBounds()
```

Both kinds accept at most 1,024 elements. Use `inspectList` to read a
compatible tape and `replayList` to require a failing predicate.
The worker returns the final event and a tape containing only the
consumed choices. The counted writer compares compressed and raw
envelopes and keeps the shorter one.

### Generate and shrink a count

A sized sequence with maximum 10 and count three has three elements
between zero and three. The first entry in the failure is the count.
The remaining entries are the elements. This callback fails at length
three or greater. Return `null` to reject a count.

```clever
fun atLeastThree(): Bool {
    val g = Series(Shape.SizedCounted,0,10,0,0,1)
    val r = g.checkCount(42,80,false) { n -> n >= 3 } ?: return false
    r.failure == countZeros(3) && r.trace.len == 204
}
law minimumThree(): atLeastThree()
```

## Unicode and binary data

The alphabet below has two distinct scalar values. The emoji takes four
UTF-8 bytes but counts as one element. Each of the five generated strings
must survive replay with the original sequence of scalar values.

```clever
fun unicodeRoundTrip(seed: U64): Bool {
    val g = sized(false,1,6,1,0,1114111,"🙂é🙂","") ?: return false
    val rows = g.generate(seed,5)
    for (i in 0u64 until rows.len) {
        val xs = rows[i].share()
        val blob = g.blob(xs) ?: return false
        val back = g.inspect(blob) ?: return false
        if (xs != back || back.len < 1 || back.len > 6) { return false }
        for (j in 0u64 until back.len) {
            if (back[j] != 233 && back[j] != 128578) { return false }
        }
    }
    true
}
law unicodeChoices(seed: U64): unicodeRoundTrip(seed)
```

```sh
clever test worker.clvr --law unicodeChoices --n 12 --seed 42
clever test worker.clvr --law sizedControls --n 12 --seed 42
```

For binary values use `sized(true,1,8,0,0,0,"","")` to draw one through
eight octets. For unrestricted text use `sized(false,1,8,0,1114111,1114111,"","")`.
The arguments after the sizes specify the inclusive range, codec ceiling,
additional characters and exclusions. A reversed range uses only the
explicit inclusions. The sampler supports up to 1,024 elements and 2,048
combined inclusion and exclusion entries. Replay requires exactly one
choice except for an empty text alphabet, which consumes no choices.

## Clone a test case

`Plan.sample` creates independent child streams. A child keeps its own
position when a parent or sibling draws a value. `Plan.check` accepts a
Boolean failure predicate on the ordered choices. Boolean choices enter
the predicate as zero or one. The native law in [worker.clvr](../worker.clvr)
checks tape round trips and changes the predicate to make the failure pass.

```clever
fun branchRoundTrip(seed: U64): Bool {
    val lo = fromMachine(-100)
    val hi = fromMachine(100)
    var steps = Buf<Branch>()
    steps.push(Branch(Action.Clone,0,1,wide(lo,hi)))
    steps.push(Branch(Action.Number,1,0,wide(lo,hi)))
    steps.push(Branch(Action.Clone,1,2,wide(lo,hi)))
    steps.push(Branch(Action.Flag,0,1,wide(lo,hi)))
    steps.push(Branch(Action.Number,2,2,wide(lo,hi)))
    steps.push(Branch(Action.Number,1,3,wide(lo,hi)))
    val g = Plan(steps,4,Buf<Buf<U64>>())
    var root = stream(seed)
    val values = g.sample(root.child(false)) ?: return false
    val blob = g.blob(values)
    val restored = g.inspect(blob) ?: return false
    g.values(values) == g.values(restored) && g.blob(restored) == blob &&
        branchFails(restored,fromMachine(-300),fromMachine(301),true) &&
        !branchFails(restored,fromMachine(302),fromMachine(302),false)
}
law childReplay(seed: U64): branchRoundTrip(seed)
```

```sh
clever test worker.clvr --law childReplay --n 12 --seed 42
```

### Shrink two child draws

The `pairShrink` law fails when the sum reaches 17. At seed 42 with a
budget of 32 it checks three schedules. Each case replays the final tape
and passes after the threshold increases to 18.

| Schedule | Minimum in callback order | Callbacks |
| --- | --- | ---: |
| Two draws from one child | 0, 17 | 82 |
| Two siblings drawn in reverse creation order | 17, 0 | 129 |
| Two draws from a grandchild with the second capped at 9 | 8, 9 | 167 |

## Addresses and UUIDs

The first 12 hex digits of a version 4 UUID come from the raw high
word. The next digit must be 4. The first digit of the low word must
be 8, 9, a or b. This law checks the formatted digits and verifies
that both raw choices were recorded.

```clever
fun versionFour(seed: U64): Bool {
    var root = stream(seed)
    var child = root.child(false)
    val trial = child.uuid(4,false) ?: return false
    val bytes = trial.value.share().utf8
    bytes.len == 32 && bytes[12] == 52u8 && (bytes[16] == 56u8 || bytes[16] == 57u8 ||
        bytes[16] == 97u8 || bytes[16] == 98u8) && trial.nodes.len == 2
}
law uuidVersionFour(seed: U64): versionFour(seed)
```

Call these methods on a child case. Each trial has a formatted `value`
and a list of serialized choice `nodes`.

| Method | Result |
| --- | --- |
| `ipv4()` | Four dotted octets, including special-use networks |
| `ipv4Network(base,prefix)` | A dotted address in an aligned network. Invalid arguments return `null`. |
| `ipv6(mixed)` | 32 lowercase hex digits, or a dotted IPv4 address when mixed generation selects IPv4 |
| `uuid(version,allowNil)` | 32 lowercase hex digits. Use 0 for arbitrary UUIDs or 1 through 5 for a fixed version. Only version 0 permits nil. Invalid settings return `null`. |

## Keep the binary64 choice when drawing a binary32 value

A trial stores two IEEE bit patterns as unsigned words. `raw` is the
binary64 choice on the tape. `value` gives the public result widened to
binary64. Recover the number with `F64.fromBits(trial.value)`. Checking
the words catches sign changes at zero and altered NaN payloads.

```clever
fun floatRoundTrip(seed: U64): Bool {
    var root = stream(seed)
    val inf = F64.fromBits(INF64)
    for (i in 1u64 until 3u64) {
        val domain = floats(32*i,-inf,inf) ?: return false
        val t = domain.drawFloat(root,false)
        val replay = domain.inspectFloat(t.blob()) ?: return false
        if (replay.raw != t.raw || replay.value != t.value) { return false }
    }
    true
}
law floatTape(seed: U64): floatRoundTrip(seed)
```

The worker accepts `lo_open` and `hi_open` on the corresponding finite
endpoints. This example draws the smallest positive binary32 value.
Excluding negative zero also excludes positive zero.

```json
{"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":1.401298464324817e-45},"seed":42,"budget":1}
```

## Keep the same recording after replay

Read the first 50 numbers of a 93-item recording. The new list has fewer
items, yet its compression header needs an extra step. The longest code
in that header would take eight bits. Clever adjusts the code lengths
to fit the seven-bit limit.

The [limitedHeader law](../worker.clvr) uses a shorter example with 36 numbers.
It reads a saved list, writes a new recording and compares every byte.

```sh
clever test worker.clvr --law limitedHeader --n 1
```

Expect one passing law. Checking only that the list decodes would miss
a change to the compressed bytes.

## How far back can a recording copy?

Imagine writing the eleven letters `ABCDEFGHIJK` twice, with the second
copy starting 4,050 bytes after the first. The entire recording, including
the integer header, takes 4,096 bytes before compression. The writer can
replace the second occurrence with a pointer back to the first.

Run the [distantCopy law](../worker.clvr) from the package directory.

```sh
clever test worker.clvr --law distantCopy --seed 42 --n 1
```

Expect one passing law. The example decodes the original 72-character
recording, checks the body length and writes it again. Saving the body
uncompressed would preserve the number but fail the last comparison.
