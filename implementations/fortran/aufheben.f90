! Deterministic Hegel scalar sampling. Compile with -fwrapv for modulo-2**64 arithmetic.
module aufheben
  use iso_fortran_env, only: int64, real64
  implicit none
  private
  integer, parameter, public :: wide=selected_int_kind(38)
  integer, parameter :: dp=real64
  integer(wide), parameter :: radix=2_wide**64
  real(dp), parameter :: edge=.4544300216602538_dp, beta=.09113995667949251_dp, alpha=1.5128493557095921_dp
  real(dp), parameter :: right=.6996197804195076_dp
  integer(wide), parameter, public :: limit=2_wide**66
  type, public :: test_case
     private
     integer(int64) :: s(4)
     real(dp) :: weights(4)
     logical :: simple
   contains
     procedure :: integer => draw_integer
     procedure :: boolean => draw_boolean
  end type
  type, public :: runner
     private
     integer(int64) :: state(4)
     logical :: first
   contains
     procedure :: start
     procedure :: next_case
     procedure :: select_index
     procedure :: copy_left
  end type
  abstract interface
     logical function property(tc)
       import test_case
       type(test_case), intent(inout) :: tc
     end function
  end interface
  ! Standard system libm functions not exposed as Fortran intrinsics.
  interface
     function log2(x) bind(c,name="log2")
       use iso_c_binding
       real(c_double),value :: x
       real(c_double) :: log2
     end function
     function expm1(x) bind(c,name="expm1")
       use iso_c_binding
       real(c_double),value :: x
       real(c_double) :: expm1
     end function
  end interface
  public :: check
