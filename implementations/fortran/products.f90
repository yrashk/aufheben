! Portable scalar products. Array shape is separate from the flat
! choice stream, so nesting never creates an additional random case.
module products
  use iso_fortran_env, only: real64,int64
  use aufheben, only: test_case, runner, wide
  use scalar_windows, only: scalar_window
  use recordings, only: valid_decimal,less
  implicit none
  private
  integer, parameter :: leaf_limit=64, depth_limit=32
  type :: leaf
     real(real64) :: probability
     character(:),allocatable :: token
     integer(wide) :: lo=0,hi=0
     type(scalar_window) :: mapping
  end type
  type :: span_group
     character(:),allocatable :: label
     integer :: starts(leaf_limit),width,size=0
  end type
  type, public :: scalar_product
     private
     character(:),allocatable :: layout
     integer :: count=0,group_count=0,calls=0,remaining=0,source=0
     type(span_group),allocatable :: groups(:)
     integer(wide),allocatable :: seen(:,:)
     type(leaf) :: leaves(leaf_limit)
   contains
     procedure :: compile
     procedure :: draw,draw_wide
     procedure :: next_product
  end type
  ! Preserve the original constructor for Boolean-only users.
  type, extends(scalar_product), public :: boolean_product
  end type
  public :: field,digits,tagged,tuple_order
