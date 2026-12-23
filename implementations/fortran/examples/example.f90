program example
  use aufheben
  implicit none
  integer :: failed
  failed=check(addition_commutes,seed=42_wide,budget=100)
  if(failed/=0)error stop 'addition property failed'
contains
  logical function addition_commutes(tc)
    type(test_case), intent(inout) :: tc
    integer(wide) :: x,y
    x=tc%integer(-100_wide,100_wide)
    y=tc%integer(-100_wide,100_wide)
    addition_commutes=x+y==y+x
  end function
end program
