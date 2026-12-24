! Deterministic Hegel scalar sampling. Compile with -fwrapv for modulo-2**64 arithmetic.
module aufheben
  use iso_fortran_env, only: int64, real64
  use recordings, only: callback_choice, encode_callback, decode_callback
  implicit none
  private
  integer, parameter, public :: wide=selected_int_kind(38)
  integer, parameter :: dp=real64
  integer(wide), parameter :: radix=2_wide**64
  real(dp), parameter :: edge=.4544300216602538_dp, beta=.09113995667949251_dp, alpha=1.5128493557095921_dp
  real(dp), parameter :: right=.6996197804195076_dp
  integer(wide), parameter, public :: limit=huge(0_wide)
  type, public :: test_case
     private
     integer(int64) :: s(4)
     real(dp) :: weights(4)
     logical :: simple
     type(callback_choice),allocatable :: tape(:)
     integer :: used=0,repair_after=0
     logical :: replaying=.false.,invalid=.false.,prefix=.false.
   contains
     procedure :: begin_prefix,finish_prefix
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
  ! Each dependent run owns its proposal source and its observed triples.
  type, public :: dependent_series
     private
     type(runner) :: root
     integer(wide) :: lo,hi,source(3)
     integer(wide), allocatable :: seen(:,:)
     integer :: calls=0,remaining=0,valid=0,budget
     integer(wide) :: divisor
     logical :: even
   contains
     procedure :: start => start_dependent
     procedure :: next => next_dependent
  end type
  ! Each row begins with a count, followed by that many readings.
  integer, parameter, public :: max_generated_count=65
  type, public :: counted_probe
     character(10) :: phase
     character(11) :: verdict
     logical :: accepted=.false.
     integer,allocatable :: draws(:)
  end type
  type, public :: counted_series
     private
     type(runner) :: root
     integer :: maximum,budget,divisor,calls,valid,remaining
     logical :: sized,sum_readings
     integer :: source(0:max_generated_count)
     integer, allocatable :: seen(:,:)
   contains
     procedure :: start => start_counted
     procedure :: next => next_counted
     procedure :: reduce_to_empty
     procedure :: confirm_total
     procedure :: reduce_window
  end type
  abstract interface
     logical function property(tc)
       import test_case
       type(test_case), intent(inout) :: tc
     end function
  end interface
  ! The logarithm to base 2 is not a Fortran intrinsic.
  interface
     function log2(x) bind(c,name="log2")
       use iso_c_binding
       real(c_double),value :: x
       real(c_double) :: log2
     end function
  end interface
  public :: check, replay_case
  integer,parameter,public :: replay_passed=0, replay_failed=1, replay_invalid=-1
