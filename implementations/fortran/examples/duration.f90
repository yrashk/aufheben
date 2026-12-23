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
