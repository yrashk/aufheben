# More examples

## Did eleven cases really pass?

<!-- example:partial-budget:2 -->

### Motivation

The packing rule applies only to full crates of a thousand items. If a generator spends most attempts on partial crates, a successful run can conceal how little valid input it exercised.

### The property

Draw one to a thousand items. For full crates only, converting to crates and back should preserve the count. The input range deliberately has a single qualifying value.

### Implementation

Open [examples/quota.dart](quota.dart) after completing setup in the manual.

```dart
import '../lib/hegel.dart';

void main() {
  final result = checkFiltered(
    (tc) {
      final items = tc.integer(1, 1000);
      // A partial crate is outside the domain. Returning false would fail the test.
      if (items % 1000 != 0) return null;
      return (items ~/ 1000) * 1000 == items;
    },
    seed: 7,
    cases: 11,
    suppressFilter: true,
  );
  print(
    '${result.status} after ${result.passed} valid and ${result.rejected} rejected',
  );
}
```

### Run it

```sh
dart examples/quota.dart
```

Expect `pass after 2 valid and 659 rejected`. The eleven requested cases are a goal. Only two complete crates reached the check.

### Break it

Replace `return null` with `return false` and rerun. Expect `fail after 0 valid and 0 rejected`. Restore `null`.

### Understand the result

A false verdict supplies a counterexample. A null verdict asks for another input. Turning off the early health check leaves a second limit of 458 rejections plus 100 per valid input. The next rejection after 658 ends this search.

### Explore further

Turn `suppressFilter` off. Why does the run stop at 50 rejected inputs before seeing a full crate? Try generating the crate count directly to remove rejections.

## Using the runner

`check` calls the property once per case and stops on the first false
result. A null return means all cases passed. Use the same seed, case
count and draw order to repeat the run. With only one case the runner
starts randomly. A larger budget starts with the simplest legal values.

| Draw | Range |
| --- | --- |
| `tc.boolean()` | False or true with equal probability |
| `tc.boolean(p)` | Probability of true from 0 through 1 |
| `tc.integer(lo, hi)` | Inclusive Dart `int` bounds |
| `tc.bigInteger(lo, hi)` | Inclusive, arbitrary-size `BigInt` bounds |
| `tc.ipv4()` | Dotted decimal, optionally restricted with `base` and `prefix` |
| `tc.ipv6()` | 32 hexadecimal digits, or either family with `mixed: true` |
| `tc.floating()` | Binary64 by default, or binary32 with `width: 32` |
| `tc.uuid()` | 32 hexadecimal digits, optionally set `version` from 1 to 5 |

For example, `tc.boolean(0.25)` is true with probability one quarter.
At 0 and 1 the result is forced and the next draw uses the same random
word it would have seen without that call. A tiny positive probability
still consumes a word even when its 64-bit threshold rounds down to zero.

The runner records failing choices. You can replay a single float, an
integer, a tuple of integer fields or a list of integers. General
replay and shrinking remain open. Use the native Dart VM
for its 64-bit integer operations.

## Draw a pair

Both calls use the same test case. The first value is always true. Because
that draw is forced, the second value is exactly what a fair draw alone
would have returned for this seed.

```dart
check((tc) {
  final pair = (tc.boolean(1), tc.boolean());
  return pair.$1;
}, seed: 42, cases: 8);
```

## Keep pairs together

Pass a nested list of probabilities to `checkBooleans`. Each inner list
describes a pair, and each zero forces its field to false.

```dart
checkBooleans([[.5, 0], [.5, 0]], (pairs, tc) {
  print(pairs);
  return true;
}, seed: 1465921, cases: 11);
```

The last line is `[[false, false], [true, false]]`. Flatten the shape to
`[.5, 0, .5, 0]` and the first ten cases keep the same values. The next
case can change because the engine can only copy pairs when it knows
where each pair starts and ends. The callback can inspect the individual
choices through `tc.choices`.

## Give each pair its own range

Use a record for inclusive integer bounds and a number for a probability.
Try this inside `main` and watch the last two lines.

```dart
checkProduct([[.5, (33, 36)], [.5, (65, 68)]], (pairs, tc) {
  print(pairs);
  return true;
}, seed: 1, cases: 11);
```

The tenth case is `[[false, 35], [true, 68]]`. Next the runner tries
copying the first pair into the second. The flag fits, but 35 falls
outside 65–68. The runner takes one step from the simplest legal value
toward the interior, so you see `[[false, 35], [false, 66]]`. Try
`(-68, -65)` for the second range and the last number becomes −66.

