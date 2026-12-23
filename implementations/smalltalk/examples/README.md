# More examples

## Shrink a reading after changing units

Imagine a sensor that reports `7 − 2x` for a raw reading `x`. You suspect
the display can reach −13 or below. Which reading first breaks the limit?
Which one is simplest to reproduce?

Load [ScalarShrink.st](../ScalarShrink.st) after [Aufheben.st](../Aufheben.st).
Evaluate the whole block and inspect the last expression.

```smalltalk
| check response |
check := [:budget |
    AufhebenScalarShrink seed: 42 cases: budget from: -100 to: 100
        map: [:x | 7 - (2 * x)]
        judge: [:v | v <= -13 ifTrue: [#fail] ifFalse: [#pass]]
        suppressFilter: false].
response := check value: 3.
response at: 'result'
```

| Draw | Raw reading | Display | Outcome |
| --- | ---: | ---: | --- |
| 1 | 0 | 7 | Pass |
| 2 | −51 | 109 | Pass |
| 3 | 61 | −115 | Fail |

Try `check value: 2`. The run ends one reading too early. With three
draws the shrinker gets to work. It accepts −51, −19, −15 and finally
**−13**. Replace the last expression with this one to see what was saved.

```smalltalk
AufhebenIntegerTape decode: ((response at: 'result') at: 'blob')
```

You get **10**. The tape stores the raw choice, so you can change the
calibration or the limit and try the same reading again.

## Why would a shrinker make a number bigger?

Load [ListGeneration.st](../ListGeneration.st) and then [ListShrink.st](../ListShrink.st) after the files above. Claim that
every list of up to six digits adds up to less than seven.

```smalltalk
| response |
response := AufhebenListShrink seed: 42 cases: 32 upTo: 9 maximum: 6
    check: [:xs | (xs inject: 0 into: [:sum :x | sum + x]) < 7].
((response at: 'trace') select: [:event | event at: 'accepted' ifAbsent: [false]])
    collect: [:event | (event at: 'draws') first]
```

The first failure is `#(4 4 2 6 0 5)`. Inspect the last three accepted
changes. At `#(2 5)` deleting either digit makes the property pass.
Moving two units to the right gives `#(0 7)`. Now the zero can go.
The single digit **7** tells you exactly where the claim breaks.

## Can two different failures shrink to the same pair?

Roll two digits. The first rule flags a total of ten or more. The second
flags only ten or eleven. With the same seed, how many rolls do you
need to see each failure?

Use the same files as in the list example. Inspect the two results.

```smalltalk
| roll |
roll := [:limit |
    AufhebenListShrink seed: 0 cases: 6 pairUpTo: 9
        check: [:digits | (digits sum between: 10 and: limit) not]].
{roll value: 18. roll value: 11}
```

The first four totals are 0, 9, 8 and 8. Then the searches part ways.

| Rule | First failure | Accepted pairs |
| --- | --- | --- |
| 10 to 18 | Roll 5 gives `#(6 7)` | `#(3 7)` → `#(1 9)` |
| 10 to 11 | Roll 6 gives `#(8 3)` | `#(3 8)` → `#(2 8)` → `#(1 9)` |

Both finish at **one and nine**. A zero in the first position would
require ten in the second, which is outside the generator. Try changing
`cases: 6` to `cases: 5`. Only the wider rule will find a failure.

## Pick a character from a custom alphabet

For a printed label, allow decimal digits plus a slash and a capital A.
Leave out 3. Load [ByteGeneration.st](../ByteGeneration.st) and
[Characters.st](../Characters.st) after [Aufheben.st](../Aufheben.st).

```smalltalk
| draw |
draw := AufhebenCharacters program: (Dictionary newFrom: {
    'codec' -> 'ascii'. 'min_codepoint' -> 48. 'max_codepoint' -> 57.
    'include_characters' -> 'AA/0'. 'exclude_characters' -> '3'}).
Aufheben seed: 42 cases: 64 draw: draw
    check: [:s | '/012456789A' includes: s first]
```

Expect `nil`. The repeated A and the extra zero each count once.
Remove the slash from the check to see a one-character counterexample.

## Share a budget between readings

Suppose a sensor can spend twelve units per cycle. The first draw says
how many readings to take. If it asks for three, each reading may use
up to four units. What if it asks for five? Integer division leaves
two units per reading and two units unused.

Load the files in [run.sh](../run.sh) in order. The count is the first
entry in the array. Sum the remaining entries to check the budget.

