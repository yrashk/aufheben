# More examples

## Read the same byte two ways

Suppose a sensor sends eight ones. Is that a reading of −1 or 255?
The old recording format saves a tag alongside the byte. Run
`make build/replay && build/replay` to see what each tag means.

```fortran
program replay
  use recordings
  implicit none
  character(:),allocatable :: value,canonical
  logical :: ok

  call replay_integer('AAEAAAAAAP8=', '-1', '255', value, canonical, ok)
  if(.not.ok)error stop 'signed recording rejected'
  print '(a)',value
  call replay_integer('AAEAAAAABf8=', '-1', '255', value, canonical, ok)
  if(.not.ok)error stop 'unsigned recording rejected'
  print '(a)',value
end program
```

[The example](replay.f90) prints `-1` and then `255`. Both recordings end
in the byte `ff`. The first tag declares a signed byte and the second
declares an unsigned byte. Change the lower bound to `'0'` in both calls.
Only the unsigned value now fits. The first call sets `ok` to false and
the example stops at the first error check.

Bounds and values use decimal strings so a recording can exceed the
compiler’s integer range. After a successful call, `canonical` contains
a new recording of just that value in the current signed format.

## Keep the first two readings

A meter saved 7, 9 and 128. Read the first two with a stricter upper
bound of 9. The size of the output array tells the reader how many
choices to consume. Try this in [the replay example](replay.f90).

```fortran
program replay
  use recordings
  implicit none
  character(*),parameter :: saved='AXicY2YAAi5GIMEOoTgZuJiAVAMDAAP6ALY='
  type(recorded_integer) :: readings(3)
  character(:),allocatable :: canonical
  logical :: ok

  call replay_list(saved,'0','9',readings(:2),canonical,ok)
  if(.not.ok)error stop 'could not replay pair'
  print '(a)',readings(1)%value,readings(2)%value,canonical
end program
```

Run `make build/replay && build/replay`. Expect `7`, then `9`, then
`AAIAAAAACgEAAAAHAAoBAAAACQ==`. That shorter recording contains only
the pair. Change `readings(:2)` to `readings` to request all three.
Now `ok` is false because 128 exceeds the bound. Raise it to `'128'`
and all three values fit.

See [the native tests](../recording_tests.f90) for the empty slice and
a recording whose third choice is a Boolean.

## What happens when the count changes?

A meter can take up to six readings at a time. Each reading is an
integer between zero and six. Check both limits in [examples/samples.f90](samples.f90)
with `make build/samples && build/samples`.

```fortran
program samples
  use aufheben
  implicit none
  type(counted_series) :: meter
  integer, allocatable :: readings(:)
  integer :: i
  logical :: accepted

  call meter%start(0_wide, 12, 6, .false.)
  do i=1,12
     call meter%next(readings, accepted)
     if (.not.accepted) error stop 'unexpected rejection'
     if (size(readings)>6.or.any(readings>6)) error stop 'outside the range'
     if (i>=10) print '(i0,a,*(1x,i0))', size(readings), ' readings =', readings
  end do
end program
```

The last three calls show why the first draw matters.

```text
3 readings = 2 5 6
6 readings = 2 5 6 4 2 6
2 readings = 2 5
```

On call ten the count is three. The generator copies the final six
into the count slot and draws three more readings. Next it returns
to the original sample, copies the two and keeps only two readings.
The count itself stays outside the array.

Change the fourth argument to `.true.` to share six units across
the readings. A sample of three now allows at most two per reading.

To request even counts, use `call meter%start(0_wide, 13, 6, .true., multiple_of=2)`.
The [native test](../tests.f90) shows how to process the filter.
Count only accepted samples toward the budget. At seed zero the
first 18 calls yield 13 accepted samples and five rejections.

### Can the failure survive an empty sample?

Suppose a meter needs at least 15 readings. The [native test](../tests.f90)
asks for a single random sample at seed zero. It gets 14. Try the
reduction with `make test`.

```fortran
type(counted_series) :: series
type(counted_probe), allocatable :: history(:)
integer, allocatable :: xs(:)
logical :: accepted

call series%start(0_wide, 1, 17, .true.)
call series%next(xs, accepted)
if (accepted.and.size(xs)<=14) call series%reduce_to_empty(14, history)
```

Two changes survive. First, the eight readings equal to one become
zeros. Then the count drops to zero. The final recording
`AAEAAAAACgEAAAAA` holds that count alone.

Look for an interrupted attempt with a count of 17. The reducer can
generate only 16 extra readings per attempt. The missing reading keeps
the predicate from running.

### What if an empty sample passes?

