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