```smalltalk
Aufheben seed: 42 cases: 16
    draw: (AufhebenCounted upTo: 12 sized: true)
    check: [:xs |
        xs first = (xs size - 1) and: [
            (xs allButFirst inject: 0 into: [:sum :x | sum + x]) <= 12]]
```

Expect `nil`. The empty case is `#(0)`. The second case is
`#(3 1 2 4)`, three readings using seven units. Change `sized: true`
to `sized: false` to give each reading its own limit of twelve.
Now the total can exceed the budget.

## When is a reading a count?

Read the same four saved choices twice. First treat them as a list,
then use the first value as a count.

```smalltalk
| saved p result |
saved := AufhebenIntegerTape encodeAll: #(2 1 5 10).
p := Dictionary newFrom: {
    'kind' -> 'counted'. 'lo' -> 0. 'hi' -> 10.
    'sized' -> true. 'fail_at' -> 2}.
result := AufhebenProtocol replayCounted: p blob: saved.
{AufhebenIntegerTape decode: saved taking: 4.
 (result at: 'event') at: 'draws'.
 AufhebenIntegerTape decode: (result at: 'blob') taking: 3}
```

Expect `#(#(2 1 5 10) #(2 1 5) #(2 1 5))`. The two readings are
one and five. Ten disappears from the new recording because the
callback never asked for it. Change the budget to nine and the second
reading becomes invalid. The largest allowed value is now four.

## Give a child its own stream

Use a branch when one part of a generator needs a variable number of
draws without changing what the parent will draw next.

```smalltalk
| root child |
root := (AufhebenStream seed: 42) child.
child := root branch.
{child integerFrom: 0 to: 12.
 child boolean: 0.5.
 root integerFrom: 0 to: 12}
```

Expect `#(2 false 6)`. Insert `child integerFrom: 0 to: 12.` just
before the opening brace. The child advances. The parent's final
reading stays at six. Creating the branch itself consumes four random
words from this parent.

## Draw a nested tuple

Supply one block per field. Each receives the same case. Here the first
flag is forced and the second field is a pair.

```smalltalk
| pair |
pair := {[:c | c boolean: 0.5]. [:c | c boolean: 0.25]}.
Aufheben seed: 1465061 cases: 10
    draw: [:sample | sample tuple: {
        [:c | c boolean: 1.0].
        [:c | c tuple: pair]}]
    check: [:fields | fields first and: [fields second size = 2]]
```

For a fixed Boolean layout, use an `AufhebenBooleanProduct` so that
repeated spans can be copied after ten successful callbacks.

```smalltalk
Aufheben seed: 1 cases: 32
    draw: (AufhebenBooleanProduct probabilities: #((0.5 0.0) (0.5 1.0)))
    check: [:pairs | pairs first second not and: [pairs second second]]
```

Nested arrays preserve the field boundaries. The example checks that
the last flag of each pair keeps its forced value when copied.

For mixed tuples, use an `AufhebenProduct` with probabilities and
integer intervals. Use nonempty intervals with integer endpoints
and unit steps.

```smalltalk
Aufheben seed: 1 cases: 32
    draw: (AufhebenProduct fields: {{0.5. -5 to: -3}. {0.5. 8 to: 10}})
    check: [:pairs | pairs second second between: 8 and: 10]
```

## Turn two digits into an even and an odd number

Use `->` to associate a range with a block. Each field draws a digit from
0 through 9, then applies its block. The property checks both results.

```smalltalk
| digit even odd |
digit := 0 to: 9.
even := digit -> [:n | n * 2].
odd := digit -> [:n | n * 2 + 1].
Aufheben seed: 0 cases: 11
    draw: (AufhebenProduct fields: {even. odd})
    check: [:pair |
        Stdio stdout nextPutAll: pair printString; lf.
        pair first even and: [pair last odd]]
```

The last two lines are `#(10 7)` and `#(10 11)`. The runner starts with
digits 5 and 3, then tries 5 in both positions. The second block still adds
one, so its result stays odd. Remove `+ 1` and the property returns the
counterexample `#(0 0)` on its first call.

## Draw a third integer between the first two

`AufhebenDependent` draws two endpoints from the same interval. Their
order can vary. This property checks that the third value lies between
them, including both endpoints.

```smalltalk
Aufheben seed: 0 cases: 12
    draw: (AufhebenDependent from: -100 to: 94)
    check: [:triple |
        triple third
            between: (triple first min: triple second)
            and: (triple first max: triple second)]
```

