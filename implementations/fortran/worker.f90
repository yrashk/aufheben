! JSON-lines adapter for the supported portable program shapes.
program worker
  use iso_fortran_env, only: input_unit,output_unit,real64,int64
  use aufheben
  use products
  use scalar_windows
  use recordings
  implicit none
  character(131072) :: line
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

  function marker(p,value,forced)result(node)
    character(*),intent(in)::p
    logical,intent(in)::value,forced
    character(:),allocatable::node
    node='{"type":"boolean","constraints":{"p":'//trim(adjustl(p))//'},"was_forced":'// &
         trim(merge('true ','false',forced))//',"value":'//trim(merge('true ','false',value))//'}'
  end function

  function list_event(p,blob,lo,hi)result(json)
    character(*),intent(in)::p,blob,lo,hi
    character(:),allocatable::json,canonical,draws,nodes,threshold,ceiling,verdict,total
    type(recorded_integer),allocatable::items(:)
    integer(wide)::a,b,n,m,x,acc
    integer::i,used
    logical::ok
    real(real64)::extra
    character(28)::probability
    json='{"error":"invalid or unsupported list replay"}'
    if(field(p,'unique','false')/='false')return
    m=number(field(p,'minimum',''),ok)
    if(.not.ok.or.m<0.or.m>255)return
    n=number(field(p,'maximum',''),ok)
    if(.not.ok.or.n<m.or.n>255)return
    if(m/=n)then
       extra=min(real(max(m,5_wide),real64),real(n-m,real64)/2)
       write(probability,'(es25.16e3)')1.0_real64-1.0_real64/(2.0_real64+extra)
    end if
    a=number(lo,ok)
    if(.not.ok.or.a< -2_wide**63)return
    b=number(hi,ok)
    if(.not.ok.or.b>=2_wide**63.or.a>b)return
    allocate(items(int(n)))
    call replay_list(blob,lo,hi,items,canonical,ok,int(m),used)
    if(.not.ok)return
    acc=0; draws=''; nodes=''
    do i=1,used
       x=number(items(i)%value,ok)
       if(.not.ok)return
       acc=acc+x
       if(i>1)then
          draws=draws//','
          nodes=nodes//','
       end if
       draws=draws//decimal(x)
       if(m/=n)nodes=nodes//marker(probability,.true.,i<=m)//','
       nodes=nodes//integer_node(x,a,b)
    end do
    if(m/=n)then
       if(used>0)nodes=nodes//','
       nodes=nodes//marker(probability,.false.,used==n)
    end if
    total=digits(decimal(acc))
    threshold=digits(field(p,'fail_at',''))
    ceiling=digits(field(p,'fail_through',total))
    verdict='pass'
    if(len(threshold)>0)then
       if(.not.valid_decimal(threshold).or..not.valid_decimal(ceiling))return
       if(.not.less(total,threshold).and..not.less(ceiling,total))verdict='fail'
    end if
    json='{"blob":"'//canonical//'","event":{"phase":"final","verdict":"'//verdict//'","draws":[['// &
         draws//']],"choice_nodes":['//nodes//']}}'
  end function

  function counted_event(p,blob,lo,hi,use_total)result(json)
    character(*),intent(in)::p,blob,lo,hi
    logical,intent(in)::use_total
    character(:),allocatable::json,canonical,draws,nodes,threshold,ceiling,verdict,mode
    integer(int64),allocatable::items(:)
    integer(int64)::upper
    integer(wide)::a,b,n,x,divisor,metric
    integer::i
    logical::ok,sized
    json='{"error":"invalid or unsupported counted replay"}'
    if(.not.valid_decimal(lo).or..not.valid_decimal(hi))return
    a=number(lo,ok)
    if(.not.ok.or.a<0)return
    b=number(hi,ok)
    if(.not.ok.or.b<a.or.b>=2_wide**63)return
    mode=field(p,'sized','false')
    if(mode/='true'.and.mode/='false')return
    sized=mode=='true'
    call replay_counted(blob,int(a,int64),int(b,int64),sized,items,upper,canonical,ok)
    if(.not.ok)return
    n=items(0)
    metric=n
    if(use_total)metric=counted_total(items)
    divisor=number(field(p,'multiple_of','1'),ok)
    if(.not.ok.or.divisor<=0)return
    if(mod(metric,divisor)/=0)return
    if(field(p,'even_only','false')=='true'.and.mod(metric,2_wide)/=0)return
    draws=decimal(n)
    nodes=integer_node(n,a,b)
    if(sized)a=0
    do i=1,int(n)
       x=items(i)
       draws=draws//','//decimal(x)
       nodes=nodes//','//integer_node(x,a,int(upper,wide))
    end do
    threshold=digits(field(p,'fail_at',''))
    ceiling=digits(field(p,'fail_through',decimal(metric)))
    if(.not.valid_decimal(threshold).or..not.valid_decimal(ceiling))return
    verdict=merge('fail','pass',.not.less(decimal(metric),threshold).and..not.less(ceiling,decimal(metric)))
    json='{"blob":"'//canonical//'","event":{"phase":"final","verdict":"'//verdict//'","draws":['// &
         draws//'],"choice_nodes":['//nodes//']}}'
  end function

  function replay(s)result(json)
    character(*),intent(in)::s
    character(:),allocatable::json,p,kind,lo,hi,blob,canonical,raw,value,floor,ceiling,verdict
    logical::ok,failed
    integer(wide)::x,scale,offset,divisor
    json='{"error":"invalid or unsupported replay"}'
    p=field(s,'program','')
    kind=field(p,'kind','')
    if(field(p,'weights','')/=''.or.field(p,'shrink_towards','')/='')return
    lo=digits(field(p,'lo',''))
    hi=digits(field(p,'hi',''))
    blob=field(s,'blob','')
    if(len(blob)<3)return
    if(blob(:1)/='"'.or.blob(len(blob):)/='"')return
    if(kind=='"counted"'.or.kind=='"counted-sum"')then
       json=counted_event(p,blob(2:len(blob)-1),lo,hi,kind=='"counted-sum"')
       return
    end if
    if(kind/='"integer"'.and.kind/='"affine"'.and.kind/='"list"')return
    if(kind=='"list"')then
       if(field(p,'even_only','')/=''.or.field(p,'multiple_of','')/='')return
       json=list_event(p,blob(2:len(blob)-1),lo,hi)
       return
    end if
    if(field(p,'fail_at','')=='')return
    call replay_integer(blob(2:len(blob)-1),lo,hi,raw,canonical,ok)
    if(.not.ok)return
    value=raw
    if(kind=='"affine"')then
       ! Each operand fits signed 64 bits, so the result fits 128 bits.
       x=number(raw,ok)
       if(.not.ok.or.x< -2_wide**63.or.x>=2_wide**63)return
       scale=number(field(p,'scale',''),ok)
       if(.not.ok.or.scale< -2_wide**63.or.scale>=2_wide**63)return
       offset=number(field(p,'offset',''),ok)
       if(.not.ok.or.offset< -2_wide**63.or.offset>=2_wide**63)return
       value=digits(decimal(x*scale+offset))
    end if
    if(field(p,'multiple_of','')/=''.or.field(p,'even_only','false')=='true')then
       divisor=number(field(p,'multiple_of','1'),ok)
       if(.not.ok.or.divisor<=0)return
       x=number(value,ok)
       if(.not.ok)return
       if(mod(x,divisor)/=0)return
       if(field(p,'even_only','false')=='true'.and.mod(x,2_wide)/=0)return
    end if
    floor=digits(field(p,'fail_at',''))
    ceiling=digits(field(p,'fail_through',value))
    failed=.false.
    if(len(floor)>0)then
       if(.not.valid_decimal(floor).or..not.valid_decimal(ceiling))return
       failed=.not.less(value,floor).and..not.less(ceiling,value)
    end if
    verdict=merge('fail','pass',failed)
    json='{"blob":"'//canonical//'","event":{"phase":"final","verdict":"'//verdict//'","draws":['// &
         tagged(value)//'],"choice_nodes":[{"type":"integer","value":'//tagged(raw)// &
         ',"was_forced":false,"constraints":{"min_value":'//tagged(lo)//',"max_value":'//tagged(hi)// &
         ',"weights":null,"shrink_towards":0}}]}}'
  end function

  subroutine counted_fields(draws,hi,sized,value,nodes)
    integer,intent(in)::draws(:)
    integer(wide),intent(in)::hi
    logical,intent(in)::sized
    character(:),allocatable,intent(out)::value,nodes
    integer::i
    integer(wide)::upper,x
    x=draws(1)
    value=decimal(x)
    nodes=integer_node(x,0_wide,hi)
    upper=hi
    if(sized)upper=upper/max(1_wide,x)
    do i=2,size(draws)
       x=draws(i)
       value=value//','//decimal(x)
       nodes=nodes//','//integer_node(x,0_wide,upper)
    end do
  end subroutine

  subroutine counted_failure(series,hi,sized,total,minimum,through,trace,status)
    type(counted_series),intent(inout)::series
    integer(wide),intent(in)::hi
    logical,intent(in)::sized,total
    integer,intent(in)::minimum,through
    character(:),allocatable,intent(inout)::trace
    character(:),allocatable,intent(out)::status
    type(counted_probe),allocatable::steps(:)
    character(:),allocatable::value,nodes,flag,blob
    integer::i
    if(total)then
       call series%confirm_total(minimum,through,steps)
    else
       call series%reduce_window(minimum,through,steps)
    end if
    do i=1,size(steps)
       call counted_fields(steps(i)%draws,hi,sized,value,nodes)
       nodes='['//nodes//']'
       if(steps(i)%phase=='unreported')nodes='null'
       flag=''
       if(steps(i)%phase=='shrink')flag=',"accepted":'//trim(merge('true ','false',steps(i)%accepted))
       trace=trace//',{"phase":"'//trim(steps(i)%phase)//'","draws":['//value//'],"choice_nodes":'//nodes// &
            ',"verdict":"'//trim(steps(i)%verdict)//'"'//flag//'}'
    end do
    blob=record_small_integers(steps(size(steps))%draws)
    status='{"status":"fail","draws":['//value//'],"blob":"'//blob//'"}'
  end subroutine

  subroutine scalar_failure(p,initial,trace,status)
    type(scalar_window),intent(in)::p
    integer(wide),intent(in)::initial
    character(:),allocatable,intent(inout)::trace
    character(:),allocatable,intent(out)::status
    type(attempt),allocatable::steps(:)
    integer(wide)::final,raw
    character(:),allocatable::value,node,blob,flag
    integer::i
    value=decimal(initial*p%scale+p%offset)
    do i=1,5
       trace=trace//',{"phase":"unreported","draws":['//value//'],"choice_nodes":null,"verdict":"fail"}'
    end do
    call reduce_window(p,initial,steps,final)
    do i=1,size(steps)
       raw=steps(i)%raw
       node=integer_node(raw,p%lo,p%hi)
       value=decimal(raw*p%scale+p%offset)
       flag=trim(merge('true ','false',steps(i)%accepted))
       trace=trace//',{"phase":"shrink","draws":['//value//'],"choice_nodes":['//node// &
            '],"verdict":"'//trim(steps(i)%outcome)//'","accepted":'//flag//'}'
    end do
    value=decimal(final*p%scale+p%offset)
    trace=trace//',{"phase":"final","draws":['//value//'],"choice_nodes":['//integer_node(final,p%lo,p%hi)// &
         '],"verdict":"fail"}'
    blob=encode_callback([callback_choice(final,p%lo,p%hi,.false.)])
    status='{"status":"fail","draws":['//value//'],"blob":"'//blob//'"}'
  end subroutine

  function run(s)result(json)
    character(*),intent(in)::s
    character(:),allocatable::json,kind,program,node,value,status,trace,verdict
    integer(wide)::seed,lo,hi,x,budget,multiple,row(3)
    type(scalar_product)::product
    type(scalar_window)::window
    logical::scalar
    integer(wide)::raw
    type(dependent_series)::series
    type(counted_series)::counts
    integer,allocatable::readings(:)
    integer::minimum,through
    logical::sized,accepted,failing,total,counted,reduce_total
    type(runner)::r
    type(test_case)::tc
    integer::valid,invalid
    logical::flag,first,suppress,ok
    json='{"error":"unsupported program or operation"}'
    if(field(s,'op','')=='"replay"')then
       json=replay(s)
       return
    end if
    if(field(s,'op','"run"')/='"run"')return
    program=field(s,'program','')
    kind=field(program,'kind','')
    total=kind=='"counted-sum"'
    reduce_total=total.and.field(program,'shrink','')=='true'
    counted=kind=='"counted"'.or.total
    minimum=0
    through=-1
    scalar=(kind=='"integer"'.or.kind=='"affine"').and.field(program,'fail_at','')/=''
    if(scalar)then
       ! Signed 64-bit inputs leave room for distances and products in wide.
       if(field(program,'weights','')/=''.or.field(program,'shrink_towards','')/='')return
       window%lo=number(field(program,'lo',''),ok)
       if(.not.ok.or.window%lo< -2_wide**63)return
       window%hi=number(field(program,'hi',''),ok)
       if(.not.ok.or.window%hi>=2_wide**63.or.window%lo>window%hi)return
       if(kind=='"affine"')then
          window%scale=number(field(program,'scale',''),ok)
          if(.not.ok.or.window%scale< -2_wide**63.or.window%scale>=2_wide**63)return
          window%offset=number(field(program,'offset',''),ok)
          if(.not.ok.or.window%offset< -2_wide**63.or.window%offset>=2_wide**63)return
       end if
       window%first=number(field(program,'fail_at',''),ok)
       if(.not.ok)return
       if(field(program,'fail_through','')/='')then
          window%last=number(field(program,'fail_through',''),ok)
          if(.not.ok)return
       end if
       window%even=field(program,'even_only','false')=='true'
    else if(total)then
       if(.not.reduce_total.and.field(program,'shrink','')/='false')return
       if(field(program,'even_only','false')/='false'.or.field(program,'suppress_filter','false')/='false')return
       x=number(field(program,'fail_at',''),ok)
       if(.not.ok.or.x<0.or.x>huge(minimum))return
       minimum=int(x)
       x=number(field(program,'fail_through','2147483647'),ok)
       if(.not.ok.or.x<minimum)return
       through=int(min(x,int(huge(through),wide)))
    else if(index(s,'"fail_at":')/=0)then
       if(kind/='"counted"')return
       x=number(field(program,'fail_at',''),ok)
       if(.not.ok.or.x<0.or.x>10)return
       minimum=int(x)
       x=number(field(program,'fail_through','65'),ok)
       if(.not.ok.or.x<minimum)return
       through=int(min(x,int(max_generated_count,wide)))
    end if
    seed=number(field(s,'seed',''))
    budget=number(field(s,'budget','32'))
    if(seed<0.or.seed>=2_wide**64.or.budget<1.or.budget>1000)return
    flag=kind=='"boolean"'.or.kind=='"weighted"'.or.kind=='"tuple"'.or.kind=='"affine"'
    if(scalar)then
       lo=window%lo
       hi=window%hi
    else if(flag)then
       call product%compile(program,ok,int(budget))
       if(.not.ok)return
    else if(kind=='"integer"'.or.kind=='"dependent"'.or.counted)then
       lo=number(field(program,'lo',''),ok)
       if(.not.ok)return
       hi=number(field(program,'hi',''),ok)
       if(.not.ok.or.hi<lo)return
    else
       return
    end if
    multiple=number(field(program,'multiple_of','1'),ok)
    if(.not.ok)return
    if(multiple<=0)return
    window%divisor=multiple
    if(field(program,'even_only','false')=='true')then
       if(kind=='"tuple"'.or.kind=='"dependent"')return
       if(kind=='"counted"')then
          multiple=min(multiple,int(max_generated_count+1,wide))
          if(mod(multiple,2_wide)/=0)multiple=multiple*2
       end if
    end if
    if((kind=='"tuple"'.or.kind=='"dependent"').and.multiple/=1)return
    if(counted)then
       if(lo/=0.or.hi>max_generated_count)return
       if(reduce_total)then
          if(minimum>1.or.(budget==1.and.hi>10))return
          if(minimum==1.and.(hi<1.or.hi>10.or.multiple/=1))return
       else if(total.and.(hi<1.or.hi>10.or.budget>24))then
          return
       end if
       ! No admissible count means generation can run without a reducer.
       if(minimum>0.and.multiple<=min(hi,int(through,wide)))then
          if(hi>10)return
       end if
       sized=field(program,'sized','false')=='true'
       call counts%start(seed,int(budget),int(hi),sized,int(min(multiple,hi*hi+1)),total)
    end if
    suppress=field(program,'suppress_filter','false')=='true'
    call r%start(seed,int(budget))
    if(kind=='"dependent"')call series%start(seed,int(budget),lo,hi)
    valid=0
    invalid=0
    trace=''
    status='{"status":"pass"}'
    do while(valid<budget)
       if(scalar)then
          call r%next_case(tc)
          raw=tc%integer(lo,hi)
          x=raw*window%scale+window%offset
          value=decimal(x)
          node=integer_node(raw,lo,hi)
       else if(counted)then
          call counts%next(readings,accepted)
          x=size(readings)
          if(total)x=sum(readings)
          call counted_fields([size(readings),readings],hi,sized,value,node)
       else if(kind=='"dependent"')then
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
          if(kind=='"affine"')then
             ! The choice node holds the source integer. Filter the projection.
             x=number(value,ok)
             if(.not.ok)return
          else
             x=merge(1_wide,0_wide,first)
          end if
       else
          call r%next_case(tc)
          x=tc%integer(lo,hi)
          value=decimal(x)
          node=integer_node(x,lo,hi)
       end if
       if(scalar)then
          verdict=trim(window%verdict(raw))
          accepted=verdict/='reject'
          failing=verdict=='fail'
       else
          if(.not.counted)then
             accepted=mod(x,multiple)==0
             if(field(program,'even_only','false')=='true')accepted=accepted.and.mod(x,2_wide)==0
          end if
          failing=accepted.and.x>=minimum.and.x<=through
       end if
       if(failing)then
          verdict='fail'
       else if(accepted)then
          verdict='pass'
          valid=valid+1
       else
          verdict='reject'
          invalid=invalid+1
       end if
       if(len(trace)>0)trace=trace//','
       trace=trace//'{"phase":"generate","draws":['//value//'],"choice_nodes":['//node//'],"verdict":"'//verdict//'"}'
       if(failing)then
          if(scalar)then
             call scalar_failure(window,raw,trace,status)
             exit
          end if
          if(reduce_total.and.minimum==1)then
             if(readings(1)==0)return
          end if
          call counted_failure(counts,hi,sized,total.and..not.reduce_total,minimum,through,trace,status)
          exit
       end if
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
