! Portable scalar products. Array shape is separate from the flat
! choice stream, so nesting never creates an additional random case.
module products
  use iso_fortran_env, only: real64,int64
  use aufheben, only: test_case, runner, wide
  implicit none
  private
  integer, parameter :: leaf_limit=64, depth_limit=32
  type :: leaf
     real(real64) :: probability
     character(:),allocatable :: token
     integer :: lo=0,hi=0,scale=1,offset=0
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
     integer,allocatable :: seen(:,:)
     type(leaf) :: leaves(leaf_limit)
   contains
     procedure :: compile
     procedure :: draw
     procedure :: next_product
  end type
  ! Preserve the original constructor for Boolean-only users.
  type, extends(scalar_product), public :: boolean_product
  end type
  public :: field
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
    integer :: i,j,st,lo,hi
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
       token=field(s,'lo','')
       read(token,*,iostat=st)lo
       if(st/=0)return
       token=field(s,'hi','')
       read(token,*,iostat=st)hi
       if(st/=0)return
       if(lo< -32768.or.hi>32767.or.hi<lo)return
       self%count=self%count+1
       token='{"min_value":'//decimal(lo)//',"max_value":'//decimal(hi)//',"weights":null,"shrink_towards":0}'
       self%leaves(self%count)=leaf(-1.0_real64,token,lo,hi)
       if(kind=='"affine"')then
          token=field(s,'scale','')
          read(token,*,iostat=st)self%leaves(self%count)%scale
          if(st/=0)return
          token=field(s,'offset','')
          read(token,*,iostat=st)self%leaves(self%count)%offset
          if(st/=0)return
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
    integer,intent(out) :: prefix(:)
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
    integer :: prefix(self%count),values(self%count)
    logical :: copied,first
    type(test_case) :: tc
    if(.not.allocated(self%seen))error stop 'compile with a budget before scheduling'
    if(self%calls>=size(self%seen,2))error stop 'product budget exhausted'
    copied=propose(self,root,prefix)
    ! Spawn even when the proposal supplies the whole child tape.
    call root%next_case(tc)
    self%calls=self%calls+1
    if(copied)then
       call self%draw(tc,value,nodes,first,values,prefix)
    else
       call self%draw(tc,value,nodes,first,values)
       if(self%calls>=10.and.self%group_count>0)then
          self%source=self%calls
          self%remaining=5
       end if
    end if
    self%seen(:,self%calls)=values
  end subroutine

  function decimal(x)result(v)
    integer,intent(in) :: x
    character(:),allocatable :: v
    character(16) :: buffer
    write(buffer,'(i0)')x
    v=trim(buffer)
  end function

  integer function normalize(v,lo,hi)result(x)
    integer,intent(in) :: v,lo,hi
    integer :: center
    x=v
    if(v>=lo.and.v<=hi)return
    center=max(lo,min(0,hi))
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
    character(:),allocatable :: text
    character(24) :: mapped
    real(real64) :: p
    integer :: i,j,begin,n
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
               n=int(tc%integer(int(slot%lo,wide),int(slot%hi,wide)))
            end if
            text=decimal(n)
            nodes=nodes//'{"type":"integer","constraints":'//slot%token// &
                 ',"was_forced":false,"value":'//text//'}'
            if(self%layout(i:i)=='@')then
               ! Keep n raw for the scheduler and node. Map only the callback.
               write(mapped,'(i0)')int(n,int64)*slot%scale+slot%offset
               text=trim(mapped)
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
       if(present(values))values(j)=n
       if(j==1)first=n/=0
       value=value//self%layout(begin:i-1)//text
       begin=i+1
    end do
    value=value//self%layout(begin:)
  end subroutine
end module
