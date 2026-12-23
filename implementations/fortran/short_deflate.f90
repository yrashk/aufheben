! Single-block zlib writer for Hegel V1 recordings. Follows the
! miniz_oxide 0.8.9 match order and tie rules, via the Python port.
! See LICENSE.miniz and RFC 1951 sections 3.2 and 3.3.
module short_deflate
  implicit none
  private
  public :: envelope
  integer, parameter :: max_body=8192
  integer, parameter :: lengths(0:28)=[3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31, &
       35,43,51,59,67,83,99,115,131,163,195,227,258]
  integer, parameter :: distances(0:25)=[1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769, &
       1025,1537,2049,3073,4097,6145]
  integer, parameter :: order(19)=[16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]

  type alphabet
     integer :: width(0:287),code(0:287),size
  end type
  type token
     integer :: symbol,span,distance
  end type
  type writer
     character(max_body) :: bytes
     integer :: bits,used,count
  end type
contains
  ! Write low bits first. Once the block fills the input size the raw
  ! representation wins, so further output can be discarded.
  subroutine put(out,value,n)
    type(writer),intent(inout) :: out
    integer,intent(in) :: value,n
    out%bits=ior(out%bits,shiftl(value,out%used))
    out%used=out%used+n
    do while(out%used>=8)
       out%count=out%count+1
       if(out%count<=max_body)out%bytes(out%count:out%count)=achar(iand(out%bits,255))
       out%bits=shiftr(out%bits,8)
       out%used=out%used-8
    end do
  end subroutine

  ! Canonical Huffman codes use the opposite bit order to the extra fields.
  subroutine assign_codes(book)
    type(alphabet),intent(inout) :: book
    integer :: code,i,w,j,r
    code=0
    do w=1,maxval(book%width(:book%size-1))
       code=code*2
       do i=0,book%size-1
          if(book%width(i)/=w)cycle
          r=0
          do j=0,w-1
             r=2*r+ibits(code,j,1)
          end do
          book%code(i)=r
          code=code+1
       end do
    end do
  end subroutine

  ! Cap the code lengths, then recover one slot per split at the
  ! deepest allowed level. Equal frequencies favor the larger symbol.
  subroutine limit_widths(book,freq,limit)
    type(alphabet),intent(inout) :: book
    integer,intent(in) :: freq(0:),limit
    integer :: counts(limit),remaining(size(freq)),occupied,i,w
    counts=0
    do i=0,book%size-1
       w=min(book%width(i),limit)
       if(w>0)counts(w)=counts(w)+1
    end do
    occupied=0
    do w=1,limit
       occupied=2*occupied+counts(w)
    end do
    do while(occupied>2**limit)
       counts(limit)=counts(limit)-1
       w=limit-1
       do while(counts(w)==0)
          w=w-1
       end do
       counts(w)=counts(w)-1
       counts(w+1)=counts(w+1)+2
       occupied=occupied-1
    end do
    remaining=freq
    do w=1,limit
       do while(counts(w)>0)
          i=maxloc(remaining,dim=1,back=.true.)
          book%width(i-1)=w
          remaining(i)=0
          counts(w)=counts(w)-1
       end do
    end do
  end subroutine

  subroutine build(book,freq,minimum,limit)
    type(alphabet),intent(out) :: book
    integer,intent(in) :: freq(0:),minimum,limit
    integer :: weight(0:575),parent(0:575),first,second,i,j,next
    book%size=minimum
    book%width=0
    parent=-1
    weight(:size(freq)-1)=freq
    next=size(freq)
    do
       ! Scan in symbol order. Ties prefer leaves, then older subtrees.
       first=-1
       second=-1
       do i=0,next-1
          if(weight(i)==0)cycle
          if(first<0)then
             first=i
          else if(weight(i)<weight(first))then
             second=first
             first=i
          else if(second<0)then
             second=i
          else if(weight(i)<weight(second))then
             second=i
          end if
       end do
       if(second<0)exit
       weight(next)=weight(first)+weight(second)
       weight(first)=0
       weight(second)=0
       parent(first)=next
       parent(second)=next
       next=next+1
    end do
    do i=0,size(freq)-1
       if(freq(i)==0)cycle
       book%size=max(book%size,i+1)
       j=i
       do while(parent(j)>=0)
          book%width(i)=book%width(i)+1
          j=parent(j)
       end do
       book%width(i)=max(1,book%width(i))
    end do
    if(maxval(book%width)>limit)call limit_widths(book,freq,limit)
    call assign_codes(book)
  end subroutine

  subroutine emit(out,book,symbol)
    type(writer),intent(inout) :: out
    type(alphabet),intent(in) :: book
    integer,intent(in) :: symbol
    call put(out,book%code(symbol),book%width(symbol))
  end subroutine

  subroutine dynamic_header(out,lit,dist)
    type(writer),intent(inout) :: out
    type(alphabet),intent(in) :: lit,dist
    type(alphabet) :: codes
    integer, parameter :: max_widths=286+size(distances)
    integer :: widths(max_widths),hist(0:18),i,n,k,w,total,j,count
    type(token) :: runs(max_widths)
    total=lit%size+dist%size
    widths(:total)=[lit%width(:lit%size-1),dist%width(:dist%size-1)]
    i=1
    j=0
    do while(i<=total)
       w=widths(i)
       n=1
       do while(i+n<=total)
          if(widths(i+n)/=w)exit
          n=n+1
       end do
       i=i+n
       if(w>0)then
          j=j+1
          runs(j)=token(w,0,0)
          n=n-1
       end if
       do while(n>=3)
          k=min(n,merge(6,138,w>0))
          j=j+1
          if(w>0)then
             runs(j)=token(16,k-3,2)
          else if(k<=10)then
             runs(j)=token(17,k-3,3)
          else
             runs(j)=token(18,k-11,7)
          end if
          n=n-k
       end do
       runs(j+1:j+n)=token(w,0,0)
       j=j+n
    end do
    hist=0
    do i=1,j
       k=runs(i)%symbol
       hist(k)=hist(k)+1
    end do
    call build(codes,hist,19,7)
    count=19
    do while(count>4)
       if(codes%width(order(count))/=0)exit
       count=count-1
    end do
    call put(out,5,3)
    call put(out,lit%size-257,5)
    call put(out,dist%size-1,5)
    call put(out,count-4,4)
    do i=1,count
       call put(out,codes%width(order(i)),3)
    end do
    do i=1,j
       call emit(out,codes,runs(i)%symbol)
       call put(out,runs(i)%span,runs(i)%distance)
    end do
  end subroutine

  subroutine match(data,prior,i,initial,n,d)
    integer,intent(in) :: data(0:),prior(0:),i,initial
    integer,intent(out) :: n,d
    integer :: limit,j,k,probe,group
    n=initial
    d=0
    limit=min(258,size(data)-i)
    if(limit<=initial)return
    j=i
    ! Level six probes three candidates at a time, advancing to the
    ! next group after the first matching two-byte suffix.
    do probe=1,merge(43,11,initial<32)
       do group=1,3
          j=prior(j)
          if(j==0)return
          if(data(i+n-1)/=data(j+n-1).or.data(i+n)/=data(j+n))cycle
          do k=0,limit-1
             if(data(j+k)/=data(i+k))exit
          end do
          if(k>n)then
             n=k
             d=i-j
          end if
          if(n==limit)return
          exit
       end do
    end do
  end subroutine

  integer function slot(bases,x)
    integer,intent(in) :: bases(0:),x
    slot=ubound(bases,1)
    do while(bases(slot)>x)
       slot=slot-1
    end do
  end function

  subroutine tokenize(data,items,count)
    integer,intent(in) :: data(0:)
    type(token),intent(out) :: items(:)
    integer,intent(out) :: count
    integer,allocatable :: heads(:)
    integer :: prior(0:size(data)-1),i,key,n,d,next,offset
    allocate(heads(0:32767),source=0)
    prior=0
    do i=1,size(data)-3
       key=iand(ieor(ieor(data(i)*1024,data(i+1)*32),data(i+2)),32767)
       prior(i)=heads(key)
       heads(key)=i
    end do
    i=0
    count=0
    do while(i<size(data))
       call match(data,prior,i,2,n,d)
       do while(d/=0.and.n<128)
          call match(data,prior,i+1,n,next,offset)
          if(offset==0)exit
          count=count+1
          items(count)=token(data(i),0,0)
          n=next
          d=offset
          i=i+1
       end do
       count=count+1
       if(d==0)then
          items(count)=token(data(i),0,0)
          i=i+1
       else
          items(count)=token(257+slot(lengths,n),n,d)
          i=i+n
       end if
    end do
    count=count+1
    items(count)=token(256,0,0)
  end subroutine

  function envelope(raw)result(saved)
    character(*),intent(in) :: raw
    character(:),allocatable :: saved
    type(writer) :: out
    type(alphabet) :: lit,dist
    type(token) :: items(max_body+1)
    integer :: data(max_body),lh(0:285),dh(0:ubound(distances,1)),n,i,count,s,k,a,b
    saved=achar(0)//raw
    n=len(raw)
    if(n<9.or.n>max_body)return
    a=1
    b=0
    do i=1,n
       data(i)=iachar(raw(i:i))
       a=mod(a+data(i),65521)
       b=mod(b+a,65521)
    end do
    call tokenize(data(:n),items,count)
    out=writer('',0,0,0)
    if(n<48)then
       call put(out,3,3)
       lit%size=288
       lit%width(:143)=8
       lit%width(144:255)=9
       lit%width(256:279)=7
       lit%width(280:)=8
       dist%size=32
       dist%width(:31)=5
       call assign_codes(lit)
       call assign_codes(dist)
    else
       lh=0
       dh=0
       do i=1,count
          s=items(i)%symbol
          lh(s)=lh(s)+1
          if(items(i)%distance>0)then
             k=slot(distances,items(i)%distance)
             dh(k)=dh(k)+1
          end if
       end do
       call build(lit,lh,257,15)
       call build(dist,dh,1,15)
       call dynamic_header(out,lit,dist)
    end if
    do i=1,count
       s=items(i)%symbol
       call emit(out,lit,s)
       if(items(i)%distance==0)cycle
       k=s-257
       call put(out,items(i)%span-lengths(k),merge(0,max(0,k/4-1),k==28))
       k=slot(distances,items(i)%distance)
       call emit(out,dist,k)
       call put(out,items(i)%distance-distances(k),max(0,k/2-1))
    end do
    if(out%used>0)call put(out,0,8-out%used)
    if(out%count+6>=n)return
    saved=achar(1)//achar(120)//achar(156)//out%bytes(:out%count)// &
         achar(b/256)//achar(mod(b,256))//achar(a/256)//achar(mod(a,256))
  end function
end module