Suppose the meter should stay silent. Any sample with one to six
readings fails. Reuse the declarations from the previous example and
try the [second reduction](../tests.f90) with seed one.

```fortran
call series%start(1_wide, 12, 6, .false.)
call series%next(xs, accepted)
call series%next(xs, accepted)
call series%reduce_window(1, 6, history)
```

The first call returns an empty sample. The second returns
`[5, 6, 5]`. Keeping just the first reading still exposes the problem.
The smallest failure is a single reading of zero. Its recording
`AAIAAAAACgEAAAABAAoBAAAAAA==` contains two choices, the count
`1` and the reading `0`. Replay it with a failure threshold of two
and the sample passes.

### What if the meter reads in pairs?

Keep the same failure rule, but accept only even counts. Reuse the
declarations above and follow the [filtered test](../tests.f90).

```fortran
call series%start(0_wide, 12, 6, .true., multiple_of=2)
call series%next(xs, accepted)
call series%next(xs, accepted)
call series%next(xs, accepted)
call series%reduce_window(1, 6, history)
```

At seed zero the empty sample passes. The next sample has five
readings and the filter rejects it. The third has two readings,
`[2, 0]`, and fails. A single reading cannot survive the filter.
The smallest failure is `[0, 0]`. Its recording
`AXicY2YAAi5GIMEEoaA8BgACLAAn` starts with the count two.

Change the failure rule to exactly one reading and no accepted sample
can fail. The worker still records rejected samples and checks whether
the filter discards too many.

### What if exactly three readings cause a failure?

A meter freezes only when it sends a batch of three. Dropping a
reading makes the problem disappear. Use the declarations above and
set both failure bounds to three, as in the [native test](../tests.f90).

```fortran
call series%start(1_wide, 32, 6, .false.)
call series%next(xs, accepted)
call series%next(xs, accepted)
call series%reduce_window(3, 3, history)
```

The first sample is empty. The second has three readings. Watch
the two equal values change together.

| Step | Readings |
| --- | --- |
| Initial failure | `[5, 6, 5]` |
| Replace both fives | `[0, 6, 0]` |
| Replace the six | `[0, 0, 0]` |

The smallest failing sample still contains three readings. Replay
`AXicY2EAAi5GIMEMoRhQKQADtAA0` to get the count three followed by
three zeros.

## How many readings fit?

A meter saved four numbers, `2, 1, 33, 66`. The first number says how
many readings follow. That makes 1 and 33 the readings. The last
number belongs to the next sample.

Make the [recordings module](../recordings.f90) available with
`make build/recordings.o`. Save this as `count.f90`.

```fortran
program count
  use iso_fortran_env, only: int64
  use recordings
  implicit none
  character(*),parameter :: saved='AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=='
  character(:),allocatable :: prefix
  integer(int64),allocatable :: readings(:)
  integer(int64) :: limit
  logical :: ok

  call replay_counted(saved,0_int64,66_int64,.true.,readings,limit,prefix,ok)
  if(.not.ok)error stop 'reading outside the shared limit'
  print '(a,i0)', 'Count = ', readings(0)
  print '(a,*(1x,i0))', 'Readings =', readings(1:)
  print '(a,i0)', 'Limit per reading = ', limit
end program
```

```sh
gfortran -Ibuild count.f90 build/recordings.o build/short_deflate.o -lz -o build/count
build/count
```

Expect these three lines.

```text
Count = 2
Readings = 1 33
Limit per reading = 33
```

Sharing a maximum of 66 between two readings gives each a limit of
33. Lower the maximum to 65 and each can reach only 32. The call
sets `ok` to false. Set the fourth argument to `.false.` to give each
reading its own limit of 65. Both fit again. The returned `prefix`
keeps only the count and its two readings.

### How large can the sample be?

Try a [recording of 1,024 ones](../recording_tests.f90) by changing
`saved` to `'AXic7cWxDQAwCAOwUDHx/8HlDuTFrk4yb0lnaitJkiRJkiRJkiRJB/rwGDAW'`
and the maximum to `1024_int64`. The count fills the first slot.
The remaining 1,024 slots each hold a reading of one. Each reading
can reach exactly one. A count of 1,025 exceeds the reader's capacity
even when you raise the maximum.

## Read past an old stop

A sensor stored −1 and 4. A stop marker before each reading says the
reader may finish there. What happens when the property requires two
readings instead of one?

Try this in [examples/replay.f90](replay.f90) and run `make build/replay && build/replay`.

