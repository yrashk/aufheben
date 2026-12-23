# Fortran

<!-- manual:1 -->

How many minutes does a duration contain? Split seconds into whole minutes and a remainder, then check that the two pieces still describe the same duration.

## Set up

Use GNU Make and GNU Fortran 14 with 128-bit integers. The Makefile builds the local module with wrapping arithmetic for the random stream. Start at the repository root.

```sh
cd implementations/fortran
make build/aufheben.o
```

## Write a property

Open [duration.f90](duration.f90).

```fortran
program duration
  use aufheben
  implicit none
  integer :: failed
  failed = check(round_trip, seed=42_wide, budget=100)
  if (failed /= 0) error stop 'duration failed'
  print '(a)', 'Duration passed'
contains
  logical function round_trip(tc)
    type(test_case), intent(inout) :: tc
    integer(wide) :: seconds, minutes, rest
    seconds = tc%integer(0_wide, 3600_wide)
    minutes = seconds / 60
    rest = mod(seconds, 60_wide)
    round_trip = minutes * 60 + rest == seconds
  end function
end program
```

Each call draws from zero through 3,600 seconds. The callback returns a logical value. `check` returns zero on success, otherwise the index of the first failing call.

## Run it

```sh
gfortran -std=f2018 -Ibuild duration.f90 build/aufheben.o -o build/duration
build/duration
```

The program prints `Duration passed` after 100 calls.

## See it fail

Remove `+ rest` and rerun both commands. The program stops with `duration failed`. For example, 61 seconds would come back as 60. Restore `+ rest`.

## Try it yourself

Extend the expression with `.and. rest >= 0 .and. rest < 60` to check that the clock can display the seconds field.

## Test a function

Create `postage.f90`. Check a postage calculation against the capacity of each stamp, including letters exactly on the 100-gram boundary.

```fortran
program postage
  use aufheben
  implicit none
  integer :: failed
  failed = check(covered, seed=17_wide, budget=64)
  if (failed /= 0) then
     print *, 'Failed on call', failed
     error stop
  end if
  print '(a)', 'Postage passed'
contains
  integer(wide) function stamps(grams)
    integer(wide), intent(in) :: grams
    stamps = (grams + 99) / 100
  end function

  logical function covered(tc)
    type(test_case), intent(inout) :: tc
    integer(wide) :: grams, n
    grams = tc%integer(1_wide, 500_wide)
    n = stamps(grams)
    covered = (n - 1) * 100 < grams .and. grams <= n * 100
    if (.not. covered) print *, 'Weight in grams', grams
  end function
end program
```

```sh
gfortran -std=f2018 -Ibuild postage.f90 build/aufheben.o -o build/postage
build/postage
```

Expect `Postage passed`. Remove `+ 99` and rebuild. The first one-gram letter gets zero stamps, and the program prints its weight and call number. Restore the rounding term.

## What could still pass?

A capacity calculation can overflow near the largest integer even if the final answer fits. Try the largest supported shipment and its predecessor. Check unused capacity using a wider integer type.

## Repeat a failure

Run `build/postage` again before fixing the bug. Keep seed 17, budget 64 and the same draw order. A budget of one changes the initial draw.

**API gap** The general `check` callback returns the failing index without shrinking or saving a replay token, so log the inputs inside the callback.