## Turn two digits into an even and an odd number

Run [examples/mapped.dart](mapped.dart) with `dart examples/mapped.dart`. Both fields draw a
digit from 0 through 9. One doubles it, the other doubles it and adds one.
The property checks that the first result is even and the second odd.

```dart
import '../lib/hegel.dart';

void main() {
  final digit = (BigInt.zero, BigInt.from(9));
  final even = MappedInteger(digit, (n) => n * BigInt.two);
  final odd = MappedInteger(digit, (n) => n * BigInt.two + BigInt.one);
  checkProduct(
    [even, odd],
    (row, tc) {
      final raw = tc.choices.map((node) => node['value']).toList();
      print('$raw -> $row');
      return (row.first as BigInt).isEven && (row.last as BigInt).isOdd;
    },
    seed: 0,
    cases: 11,
  );
}
```

Watch the final two lines. On the left you see the original digits. On the
right you see what the property receives.

```text
[5, 3] -> [10, 7]
[5, 5] -> [10, 11]
```

The runner copied the first digit into the second field. The second field
still applied its own rule, so the property passed. Try removing
`+ BigInt.one` to make it fail on the first case.

## Inspect a UUID before and after formatting

Run [this property](addresses.dart) with `dart examples/addresses.dart`. It checks
the version digit and the two high bits of the variant digit.

```dart
import '../lib/hegel.dart';

void main() {
  check(
    (tc) {
      final id = tc.uuid(version: 4);
      print(id);
      return id[12] == '4' && '89ab'.contains(id[16]);
    },
    seed: 1,
    cases: 11,
  );
}
```

The last line is `0000000000004800800000000000001f`. The two integers
in `tc.choices` are still 2048 and 31. Only the formatted result carries
the version and variant bits. Remove `version: 4` and change the assertion
to `id != '0' * 32` to check the default nonzero result. Use
`tc.uuid(allowNil: true)` to let the runner try an all-zero UUID.

For a network, try `tc.ipv4(base: 0xc0000200, prefix: 24)`. Every address
starts with `192.0.2.` and the last byte can be 0 or 255. The base must
have all host bits clear.

## Leave exactly one float between the bounds

Near 1, consecutive binary32 numbers are spaced 1/8388608 apart. Move
two steps to the right and exclude both endpoints. Which number remains?

Run [the interval example](interval.dart) with `dart examples/interval.dart`.

```dart
import '../lib/hegel.dart';

void main() {
  final failure = check(
    (tc) {
      final x = tc.floating(
        width: 32,
        low: 1,
        high: 1 + 2 / 8388608,
        excludeLow: true,
        excludeHigh: true,
      );
      return x == 1 + 1 / 8388608;
    },
    seed: 42,
    cases: 24,
  );
  print(failure?.choices ?? 'Passed');
}
```

You should see `Passed`. Change the width to 64. Many more numbers now
fit, and the first case shows a counterexample. Inspect `tc.choices` for
the original binary64 value. The callback sees the result after conversion
to the requested precision.

## Why did a float round down?

Run [examples/replay.dart](replay.dart) with `dart examples/replay.dart`. Put a number exactly
halfway between 1 and the next binary32 value on the tape.

```dart
import '../lib/hegel.dart';

void main() {
  final halfway = 1 + 1 / 16777216;
  final (value, tc) = replayFloat(halfway, width: 32);
  print(value);
  print(tc.choices.single['value']);
}
```

The property sees `1.0`. At a tie, binary32 picks the neighbor with an
even last bit. The recording keeps `1.0000000596046448`, the original
binary64 choice. Change the width to 64 and both lines agree.

Try adding `low: 1, excludeLow: true` at width 32. The next allowed
number is now above the recorded choice, so replay throws an
`ArgumentError`. This check happens before rounding.

## Pick a meeting time between two hours

Imagine two people each suggest an hour. Pick a time between their
suggestions, including either endpoint. They might suggest the same hour
or give their answers in reverse order.

Run [examples/between.dart](between.dart) with `dart examples/between.dart`.

```dart
import '../lib/hegel.dart';

void main() {
  final hour = (BigInt.zero, BigInt.from(23));
  final failure = checkProduct(
    [hour, hour, const BetweenPrevious()],
    (values, tc) {
      final [a, b, meeting] = values.cast<BigInt>();
      return a <= meeting && meeting <= b || b <= meeting && meeting <= a;
    },
    seed: 42,
    cases: 32,
  );
  print(failure?.choices ?? 'Passed');
}
```