contains
  ! Find a complete value within a compact protocol record. String tokens
  ! in supported programs are field names, numeric tags and kind names.
  integer function last(s,start)
    character(*),intent(in) :: s
    integer,intent(in) :: start
    logical :: quoted
    integer :: i,level
    level=0
    quoted=.false.
    last=0
    do i=start,len(s)
       if(s(i:i)=='"')quoted=.not.quoted
       if(quoted)cycle
       if(level==0.and.index(',]}',s(i:i))/=0)then
          last=i-1
          return
       end if
       select case(s(i:i))
       case('[','{')
          level=level+1
       case(']','}')
          level=level-1
       end select
    end do
  end function

  function field(s,key,default)result(out)
    character(*),intent(in)::s,key,default
    character(:),allocatable::out
    integer :: i,j,k
    out=default
    i=2
    do while(i<len(s))
       j=index(s(i:),'":')+i-1
       if(j<i+1.or.j+2>len(s))return
       k=last(s,j+2)
       if(k<j+2)return
       if(s(i+1:j-1)==key)then
          out=s(j+2:k)
          return
       end if
       if(s(k+1:k+1)/=',')return
       i=k+2
    end do
  end function

  function digits(s)result(out)
    character(*),intent(in)::s
    character(:),allocatable::out
    out=s
    if(index(s,'["integer","')==1.and.len(s)>14)then
       if(s(len(s)-1:)=='"]')out=s(13:len(s)-2)
    end if
  end function

  function tagged(s)result(out)
    character(*),intent(in)::s
    character(:),allocatable::out
    out=s
    if(.not.less('-9223372036854775808',s).or.less('9223372036854775807',s))out='["integer","'//s//'"]'
  end function

  recursive integer function tuple_order(a,b,ok,depth)result(order)
    character(*),intent(in)::a,b
    logical,intent(out)::ok
    integer,intent(in)::depth
    integer::i,j,k,l
    character(:),allocatable::x,y
    logical::left,right
    ok=.false.
    order=0
    if(depth>depth_limit.or.len(a)==0.or.len(b)==0)return
    left=a(:1)=='['.and.index(a,'["integer",')/=1
    right=b(:1)=='['.and.index(b,'["integer",')/=1
    if(left.neqv.right)return
    if(.not.left)then
       x=digits(a)
       y=digits(b)
       if(a=='true'.or.a=='false')x=merge('1','0',a=='true')
       if(b=='true'.or.b=='false')y=merge('1','0',b=='true')
       if(.not.valid_decimal(x).or..not.valid_decimal(y))return
       if(less(x,y))order=-1
       if(less(y,x))order=1
       ok=.true.
       return
    end if
    i=2
    j=2
    do while(i<len(a).and.j<len(b))
       k=last(a,i)
       l=last(b,j)
       ok=.false.
       if(k<i.or.l<j)return
       order=tuple_order(a(i:k),b(j:l),ok,depth+1)
       if(.not.ok.or.order/=0)return
       i=k+2
       j=l+2
    end do
    if(i<len(a))order=1
    if(j<len(b))order=-1
    ok=.true.
  end function

  subroutine compile(self,s,ok,budget)
    class(scalar_product), intent(out) :: self
    character(*),intent(in) :: s
    logical,intent(out) :: ok
    integer,optional,intent(in) :: budget
    self%layout=''
    call visit(self,s,0,ok)
    if(ok.and.present(budget))then
       allocate(self%seen(self%count,budget))
       if(budget>10)call group_spans(self)
    end if
  end subroutine

  recursive subroutine visit(self,s,depth,ok)
    class(scalar_product),intent(inout) :: self
    character(*),intent(in) :: s
    integer,intent(in) :: depth
    logical,intent(out) :: ok
    character(:),allocatable :: kind,parts,token
    real(real64) :: p
    integer :: i,j,st
    integer(wide) :: lo,hi
    ok=.false.
    if(depth>depth_limit)return
    kind=field(s,'kind','')
    select case(kind)
    case('"tuple"')
       parts=field(s,'parts','')
       if(len(parts)<3)return
       if(parts(:1)/='['.or.parts(len(parts):)/=']')return
       self%layout=self%layout//'['
       i=2
       do
          ok=.false.
          j=last(parts,i)
          if(j<i)return
          call visit(self,parts(i:j),depth+1,ok)
          if(.not.ok)return
          if(j+1==len(parts))exit
          if(parts(j+1:j+1)/=',')then
             ok=.false.
             return
          end if
          self%layout=self%layout//','
          i=j+2
       end do
       self%layout=self%layout//']'
    case('"integer"','"affine"')
       if(self%count==leaf_limit)return
       token=digits(field(s,'lo',''))
       if(.not.valid_decimal(token))return
       read(token,*,iostat=st)lo
       if(st/=0)return
       token=digits(field(s,'hi',''))
       if(.not.valid_decimal(token))return
       read(token,*,iostat=st)hi
       if(st/=0)return
       if(hi<lo)return
       self%count=self%count+1
       token='{"min_value":'//tagged(decimal(lo))//',"max_value":'//tagged(decimal(hi))//',"weights":null,"shrink_towards":0}'
       self%leaves(self%count)=leaf(-1.0_real64,token,lo,hi)
       if(kind=='"affine"')then
          associate(m=>self%leaves(self%count)%mapping)
            m%factor=digits(field(s,'scale',''))
            m%bias=digits(field(s,'offset',''))
            if(.not.valid_decimal(m%factor).or..not.valid_decimal(m%bias))return
          end associate
          self%layout=self%layout//'@'
       else
          self%layout=self%layout//'#'
       end if
       ok=.true.
    case('"boolean"','"weighted"')
       if(self%count==leaf_limit)return
       token='0.5'
       if(kind=='"weighted"')token=field(s,'p','')
       if(len(token)==0)return
       read(token,*,iostat=st)p
       if(st/=0)return
       if(.not.(p>=0.and.p<=1))return
       self%count=self%count+1
       self%leaves(self%count)=leaf(p,token)
       self%layout=self%layout//'?'
       ok=.true.
    end select
  end subroutine

  subroutine group_spans(self)
    class(scalar_product),intent(inout) :: self
    character(:),allocatable :: layout
    integer :: i,j,width,slot,g,n
    layout=self%layout//','
    allocate(self%groups(len(layout)+2))
    slot=1
    do i=1,len(self%layout)
       select case(layout(i:i))
       case('[')
          j=last(layout,i)
          width=count([(index('?#@',layout(g:g))>0,g=i,j)])
          call add(layout(i:j),width)
       case('#','@')
          if(layout(i:i)=='@')call add('affine',1)
          call add('integer',1)
          call add('raw_integer',1)
          slot=slot+1
       case('?')
          ! Separate spans for the generator and the underlying flag.
          call add('boolean',1)
          call add('flag',1)
          slot=slot+1
       end select
    end do
    n=0
    do i=1,self%group_count
       if(self%groups(i)%size<2)cycle
       n=n+1
       if(i/=n)self%groups(n)=self%groups(i)
    end do
    self%group_count=n
  contains
    subroutine add(label,length)
      character(*),intent(in) :: label
      integer,intent(in) :: length
      integer :: k
      do k=1,self%group_count
         if(self%groups(k)%label==label)exit
      end do
      if(k>self%group_count)then
         self%group_count=k
         self%groups(k)%label=label
         self%groups(k)%width=length
      end if
      associate(group=>self%groups(k))
        group%size=group%size+1
        group%starts(group%size)=slot
      end associate
    end subroutine
  end subroutine

  ! Every span in a group has the same shape, so copying preserves the
  ! leaf count. Compare the raw candidate with previously observed tapes
  ! before replacing forced flags with their required values.
  logical function propose(self,root,prefix)
    class(scalar_product),intent(inout) :: self
    type(runner),intent(inout) :: root
    integer(wide),intent(out) :: prefix(:)
    integer :: i,j,g,left,right,width
    propose=.false.
    do while(self%remaining>0)
       self%remaining=self%remaining-1
       g=root%select_index(self%group_count)
       associate(group=>self%groups(g))
         i=root%select_index(group%size)
         j=root%select_index(group%size-1)
         if(j>=i)j=j+1
         left=group%starts(min(i,j))
         right=group%starts(max(i,j))
         width=group%width
       end associate
       if(self%leaves(left)%probability/=self%leaves(right)%probability)cycle
       if(self%leaves(left)%lo/=self%leaves(right)%lo.or.self%leaves(left)%hi/=self%leaves(right)%hi)cycle
       prefix=self%seen(:,self%source)
       if(root%copy_left())then
          prefix(right:right+width-1)=prefix(left:left+width-1)
       else
          prefix(left:left+width-1)=prefix(right:right+width-1)
       end if
       do i=1,self%calls
          if(all(self%seen(:,i)==prefix))exit
       end do
       if(i<=self%calls)cycle
       propose=.true.
       return
    end do
  end function

  subroutine next_product(self,root,value,nodes)
    class(scalar_product),intent(inout) :: self
    type(runner),intent(inout) :: root
    character(:),allocatable,intent(out) :: value,nodes
    integer(wide) :: prefix(self%count),values(self%count)
    logical :: copied,first
    type(test_case) :: tc
    if(.not.allocated(self%seen))error stop 'compile with a budget before scheduling'
    if(self%calls>=size(self%seen,2))error stop 'product budget exhausted'
    copied=propose(self,root,prefix)
    ! Spawn even when the proposal supplies the whole child tape.
    call root%next_case(tc)
    self%calls=self%calls+1
    if(copied)then
       call draw_wide(self,tc,value,nodes,first,values,prefix)
    else
       call draw_wide(self,tc,value,nodes,first,values)
       if(self%calls>=10.and.self%group_count>0)then
          self%source=self%calls
          self%remaining=5
       end if
    end if
    self%seen(:,self%calls)=values
  end subroutine

  function decimal(x)result(v)
    integer(wide),intent(in) :: x
    character(:),allocatable :: v
    character(45) :: buffer
    write(buffer,'(i0)')x
    v=trim(buffer)
  end function

  integer(wide) function normalize(v,lo,hi)result(x)
    integer(wide),intent(in) :: v,lo,hi
    integer(wide) :: center
    x=v
    if(v>=lo.and.v<=hi)return
    center=max(lo,min(0_wide,hi))
    x=merge(center+1,max(lo,center-1),center<hi)
  end function

  function boolean(x)result(v)
    logical,intent(in)::x
    character(:),allocatable::v
    v=trim(merge('true ','false',x))
  end function

  subroutine draw(self,tc,value,nodes,first,values,prefix)
    class(scalar_product),intent(in) :: self
    type(test_case),intent(inout) :: tc
    character(:),allocatable,intent(out) :: value,nodes
    logical,intent(out) :: first
    integer,optional,intent(out) :: values(:)
    integer,optional,intent(in) :: prefix(:)
    integer(wide) :: raw(self%count)
    if(present(prefix))then
       call draw_wide(self,tc,value,nodes,first,raw,int(prefix,wide))
    else
       call draw_wide(self,tc,value,nodes,first,raw)
    end if
    if(present(values))then
       if(any(raw>huge(0)).or.any(raw< -int(huge(0),wide)-1))error stop 'use draw_wide for wide choices'
       values=int(raw)
    end if
  end subroutine

  subroutine draw_wide(self,tc,value,nodes,first,values,prefix)
    class(scalar_product),intent(in) :: self
    type(test_case),intent(inout) :: tc
    character(:),allocatable,intent(out) :: value,nodes
    logical,intent(out) :: first
    integer(wide),intent(out) :: values(:)
    integer(wide),optional,intent(in) :: prefix(:)
    character(:),allocatable :: text
    integer(wide) :: n
    real(real64) :: p
    integer :: i,j,begin
    logical :: x
    nodes=''
    value=''
    j=0
    begin=1
    do i=1,len(self%layout)
       if(index('?#@',self%layout(i:i))==0)cycle
       j=j+1
       if(j>1)nodes=nodes//','
       associate(slot=>self%leaves(j))
         if(self%layout(i:i)/='?')then
            if(present(prefix))then
               n=normalize(prefix(j),slot%lo,slot%hi)
            else
               n=tc%integer(slot%lo,slot%hi)
            end if
            text=tagged(decimal(n))
            nodes=nodes//'{"type":"integer","constraints":'//slot%token// &
                 ',"was_forced":false,"value":'//text//'}'
            if(self%layout(i:i)=='@')then
               ! Keep n raw for the scheduler and node. Map only the callback.
               text=tagged(slot%mapping%image(decimal(n)))
            end if
         else
            p=slot%probability
            if(present(prefix))then
               x=p==1.or.(p/=0.and.prefix(j)/=0)
            else
               x=tc%boolean(p)
            end if
            n=merge(1,0,x)
            text=boolean(x)
            nodes=nodes//'{"type":"boolean","constraints":{"p":'//slot%token// &
                 '},"was_forced":'//boolean(p==0.or.p==1)//',"value":'//text//'}'
         end if
       end associate
       values(j)=n
       if(j==1)first=n/=0
       value=value//self%layout(begin:i-1)//text
       begin=i+1
    end do
    value=value//self%layout(begin:)
  end subroutine
end module
