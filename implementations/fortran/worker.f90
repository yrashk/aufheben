! JSON-lines adapter for the supported portable program shapes.
program worker
  use iso_fortran_env, only: input_unit,output_unit
  use aufheben
  use products
  implicit none
  character(8192) :: line
  character(8192) :: block
  character(:), allocatable :: reply
  integer :: ios,n
  do
     read(input_unit,'(a)',advance='no',iostat=ios,size=n)line
     if(is_iostat_end(ios))exit
     if(ios==0)then
        do while(ios==0)
           read(input_unit,'(a)',advance='no',iostat=ios)block
        end do
        reply='{"error":"line too long"}'
     else
        reply=run(compact(line(:n)))
     end if
     write(output_unit,'(a)')reply
     flush(output_unit)
  end do
contains
  function compact(s)result(out)
    character(*),intent(in)::s
    character(:),allocatable::out
    logical :: quoted
    integer :: i,j
    allocate(character(len(s))::out)
    quoted=.false.
    j=0
    do i=1,len(s)
       if(s(i:i)=='"')quoted=.not.quoted
       if(.not.quoted.and.iachar(s(i:i))<=32)cycle
       j=j+1
       out(j:j)=s(i:i)
    end do
    out=out(:j)
  end function

  function number(s,ok)result(v)
    logical,optional,intent(out)::ok
    character(*),intent(in)::s
    integer(wide) :: v
    integer :: st
    if(index(s,'["integer","')==1.and.len(s)>14)then
       read(s(13:len(s)-2),*,iostat=st)v
    else
       read(s,*,iostat=st)v
    end if
    if(present(ok))ok=st==0
    if(st/=0)v=huge(v)
  end function

  function decimal(x)result(v)
    integer(wide),intent(in)::x
    character(:),allocatable::v
    character(45)::buf
    write(buf,'(i0)')x
    v=trim(buf)
    if(x<=-2_wide**63.or.x>=2_wide**63)v='["integer","'//v//'"]'
  end function

  function integer_node(x,lo,hi)result(node)
    integer(wide),intent(in)::x,lo,hi
    character(:),allocatable::node
    node='{"type":"integer","constraints":{"min_value":'//decimal(lo)//',"max_value":'//decimal(hi)// &
         ',"weights":null,"shrink_towards":0},"was_forced":false,"value":'//decimal(x)//'}'
  end function

  function run(s)result(json)
    character(*),intent(in)::s
    character(:),allocatable::json,kind,program,node,value,status,trace,verdict
    integer(wide)::seed,lo,hi,x,budget,multiple,row(3)
    type(scalar_product)::product
    type(dependent_series)::series
    type(runner)::r
    type(test_case)::tc
    integer::valid,invalid
    logical::flag,first,suppress,ok
    json='{"error":"unsupported program or operation"}'
    if(field(s,'op','"run"')/='"run"'.or.index(s,'"fail_at":')/=0)return
    program=field(s,'program','')
    kind=field(program,'kind','')
    seed=number(field(s,'seed',''))
    budget=number(field(s,'budget','32'))
    if(seed<0.or.seed>=2_wide**64.or.budget<1.or.budget>1000)return
    flag=kind=='"boolean"'.or.kind=='"weighted"'.or.kind=='"tuple"'
    if(flag)then
       call product%compile(program,ok,int(budget))
       if(.not.ok)return
    else if(kind=='"integer"'.or.kind=='"dependent"')then
       lo=number(field(program,'lo',''),ok)
       if(.not.ok)return
       hi=number(field(program,'hi',''),ok)
       if(.not.ok.or.hi<lo)return
    else
       return
    end if
    multiple=number(field(program,'multiple_of','1'),ok)
    if(.not.ok)return
    if(field(program,'even_only','false')=='true')multiple=2
    if((kind=='"tuple"'.or.kind=='"dependent"').and.multiple/=1)return
    if(multiple<=0)return
    suppress=field(program,'suppress_filter','false')=='true'
    call r%start(seed,int(budget))
    if(kind=='"dependent"')call series%start(seed,int(budget),lo,hi)
    valid=0
    invalid=0
    trace=''
    status='{"status":"pass"}'
    do while(valid<budget)
       if(kind=='"dependent"')then
          call series%next(row)
          value=decimal(row(1))//','//decimal(row(2))//','//decimal(row(3))
          node=integer_node(row(1),lo,hi)//','//integer_node(row(2),lo,hi)//','// &
               integer_node(row(3),min(row(1),row(2)),max(row(1),row(2)))
          x=0
       else if(kind=='"tuple"')then
          call product%next_product(r,value,node)
          x=0
       else if(flag)then
          call r%next_case(tc)
          call product%draw(tc,value,node,first)
          x=merge(1_wide,0_wide,first)
       else
          call r%next_case(tc)
          x=tc%integer(lo,hi)
          value=decimal(x)
          node=integer_node(x,lo,hi)
       end if
       if(mod(x,multiple)==0)then
          verdict='pass'
          valid=valid+1
       else
          verdict='reject'
          invalid=invalid+1
       end if
       if(len(trace)>0)trace=trace//','
       trace=trace//'{"phase":"generate","draws":['//value//'],"choice_nodes":['//node//'],"verdict":"'//verdict//'"}'
       if(valid<10.and.invalid>=50.and..not.suppress)then
          status='{"status":"health_check","check":"filter_too_much"}'
          exit
       else if(invalid>458+100*valid)then
          if(valid==0)status='{"status":"unsatisfiable"}'
          exit
       end if
    end do
    json='{"trace":['//trace//'],"result":'//status//'}'
  end function
end program