The tenth triple is `#(7 -27 3)`. The next case copies −27 onto the
first endpoint, so only −27 is possible for the third draw. The result
is `#(-27 -27 -27)`. The next copy uses the original 7 for both
endpoints and produces `#(7 7 7)`.

## Why does a replay of one fail a limit of one?

The saved number is exactly halfway between 1 and the next larger
binary32 value. At width 32 the callback sees 1. The recording keeps
the more precise number so that replay can check it against a new limit.

Load [FloatGeneration.st](../FloatGeneration.st) after [Aufheben.st](../Aufheben.st).

```smalltalk
| program reply event |
program := Dictionary newFrom: {'kind' -> 'float'. 'width' -> 32}.
reply := AufhebenFloatGeneration new
    replay: 'AAEAAAACAAAAEAAA8D8=' program: program.
event := reply at: 'event'.
{(event at: 'draws') first second.
 ((event at: 'choice_nodes') first at: 'value') asIEEE64BitWord}
```

Expect the displayed bits `3ff0000000000000` and the original word
`16r3FF0000010000000`. Add `program at: 'hi' put: 1.0.` before replay.
The original value is slightly above one, so replay rejects it before
the callback runs.

## When does a stop become a required item?

A receipt has space for three items. It records a seven-cent charge and
a two-cent refund, each preceded by a stop. Inspect the result of this
expression in a Playground to see how changing the minimum changes the
prices you read.

```smalltalk
| receipt |
receipt := 'AAUAAAABAAAKAQAAAAcBAAAKAQAAAP4BAA=='.
#(0 1 2) collect: [:minimum | | replay |
    replay := AufhebenIntegerTape replayList: receipt
        minimum: minimum maximum: 3 from: -9 to: 9.
    {replay first. replay second size}]
```

The first result pairs an empty list with one choice, the stop. The next
pairs `#(7)` with three choices. Requiring two items gives `#(7 -2)`
and five choices. Each required item turns a saved stop into a
continuation. The first optional stop ends the list.

Use `AufhebenIntegerTape encodeAll: replay first withMarkers: true`
inside the block to save the decisions made during replay.

## When does compression pay off?

Try both powers of two in a Pharo Playground. Inspect the first byte of
each saved recording. A zero means raw bytes and a one means zlib.

```smalltalk
#(48 56) collect: [:bit | | saved |
    saved := AufhebenIntegerTape encode: 1 << bit.
    saved base64Decoded first]
```

You get `#(0 1)`. For 2⁴⁸, both forms need 17 bytes before the envelope
flag. A tie keeps the raw bytes. Shifting left another eight bits adds a
zero byte to the raw body. The compressed form still takes 17 bytes and
wins by one. To inspect the integers again, replace the last line with
`AufhebenIntegerTape decode: saved]`.

See the [runnable checks](../Tests.st) for the exact strings, the switch to
dynamic codes at 48 bytes and a 999-byte gap between the starts of two
identical patterns.

## How far back can a recording copy?

Imagine writing the eleven letters `ABCDEFGHIJK` twice, with the second
copy starting 4,050 bytes after the first. The entire recording, including
the integer header, takes 4,096 bytes before compression. The writer can
replace the second occurrence with a pointer back to the first.

Load `Aufheben.st` and evaluate this expression in a Playground.

```smalltalk
91020243411355680035258945 in: [:marker | | x saved |
    x := marker + (marker << 32400) + (1 << 32680).
    saved := AufhebenIntegerTape encode: x.
    Stdio stdout nextPutAll: {
        saved size.
        (AufhebenIntegerTape decode: saved) = x.
        saved = 'AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW'
    } printString; lf].
```

Expect `#(72 true true)` on standard output. The 72 characters are the
Base64 recording. The first Boolean checks the number and the second
compares the saved bytes with the pinned Rust writer. Change `32400` to
`32392` to move the second copy one byte closer. The number should still
round-trip but the last comparison should now be false.

## Which prices belong to the receipt?

The cashier scans two prices. The last choice on the tape belongs to a
longer receipt. Run this in a Playground with the package loaded.

```smalltalk
| rule result |
rule := Dictionary newFrom: {'kind' -> 'counted-sum'. 'lo' -> 0.
    'hi' -> 8. 'sized' -> true. 'fail_at' -> 7}.
result := AufhebenProtocol replayCounted: rule
    blob: 'AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=='.
result at: 'event'
```

The event records `#(2 3 4)` and fails at seven. Raise the threshold to
eight and it passes. Only the two prices contribute to the bill.
