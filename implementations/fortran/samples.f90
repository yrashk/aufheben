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
