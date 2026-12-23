! Scalar JSON-lines adapter. Only the portable protocol's flat scalar
! program records are accepted, not general user-supplied JSON.
program worker
  use iso_fortran_env, only: input_unit,output_unit,real64
  use aufheben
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

  function field(s,key,default)result(out)
    character(*),intent(in)::s,key,default
    character(:),allocatable::out
    integer :: i,j
    i=index(s,'"'//key//'":')
    out=default
    if(i==0)return
    i=i+len(key)+3
    if(i>len(s))return
    j=scan(s(i:),',}')
    if(s(i:i)=='[')j=index(s(i:),']')+1
    if(j>1.and.i+j-2<=len(s))out=s(i:i+j-2)
  end function

  function number(s)result(v)
    character(*),intent(in)::s
    integer(wide) :: v
    integer :: st
    if(index(s,'["integer","')==1.and.len(s)>14)then
       read(s(13:len(s)-2),*,iostat=st)v
    else
       read(s,*,iostat=st)v
    end if
    if(st/=0)v=huge(v)
  end function

  function decimal(x)result(v)
    integer(wide),intent(in)::x
    character(:),allocatable::v
    character(45)::buf
    write(buf,'(i0)')x
    v=trim(buf)
    if(abs(x)>=2_wide**63)v='["integer","'//v//'"]'
  end function

  function boolean(x)result(v)
    logical,intent(in)::x
    character(:),allocatable::v
    v=trim(merge('true ','false',x))
  end function

  function run(s)result(json)
    character(*),intent(in)::s
    character(:),allocatable::json,kind,raw_p,node,value,status,trace,verdict,bounds
    integer(wide)::seed,lo,hi,x,budget,multiple
    real(real64)::p
    type(runner)::r
    type(test_case)::tc
    integer::st,valid,invalid
    logical::flag,forced,suppress
    json='{"error":"unsupported scalar program or operation"}'
    if(field(s,'op','"run"')/='"run"'.or.index(s,'"fail_at":')/=0)return
    kind=field(s,'kind','')
    seed=number(field(s,'seed',''))
    budget=number(field(s,'budget','32'))
    if(seed<0.or.seed>=2_wide**64.or.budget<1.or.budget>1000)return
    flag=kind=='"boolean"'.or.kind=='"weighted"'
    if(flag)then
       raw_p=field(s,'p','0.5')
       read(raw_p,*,iostat=st)p
       if(st/=0)return
       if(.not.(p>=0.and.p<=1))return
       forced=p==0.or.p==1
    else if(kind=='"integer"')then
       lo=number(field(s,'lo',''))
       hi=number(field(s,'hi',''))
       if(lo< -limit.or.hi>limit.or.hi<lo)return
       bounds='{"min_value":'//decimal(lo)//',"max_value":'//decimal(hi)//',"weights":null,"shrink_towards":0}'
    else
       return
    end if
    multiple=number(field(s,'multiple_of','1'))
    if(field(s,'even_only','false')=='true')multiple=2
    if(multiple<=0.or.multiple>limit)return
    suppress=field(s,'suppress_filter','false')=='true'
    call r%start(seed,int(budget))
    valid=0
    invalid=0
    trace=''
    status='{"status":"pass"}'
    do while(valid<budget)
       call r%next_case(tc)
       if(flag)then
          x=merge(1_wide,0_wide,tc%boolean(p))
          value=boolean(x==1)
          node='{"type":"boolean","constraints":{"p":'//raw_p//'},"was_forced":'//boolean(forced)//',"value":'//value//'}'
       else
          x=tc%integer(lo,hi)
          value=decimal(x)
          node='{"type":"integer","constraints":'//bounds//',"was_forced":false,"value":'//value//'}'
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
