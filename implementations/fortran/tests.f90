program tests
  use aufheben
  implicit none
  type(runner) :: r
  type(test_case) :: tc
  integer :: i
  call r%start(0_wide,2)
  call r%next_case(tc)
  if(tc%integer(-100_wide,100_wide)/=0)error stop 'simple'
  if(tc%boolean())error stop 'simple flag'
  call r%next_case(tc)
  if(tc%integer(-100_wide,100_wide)/=58)error stop 'first random draw'
  call r%start(2_wide**64-1,1)
  call r%next_case(tc)
  if(tc%boolean(0.0d0))error stop 'impossible'
  if(.not.tc%boolean(1.0d0))error stop 'forced'
  if(tc%integer(-100_wide,100_wide)/=-88)error stop 'unsigned seed'
  do i=0,31
     if(check(in_range,int(i,wide),100)/=0)error stop 'bad interval'
  end do
  if(check(always_zero,0_wide,32)/=2)error stop 'negative control'
  print '(a)', 'Fortran properties passed'
contains
  logical function in_range(c)
    type(test_case), intent(inout) :: c
    integer(wide) :: a,b,x
    a=c%integer(-limit,limit)
    b=c%integer(-limit,limit)
    x=c%integer(min(a,b),max(a,b))
    in_range=min(a,b)<=x.and.x<=max(a,b)
  end function
  logical function always_zero(c)
    type(test_case), intent(inout) :: c
    always_zero=c%integer(-100_wide,100_wide)==0
  end function
end program