You should see `Passed`. Replace every `<=` with `<`. The very first case
chooses midnight twice. The third choice has bounds `0..0`, so the only
legal meeting time is midnight too.

`BetweenPrevious()` uses the preceding two `BigInt` choices, even when
they came from a nested list. Use `BigInt` for both endpoints so hours
and much larger values follow the same rules.

## Move a range without changing its width

Imagine a row of 257 seats with very large seat numbers. Move the
first seat from 2²⁰⁰ to 2⁵⁰⁰. Does the same seed pick the same positions?

Run [examples/offsets.dart](offsets.dart) with `dart examples/offsets.dart`.

```dart
import '../lib/hegel.dart';

List<BigInt> offsets(int bits) {
  final start = BigInt.one << bits;
  final seen = <BigInt>[];
  check(
    (tc) {
      final value = tc.bigInteger(start, start + BigInt.from(256));
      seen.add(value - start);
      return true;
    },
    seed: 688,
    cases: 12,
  );
  return seen;
}

void main() {
  print(offsets(200));
  print(offsets(500));
}
```

Both lines start with `[0, 132, 105, 50]`. Subtracting the first seat
number lets you compare positions directly. Both ranges sit beyond the
sampler's preferred powers of two. Try changing 200 to 3. The smaller
range uses a different sampling algorithm, so the sequences can differ.

Keep the endpoints as `BigInt` throughout. Converting either large
range to `double` would make the first and last seat indistinguishable.

## Replay one integer after changing the property

Run [examples/recorded.dart](recorded.dart) with `dart examples/recorded.dart`. Save the
second position in a three-value range, then try two failure thresholds.

```dart
import '../lib/hegel.dart';

void main() {
  final start = BigInt.one << 160;
  final blob = integerBlob(start + BigInt.one);
  final (value, _) = replayInteger(blob, start, start + BigInt.two);
  print(value - start);
  print(value >= start + BigInt.one);
  print(value >= start + BigInt.two);
}
```

The output is `1`, `true`, then `false`. Raising the threshold by one
makes the failure disappear. The recorded value is still legal.

Now replace the last argument of `replayInteger` with `start`. Replay
throws an `ArgumentError` before either comparison runs. The new
interval leaves no room for the recorded choice.

## Change a formula on a saved pair

A property failed on the prices 5 and 3. Each price was twice a quantity
plus one. What happens if we replace the rule with a discount of two
per item from a starting price of two?

Run `dart examples/pair_replay.dart` from this directory. The [example](pair_replay.dart)
uses the original recording and gives each choice the same inclusive range.

```dart
const blob = 'AAIAAAAACgEAAAACAAoBAAAAAQ==';
final range = (BigInt.from(-9), BigInt.from(9));
final (raw, _) = replayIntegers(blob, [range, range]);
final prices = [for (final x in raw) BigInt.two - BigInt.two * x];
print(prices);
```

| | First item | Second item |
| --- | ---: | ---: |
| Recorded quantity | 2 | 1 |
| Original price | 5 | 3 |
| New price | −2 | 0 |

Try `print(raw)`. The recording still holds the two quantities. You can
change the formula again without generating a new example. Add a third
range to the call and the reader throws a `FormatException` because there
is no third quantity. This example reads a failure already shrunk by
the reference runner.

## Why two equal quantities take fewer bytes

Try these two pairs in [the Dart package](../lib/replay.dart). Each has two
small whole numbers, and both decode to exactly what you put in.

```dart
for (final first in [BigInt.one, BigInt.two]) {
  final tape = integerRecording([first, BigInt.one]);
  print(tape);
}
```

| Quantities | Recording | Bytes before Base64 |
| --- | --- | ---: |
| 1, 1 | `AXicY2IAAi5GIMEIpQABDgAb` | 18 |
| 2, 1 | `AAIAAAAACgEAAAACAAoBAAAAAQ==` | 19 |

The first pair repeats the same integer record. Compression saves a byte.
For the second pair it saves nothing, so the writer keeps the plain form.
Changing only one number can change the format of the entire recording.

The [standalone tests](../test.dart) check the exact bytes for these pairs,
negative numbers and values that need an extra sign byte. The writer
tries compression for bodies through 8,192 bytes. Larger bodies remain
readable but can differ from the reference byte for byte.

## Read just the first two prices

A receipt records 7, 9 and 255 cents. Suppose you only need to check
the first two prices, each at most nine cents. Run
[`dart examples/list_replay.dart`](list_replay.dart) in this directory.

