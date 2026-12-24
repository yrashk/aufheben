! One-choice reduction for integer and affine failure windows.
! Pass order and distance searches follow Aufheben's ../c/scalar.inc.
module scalar_windows
  use aufheben, only: wide, limit
  use recordings, only: less
  implicit none
  private
  public :: scalar_window, attempt, reduce_window
  type scalar_window
     integer(wide) :: lo,hi,scale=1,offset=0,first,last=limit,divisor=1
     logical :: even=.false.
     character(:),allocatable :: factor,bias,modulus,lower,upper
   contains
     procedure :: verdict,image,classify
  end type
  type attempt
     integer(wide) :: raw
     character(6) :: outcome
     logical :: accepted
  end type
  integer,parameter :: reduce=1,inspect=2,probe=3
  integer,parameter :: mask=1,shift=2,by_two=3,by_one=4
contains
  ! Signed decimal columns as in the Pascal and C projection workers.
  ! A negative carry past the last guard digit means we need the opposite sign.
  function image(self,raw) result(text)
    class(scalar_window),intent(in) :: self
    character(*),intent(in) :: raw
    character(:),allocatable :: text
    integer,allocatable :: columns(:)
    integer :: i,j,n,k,polarity,carry,total,digit,product_sign,bias_sign
    if(self%factor=='1'.and.self%bias=='0')then
       text=raw
       return
    end if
    n=max(len(raw)+len(self%factor),len(self%bias))+1
    allocate(columns(n),source=0)
    product_sign=merge(-1,1,(raw(:1)=='-').neqv.(self%factor(:1)=='-'))
    bias_sign=merge(-1,1,self%bias(:1)=='-')
    do i=len(self%bias),merge(2,1,bias_sign<0),-1
       columns(len(self%bias)-i+1)=bias_sign*(iachar(self%bias(i:i))-48)
    end do
    do i=len(raw),merge(2,1,raw(:1)=='-'),-1
       do j=len(self%factor),merge(2,1,self%factor(:1)=='-'),-1
          k=len(raw)-i+len(self%factor)-j+1
          columns(k)=columns(k)+product_sign*(iachar(raw(i:i))-48)*(iachar(self%factor(j:j))-48)
       end do
    end do
    allocate(character(n)::text)
    do polarity=1,-1,-2
       carry=0
       do i=1,n
          total=polarity*columns(i)+carry
          digit=modulo(total,10)
          text(n-i+1:n-i+1)=achar(48+digit)
          carry=(total-digit)/10
       end do
       if(carry>=0)exit
    end do
    i=verify(text,'0')
    if(i==0)i=n
    text=text(i:)
    if(polarity<0)text='-'//text
  end function

  logical function divisible(y,d)
    character(*),intent(in) :: y,d
    character(:),allocatable :: r
    integer :: i,j,k,v,borrow
    divisible=.true.
    if(d=='1')return
    r='0'
    do i=merge(2,1,y(:1)=='-'),len(y)
       if(r=='0')then
          r=y(i:i)
       else
          r=r//y(i:i)
       end if
       ! Appending a digit preserves r < 10*d. At most nine subtractions.
       do while(.not.less(r,d))
          borrow=0
          k=len(d)
          do j=len(r),1,-1
             v=iachar(r(j:j))-48-borrow
             if(k>0)v=v-(iachar(d(k:k))-48)
             k=k-1
             borrow=merge(1,0,v<0)
             r(j:j)=achar(48+v+10*borrow)
          end do
          j=verify(r,'0')
          if(j==0)j=len(r)
          r=r(j:)
       end do
    end do
    divisible=r=='0'
  end function

  function classify(self,y) result(status)
    class(scalar_window),intent(in) :: self
    character(*),intent(in) :: y
    character(6) :: status
    status='reject'
    if(self%even.and.btest(iachar(y(len(y):)),0))return
    if(.not.divisible(y,self%modulus))return
    status='pass'
    if(len(self%lower)==0)return
    if(less(y,self%lower))return
    if(len(self%upper)>0)then
       if(less(self%upper,y))return
    end if
    status='fail'
  end function

  function verdict(self,x) result(status)
    class(scalar_window),intent(in) :: self
    integer(wide),intent(in) :: x
    integer(wide) :: y
    character(6) :: status
    character(45) :: raw
    if(allocated(self%factor))then
       write(raw,'(i0)')x
       status=self%classify(self%image(trim(raw)))
       return
    end if
    y=self%scale*x+self%offset
    if(mod(y,self%divisor)/=0.or.(self%even.and.mod(y,2_wide)/=0))then
       status='reject'
    else if(y>=self%first.and.y<=self%last)then
       status='fail'
    else
       status='pass'
    end if
  end function

  integer(wide) function rank_of(v)
    integer(wide),intent(in) :: v
    rank_of=2*abs(v)-merge(1,0,v>0)
  end function

  subroutine reduce_window(p,initial,steps,final)
    type(scalar_window),intent(in) :: p
    integer(wide),intent(in) :: initial
    type(attempt),allocatable,intent(out) :: steps(:)
    integer(wide),intent(out) :: final
    type(attempt),allocatable :: seen(:)
    integer(wide) :: anchor,direction,lo,hi,best,old
    integer :: order(7),i,used,adopted
    logical :: improved(7),coarse

    anchor=max(p%lo,min(0_wide,p%hi))
    direction=merge(-1,1,p%hi<0)
    lo=min(0_wide,p%lo-anchor)
    hi=p%hi-anchor
    if(direction<0)then
       hi=-lo
       lo=0
    end if
    best=direction*(initial-anchor)
    coarse=p%lo==0.and.initial<=10
    allocate(seen(64))
    seen(1)=attempt(initial,'fail',.false.)
    used=1
    adopted=0
    order=[1,2,3,4,5,6,7]
    do
       do i=1,7
          old=best
          call run_pass(order(i))
          improved(i)=best/=old
       end do
       if(.not.any(improved))exit
       order=[pack(order,improved),pack(order,.not.improved)]
    end do
    steps=seen(2:used)
    final=anchor+direction*best
  contains
    logical function try(v,mode) result(taken)
      integer(wide),value :: v
      integer,intent(in) :: mode
      type(attempt),allocatable :: grown(:)
      integer(wide) :: raw
      integer :: j
      logical :: better,fresh
      taken=v==best
      if(taken.or.v<lo.or.v>hi.or.adopted>=500)return
      better=rank_of(v)<rank_of(best)
      if(.not.better.and.mode==reduce)return
      raw=anchor+direction*v
      do j=1,used
         if(seen(j)%raw==raw)exit
      end do
      fresh=j>used
      if(fresh)then
         if(used==size(seen))then
            allocate(grown(2*used))
            grown(:used)=seen
            call move_alloc(grown,seen)
         end if
         used=j
         seen(j)=attempt(raw,p%verdict(raw),.false.)
      end if
      ! An inspected choice can be adopted later without a second callback.
      taken=better.and.mode/=inspect.and.seen(j)%outcome=='fail'
      if(taken)then
         if(fresh)seen(j)%accepted=.not.(coarse.and.v==0)
         best=v
         adopted=adopted+1
      end if
    end function

    logical function lower(v)
      integer(wide),value :: v
      lower=try(v,reduce)
      if(.not.lower.and.v/=0)lower=try(-v,reduce)
    end function

    logical function step(kind,base,k) result(ok)
      integer,intent(in) :: kind
      integer(wide),intent(in) :: base,k
      integer(wide) :: delta
      integer :: bits
      ok=.false.
      select case(kind)
      case(mask)
         bits=bit_size(base)-leadz(base)
         if(k<bits)ok=lower(ibits(base,0,bits-int(k)))
      case(shift)
         ok=lower(shiftr(base,int(min(64_wide,k))))
      case default
         delta=merge(2,1,kind==by_two)*k
         if(base>=delta)ok=lower(base-delta)
      end select
    end function

    subroutine search(kind)
      integer,intent(in) :: kind
      integer(wide) :: base,k,left,right
      base=abs(best)
      k=1
      do while(step(kind,base,k))
         k=merge(k+1,k*2,k<5)
      end do
      if(k<=5)return
      left=k/2
      right=k
      do while(right-left>1)
         k=(left+right)/2
         if(step(kind,base,k))then
            left=k
         else
            right=k
         end if
      end do
    end subroutine

    subroutine minimize()
      integer,parameter :: divisors(4)=[3,5,7,10]
      integer :: bits,d,base,keep,stride
      integer(wide) :: n,x,power,previous
      logical :: accepted
      accepted=lower(0_wide)
      accepted=lower(1_wide)
      call search(mask)
      x=abs(best)
      if(x>255)then
         accepted=lower(shiftr(x,int(bit_size(x)-leadz(x)-8)))
         accepted=lower(iand(x,255_wide))
      end if
      do while(best/=0)
         previous=abs(best)
         call search(shift)
         do d=1,size(divisors)
            if(abs(best)>=divisors(d))accepted=lower(abs(best)/divisors(d))
         end do
         n=abs(best)
         do d=2,1000
            if(d*d>n)exit
            if(mod(n,int(d,wide))/=0)cycle
            if(d>7)accepted=lower(abs(best)/d)
            do while(mod(n,int(d,wide))==0)
               n=n/d
            end do
         end do
         if(n>7)accepted=lower(abs(best)/n)
         do base=10,2,-8
            n=abs(best)
            power=base
            do while(power<n.and.mod(n,power)==0)
               if(mod(n,power*base)/=0)then
                  accepted=lower(power)
                  exit
               end if
               power=power*base
            end do
         end do
         call search(by_two)
         call search(by_one)
         if(abs(best)==previous)exit
      end do
      x=abs(best)
      bits=bit_size(x)-leadz(x)
      keep=2
      stride=1
      do while(bits>8.and.keep<bits)
         if(try(sign(shiftr(x,bits-keep),best),reduce))exit
         if(keep>=8.and.popcnt(keep)==1)stride=keep/2
         keep=keep+stride
      end do
    end subroutine

    ! The shorter side of a signed range interleaves with the longer one.
    subroutine neighbor(v,delta)
      integer(wide),value :: v
      integer,intent(in) :: delta
      integer(wide) :: paired,pos
      logical :: accepted
      paired=min(-lo,hi)
      pos=merge(rank_of(v),abs(v)+paired,abs(v)<=paired)+delta
      if(pos<0.or.pos>hi-lo)return
      if(pos<=2*paired)then
         v=merge((pos+1)/2,-pos/2,btest(pos,0))
      else
         v=merge(pos-paired,paired-pos,hi> -lo)
      end if
      accepted=try(v,probe)
    end subroutine

    subroutine run_pass(id)
      integer,intent(in) :: id
      integer(wide) :: prev,a,b,mid
      integer :: d
      logical :: accepted
      select case(id)
      case(1)
         accepted=try(0_wide,reduce)
      case(2)
         if(best<0)accepted=try(-best,reduce)
      case(3)
         do
            prev=best
            call minimize()
            if(best==prev)exit
         end do
      case(4,5)
         do
            prev=best
            a=0
            b=merge(best,0_wide,direction>0)
            do while(b-a>1)
               mid=(a+b)/2
               if(try(mid,reduce))then
                  b=mid
               else
                  a=mid
               end if
            end do
            if(best==prev)exit
         end do
         if(id==5.and.best/=0)accepted=try(best-sign(1_wide,best),inspect)
      case(6)
         call neighbor(best,1)
         accepted=try(merge(lo,hi,-lo>=hi),probe)
      case(7)
         prev=best
         do d=1,5
            call neighbor(prev,d)
            call neighbor(prev,-d)
         end do
      end select
    end subroutine
  end subroutine
end module
