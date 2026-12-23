program dependent
  use aufheben
  implicit none
  type(dependent_series) :: draws
  integer(wide) :: row(3)
  integer :: i

  call draws%start(seed=1_wide,budget=32,lo=-100_wide,hi=100_wide)
  do i=1,32
     call draws%next(row)
     if(row(3)<min(row(1),row(2)).or.row(3)>max(row(1),row(2))) &
          error stop 'third draw outside the interval'
  end do
end program