```fortran
program replay
  use recordings
  implicit none
  character(*),parameter :: saved='AAUAAAABAAAKAQAAAP8BAAAKAQAAAAQBAA=='
  type(recorded_integer) :: readings(3)
  character(:),allocatable :: canonical
  integer :: minimum,used,i
  logical :: ok

  do minimum=1,2
     call replay_list(saved,'-9','9',readings,canonical,ok,minimum,used)
     if(.not.ok)error stop 'invalid recording'
     print '(*(a,1x))',(readings(i)%value,i=1,used)
  end do
end program
```

The first line shows `-1`. The reader needs one value, so it ignores
the first stop and honors the second. The next line shows `-1 4`.
Both readings are now required, so the reader continues through both
stops. In each run the maximum is three. Setting the minimum equal to
the maximum would select a fixed list, which has no stop markers.

## When does one byte matter?

Take two positive integers whose recordings each occupy 47 bytes before
compression. One starts with seven zero bytes in little-endian order.
The other starts with eight. Both have enough repetition to compress,
but the first saves no space after including the compression header and
checksum. The second saves one byte.

Try these calls in [the replay example](replay.f90), just before
`end program`. Rebuild with `make build/replay` and run `build/replay`.

```fortran
  call replay_integer('AXicY2QAAi5VBjgwrTsuELnotUntMf6Iha+Ma47yhS94aVR9hDds/gtDRgDhgg35', &
       '0',repeat('9',90),value,canonical,ok)
  if(.not.ok)error stop 'tie rejected'
  print '(a)',canonical
  call replay_integer('AAEAAAAACiUAAAAAAAAAAAAAADV+xxBZous0fcYPWKHqM3zFDleg6TJ7xA1Wn+gB', &
       '0',repeat('9',90),value,canonical,ok)
  if(.not.ok)error stop 'saving rejected'
  print '(a)',canonical
```

The first input was compressed. It comes back raw because a tie goes
to the raw form. The second starts raw and comes back compressed. Both
outputs take 64 Base64 characters. The final `=` on the second line is
padding for the missing byte.

```text
AAEAAAAACiUAAAAAAAAAAAAANX7HEFmi6zR9xg9YoeozfMUOV6DpMnvEDVaf6DEB
AXicY2QAAi5VBgQwrTsuELnotUntMf6Iha+Ma47yhS94aVR9hDds/gtGANOKDcg=
```

[The recording tests](../recording_tests.f90) reopen both outputs and
check that the integer and saved string survive a second replay.

## Why two identical tuples can be different tests

Run the worker with four integers between −8 and 8. The third field
multiplies its input by zero and adds 100. Can you tell when it receives
a different input?

```sh
build/worker <<'JSON'
{"seed":42,"budget":12,"program":{"kind":"tuple","parts":[{"kind":"affine","lo":-8,"hi":8,"scale":-2,"offset":5},{"kind":"integer","lo":-8,"hi":8},{"kind":"affine","lo":-8,"hi":8,"scale":0,"offset":100},{"kind":"affine","lo":-8,"hi":8,"scale":3,"offset":-4}]}}
JSON
```

Read the last three events in the trace.

| Callback | Raw choices | Tuple seen by the property |
| --- | --- | --- |
| 10 | 7, 3, −5, −8 | −9, 3, 100, −28 |
| 11 | 7, 3, 3, −8 | −9, 3, 100, −28 |
| 12 | 7, 3, −5, −5 | −9, 3, 100, −19 |

At callback 11, the third input changes from −5 to 3. Both become 100.
Inspect `choice_nodes` to see the difference. Callback 12 copies −5 into
the last field, where the rule `3*x - 4` yields −19.

Compile the product with a budget and call `next_product` to get both
the transformed value and the raw nodes. The integer bounds fit 16 bits,
the scale and offset fit 32 bits, and the calculation uses 64 bits.

## How many digits fit in a short recording?

This recording holds a single positive integer. Its 4,096-byte body
contains long stretches of zeros and two copies of `ABCDEFGHIJK`,
4,050 bytes apart. Count the decimal digits and check that saving
the number again reproduces every byte.

Save this as `digits.f90`. After `make`, run
`gfortran -Ibuild digits.f90 build/recordings.o build/short_deflate.o -lz -o build/digits`
and then `build/digits`.

```fortran
program digits_count
  use recordings
  implicit none
  character(*),parameter :: saved= &
       'AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW'
  character(:),allocatable :: value,canonical
  logical :: ok

  call replay_integer(saved,'0',repeat('9',10000),value,canonical,ok)
  if(.not.ok)error stop 'recording rejected'
  print '(i0,1x,l1)',len(value),canonical==saved
end program
```

Expect `9838 T`. Try changing the upper bound from 10,000 nines
to 9,837. The reader rejects the same recording because its value
needs one more digit.