```dart
import '../lib/hegel.dart';

void main() {
  const receipt = 'AXicY2YAAi5GIMEOoTgZuJiA1H8GAAT4ATU=';
  final (prices, tc) = replayIntegerList(
    receipt,
    BigInt.zero,
    BigInt.from(9),
    length: 2,
  );
  final total = prices.fold(BigInt.zero, (a, b) => a + b);
  print('$prices cost $total cents');
  print('${tc.choices.length} choices');
  print(integerRecording(prices));
}
```

You should see the two prices, their sum and the shorter recording.

```text
[7, 9] cost 16 cents
2 choices
AAIAAAAACgEAAAAHAAoBAAAACQ==
```

Change `length` to 3. The same receipt now raises an `ArgumentError`
because 255 exceeds the nine-cent limit. Raise the limit to 255 and the
sum becomes 271. Try asking for all three prices from the shorter
recording. It has only two choices, so replay raises a `FormatException`.

## When does a stop become a required item?

A receipt can contain a charge of seven cents and a refund of two.
The saved recording says to stop before either item. Change the minimum
number of items and replay the same recording with a maximum of three.

Run [`dart examples/required_items.dart`](required_items.dart).

```dart
import '../lib/hegel.dart';

void main() {
  const receipt = 'AAUAAAABAAAKAQAAAAcBAAAKAQAAAP4BAA==';
  for (var minimum = 0; minimum <= 2; minimum++) {
    final (prices, tc) = replayBoundedIntegerList(
      receipt,
      BigInt.from(-9),
      BigInt.from(9),
      minimum: minimum,
      maximum: 3,
    );
    print('$prices from ${tc.choices.length} choices');
  }
}
```

```text
[] from 1 choices
[7] from 3 choices
[7, -2] from 5 choices
```

A stop before the minimum becomes a required continuation. After the
minimum, the first optional stop ends the list. Every item costs two
choices, one for the decision and one for the price. The final stop
adds one more choice. To save what the property actually read, use
`boundedIntegerRecording(prices, minimum: minimum, maximum: 3)`.

## Can one extra reading change the first two?

Imagine a meter with ten units to share. Two readings can use five
units each. Three readings can use only three each, even if the third
reading is zero.

Run [the example](counted.dart) with `dart examples/counted.dart`. Change just the
first number in the recording from two to three.

```dart
final blob = integerRecording([2, 1, 5, 0].map(BigInt.from).toList());
final (values, tc) = replayCounted(blob, BigInt.from(10), sized: true);
print(values);             // [1, 5]
print(tc.choices.length);  // 3, including the count
```

With two readings, replay drops the spare zero. With three, the five
exceeds the new limit and Dart throws `ArgumentError`. Leave out
`sized: true` to give each reading its own limit of ten. Now the
three readings fit and you get `[1, 5, 0]`.

A missing reading raises `FormatException`. Increasing the maximum
cannot restore an entry missing from the recording.

## What happens when the count changes?

A meter sends up to eight readings at once. Can the next sample keep all
four previous readings and still be twice as long? Run
[`dart examples/readings.dart`](readings.dart) to see samples ten and eleven.

```dart
var sample = 0;
final status = generateCounted((readings) {
  sample++;
  if (sample >= 10) print('$sample  $readings');
}, maximum: 8, seed: 0, cases: 11);
print(status);
```

```text
10  [3, 7, 8, 2]
11  [3, 7, 8, 2, 5, 2, 8, 3]
pass
```

The third reading, 8, becomes the new count. The first four readings
still fit. The runner draws four more to fill the gap.

Try `sized: true`. Four readings now share eight units, so each can be at
most two. Sample eleven becomes `[2, 2, 2, 0]`. To process only pairs,
add `multipleOf: 2`. The callback receives accepted samples, including
empty ones. Check the returned status because a restrictive filter can
stop the run early.

## Why does the seventeenth reading go missing?

A meter promises at least one reading. An empty sample breaks the promise.
Run [`dart examples/empty.dart`](empty.dart) to see why the runner still asks for
a much larger sample while shrinking.

```dart
checkReadingCount(
  maximum: 17,
  seed: 0,
  cases: 2,
  observe: (event) {
    if (event.tape.first == 17 || event.phase == 'final') {
      final supplied = event.tape.length - 1;
      print('${event.phase}  $supplied of ${event.tape.first}  ${event.verdict}');
    }
  },
);
```

```text
shrink  16 of 17  interrupted
final  0 of 0  fail
```