contains
  ! Return the first failing callback number, or zero if all passed.
  integer function check(predicate,seed,budget,blob,shrink) result(failure)
    procedure(property) :: predicate
    integer(wide), intent(in) :: seed
    integer, intent(in) :: budget
    character(:),allocatable,optional,intent(out)::blob
    logical,optional,intent(in)::shrink
    type(runner) :: r
    type(test_case) :: tc
    integer :: i
    logical :: reduce
    reduce=.true.
    if(present(shrink))reduce=shrink
    call r%start(seed,budget)
    failure=0
    do i=1,budget
       call r%next_case(tc)
       if(present(blob))allocate(tc%tape(8))
       if (.not.predicate(tc)) then
          failure=i
          if(present(blob))then
             if(reduce)call reduce_callback(predicate,tc%tape,tc%used)
             blob=encode_callback(tc%tape(:tc%used))
             if(replay_case(predicate,blob)/=replay_failed)error stop 'unstable callback failure'
          end if
          return
       end if
    end do
  end function

  ! A prefix replay rewrites forced slots and returns the tape consumed by
  ! this callback. Keep strict replay_case and shrink proposals separate.
  subroutine begin_prefix(self,blob,ok)
    class(test_case),intent(out)::self
    character(*),intent(in)::blob
    logical,intent(out)::ok
    call decode_callback(blob,self%tape,ok)
    self%invalid=.not.ok
    self%replaying=.true.
    self%prefix=.true.
  end subroutine

  subroutine finish_prefix(self,blob,ok)
    class(test_case),intent(in)::self
    character(:),allocatable,intent(out)::blob
    logical,intent(out)::ok
    ok=self%prefix.and..not.self%invalid
    if(ok)blob=encode_callback(self%tape(:self%used))
  end subroutine

  integer function replay_case(predicate,blob) result(status)
    procedure(property)::predicate
    character(*),intent(in)::blob
    type(callback_choice),allocatable::choices(:)
    logical::ok
    call decode_callback(blob,choices,ok)
    status=replay_invalid
    if(ok)status=evaluate(predicate,choices)
  end function

  ! Public replay is exact. Only a shrink trial may leave an unused
  ! suffix or repair bounds that depend on a choice it just changed.
  integer function evaluate(predicate,choices,changed,consumed) result(status)
    procedure(property)::predicate
    type(callback_choice),intent(inout)::choices(:)
    integer,optional,intent(in)::changed
    integer,optional,intent(out)::consumed
    type(test_case)::tc
    logical::passed
    tc%replaying=.true.
    if(present(changed))tc%repair_after=changed
    tc%tape=choices
    passed=predicate(tc)
    status=replay_invalid
    if(tc%invalid)return
    if(present(changed))then
       if(tc%used<changed)return
    else if(tc%used/=size(choices))then
       return
    end if
    if(present(consumed))consumed=tc%used
    choices(:tc%used)=tc%tape(:tc%used)
    status=merge(replay_passed,replay_failed,passed)
  end function

  ! Try each choice at its closest allowed value to zero, then bisect
  ! toward the failure. Commit only choices read by a failing trial.
  subroutine reduce_callback(predicate,choices,used)
    procedure(property)::predicate
    type(callback_choice),intent(inout)::choices(:)
    integer,intent(inout)::used
    integer(wide)::current,target,proposal,half
    integer::i
    do i=1,used
       ! The DO limit was evaluated before any prefix was shortened.
       if(i>used)exit
       current=choices(i)%value
       target=max(choices(i)%lo,min(0_wide,choices(i)%hi))
       if(current==target)cycle
       if(accept(target))cycle
       do
          half=shiftr(max(current,target)-min(current,target),1)
          if(half==0)exit
          proposal=target+merge(half,-half,current>target)
          if(accept(proposal))then
             current=proposal
          else
             target=proposal
          end if
       end do
    end do
  contains
    logical function accept(value)
      integer(wide),intent(in)::value
      type(callback_choice),allocatable::trial(:)
      integer::consumed
      trial=choices(:used)
      trial(i)%value=value
      accept=evaluate(predicate,trial,i,consumed)==replay_failed
      if(accept)then
         used=consumed
         choices(:used)=trial(:used)
      end if
    end function
  end subroutine

  subroutine choice(self,flag,lo,hi,x)
    class(test_case),intent(inout)::self
    logical,intent(in)::flag
    integer(wide),intent(in)::lo,hi
    integer(wide),intent(inout)::x
    type(callback_choice),allocatable::larger(:)
    integer::k
    if(.not.allocated(self%tape))return
    self%used=self%used+1
    k=self%used
    if(self%prefix.and.flag.and.lo==hi.and..not.self%invalid)then
       ! A forced Boolean never consults the previous type or value.
       x=lo
       if(k>size(self%tape))then
          allocate(larger(k))
          larger(:k-1)=self%tape
          call move_alloc(larger,self%tape)
       end if
    else if(self%replaying)then
       ! On an incompatible path give the callback an in-range fallback
       ! and invalidate the whole attempt, regardless of its verdict.
       x=max(lo,min(0_wide,hi))
       if(k>size(self%tape))then
          self%invalid=.true.
          return
       end if
       if(self%tape(k)%flag.neqv.flag)then
          self%invalid=.true.
          return
       end if
       if(self%tape(k)%value<lo.or.self%tape(k)%value>hi)then
          if(self%repair_after==0.or.k<=self%repair_after)then
             self%invalid=.true.
             return
          end if
          ! A changed count may narrow a later interval or force a flag.
          ! The callback sees a legal value, which replaces the old one.
          x=max(lo,min(hi,self%tape(k)%value))
       else
          x=self%tape(k)%value
       end if
    else if(k>size(self%tape))then
       allocate(larger(2*size(self%tape)))
       larger(:k-1)=self%tape
       call move_alloc(larger,self%tape)
    end if
    self%tape(k)=callback_choice(x,lo,hi,flag)
  end subroutine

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
    integer(wide) :: value
    q=.5_dp
    if(present(p))q=p
    if(.not.(q>=0.and.q<=1))then
       if(.not.self%replaying)error stop 'invalid probability'
       self%invalid=.true.
       draw_boolean=.false.
       return
    end if
    value=merge(1_wide,0_wide,q==1)
    if(.not.self%replaying)then
       if(.not.self%simple.and.q>0.and.q<1)then
          value=merge(1_wide,0_wide,modulo(int(word(self%s),wide),radix)<int(q*2.0_dp**64,wide))
       end if
    end if
    call choice(self,.true.,merge(1_wide,0_wide,q==1),merge(1_wide,0_wide,q>0),value)
    draw_boolean=value/=0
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

  ! SunPro range reduction for positive inverse-CDF tails. See LICENSE.expm1.
  ! At large magnitudes a one-ULP difference can move a draw by thousands.
  real(dp) function positive_expm1(v)result(value)
    real(dp),intent(in)::v
    real(dp),parameter::coeff(6)=[-2.0109921818362437e-7_dp,4.008217827329362e-6_dp, &
         -7.936507578674879e-5_dp,.0015873015872548146_dp,-.03333333333333313_dp,1.0_dp]
    real(dp)::hi,lo,x,c,h,poly,t,e,factor
    integer::k,i
    k=nint(v*1.4426950408889634_dp)
    hi=v-k*.6931471803691238_dp
    lo=k*1.9082149292705877e-10_dp
    x=hi-lo
    c=hi-x-lo
    h=.5_dp*x*x
    poly=coeff(1)
    do i=2,size(coeff)
       poly=coeff(i)+h*poly
    end do
    t=3-poly*.5_dp*x
    e=x*(h*((poly-t)/(6-x*t))-c)-c-h
    factor=scale(1.0_dp,k)
    if(k>56)then
       value=(x-e+1)*factor-1
    else if(k<20)then
       value=(x-e+(1-1/factor))*factor
    else
       value=(x-(e+1/factor)+1)*factor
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
    inverse=sign(positive_expm1(abs(y)*log(2.0_dp)),y)
  end function

  ! Multiply a uniform 128-bit word by an interval length. Splitting
  ! both factors into four limbs keeps every partial product below 2**64.
  recursive integer(wide) function uniform_offset(s,n,correct) result(v)
    integer(int64),intent(inout) :: s(4)
    integer(wide),intent(in) :: n
    logical,intent(in) :: correct
    integer(wide),parameter :: base=2_wide**32
    integer(wide) :: r,t,low,carry,limbs(0:7)
    integer :: i,j
    limbs=0
    do i=0,3
       if(mod(i,2)==0)r=modulo(int(word(s),wide),radix)
       carry=0
       do j=0,3
          t=limbs(i+j)+modulo(r,base)*ibits(n,32*j,32)+carry
          limbs(i+j)=modulo(t,base)
          carry=t/base
       end do
       limbs(i+4)=carry
       r=r/base
    end do
    v=0
    low=0
    do i=0,3
       low=ior(low,shiftl(limbs(i),32*i))
       v=ior(v,shiftl(limbs(i+4),32*i))
    end do
    if(correct.and.low<0.and.low> -n)then
       carry=uniform_offset(s,n,.false.)
       if(low+carry>=0)v=v+1
    end if
  end function

  integer(wide) function draw_integer(self,lo,hi) result(x)
    class(test_case),intent(inout) :: self
    integer(wide),intent(in) :: lo,hi
    if(hi<lo)then
       if(.not.self%replaying)error stop 'inverted interval'
       self%invalid=.true.
       x=lo
       return
    end if
    if(.not.self%replaying)x=sample_integer(self,lo,hi)
    call choice(self,.false.,lo,hi,x)
  end function

  integer(wide) function sample_integer(self,lo,hi) result(x)
    class(test_case),intent(inout) :: self
    integer(wide),intent(in) :: lo,hi
    integer(wide) :: a(600),b(500),ends(4)
    integer :: na,nb,i
    real(dp) :: u,l,r,y
    logical :: small
    x=max(lo,min(0_wide,hi))
    if(lo==hi.or.self%simple)return
    call pools(lo,hi,a,na,b,nb)
    u=uniform(self%s)
    ! A signed interval crossing zero can span more than HUGE(wide).
    small=.false.
    if(lo>=0.or.hi<=-1.or.(lo>=-255.and.hi<=255))small=hi-lo<256
    if(small)then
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
       y=inverse(l+u*(r-l))
       ! A rounded positive endpoint can equal 2**127 in binary64.
       if(y>=2.0_dp**127)then
          x=hi
       else if(y<=-2.0_dp**127)then
          x=lo
       else
          x=min(hi,max(lo,nint(y,wide)))
       end if
    end if
  end function

  subroutine start_dependent(self,seed,budget,lo,hi,multiple_of,even_only)
    class(dependent_series),intent(inout) :: self
    integer(wide),intent(in) :: seed,lo,hi
    integer,intent(in) :: budget
    integer(wide),intent(in),optional :: multiple_of
    logical,intent(in),optional :: even_only
    if(hi<lo)error stop 'inverted dependent interval'
    self%divisor=1
    if(present(multiple_of))self%divisor=multiple_of
    if(self%divisor<1)error stop 'invalid dependent filter'
    self%even=.false.
    if(present(even_only))self%even=even_only
    self%budget=budget
    self%valid=0
    call self%root%start(seed,budget)
    self%lo=lo
    self%hi=hi
    self%calls=0
    self%remaining=0
    if(allocated(self%seen))deallocate(self%seen)
    allocate(self%seen(3,budget))
  end subroutine

  subroutine next_dependent(self,row,accepted)
    class(dependent_series),intent(inout) :: self
    integer(wide),intent(out) :: row(3)
    logical,intent(out),optional :: accepted
    integer(wide),allocatable :: larger(:,:)
    type(test_case) :: tc
    integer(wide) :: low,high,donor
    integer :: i,j,k,label
    logical :: copied,passed
    if(self%valid>=self%budget)error stop 'dependent budget exhausted'
    if(self%calls==size(self%seen,2))then
       allocate(larger(3,2*self%calls))
       larger(:,:self%calls)=self%seen
       call move_alloc(larger,self%seen)
    end if
    copied=.false.
    do while(self%remaining>0)
       self%remaining=self%remaining-1
       ! Both generator and raw integer labels cover the same three slots.
       label=self%root%select_index(2)
       i=self%root%select_index(3)
       j=self%root%select_index(2)
       if(j>=i)j=j+1
       row=self%source
       if(max(i,j)==3)then
          if(min(row(1),row(2))/=self%lo.or.max(row(1),row(2))/=self%hi)cycle
       end if
       donor=merge(row(min(i,j)),row(max(i,j)),self%root%copy_left())
       row(i)=donor
       row(j)=donor
       ! Check the raw candidate before repairing its dependent field.
       do k=1,self%calls
          if(all(self%seen(:,k)==row))exit
       end do
       if(k<=self%calls)cycle
       copied=.true.
       exit
    end do
    call self%root%next_case(tc)
    if(.not.copied)then
       row(1)=tc%integer(self%lo,self%hi)
       row(2)=tc%integer(self%lo,self%hi)
    end if
    low=min(row(1),row(2))
    high=max(row(1),row(2))
    if(copied)then
       if(row(3)<low.or.row(3)>high)row(3)=max(low,min(0_wide,high))
    else
       row(3)=tc%integer(low,high)
    end if
    self%calls=self%calls+1
    self%seen(:,self%calls)=row
    ! Cache every completed triple. Only valid fresh calls can donate.
    passed=mod(row(3),self%divisor)==0.and.(.not.self%even.or.mod(row(3),2_wide)==0)
    if(present(accepted))accepted=passed
    if(.not.passed)return
    self%valid=self%valid+1
    if(self%valid>=10.and..not.copied)then
       self%source=row
       self%remaining=5
    end if
  end subroutine

  subroutine start_counted(self,seed,budget,maximum,sized,multiple_of,sum_readings)
    class(counted_series),intent(inout) :: self
    integer(wide),intent(in) :: seed
    integer,intent(in) :: budget,maximum
    logical,intent(in) :: sized
    integer,optional,intent(in) :: multiple_of
    logical,optional,intent(in) :: sum_readings
    self%sum_readings=.false.
    if(present(sum_readings))self%sum_readings=sum_readings
    if(maximum<0.or.maximum>max_generated_count)error stop 'unsupported count maximum'
    self%divisor=1
    if(present(multiple_of))self%divisor=multiple_of
    if(self%divisor<1)error stop 'invalid count filter'
    call self%root%start(seed,budget)
    self%budget=budget
    self%maximum=maximum
    self%sized=sized
    self%calls=0
    self%valid=0
    self%remaining=0
    if(allocated(self%seen))deallocate(self%seen)
    allocate(self%seen(0:maximum,budget))
  end subroutine

  subroutine next_counted(self,values,accepted)
    class(counted_series),intent(inout) :: self
    integer,allocatable,intent(out) :: values(:)
    logical,intent(out) :: accepted
    type(test_case) :: tc
    integer :: row(0:max_generated_count),i,j,k,n,used,upper,donor,label
    integer,allocatable :: expanded(:,:)
    logical :: copied
    if(self%valid>=self%budget)error stop 'counted budget exhausted'
    copied=.false.
    used=0
    do while(self%remaining>0)
       self%remaining=self%remaining-1
       n=self%source(0)
       ! The generator and primitive labels cover the same slots.
       label=self%root%select_index(2)
       i=self%root%select_index(n+1)-1
       j=self%root%select_index(n)-1
       if(j>=i)j=j+1
       if(self%sized.and.n>1.and.min(i,j)==0)cycle
       row(0:n)=self%source(0:n)
       donor=merge(row(min(i,j)),row(max(i,j)),self%root%copy_left())
       row(i)=donor
       row(j)=donor
       ! A changed count cannot match a complete row before resizing.
       if(row(0)==n)then
          do k=1,self%calls
             if(self%seen(0,k)/=n)cycle
             if(all(self%seen(1:n,k)==row(1:n)))exit
          end do
          if(k<=self%calls)cycle
       end if
       copied=.true.
       used=n
       exit
    end do
    call self%root%next_case(tc)
    if(.not.copied)row(0)=int(tc%integer(0_wide,int(self%maximum,wide)))
    n=row(0)
    upper=self%maximum
    if(self%sized)upper=upper/max(1,n)
    do i=1,min(used,n)
       if(row(i)>upper)row(i)=min(1,upper)
    end do
    do i=used+1,n
       row(i)=int(tc%integer(0_wide,int(upper,wide)))
    end do
    if(self%calls==size(self%seen,2))then
       allocate(expanded(0:self%maximum,2*self%calls))
       expanded(:,:self%calls)=self%seen
       call move_alloc(expanded,self%seen)
    end if
    self%calls=self%calls+1
    self%seen(:n,self%calls)=row(:n)
    values=row(1:n)
    ! Filter before spending a valid case or choosing a copy source.
    if(self%sum_readings)then
       accepted=mod(sum(values),self%divisor)==0
    else
       accepted=mod(n,self%divisor)==0
    end if
    if(.not.accepted)return
    self%valid=self%valid+1
    if(.not.copied.and.self%valid>=10.and.n>0)then
       self%source(:n)=row(:n)
       self%remaining=5
    end if
  end subroutine

  ! Without shrinking, replay the original sample four times before
  ! reporting it. No extra random choices are consumed.
  subroutine confirm_total(self,minimum,through,history)
    class(counted_series),intent(in)::self
    integer,intent(in)::minimum,through
    type(counted_probe),allocatable,intent(out)::history(:)
    integer::n,total,i
    if(.not.self%sum_readings.or.self%calls==0)error stop 'no total sample'
    n=self%seen(0,self%calls)
    total=sum(self%seen(1:n,self%calls))
    if(total<minimum.or.total>through.or.mod(total,self%divisor)/=0)error stop 'last total did not fail'
    allocate(history(5))
    do i=1,5
       history(i)%phase='unreported'
       history(i)%verdict='fail'
       history(i)%draws=self%seen(0:n,self%calls)
    end do
    history(5)%phase='final'
  end subroutine

  ! Retain the empty-minimum entry point for callers of the original reducer.
  subroutine reduce_to_empty(self,through,history)
    class(counted_series),intent(inout)::self
    integer,intent(in)::through
    type(counted_probe),allocatable,intent(out)::history(:)
    call self%reduce_window(0,through,history)
  end subroutine

  subroutine reduce_window(self,minimum,through,history)
    class(counted_series),intent(inout)::self
    integer,intent(in)::minimum,through
    type(counted_probe),allocatable,intent(out)::history(:)
    type(counted_probe),allocatable::steps(:)
    integer,allocatable::original(:)
    integer::n,i,used,amount
    if(self%sum_readings.and.minimum>1)error stop 'positive total minimum unsupported'
    if(minimum<0.or.minimum>10)error stop 'unsupported counted minimum'
    if(minimum>0.and.self%maximum>10)error stop 'unsupported positive reduction'
    if(self%calls==0)error stop 'no counted sample'
    n=self%seen(0,self%calls)
    amount=n
    if(self%sum_readings)amount=sum(self%seen(1:n,self%calls))
    if(amount<minimum.or.amount>through.or.mod(amount,self%divisor)/=0)error stop 'last sample did not fail'
    original=self%seen(0:n,self%calls)
    if(self%sum_readings.and.minimum==1)then
       if(self%divisor/=1.or.original(2)==0)error stop 'unit reduction requires a positive first reading'
    end if
    allocate(steps(64))
    used=0
    do i=1,5
       call emit(original,'unreported',.false.)
    end do
    if(minimum==0)then
       call empty()
    else
       call emit([0],'shrink',.false.)
       amount=minimum+modulo(-minimum,self%divisor)
       select case(amount)
       case(1)
          if(n>1)call emit([1,original(2)],'shrink',.true.)
          if(original(2)/=0)call emit([1,0],'shrink',.false.)
          if(self%sum_readings.and.original(2)>1)then
             if(original(2)/=n)then
                do i=1,2
                   call emit([original(2)],'shrink',.false.)
                end do
             end if
             call emit([1,1],'shrink',.true.)
          end if
       case(2)
          call pair()
       case default
          call many(amount)
       end select
       call sweep(amount)
    end if
    history=steps(:used)
  contains
    subroutine empty()
      integer,allocatable::candidate(:)
      integer::i,k,x,pass,retry
      if(n>0.and.n<=10)then
         call emit([0],'shrink',.false.)
      else if(n>10)then
         do i=2,size(original)
            if(original(i)<1.or.original(i)>10)cycle
            candidate=original
            candidate(i)=0
            call emit(candidate,'shrink',.false.)
         end do
         ! Remove repeated values in first-appearance order. When the
         ! count itself repeats, replacing it changes the whole shape.
         candidate=original
         do i=1,size(original)
            x=original(i)
            if(x==0.or.any(original(:i-1)==x))cycle
            if(count(original==x)<2)cycle
            if(x==n)exit
            where(candidate==x)candidate=0
            call emit(candidate,'shrink',.true.)
         end do
         call emit([0],'shrink',.true.)
      end if
      do pass=1,merge(2,1,n>10)
         if(self%maximum>0)call probe([1],16)
         if(self%maximum>1)call probe([self%maximum],16)
         do retry=1,6
            do k=2,min(self%maximum-1,5)
               if(k/=n)call emit([k],'shrink',.false.)
            end do
         end do
      end do
      call emit([0],'final',.false.)
    end subroutine

    integer function bound(amount)
      integer,intent(in)::amount
      bound=self%maximum
      if(self%sized)bound=bound/amount
    end function

    subroutine pair()
      integer::a,b,j,order(8)
      logical::shorter(0:10)
      a=original(2)
      b=original(3)
      shorter=.false.
      shorter(a)=.true.
      call probe([1,a],0)
      do j=1,3
         call probe([1],16)
         shorter(steps(used)%draws(2))=.true.
      end do
      if(n>2)call emit([2,a,b],'shrink',.true.)
      if(a/=0)call probe([2,0,b],0)
      if(b/=0)call probe([2,a,0],0)
      ! The first element can also equal the count. Try a smaller
      ! singleton before moving all duplicate readings together.
      if(a==2)call try_shorter(shorter,1)
      if(a/=0.and.b/=0)call emit([2,0,0],'shrink',.true.)
      order=[0,1,2,4,3,7,8,bound(2)]
      do j=1,size(order)
         call try_shorter(shorter,order(j))
      end do
    end subroutine

    subroutine try_shorter(shorter,x)
      logical,intent(inout)::shorter(0:)
      integer,intent(in)::x
      if(x>bound(2).or.shorter(x))return
      shorter(x)=.true.
      call probe([1,x],0)
    end subroutine

    ! Match traces before the current attempt. During the neighbor
    ! sweep, stochastic extensions always have a larger count.
    logical function visited(row,prefix)
      integer,intent(in)::row(:)
      logical,intent(in)::prefix
      integer::index
      visited=.true.
      do index=1,used
         if(size(steps(index)%draws)<size(row))cycle
         if(.not.prefix.and.size(steps(index)%draws)/=size(row))cycle
         if(all(steps(index)%draws(:size(row))==row))return
      end do
      visited=.false.
    end function

    subroutine attempt(row,accepted)
      integer,intent(in)::row(:)
      logical,intent(in)::accepted
      if(.not.visited(row,.false.))call emit(row,'shrink',accepted)
    end subroutine

    subroutine many(m)
      integer,intent(in)::m
      integer::best(0:m),before(0:m),row(0:m),zeros(m),k,i,j,x,upper,masked
      integer::sizes(9),offsets(6),smaller(3)
      upper=bound(m)
      zeros=0
      do k=1,m-1
         call probe([k,original(2:k+1)],0)
         do j=1,3
            call probe([k],16)
         end do
      end do
      best=[m,original(2:m+1)]
      if(n>m)call emit(best,'shrink',.true.)
      do i=1,m
         row=best
         row(i)=0
         call attempt(row,.false.)
      end do

      ! Reduce equal values together in first-appearance order. If the
      ! count repeats, try lowering all its copies before clearing them.
      smaller=[m/2,m-2,m-1]
      do
         before=best
         do i=0,m
            x=before(i)
            if(x==0.or.any(before(:i-1)==x).or.count(best==x)<2)cycle
            if(x==m)then
               do j=1,size(smaller)
                  k=smaller(j)
                  row(:k)=merge(k,best(:k),best(:k)==m)
                  call attempt(row(:k),.false.)
               end do
            end if
            if(count(best(1:)==x)>=2)then
               where(best(1:)==x)best(1:)=0
               call attempt(best,.true.)
            end if
         end do
         if(all(before==best))exit
      end do
      do i=1,m
         best(i)=0
         call attempt(best,.true.)
      end do

      ! A completed choice sequence also rules out its shorter prefixes.
      do i=max(1,m-8),m-1
         if(.not.visited([m-1,zeros(:i)],.true.))call attempt([m-1,zeros(:i)],.false.)
      end do
      masked=ibclr(m,bit_size(m)-leadz(m)-1)
      sizes=[1,masked,m/2,m/3,m/5,m/7,m/10,m-2,m-1]
      do i=1,size(sizes)
         k=sizes(i)
         if(k>0)call attempt([k,zeros(:k)],.false.)
      end do
      k=m/2
      do while(k<m)
         call attempt([k,zeros(:k)],.false.)
         k=max(k+1,(m+k)/2)
      end do

      ! Transfer the removed count to a reading, then try nearby offsets.
      do i=1,min(8,m)-1
         k=m/2
         do while(k<m)
            if(i<=k.and.m-k<=upper)then
               row(:k)=[k,zeros(:k)]
               row(i)=m-k
               call attempt(row(:k),.false.)
            end if
            k=max(k+1,(m+k)/2)
         end do
      end do
      offsets=[2,4,3,7,8,upper]
      do i=1,min(m,4)-1
         do j=1,size(offsets)
            if(offsets(j)>upper)cycle
            row(:m-1)=[m-1,zeros(:m-1)]
            row(i)=offsets(j)
            call attempt(row(:m-1),.false.)
         end do
      end do
    end subroutine

    subroutine sweep(amount)
      integer,intent(in)::amount
      integer::pass,retry,k,j,hi,upper,base(amount),delta,floor
      logical::changed,known(amount,0:10)
      hi=self%maximum
      upper=bound(amount)
      floor=merge(1,0,self%sum_readings)
      base=floor
      known=.false.
      if(amount<=2)then
         do j=1,amount
            known(j,original(j+1))=.true.
         end do
      end if
      changed=any(original(2:amount+1)/=base)
      do pass=1,merge(2,1,changed)
         if(hi>amount)call probe([amount+1,base],16)
         if(hi>amount+1)call probe([hi,base],16)
         ! Endpoint probes allocate a fresh stream even with a full prefix.
         call elements(known,[min(floor+1,upper),upper],16)
         do retry=1,6
            do delta=1,5
               k=amount+delta
               if(k<=hi)then
                  if(k/=amount+1.and.k/=hi.and.(k/=n.or.changed))call probe([k,base],0)
                  if(bound(k)/=upper)then
                     do j=1,5
                        call probe([k],amount)
                     end do
                  end if
               end if
               k=amount-delta
               if(amount>=3.and.k>0)call attempt([k,base(:k)],.false.)
            end do
            call elements(known,[(j,j=floor+1,min(floor+5,upper))],0)
         end do
      end do
      call emit([amount,base],'final',.false.)
    end subroutine

    subroutine elements(known,values,extra)
      logical,intent(inout)::known(:,0:)
      integer,intent(in)::values(:),extra
      integer::row(size(known,1)),i,j,x
      do i=1,size(row)
         do j=1,size(values)
            x=values(j)
            if(known(i,x))cycle
            known(i,x)=.true.
            row=0
            row(i)=x
            if(size(row)>=3)then
               if(visited([size(row),row],.false.))cycle
            end if
            call probe([size(row),row],extra)
         end do
      end do
    end subroutine

    subroutine probe(prefix,extra)
      integer,intent(in)::prefix(:),extra
      integer::row(1+min(prefix(1),size(prefix)-1+extra)),j,upper
      type(test_case)::tc
      if(extra>0)call self%root%next_case(tc)
      upper=bound(prefix(1))
      row(:size(prefix))=prefix
      do j=size(prefix)+1,size(row)
         row(j)=int(tc%integer(0_wide,int(upper,wide)))
      end do
      call emit(row,'shrink',.false.)
    end subroutine

    subroutine emit(draws,phase,accepted)
      integer,intent(in)::draws(:)
      character(*),intent(in)::phase
      logical,intent(in)::accepted
      type(counted_probe),allocatable::expanded(:)
      integer::metric
      metric=draws(1)
      if(self%sum_readings)metric=sum(draws(2:))
      if(used==size(steps))then
         allocate(expanded(2*used))
         expanded(:used)=steps
         call move_alloc(expanded,steps)
      end if
      used=used+1
      steps(used)%phase=phase
      steps(used)%draws=draws
      steps(used)%accepted=accepted
      if(size(draws)/=draws(1)+1)then
         steps(used)%verdict='interrupted'
      else if(mod(metric,self%divisor)/=0)then
         steps(used)%verdict='reject'
      else if(metric>=minimum.and.metric<=through)then
         steps(used)%verdict='fail'
      else
         steps(used)%verdict='pass'
      end if
    end subroutine
  end subroutine
end module
