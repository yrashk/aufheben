! Portable Boolean expressions. Array shape is separate from the flat
! choice stream, so nesting never creates an additional random case.
module products
  use iso_fortran_env, only: real64
  use aufheben, only: test_case, runner
  implicit none
  private
  integer, parameter :: leaf_limit=64, depth_limit=32
  type :: leaf
     real(real64) :: probability
     character(:),allocatable :: token
  end type
  type :: span_group
     character(:),allocatable :: label
     integer :: starts(leaf_limit),width,size=0
  end type
  type, public :: boolean_product
     private
     character(:),allocatable :: layout
     integer :: count=0,group_count=0,calls=0,remaining=0,source=0
     type(span_group),allocatable :: groups(:)
     logical,allocatable :: seen(:,:)
     type(leaf) :: leaves(leaf_limit)
   contains
     procedure :: compile
     procedure :: draw
     procedure :: next_product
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
    class(boolean_product), intent(out) :: self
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
    class(boolean_product),intent(inout) :: self
    character(*),intent(in) :: s
    integer,intent(in) :: depth
    logical,intent(out) :: ok
    character(:),allocatable :: kind,parts,token
    real(real64) :: p
    integer :: i,j,st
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
    class(boolean_product),intent(inout) :: self
    character(:),allocatable :: layout
    integer :: i,j,width,slot,g,n
    layout=self%layout//','
    allocate(self%groups(len(layout)+1))
    slot=1
    do i=1,len(self%layout)
       select case(layout(i:i))
       case('[')
          j=last(layout,i)
          width=count([(layout(g:g)=='?',g=i,j)])
          call add(layout(i:j),width)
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
    class(boolean_product),intent(inout) :: self
    type(runner),intent(inout) :: root
    logical,intent(out) :: prefix(:)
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
       prefix=self%seen(:,self%source)
       if(root%copy_left())then
          prefix(right:right+width-1)=prefix(left:left+width-1)
       else
          prefix(left:left+width-1)=prefix(right:right+width-1)
       end if
       do i=1,self%calls
          if(all(self%seen(:,i).eqv.prefix))exit
       end do
       if(i<=self%calls)cycle
       propose=.true.
       return
    end do
  end function

  subroutine next_product(self,root,value,nodes)
    class(boolean_product),intent(inout) :: self
    type(runner),intent(inout) :: root
    character(:),allocatable,intent(out) :: value,nodes
    logical :: prefix(self%count),values(self%count),copied,first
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

  function boolean(x)result(v)
    logical,intent(in)::x
    character(:),allocatable::v
    v=trim(merge('true ','false',x))
  end function

  subroutine draw(self,tc,value,nodes,first,values,prefix)
    class(boolean_product),intent(in) :: self
    type(test_case),intent(inout) :: tc
    character(:),allocatable,intent(out) :: value,nodes
    logical,intent(out) :: first
    logical,optional,intent(out) :: values(:)
    logical,optional,intent(in) :: prefix(:)
    character(:),allocatable :: text
    real(real64) :: p
    integer :: i,j,begin
    logical :: x
    nodes=''
    value=''
    j=0
    begin=1
    do i=1,len(self%layout)
       if(self%layout(i:i)/='?')cycle
       j=j+1
       p=self%leaves(j)%probability
       if(present(prefix))then
          x=p==1.or.(p/=0.and.prefix(j))
       else
          x=tc%boolean(p)
       end if
       if(present(values))values(j)=x
       if(j==1)first=x
       text=boolean(x)
       value=value//self%layout(begin:i-1)//text
       begin=i+1
       if(j>1)nodes=nodes//','
       nodes=nodes//'{"type":"boolean","constraints":{"p":'//self%leaves(j)%token// &
            '},"was_forced":'//boolean(p==0.or.p==1)//',"value":'//text//'}'
    end do
    value=value//self%layout(begin:)
  end subroutine
end module
