# Fortran

<!-- manual:2 -->

How many minutes does a duration contain? Split seconds into whole minutes and a remainder, then check that the two pieces still describe the same duration.

## Set up

Use GNU Make, GNU Fortran 14 with 128-bit integers and the zlib development package (`zlib1g-dev` on Debian). The Makefile builds the local module with wrapping arithmetic for the random stream. Start at the repository root.

```sh
cd implementations/fortran
make build/aufheben.o
```

## Write a property

Open [examples/duration.f90](examples/duration.f90). Save a copy before making changes. Define the property in a module so you can pass it directly to `check` without capturing local variables from the program.

```fortran
module duration_properties
  use aufheben
  implicit none
  private
  public :: round_trip
contains
  logical function round_trip(tc)
    type(test_case), intent(inout) :: tc
    integer(wide) :: seconds, minutes, rest
    ! Include 3600 so an exact hour is a possible input.
    seconds = tc%integer(0_wide, 3600_wide)
    minutes = seconds / 60
    rest = mod(seconds, 60_wide)
    round_trip = minutes * 60 + rest == seconds
  end function
end module

program duration
  use aufheben
  use duration_properties, only: round_trip
  implicit none
  integer :: failed
  failed = check(round_trip, seed=42_wide, budget=100)
  if (failed /= 0) error stop 'duration failed'
  print '(a)', 'Duration passed'
end program
```

Each call draws from zero through 3,600 seconds. The callback returns a logical value. `check` returns zero on success, otherwise the index of the first failing call.

## Run it

```sh
make build/duration
build/duration
```

The program prints `Duration passed` after 100 calls.

## See it fail

Remove `+ rest` and rerun both commands. The program stops with `duration failed`. For example, 61 seconds would come back as 60. Restore `+ rest`.

## Try it yourself

Extend the expression with `.and. rest >= 0 .and. rest < 60` to check that the clock can display the seconds field.

## Test a function

Open [examples/postage.f90](examples/postage.f90) and save a copy. Each stamp covers 100 grams. Check that the postage covers the letter and that one fewer stamp would leave it short.

```fortran
module postage_properties
  use aufheben
  implicit none
  private
  public :: covered, weight
  integer(wide) :: weight
contains
  integer(wide) function stamps(grams)
    integer(wide), intent(in) :: grams
    stamps = (grams + 99) / 100
  end function

  logical function covered(tc)
    type(test_case), intent(inout) :: tc
    integer(wide) :: n
    ! Start at one so a parcel always needs at least one stamp.
    weight = tc%integer(1_wide, 500_wide)
    n = stamps(weight)
    covered = (n - 1) * 100 < weight .and. weight <= n * 100
  end function
end module

program postage
  use aufheben
  use postage_properties, only: covered, weight
  implicit none
  integer :: failed, length
  character(:), allocatable :: saved
  if (command_argument_count() == 1) then
    call get_command_argument(1, length=length)
    allocate(character(length) :: saved)
    call get_command_argument(1, saved)
    select case (replay_case(covered, saved))
    case (replay_invalid)
      error stop 'incompatible input'
    case (replay_failed)
      error stop 'still fails'
    case (replay_passed)
      print '(a)', 'Saved case passed'
    end select
  else
    failed = check(covered, seed=17_wide, budget=64, blob=saved)
    if (failed /= 0) then
      print '(a,i0)', 'Weight in grams = ', weight
      print '(a)', 'Replay with build/postage ' // saved
      error stop 'postage failed'
    end if
    print '(a)', 'Postage passed'
  end if
end program
```

```sh
make build/postage
build/postage
```

Expect `Postage passed`. Remove `+ 99` and rebuild. A one-gram letter gets zero stamps. The program prints `Weight in grams = 1` and a command to repeat the failure.

## What could still pass?

The inequalities determine the correct count for each tested weight. A bug only at exact multiples of 100 could escape 64 generated cases. Pin a boundary with `if (stamps(100_wide) /= 1) error stop "exact weight"` before the argument check.

## Repeat a failure

With the defect in place, run `build/postage AAEAAAAACgEAAAAB`. Only the saved one-gram letter runs. Expect `ERROR STOP still fails`. Restore `+ 99`, run `make build/postage` and repeat the command. It should print `Saved case passed`.

If your property now draws fewer values or forces a Boolean, use a `type(test_case)` variable named `tc`. Call `tc%begin_prefix(saved, ok)` and stop if the logical variable `ok` is false. Run the property on `tc`, then call `tc%finish_prefix(consumed, ok)` with a separate allocatable character string. Check `ok` again before using the verdict. A forced Boolean can replace a stored integer or fill a missing position. Ordinary draws still require compatible choices. The new string holds only the choices the property used.

Passing `blob=saved` to `check` asks for a reduced example of the first failure. Add `shrink=.false.` to keep the original. On success `saved` stays unallocated. `replay_case` distinguishes a changed verdict from an invalid token or an incompatible set of draws.

Try a whole tray of letters in [examples/batch.f90](examples/batch.f90). Run `make build/batch && build/batch` and look for `Slots passed`. Each letter has a slot from 1 to the tray size. Change `zero_based = slot - 1` to `zero_based = slot` and rerun. The three-letter tray shrinks to `Letters = 1, slot = 1`. That slot belongs at index zero. Restore the subtraction and rerun.

When a smaller count needs fewer draws, the shrinker drops the unused tail and clamps retained values to their new bounds. Public replay still rejects spare or out-of-range values. The shrinker cannot insert new draws, delete arbitrary middle choices or guarantee the smallest failure.