The first entry is the requested count. The remaining entries are readings.
This probe can draw only sixteen fresh readings, so it stops before the
property can inspect the incomplete sample. The final sample is complete.
It asks for zero readings and receives zero, which breaks the promise.

Change both occurrences of 17 to 16. The probe now returns `pass`.
Set `cases: 1` to start with a random count instead of an empty sample.

## Is a zero reading the same as no readings?

A meter can stay silent. When it sends a batch, it must send at least
five readings. Test the short batches by running [`dart examples/single.dart`](single.dart).

```dart
checkReadingCount(
  seed: 2, cases: 2, maximum: 4,
  minimumExclusive: 4, allowEmpty: true,
  observe: (event) {
    if (event.phase == 'final') print(event.tape);
  },
);
```

The smallest failure is `[1, 0]`. Read the first number as the count and
the second as the meter value. Silence would be `[0]`, which passes.

The example runs twice. Both runs start with the same failing batch
`[2, 0, 0]`. In the second run, `sized: true` divides four units among
the readings. Changing the count now changes each reading’s range.
The runner tries fresh values when the old range no longer applies.

| Reading limit | Interrupted attempts | Smallest failure |
| --- | ---: | --- |
| Four per reading | 6 | `[1, 0]` |
| Four shared | 96 | `[1, 0]` |

## What happens to a single reading?

A meter sends a batch of two readings, 3 and 4. The property fails for
batches of two to four. What happens when the runner tries keeping just
the first reading? Run [`dart examples/pairs.dart`](pairs.dart) to change the filter.

```text
Group 1  [1, 3]  pass
Smallest failure  [2, 0, 0]
Group 2  [1, 3]  reject
Smallest failure  [2, 0, 0]
```

With `multipleOf: 1` the property sees the single reading. It passes
because `ignoreBelow: 2` exempts small batches. With `multipleOf: 2`
the filter drops the batch before the property runs.

Try setting `ignoreBelow` and `minimumExclusive` to 1. Now only a
singleton can fail. With the even filter, the runner spends all eight
passing cases without finding a failure.

## Which threes can disappear?

Suppose a meter drops a packet whenever it carries exactly three
readings. Can you reproduce the bug without knowing any of their values?
Run [`dart examples/groups.dart`](groups.dart). The example prints the first failure
and each improvement.

```text
generate  [3, 7, 3, 3]
shrink    [3, 7, 0, 0]
shrink    [3, 0, 0, 0]
```

The first 3 tells the receiver how many readings to expect. The other
two are measurements. The shrinker clears both matching measurements
together, then clears the 7. You now have a test packet you can write by
hand. Three zero readings still trigger the bug.

Try adding `multipleOf: 3` and printing every event’s `verdict`. A packet
with two readings used to pass. Now the filter rejects it before the
check runs. The smallest failing packet stays the same.

## What does the packet add up to?

Run [`dart examples/total.dart`](total.dart). The meter recorded `[2, 3, 4, 8]`.
The first number tells us to read two measurements. The last number is
left over from a longer packet.

```dart
final (readings, tc) = replayCounted(packet, BigInt.from(8), sized: true);
final total = readings.fold<BigInt>(BigInt.zero, (sum, x) => sum + x);
```

The readings add up to **7**. The replay uses three choices because it
also reads the count. Change the last 8 to 1 and run again. The result
stays the same. Change the first 2 to 1 and only the 3 contributes.

## Can a shared limit silence the alarm?

The meter sounds an alarm at a total of 13. Run [`dart examples/alarm.dart`](alarm.dart)
to generate one packet twice with seed 275. The example prints only
the opening packet from each run.

```text
[7, 3, 3]  fail
[2, 1, 1]  pass
```

In the first run each reading can reach ten. With `sized: true` the
three readings share ten units, so each can reach only three.
`checkReadingTotal` preserves the first failing packet. Remove the
phase check to see four confirmations and the final failure.

## Why try a larger packet after reaching zero?

Suppose a meter must report a positive total. An empty packet already
breaks that rule. The shrinker still checks nearby counts.

Run [the example](probes.dart) with `dart examples/probes.dart`. It prints the
first three probes and the final packet twice. The second run filters
out totals that are not divisible by three.

To see the full trace, send this line to the worker.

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

Run [the example](signal.dart) with `dart examples/signal.dart`. It prints
the five attempted reductions for each rule and marks the one the
runner keeps. Here is the first rule as a worker request.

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

Run [the example](shorten.dart) with `dart examples/shorten.dart`. It prints the
first failure and each improvement, leaving out the count.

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