contains
  ! Return the first failing callback number, or zero if all passed.
  integer function check(predicate,seed,budget) result(failure)
    procedure(property) :: predicate
    integer(wide), intent(in) :: seed
    integer, intent(in) :: budget
    type(runner) :: r
    type(test_case) :: tc
    integer :: i
    call r%start(seed,budget)
    failure=0
    do i=1,budget
       call r%next_case(tc)
       if (.not.predicate(tc)) then
          failure=i
          return
       end if
    end do
  end function

  subroutine start(self,seed,budget)
    class(runner), intent(out) :: self
    integer(wide), intent(in) :: seed
    integer, intent(in) :: budget
    integer(int64) :: x, current
    integer :: i
    if(seed<0.or.seed>=radix.or.budget<1) error stop 'invalid seed or budget'
    self%first=budget>1
    current=int(seed,int64)
    do i=1,4
       current=current+int(z'9E3779B97F4A7C15',int64)
       x=ieor(current,shiftr(current,30))*int(z'BF58476D1CE4E5B9',int64)
       x=ieor(x,shiftr(x,27))*int(z'94D049BB133111EB',int64)
       self%state(i)=ieor(x,shiftr(x,31))
    end do
  end subroutine

  integer(int64) function word(s)
    integer(int64), intent(inout) :: s(4)
    integer(int64) :: t
    word=s(1)+ishftc(s(1)+s(4),23)
    t=shiftl(s(2),17)
    s(3)=ieor(s(3),s(1))
    s(4)=ieor(s(4),s(2))
    s(2)=ieor(s(2),s(3))
    s(1)=ieor(s(1),s(4))
    s(3)=ieor(s(3),t)
    s(4)=ishftc(s(4),45)
  end function

  real(dp) function uniform(s)
    integer(int64), intent(inout) :: s(4)
    uniform=real(shiftr(word(s),11),dp)*2.0_dp**(-53)
  end function

  recursive real(dp) function gamma_sample(s,a) result(g)
    integer(int64), intent(inout) :: s(4)
    real(dp), intent(in) :: a
    real(dp) :: d,c,x,t,v,u
    if(a<1) then
       g=gamma_sample(s,a+1)
       g=g*uniform(s)**(1/a)
       return
    end if
    d=a-1.0_dp/3
    c=1/sqrt(9*d)
    do
       x=sqrt(-2*log(1-uniform(s)))
       x=x*cos(2*acos(-1.0_dp)*uniform(s))
       t=1+c*x
       if(t<=0) cycle
       v=t*t*t
       u=uniform(s)
       if(u<1-0.0331_dp*x*x*x*x) exit
       if(log(u)<0.5_dp*x*x+d*(1-v+log(v))) exit
    end do
    g=d*v
  end function

  integer function select_index(self,n)
    class(runner),intent(inout) :: self
    integer,intent(in) :: n
    if(n<=0)error stop 'empty selection'
    select_index=pick(self%state,n)
  end function

  logical function copy_left(self)
    class(runner),intent(inout) :: self
    copy_left=btest(word(self%state),63)
  end function

  subroutine next_case(self,tc)
    class(runner), intent(inout) :: self
    type(test_case), intent(out) :: tc
    real(dp), parameter :: shape(4)=[.08_dp,.8_dp,.12_dp,2.2_dp]
    real(dp) :: discard,a
    integer :: i
    tc%simple=self%first
    self%first=.false.
    if(tc%simple) return
    do i=1,4
       tc%s(i)=word(self%state)
    end do
    do i=1,4
       tc%weights(i)=gamma_sample(tc%s,shape(i))
    end do
    tc%weights=tc%weights/sum(tc%weights)
    ! The reference samples both parameter sets even on integer-only paths.
    do i=1,17
       a=.25_dp
       if(i>=10.and.i<=14)a=.125_dp
       if(i==17)a=4
       discard=gamma_sample(tc%s,a)
    end do
  end subroutine

  logical function draw_boolean(self,p)
    class(test_case), intent(inout) :: self
    real(dp), optional, intent(in) :: p
    real(dp) :: q
    q=.5_dp
    if(present(p))q=p
    if(.not.(q>=0.and.q<=1))error stop 'invalid probability'
    draw_boolean=q==1
    if(self%simple.or.q==0.or.q==1)return
    draw_boolean=modulo(int(word(self%s),wide),radix)<int(q*2.0_dp**64,wide)
  end function

  integer function pick(s,n)
    integer(int64), intent(inout) :: s(4)
    integer, intent(in) :: n
    integer(int64) :: product,lo
    product=n*shiftr(word(s),32)
    lo=ibits(product,0,32)
    pick=1+int(shiftr(product,32))
    if(lo>2_int64**32-n)pick=pick+int(shiftr(lo+shiftr(n*shiftr(word(s),32),32),32))
  end function

  subroutine insert(xs,n,v,lo,hi)
    integer(wide), intent(inout) :: xs(:)
    integer, intent(inout) :: n
    integer(wide), intent(in) :: v,lo,hi
    integer :: i
    if(v<lo.or.v>hi)return
    do i=1,n
       if(xs(i)==v)return
       if(xs(i)>v)exit
    end do
    xs(i+1:n+1)=xs(i:n)
    xs(i)=v
    n=n+1
  end subroutine

  subroutine pools(lo,hi,a,na,b,nb)
    integer(wide),intent(in) :: lo,hi
    integer(wide),intent(out) :: a(:),b(:)
    integer,intent(out) :: na,nb
    integer(wide) :: base
    integer :: i,j,k
    integer(wide), parameter :: primes(4)=[510510_wide,6469693230_wide,304250263527210_wide,32589158477190044730_wide]
    na=0
    nb=0
    do i=-8,8
       call insert(a,na,int(i,wide),lo,hi)
    end do
    do i=4,13
       do j=-1,0
          call insert(a,na,2_wide**i+j,lo,hi)
          call insert(a,na,-(2_wide**i+j),lo,hi)
       end do
    end do
    do i=4,6
       call insert(a,na,-2_wide**(2**i-1),lo,hi)
       call insert(a,na,2_wide**(2**i-1)-1,lo,hi)
    end do
    do i=16,65
       call diffuse(2_wide**i)
    end do
    do i=5,19
       call diffuse(10_wide**i)
    end do
    base=40320
    do i=9,20
       base=base*i
       call diffuse(base)
    end do
    do i=1,4
       call diffuse(primes(i))
    end do
  contains
    subroutine diffuse(x)
      integer(wide), intent(in) :: x
      do k=-1,1
         call insert(b,nb,x+k,lo,hi)
         call insert(b,nb,-(x+k),lo,hi)
      end do
    end subroutine
  end subroutine

  real(dp) function outer(x)
    real(dp), intent(in) :: x
    real(dp) :: z
    z=log2(1+abs(x))/13
    outer=.5_dp+sign(.5_dp,x)*(z/sqrt(2+z*z))
  end function

  real(dp) function cdf(x)
    real(dp), intent(in) :: x
    if(x< -256)then
       cdf=alpha*outer(x)
    else if(x<=256)then
       cdf=edge+beta*((x+256)/512)
    else
       cdf=edge+beta+alpha*(outer(x)-right)
    end if
  end function

  real(dp) function inverse(u)
    real(dp),intent(in) :: u
    real(dp) :: p,y
    if(edge<u.and.u<edge+beta)then
       inverse=-256+512*((u-edge)/beta)
       return
    end if
    p=merge(u/alpha,right+(u-edge-beta)/alpha,u<=edge)
    y=13*((2*p-1)/sqrt(2*p*(1-p)))
    inverse=sign(expm1(abs(y)*log(2.0_dp)),y)
  end function

  ! Upper half of a 128-bit uniform word times an interval length.
  ! Accumulate each base-2**32 limb in a signed 128-bit temporary.
  recursive integer(wide) function uniform_offset(s,n,correct) result(v)
    integer(int64),intent(inout) :: s(4)
    integer(wide),intent(in) :: n
    logical,intent(in) :: correct
    integer(wide),parameter :: base=2_wide**32
    integer(wide) :: r,t,low,carry
    integer :: i,j
    v=0
    low=0
    do i=0,1
       r=modulo(int(word(s),wide),radix)
       do j=0,1
          t=v+modulo(r,base)*n
          low=ior(low,shiftl(modulo(t,base),64*i+32*j))
          v=t/base
          r=r/base
       end do
    end do
    if(correct.and.low<0.and.low> -n)then
       carry=uniform_offset(s,n,.false.)
       if(low+carry>=0)v=v+1
    end if
  end function

  integer(wide) function draw_integer(self,lo,hi) result(x)
    class(test_case),intent(inout) :: self
    integer(wide),intent(in) :: lo,hi
    integer(wide) :: a(600),b(500),ends(4)
    integer :: na,nb,i
    real(dp) :: u,l,r
    if(lo< -limit.or.hi>limit.or.hi<lo)error stop 'unsupported interval'
    x=max(lo,min(0_wide,hi))
    if(lo==hi.or.self%simple)return
    call pools(lo,hi,a,na,b,nb)
    u=uniform(self%s)
    if(hi-lo<256)then
       call insert(a,na,lo,lo,hi)
       call insert(a,na,hi,lo,hi)
       do i=1,nb
          call insert(a,na,b(i),lo,hi)
       end do
       if(u<min(.5_dp,.01_dp*na))then
          x=a(pick(self%s,na))
          return
       end if
    else
       if(u<self%weights(1))then
          ends=[lo,hi,lo+1,hi-1]
          x=ends(pick(self%s,4))
          return
       else if(na>0.and.u<sum(self%weights(:2)))then
          x=a(pick(self%s,na))
          return
       else if(nb>0.and.u<sum(self%weights(:3)))then
          x=b(pick(self%s,nb))
          return
       end if
    end if
    l=cdf(real(lo,dp)-.5_dp)
    r=cdf(real(hi,dp)+.5_dp)
    if(r-l<1e-13_dp)then
       x=lo+uniform_offset(self%s,hi-lo+1,.true.)
    else
       u=uniform(self%s)
       x=min(hi,max(lo,nint(inverse(l+u*(r-l)),wide)))
    end if
  end function
end module
