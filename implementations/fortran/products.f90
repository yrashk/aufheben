! Portable Boolean expressions. Array shape is separate from the flat
! choice stream, so nesting never creates an additional random case.
module products
  use iso_fortran_env, only: real64
  use aufheben, only: test_case
  implicit none
  private
  integer, parameter :: leaf_limit=64, depth_limit=32
  type :: leaf
     real(real64) :: probability
     character(:),allocatable :: token
  end type
  type, public :: boolean_product
     private
     character(:),allocatable :: layout
     integer :: count=0
     type(leaf) :: leaves(leaf_limit)
   contains
     procedure :: compile
     procedure :: draw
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

  subroutine compile(self,s,ok)
    class(boolean_product), intent(out) :: self
    character(*),intent(in) :: s
    logical,intent(out) :: ok
    self%layout=''
    call visit(self,s,0,ok)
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

  function boolean(x)result(v)
    logical,intent(in)::x
    character(:),allocatable::v
    v=trim(merge('true ','false',x))
  end function

  subroutine draw(self,tc,value,nodes,first)
    class(boolean_product),intent(in) :: self
    type(test_case),intent(inout) :: tc
    character(:),allocatable,intent(out) :: value,nodes
    logical,intent(out) :: first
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
       x=tc%boolean(p)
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
