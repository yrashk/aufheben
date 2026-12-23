module batch_properties
  use aufheben
  implicit none
  private
  public :: slots_fit, count, slot
  integer(wide) :: count, slot
contains
  integer(wide) function zero_based(slot)
    integer(wide), intent(in) :: slot
    zero_based = slot - 1
  end function

  logical function slots_fit(tc)
    type(test_case), intent(inout) :: tc
    integer :: i
    integer(wide) :: idx
    ! Each slot belongs to this tray, whose size is the first draw.
    count = tc%integer(0_wide, 10_wide)
    slots_fit = .true.
    do i = 1, int(count)
      slot = tc%integer(1_wide, count)
      idx = zero_based(slot)
      if (idx < 0 .or. idx >= count .or. idx + 1 /= slot) slots_fit = .false.
    end do
  end function
end module

program batch
  use aufheben
  use batch_properties, only: slots_fit, count, slot
  implicit none
  integer :: failed
  character(:), allocatable :: saved

  failed = check(slots_fit, seed=275_wide, budget=1, blob=saved)
  if (failed /= 0) then
    print '(a,i0,a,i0)', 'Letters = ', count, ', slot = ', slot
    print '(a)', saved
    error stop 'slot outside tray'
  end if
  print '(a)', 'Slots passed'
end program
