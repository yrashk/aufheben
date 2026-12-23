module recordings
  use short_deflate, only: envelope
  use iso_c_binding, only: c_int,c_long,c_char
  use iso_fortran_env, only: int64
  implicit none
  private
  public :: replay_integer, replay_list, replay_counted, record_small_integers, less, valid_decimal
  public :: counted_total, encode_callback, decode_callback
  integer,parameter :: wide=selected_int_kind(38)
  type,public :: callback_choice
     integer(wide) :: value,lo,hi
     logical :: flag
  end type
  type,public :: recorded_integer
     character(:),allocatable :: value
  end type
  integer,parameter :: limit=1048576, max_count=1024
  character(*),parameter :: alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
  interface
     integer(c_int) function uncompress(dest,n,src,m) bind(c,name='uncompress')
       import c_int,c_long,c_char
       character(c_char),intent(out)::dest(*)
       character(c_char),intent(in)::src(*)
       integer(c_long),intent(inout)::n
       integer(c_long),value::m
     end function
  end interface
contains
  function encode(bytes)result(text)
    character(*),intent(in)::bytes
    character(:),allocatable::text
    integer::bits,n,i,j,k
    text=repeat('=',4*((len(bytes)+2)/3))
    bits=0; n=0; j=0
    do i=1,len(bytes)
       bits=bits*256+iachar(bytes(i:i)); n=n+8
       do while(n>=6)
          n=n-6; j=j+1
          k=1+shiftr(bits,n)
          text(j:j)=alphabet(k:k)
          bits=mod(bits,2**n)
       end do
    end do
    if(n>0)then
       k=1+shiftl(bits,6-n)
       text(j+1:j+1)=alphabet(k:k)
    end if
  end function

  ! Canonical signed-byte integer choices for generated small counts.
  function record_small_integers(values)result(blob)
    integer,intent(in)::values(:)
    character(:),allocatable::blob,body
    integer::i
    if(size(values)>255.or.any(values<0).or.any(values>127))error stop 'small integer tape overflow'
    body=achar(size(values))//repeat(achar(0),3)
    do i=1,size(values)
       body=body//achar(0)//achar(10)//achar(1)//repeat(achar(0),3)//achar(values(i))
    end do
    blob=encode(envelope(body))
  end function

  subroutine unpack_blob(text,data)
    character(*),intent(in)::text
    character(:),allocatable,intent(out)::data
    character(:),allocatable::bytes,buf
    integer::i,j,k,bits,n,pad
    integer(c_long)::size
    if(len(text)<4.or.len(text)>2*limit.or.mod(len(text),4)/=0)return
    allocate(character(len(text))::bytes)
    bits=0; n=0; j=0; pad=0
    do i=1,len(text)
       if(text(i:i)=='=')then
          pad=pad+1
          cycle
       end if
       k=index(alphabet,text(i:i))-1
       if(k<0.or.pad/=0)return
       bits=bits*64+k; n=n+6
       if(n>=8)then
          n=n-8; j=j+1
          bytes(j:j)=achar(shiftr(bits,n))
          bits=mod(bits,2**n)
       end if
    end do
    if(j<2.or.pad>2.or.n/=2*pad.or.bits/=0)return
    select case(iachar(bytes(1:1)))
    case(0)
       if(j-1<=limit)data=bytes(2:j)
    case(1)
       allocate(character(limit)::buf)
       size=limit
       if(uncompress(buf,size,bytes(2:j),int(j-1,c_long))==0)data=buf(:size)
    end select
  end subroutine

  ! Canonical V1 records store only the value and the draw kind. Bounds
  ! are recalculated by the callback, including for dependent draws.
  function encode_callback(choices) result(blob)
    type(callback_choice),intent(in)::choices(:)
    character(:),allocatable::blob,body
    integer::i,j,n,pos
    integer(wide)::x
    character(16)::bytes
    if(size(choices)>(limit-4)/2)error stop 'too many callback choices'
    allocate(character(min(limit,4+22*size(choices)))::body)
    do j=0,3
       body(j+1:j+1)=achar(ibits(size(choices),8*j,8))
    end do
    pos=5
    do i=1,size(choices)
       x=choices(i)%value
       if(choices(i)%flag)then
          if(pos+1>limit)error stop 'callback tape too large'
          body(pos:pos+1)=achar(1)//achar(int(x))
          pos=pos+2
       else
          n=0
          do
             n=n+1
             bytes(n:n)=achar(int(ibits(x,0,8)))
             if(x>=-128.and.x<=127)exit
             x=shifta(x,8)
          end do
          if(pos+5+n>limit)error stop 'callback tape too large'
          body(pos:pos+5+n)=achar(0)//achar(10)//achar(n)//repeat(achar(0),3)//bytes(:n)
          pos=pos+6+n
       end if
    end do
    blob=encode(envelope(body(:pos-1)))
  end function

  subroutine decode_callback(blob,choices,ok)
    character(*),intent(in)::blob
    type(callback_choice),allocatable,intent(out)::choices(:)
    logical,intent(out)::ok
    character(:),allocatable::data
    integer::i,j,n,pos,tag,width
    integer(wide)::x
    ok=.false.
    call unpack_blob(blob,data)
    if(.not.allocated(data))return
    pos=1
    n=count32()
    if(n<0.or.n>(len(data)-4)/2)return
    allocate(choices(n))
    do i=1,size(choices)
       if(pos+1>len(data))return
       tag=iachar(data(pos:pos))
       width=iachar(data(pos+1:pos+1))
       pos=pos+2
       choices(i)%flag=tag==1
       select case(tag)
       case(1)
          if(width>1)return
          choices(i)%value=width
       case(0)
          if(width>10)return
          n=2**mod(width,5)
          if(width==10)n=count32()
          if(n<0.or.n>16.or.pos+n-1>len(data))return
          x=0
          if(n>0)then
             if(btest(iachar(data(pos+n-1:pos+n-1)),7))then
                if(width<5.or.width==10)then
                   x=-1
                else if(n==16)then
                   return
                end if
             end if
          end if
          do j=pos+n-1,pos,-1
             x=ior(shiftl(x,8),int(iachar(data(j:j)),wide))
          end do
          choices(i)%value=x
          pos=pos+n
       case default
          return
       end select
    end do
    ok=pos==len(data)+1
  contains
    integer function count32()
      integer::j
      count32=-1
      if(pos+3>len(data))return
      count32=0
      do j=pos+3,pos,-1
         count32=count32*256+iachar(data(j:j))
         if(count32>limit)then
            count32=-1
            return
         end if
      end do
      pos=pos+4
    end function
  end subroutine

  logical function valid_decimal(s)
    character(*),intent(in)::s
    integer::i
    valid_decimal=.false.
    if(len(s)==0)return
    i=merge(2,1,s(1:1)=='-')
    if(i>len(s))return
    if(s(i:i)=='0'.and.s/='0')return
    valid_decimal=verify(s(i:),'0123456789')==0
  end function

  ! Numeric order on canonical signed decimal strings.
  logical function less(a,b)
    character(*),intent(in)::a,b
    logical::neg
    neg=a(1:1)=='-'
    if(neg.neqv.(b(1:1)=='-'))then
       less=neg
    else if(len(a)/=len(b))then
       less=(len(a)<len(b)).neqv.neg
    else
       less=merge(a>b,a<b,neg)
    end if
  end function

  ! Base 10^9 groups avoid converting a saved value through a machine integer.
  function signed_text(bytes)result(text)
    character(*),intent(in)::bytes
    character(:),allocatable::text
    integer(int64),parameter::base=1000000000_int64
    integer(int64)::parts(len(bytes)+1),carry
    character(10)::chunk
    integer::i,j,n
    logical::neg
    neg=iachar(bytes(len(bytes):))>=128
    parts=0; n=1
    do i=len(bytes),1,-1
       carry=iachar(bytes(i:i))
       if(neg)carry=255-carry+merge(1,0,i==1)
       do j=1,n
          carry=carry+parts(j)*256
          parts(j)=mod(carry,base)
          carry=carry/base
       end do
       if(carry/=0)then
          n=n+1; parts(n)=carry
       end if
    end do
    write(chunk,'(i0)')parts(n)
    text=trim(chunk)
    if(neg)text='-'//text
    do i=n-1,1,-1
       write(chunk,'(i9.9)')parts(i)
       text=text//chunk(:9)
    end do
  end function

  subroutine replay_integer(blob,lo,hi,value,canonical,ok)
    character(*),intent(in)::blob,lo,hi
    character(:),allocatable,intent(out)::value,canonical
    logical,intent(out)::ok
    type(recorded_integer)::one(1)
    call replay_list(blob,lo,hi,one,canonical,ok)
    if(ok)call move_alloc(one(1)%value,value)
  end subroutine

  ! The count in slot zero only describes the shape. Even 1,024 readings
  ! at huge(int64) fit when each is widened before addition.
  pure function counted_total(values) result(total)
    integer(int64),intent(in)::values(0:)
    integer(selected_int_kind(38))::total
    total=sum(int(values(1:),kind(total)))
  end function

  ! A count followed by n integers occupies n+1 fixed slots. Validate the
  ! count first so the maximum never determines the space allocated.
  subroutine replay_counted(blob,lo,hi,sized,values,upper,canonical,ok)
    character(*),intent(in)::blob
    integer(int64),intent(in)::lo,hi
    logical,intent(in)::sized
    integer(int64),allocatable,intent(out)::values(:)
    integer(int64),intent(out)::upper
    character(:),allocatable,intent(out)::canonical
    logical,intent(out)::ok
    character(20)::a,b
    character(:),allocatable::first,prefix
    type(recorded_integer),allocatable::choices(:)
    integer(int64)::n,lower
    integer::i
    logical::valid
    ok=.false.
    if(lo<0.or.hi<lo)return
    write(a,'(i0)')lo
    write(b,'(i0)')hi
    call replay_integer(blob,trim(a),trim(b),first,prefix,valid)
    if(.not.valid)return
    read(first,*)n
    if(n>max_count)return
    lower=lo
    upper=hi
    if(sized)then
       lower=0
       upper=hi/max(n,1_int64)
    end if
    allocate(choices(n+1))
    call replay_list(blob,'0',trim(b),choices,canonical,valid)
    if(.not.valid)return
    allocate(values(0:n))
    do i=0,int(n)
       read(choices(i+1)%value,*)values(i)
    end do
    ok=all(values(1:)>=lower.and.values(1:)<=upper)
  end subroutine

  ! The shape of values sets the number of top-level integer choices to consume.
  ! The output array sets the maximum length. Pass minimum and used
  ! together for variable lengths. Only values(:used) are consumed.
  subroutine replay_list(blob,lo,hi,values,canonical,ok,minimum,used)
    character(*),intent(in)::blob,lo,hi
    type(recorded_integer),intent(out)::values(:)
    character(:),allocatable,intent(out)::canonical
    logical,intent(out)::ok
    integer,optional,intent(in)::minimum
    integer,optional,intent(out)::used
    character(:),allocatable::data,tape
    integer::pos,required,n,records
    logical::valid,variable,decision,stopped
    ok=.false.
    if(present(used))used=0
    required=size(values)
    if(present(minimum))required=minimum
    if(size(values)>max_count+1.or.required<0.or.required>size(values))return
    variable=required/=size(values)
    if(variable.and..not.present(used))return
    decision=variable
    stopped=.false.
    n=0
    if(.not.valid_decimal(lo).or..not.valid_decimal(hi))return
    if(less(hi,lo))return
    tape=repeat(achar(0),4)
    call unpack_blob(blob,data)
    if(.not.allocated(data))return
    pos=1; valid=.true.
    call choices(0)
    if(.not.valid)return
    if(.not.stopped.and.n/=size(values))return
    records=n
    if(variable)then
       ! Even without a saved slot at maximum, the final stop is forced.
       tape=tape//achar(1)//achar(0)
       records=2*n+1
    end if
    tape(:2)=achar(mod(records,256))//achar(records/256)
    if(present(used))used=n
    canonical=encode(envelope(tape))
    ok=.true.
  contains
    subroutine keep(i,bytes)
      integer,intent(in)::i
      character(*),intent(in)::bytes
      integer::n,last,prev
      n=len(bytes)
      do while(n>1)
         last=iachar(bytes(n:n)); prev=iachar(bytes(n-1:n-1))
         if(.not.((last==0.and.prev<128).or.(last==255.and.prev>=128)))exit
         n=n-1
      end do
      values(i)%value=signed_text(bytes(:n))
      if(less(values(i)%value,lo).or.less(hi,values(i)%value))then
         valid=.false.
         return
      end if
      tape=tape//achar(0)//achar(10)//achar(mod(n,256))//achar(n/256)//repeat(achar(0),2)//bytes(:n)
    end subroutine

    integer function take(k)
      integer,intent(in)::k
      take=0
      if(k>len(data)-pos+1)valid=.false.
      if(.not.valid)return
      take=pos
      pos=pos+k
    end function
    integer function byte()
      integer::i
      i=take(1)
      byte=0
      if(valid)byte=iachar(data(i:i))
    end function
    integer function count32()
      integer::i,j
      i=take(4)
      count32=0
      if(.not.valid)return
      do j=i+3,i,-1
         count32=count32*256+iachar(data(j:j))
         if(count32>limit)then
            valid=.false.
            count32=0
            return
         end if
      end do
    end function
    recursive subroutine choices(depth)
      integer,intent(in)::depth
      integer::total,i,tag,width,k,start
      total=count32()
      if(depth>100)valid=.false.
      if(.not.valid)return
      do i=1,total
         tag=byte()
         if(.not.valid)return
         select case(tag)
         case(0)
            width=byte()
            select case(width)
            case(0:9)
               k=2**mod(width,5)
            case(10)
               k=count32()
            case default
               valid=.false.; return
            end select
         case(1)
            k=1
         case(2)
            k=8
         case(3)
            k=count32()
         case(4)
            k=4*count32()
         case(5)
            call choices(depth+1)
            k=0
         case default
            valid=.false.; return
         end select
         start=take(k)
         if(.not.valid)return
         if(depth/=0.or.stopped.or.n==size(values))cycle
         if(decision)then
            ! A required continuation consumes any well-formed slot.
            if(n>=required)then
               if(tag/=1)then
                  valid=.false.; return
               end if
               stopped=iachar(data(start:start))==0
               if(stopped)cycle
            end if
            tape=tape//achar(1)//achar(1)
            decision=.false.
         else
            if(tag/=0.or.k>4096)then
               valid=.false.; return
            end if
            n=n+1
            if(k==0.or.(width>=5.and.width<=9))then
               call keep(n,data(start:start+k-1)//achar(0))
            else
               call keep(n,data(start:start+k-1))
            end if
            if(.not.valid)return
            decision=variable
         end if
      end do
    end subroutine
  end subroutine
end module
