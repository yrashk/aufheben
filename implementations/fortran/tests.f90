module test_properties
  use aufheben
  use products
  implicit none
  private
  public :: callback_checks, counted_checks, dependent_checks, product_checks, in_range, always_zero
  integer(wide) :: last,threshold
  logical :: flag
contains
  subroutine callback_checks()
    character(:),allocatable::blob,raw
    integer::index
    threshold=2
    index=check(under_limit,275_wide,1,raw,shrink=.false.)
    if(index/=1.or.last/=3.or.raw/='AAEAAAAACgEAAAAD')error stop 'raw callback'
    index=check(under_limit,275_wide,1,blob)
    if(index/=1.or.last/=2.or.blob/='AAEAAAAACgEAAAAC')error stop 'shrunken callback'
    if(replay_case(under_limit,blob)/=replay_failed)error stop 'positive failure'
    threshold=3
    if(replay_case(under_limit,blob)/=replay_passed)error stop 'changed predicate'
    if(replay_case(under_limit,raw)/=replay_failed)error stop 'original still fails'
    if(replay_case(under_limit,'invalid')/=replay_invalid)error stop 'invalid encoding'
    if(replay_case(under_limit,'AAEAAAAACgIAAAAB')/=replay_invalid)error stop 'truncated'
    if(replay_case(negative,raw)/=replay_invalid)error stop 'changed bounds'
    if(replay_case(flag_draw,raw)/=replay_invalid)error stop 'changed kind'
    if(replay_case(dependent,raw)/=replay_invalid)error stop 'missing choice'
    if(replay_case(empty,raw)/=replay_invalid)error stop 'extra choice'
    ! Seed 275 draws [3,7,3,3]. Shorten to [1,7], then reduce to [1,0].
    index=check(is_empty,275_wide,1,raw,shrink=.false.)
    if(index/=1.or.raw/='AXicY2EAAi5GIMEModhReMwABDgAQQ==')error stop 'raw readings'
    index=check(is_empty,275_wide,1,blob)
    if(index/=1.or.blob/='AAIAAAAACgEAAAABAAoBAAAAAA==')error stop 'shortened readings'
    if(replay_case(is_empty,blob)/=replay_failed)error stop 'shortened replay'
    if(replay_case(is_empty,'AXicY2YAAi5GIMGIQiUDAAKIAIo=')/=replay_invalid)error stop 'unused reading'
    if(replay_case(is_empty,'AAEAAAAACgEAAAAB')/=replay_invalid)error stop 'missing reading'
    ! Each retained reading must equal the new count, even if the old value was 3.
    threshold=1
    index=check(batch_limit,275_wide,1,raw,shrink=.false.)
    if(index/=1.or.raw/='AXicY2EAAi5GIMGMlQIAA/wAPQ==')error stop 'raw dependent batch'
    index=check(batch_limit,275_wide,1,blob)
    if(index/=1.or.blob/='AXicY2IAAi5GIMEIpQABDgAb')error stop 'shortened dependent prefix'
    if(replay_case(batch_limit,blob)/=replay_failed)error stop 'dependent prefix replay'
    if(replay_case(batch_limit,'AAIAAAAACgEAAAABAAoBAAAAAw==')/=replay_invalid)error stop 'no replay repair'
    threshold=2
    if(replay_case(batch_limit,blob)/=replay_passed)error stop 'changed limit'
    threshold=0
    index=check(batch_limit,275_wide,1,blob)
    if(index/=1.or.blob/='AAEAAAAACgEAAAAA')error stop 'drop all readings'
    index=check(guarded,275_wide,1,blob)
    if(index/=1.or.blob/='AXicY2IAAi5GIMEIpQABDgAb')error stop 'inverted trial bounds'
    if(replay_case(guarded,'AXicY2IAAi5GBjjFCAABBgAa')/=replay_invalid)error stop 'inverted replay bounds'
    index=check(negative,0_wide,1,blob)
    if(index/=1.or.last/=-17)error stop 'negative shrink'
    if(replay_case(negative,blob)/=replay_failed)error stop 'negative replay'
    index=check(dependent,42_wide,128,blob)
    if(index==0.or.last/=3)error stop 'dependent shrink'
    if(replay_case(dependent,blob)/=replay_failed)error stop 'dependent replay'
    threshold=1
    index=check(mixed,0_wide,1,blob)
    if(index/=1.or.flag.or.last/=1)error stop 'mixed callback'
    if(replay_case(mixed,blob)/=replay_failed)error stop 'mixed replay'
    threshold=2
    if(replay_case(mixed,blob)/=replay_passed)error stop 'changed mixed predicate'
    index=check(empty,0_wide,1,blob)
    if(index/=1)error stop 'empty failure'
    if(replay_case(empty,blob)/=replay_failed)error stop 'empty tape'
    index=check(in_range,0_wide,3,blob)
    if(index/=0.or.allocated(blob))error stop 'stale tape'
  end subroutine

  logical function is_empty(c)
    type(test_case),intent(inout)::c
    integer::j,n
    n=int(c%integer(0_wide,10_wide))
    do j=1,n
       last=c%integer(0_wide,10_wide)
    end do
    is_empty=n==0
  end function

  logical function batch_limit(c)
    type(test_case),intent(inout)::c
    integer::j
    integer(wide)::n
    n=c%integer(0_wide,10_wide)
    do j=1,int(n)
       last=c%integer(n,n)
       if(last/=n)error stop 'illegal reading'
    end do
    batch_limit=n<threshold
  end function

  logical function guarded(c)
    type(test_case),intent(inout)::c
    integer(wide)::n
    n=c%integer(0_wide,10_wide)
    last=c%integer(1_wide,n)
    guarded=.false.
  end function

  logical function under_limit(c)
    type(test_case),intent(inout)::c
    last=c%integer(0_wide,10_wide)
    under_limit=last<threshold
  end function

  logical function negative(c)
    type(test_case),intent(inout)::c
    last=c%integer(-100_wide,-1_wide)
    negative=last > -17
  end function

  logical function dependent(c)
    type(test_case),intent(inout)::c
    integer(wide)::n
    n=c%integer(0_wide,10_wide)
    last=c%integer(0_wide,n)
    dependent=last<3
  end function

  logical function mixed(c)
    type(test_case),intent(inout)::c
    integer::j
    flag=c%boolean()
    last=c%integer(1_wide,10_wide)
    do j=1,5
       if(c%integer(limit,limit)/=limit)error stop 'upper value'
       if(c%integer(-limit,-limit)/=-limit)error stop 'lower value'
    end do
    mixed=last<threshold
  end function

  logical function flag_draw(c)
    type(test_case),intent(inout)::c
    flag_draw=c%boolean()
  end function

  logical function empty(c)
    type(test_case),intent(inout)::c
    empty=.false.
  end function

  subroutine counted_checks()
    type(counted_series) :: series
    type(counted_probe),allocatable :: history(:)
    integer,allocatable :: xs(:)
    integer :: k,valid
    logical :: accepted
    call series%start(275_wide,1,10,.false.,sum_readings=.true.)
    call series%next(xs,accepted)
    call series%reduce_window(1,13,history)
    if(any(history(9:10)%verdict/='interrupted').or..not.history(11)%accepted)error stop 'lower first reading'
    if(any(history(size(history))%draws/=[1,1]))error stop 'lowered minimum'
    call series%start(38_wide,1,10,.false.,sum_readings=.true.)
    call series%next(xs,accepted)
    call series%reduce_window(1,15,history)
    if(.not.history(7)%accepted.or.history(8)%verdict/='pass')error stop 'unit probes'
    if(any(history(size(history))%draws/=[1,1]))error stop 'unit minimum'
    call series%start(275_wide,1,10,.false.,13,sum_readings=.true.)
    call series%next(xs,accepted)
    if(.not.accepted.or.any(xs/=[7,3,3]))error stop 'filter the total'
    call series%confirm_total(13,13,history)
    if(size(history)/=5.or.any(history(:4)%phase/='unreported').or.history(5)%phase/='final')error stop 'confirm'
    do k=1,5
       if(any(history(k)%draws/=[3,7,3,3]).or.history(k)%verdict/='fail')error stop 'changed packet'
    end do
    call series%reduce_to_empty(13,history)
    if(any(history(6)%draws/=[0]).or.history(6)%accepted)error stop 'empty total probe'
    if(any(history(size(history))%draws/=[0]))error stop 'empty total minimum'
    call series%start(275_wide,1,10,.true.,sum_readings=.true.)
    call series%next(xs,accepted)
    if(.not.accepted.or.sum(xs)>10)error stop 'shared packet'
    call series%start(0_wide,16,6,.false.)
    do k=1,16
       call series%next(xs,accepted)
       if(.not.accepted)error stop 'unfiltered count'
       select case(k)
       case(10)
          if(size(xs)/=3)error stop 'count source'
          if(any(xs/=[2,5,6]))error stop 'initial row'
       case(11)
          if(size(xs)/=6)error stop 'count expansion'
          if(any(xs/=[2,5,6,4,2,6]))error stop 'fresh suffix'
       case(12)
          if(size(xs)/=2)error stop 'count contraction'
          if(any(xs/=[2,5]))error stop 'short prefix'
       case(14)
          if(size(xs)/=6)error stop 'repeated count edit'
          if(any(xs/=[2,5,6,0,1,0]))error stop 'cached edited prefix'
       end select
    end do
    call series%start(0_wide,13,6,.true.,multiple_of=2)
    valid=0
    do k=1,18
       call series%next(xs,accepted)
       if(accepted.neqv.(mod(size(xs),2)==0))error stop 'count filter'
       if(any(xs>6/max(1,size(xs))))error stop 'shared limit'
       if(accepted)valid=valid+1
    end do
    if(valid/=13.or.size(xs)/=6)error stop 'filtered count budget'
    if(any(xs/=[1,1,0,0,0,1]))error stop 'filtered copy'

    ! One random case hits 14. Replace repeated ones, then empty the sample.
    call series%start(0_wide,1,17,.true.)
    call series%next(xs,accepted)
    if(.not.accepted.or.size(xs)/=14)error stop 'initial count'
    call series%reduce_to_empty(14,history)
    if(size(history)/=68.or.count(history%accepted)/=2)error stop 'shrink attempts'
    if(any(history(:5)%phase/='unreported'))error stop 'confirmations'
    if(.not.history(14)%accepted.or.any(history(14)%draws(2:)/=0))error stop 'all copies of one'
    if(.not.history(15)%accepted.or.any(history(15)%draws/=[0]))error stop 'empty accepted'
    if(any(history(16)%draws/=[1,6]).or.any(history(42)%draws/=[1,11]))error stop 'two sweeps'
    if(history(17)%verdict/='interrupted'.or.size(history(17)%draws)/=17)error stop 'continuation overrun'
    if(history(68)%phase/='final'.or.any(history(68)%draws/=[0]))error stop 'minimum'

    ! A complete rejected probe differs from an incomplete one.
    call series%start(0_wide,2,16,.false.,multiple_of=2)
    call series%next(xs,accepted)
    call series%reduce_to_empty(0,history)
    if(history(6)%verdict/='reject'.or.history(7)%verdict/='pass')error stop 'filtered shrink'
    if(history(8)%verdict/='interrupted')error stop 'missing suffix'

    ! Empty passes. Keep the first reading, then lower it to zero.
    call series%start(1_wide,12,6,.false.)
    call series%next(xs,accepted)
    if(size(xs)/=0)error stop 'expected initial empty sample'
    call series%next(xs,accepted)
    if(any(xs/=[5,6,5]))error stop 'expected three readings'
    call series%reduce_window(1,6,history)
    if(size(history)/=54.or.count(history%accepted)/=1)error stop 'singleton sweep'
    if(history(6)%verdict/='pass'.or..not.history(7)%accepted)error stop 'empty should pass'
    if(any(history(7)%draws/=[1,5]))error stop 'lost first reading'
    if(history(8)%accepted.or.any(history(8)%draws/=[1,0]))error stop 'cached minimum'
    if(history(54)%phase/='final'.or.any(history(54)%draws/=[1,0]))error stop 'singleton reproduction'

    ! A shared limit changes later constraints and triggers fresh partial probes.
    call series%start(0_wide,12,4,.true.,multiple_of=1)
    do k=1,2
       call series%next(xs,accepted)
    end do
    call series%reduce_window(1,4,history)
    if(size(history)/=104)error stop 'shared singleton sweep'
    if(history(12)%verdict/='interrupted'.or.any(history(12)%draws/=[2,1]))error stop 'partial probe'
    if(any(history(13)%draws/=[2,2]))error stop 'child stream reuse'

    ! The same failing sample of three can instead require two readings.
    call series%start(1_wide,12,6,.false.)
    do k=1,2
       call series%next(xs,accepted)
    end do
    call series%reduce_window(2,6,history)
    if(size(history)/=57.or.count(history%accepted)/=2)error stop 'pair sweep'
    if(any(history(7:10)%verdict/='pass'))error stop 'singleton candidates'
    if(.not.history(11)%accepted.or.any(history(11)%draws/=[2,5,6]))error stop 'keep first pair'
    if(.not.history(14)%accepted.or.any(history(14)%draws/=[2,0,0]))error stop 'empty both readings'

    ! Filtering out odd counts makes two the first admissible failure.
    call series%start(0_wide,12,6,.true.,multiple_of=2)
    call series%next(xs,accepted)
    call series%next(xs,accepted)
    if(accepted.or.size(xs)/=5)error stop 'odd count'
    call series%next(xs,accepted)
    if(.not.accepted.or.any(xs/=[2,0]))error stop 'first even failure'
    call series%reduce_window(1,6,history)
    if(size(history)/=288.or.any(history%accepted))error stop 'filtered pair sweep'
    if(any(history(7:10)%verdict/='reject'))error stop 'rejected singletons'
    if(history(21)%verdict/='interrupted'.or.any(history(21)%draws/=[3,0,2]))error stop 'partial triple'
    if(any(history(288)%draws/=[2,0,0]))error stop 'final pair'

    ! An exact length keeps the count fixed. Equal fives shrink together.
    call series%start(1_wide,32,6,.false.)
    do k=1,2
       call series%next(xs,accepted)
    end do
    if(any(xs/=[5,6,5]))error stop 'three readings'
    call series%reduce_window(3,3,history)
    if(size(history)/=66.or.count(history%accepted)/=2)error stop 'exact length sweep'
    if(.not.history(18)%accepted.or.any(history(18)%draws/=[3,0,6,0]))error stop 'duplicate fives'
    if(.not.history(19)%accepted.or.any(history(19)%draws/=[3,0,0,0]))error stop 'remaining six'
    if(history(20)%verdict/='interrupted'.or.any(history(20)%draws/=[2,0]))error stop 'short pair'

    ! Admissible counts are multiples of three. Six can shrink to three.
    call series%start(0_wide,32,6,.false.,multiple_of=3)
    do k=1,6
       call series%next(xs,accepted)
    end do
    if(.not.accepted.or.size(xs)/=6)error stop 'initial six'
    call series%reduce_window(2,6,history)
    if(size(history)/=67.or.count(history%accepted)/=3)error stop 'filtered triple'
    if(.not.history(15)%accepted.or.any(history(15)%draws/=[3,2,5,4]))error stop 'retained prefix'
    if(any(history(67)%draws/=[3,0,0,0]))error stop 'filtered final'

    call series%start(0_wide,32,10,.true.,multiple_of=5)
    do k=1,15
       call series%next(xs,accepted)
    end do
    if(.not.accepted.or.size(xs)/=10)error stop 'initial ten'
    call series%reduce_window(10,10,history)
    if(size(history)/=82.or.count(history%accepted)/=1)error stop 'exact ten'
    if(any(history(51)%draws/=[9,0,0,0]))error stop 'predicted overrun'
    if(size(history(82)%draws)/=11.or.any(history(82)%draws(2:)/=0))error stop 'ten zeros'
  end subroutine

  subroutine dependent_checks()
    type(dependent_series) :: g
    integer(wide) :: row(3)
    integer :: k
    logical :: accepted
    call g%start(7_wide,1,-1_wide,0_wide,multiple_of=2_wide)
    call g%next(row,accepted)
    if(accepted.or.any(row/=[0,-1,-1]))error stop 'derived rejection'
    call g%next(row,accepted)
    if(.not.accepted.or.any(row/=[-1,0,0]))error stop 'derived acceptance'
    call g%start(1_wide,16,-100_wide,100_wide)
    do k=1,16
       call g%next(row)
       if(k==10.and.any(row/=[-13,-35,-17]))error stop 'wrong dependent source'
       if(k==11.and.any(row/=-35))error stop 'copied parent did not collapse interval'
       if(k==12.and.any(row/=-13))error stop 'lost original dependent source'
       if(k==14.and.any(row/=[74,6,66]))error stop 'dependent stream consumption'
    end do
    call g%start(8783901038470446337_wide,32,2_wide**63-1,2_wide**64-1)
    do k=1,19
       call g%next(row)
       if(row(3)<min(row(1),row(2)).or.row(3)>max(row(1),row(2)))error stop 'dependent bounds'
    end do
    if(row(1)/=12581825371357491200_wide)error stop 'unsigned inverse CDF tail'
  end subroutine

  subroutine product_checks()
    type(boolean_product) :: product
    type(test_case) :: plain,prefixed
    type(runner) :: sequence
    character(:),allocatable :: value,nodes
    logical :: ok,first,fair,weighted
    integer :: k
    call product%compile('{"parts":[{"kind":"weighted","p":0.0},{"p":1.0,"kind":"weighted"},'// &
         '{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"weighted","p":0.25}]}],"kind":"tuple"}',ok)
    if(.not.ok)error stop 'nested product not recognized'
    call sequence%start(1465061_wide,10)
    do k=1,10
       call sequence%next_case(plain)
       prefixed=plain
       call product%draw(prefixed,value,nodes,first)
       fair=plain%boolean()
       weighted=plain%boolean(0.25d0)
       if(first.or.value/='[false,true,['//trim(merge('true ','false',fair))//','// &
            trim(merge('true ','false',weighted))//']]')error stop 'wrong product shape or draw'
       if(index(nodes,'"p":0.0},"was_forced":true,"value":false')==0)error stop 'missing forced false'
       if(index(nodes,'"p":1.0},"was_forced":true,"value":true')==0)error stop 'missing forced true'
       if(prefixed%integer(-limit,limit)/=plain%integer(-limit,limit))error stop 'forced prefix advanced RNG'
    end do
    ! The two pairs have the same span shape and leading constraint.
    ! Copying the first pair must not overwrite the second forced flag.
    call product%compile('{"kind":"tuple","parts":['// &
         '{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"weighted","p":0.0}]},'// &
         '{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"weighted","p":1.0}]}]}',ok,12)
    if(.not.ok)error stop 'missing repeated spans'
    call sequence%start(1_wide,12)
    do k=1,12
       call product%next_product(sequence,value,nodes)
       if(k==10.and.value/='[[false,false],[true,true]]')error stop 'wrong copy source'
       if(k>=11.and.value/='[[false,false],[false,true]]')error stop 'forced flag overwritten'
    end do
    ! The first block has a negative second field. When it is copied
    ! into the positive interval [8,10], normalization must return 9.
    call product%compile('{"kind":"tuple","parts":['// &
         '{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"integer","lo":-5,"hi":-3}]},'// &
         '{"kind":"tuple","parts":[{"kind":"weighted","p":0.5},{"kind":"integer","lo":8,"hi":10}]}]}',ok,12)
    if(.not.ok)error stop 'missing mixed product'
    call sequence%start(1_wide,12)
    do k=1,12
       call product%next_product(sequence,value,nodes)
       if(k==10.and.value/='[[false,-4],[true,10]]')error stop 'wrong mixed source'
       if(k==11.and.value/='[[false,-4],[false,9]]')error stop 'invalid integer copy'
       if(k==12.and.value/='[[true,-4],[true,10]]')error stop 'mixed copy cursor'
    end do
    ! The constant third projection hides a raw copy at callback 11.
    call product%compile('{"kind":"tuple","parts":['// &
         '{"kind":"affine","lo":-8,"hi":8,"scale":-2,"offset":5},'// &
         '{"kind":"integer","lo":-8,"hi":8},'// &
         '{"kind":"affine","lo":-8,"hi":8,"scale":0,"offset":100},'// &
         '{"kind":"affine","lo":-8,"hi":8,"scale":3,"offset":-4}]}',ok,12)
    if(.not.ok)error stop 'missing affine layout'
    call sequence%start(42_wide,12)
    do k=1,12
       call product%next_product(sequence,value,nodes)
       if(k==10.or.k==11)then
          if(value/='[-9,3,100,-28]')error stop 'incorrect affine projection'
          if((index(nodes,'"value":-5}')/=0).neqv.(k==10))error stop 'hidden raw copy'
       end if
       if(k==12.and.value/='[-9,3,100,-19]')error stop 'copied value used the wrong map'
    end do
    call product%compile('{"kind":"tuple","parts":[{"kind":"integer","lo":-128,"hi":128}]}',ok)
    if(.not.ok)error stop 'signed interval across sampler boundary'
    call product%compile('{"kind":"tuple","parts":[{"kind":"integer","lo":-128,"hi":32768}]}',ok)
    if(.not.ok)error stop 'refused first bound beyond signed 16 bits'
    call product%compile('{"kind":"tuple","parts":[{"kind":"integer","lo":0,'// &
         '"hi":["integer","170141183460469231731687303715884105728"]}]}',ok)
    if(ok)error stop 'accepted a bound above signed 128 bits'
    call prefix_checks()
  end subroutine
  subroutine prefix_checks()
    type(test_case)::tc
    integer(wide)::reading
    logical::ok,first,tail
    character(:),allocatable::saved,again
    call tc%begin_prefix('AAIAAAAACgEAAAABAAoBAAAABw==',ok)
    if(.not.ok)error stop 'integer prefix'
    first=tc%boolean(1.0d0)
    reading=tc%integer(0_wide,9_wide)
    tail=tc%boolean(0.0d0)
    call tc%finish_prefix(saved,ok)
    if(.not.ok.or..not.first.or.tail.or.reading/=7)error stop 'slot alignment'
    if(saved/='AAMAAAABAQAKAQAAAAcBAA==')error stop 'wrong forced type'
    call tc%begin_prefix(saved,ok)
    if(.not.ok)error stop 'decode rewritten tape'
    first=tc%boolean()
    reading=tc%integer(0_wide,9_wide)
    call tc%finish_prefix(again,ok)
    if(.not.ok.or..not.first.or.reading/=7)error stop 'ordinary release'
    if(again/='AAIAAAABAQAKAQAAAAc=')error stop 'unused suffix'
    call tc%begin_prefix(again,ok)
    first=tc%boolean()
    reading=tc%integer(0_wide,9_wide)
    tail=tc%boolean()
    call tc%finish_prefix(saved,ok)
    if(ok.or.allocated(saved))error stop 'missing ordinary Boolean accepted'
  end subroutine

  logical function in_range(c)
    type(test_case), intent(inout) :: c
    integer(wide) :: a,b,x
    a=c%integer(-limit,limit)
    b=c%integer(-limit,limit)
    x=c%integer(min(a,b),max(a,b))
    in_range=min(a,b)<=x.and.x<=max(a,b)
  end function
  logical function always_zero(c)
    type(test_case), intent(inout) :: c
    always_zero=c%integer(-100_wide,100_wide)==0
  end function
end module

program tests
  use aufheben
  use products
  use test_properties
  implicit none
  type(runner) :: r
  type(test_case) :: tc
  integer :: i
  integer(wide) :: tail
  call callback_checks()
  call r%start(0_wide,2)
  call r%next_case(tc)
  if(tc%integer(-100_wide,100_wide)/=0)error stop 'simple'
  if(tc%boolean())error stop 'simple flag'
  call r%next_case(tc)
  if(tc%integer(-100_wide,100_wide)/=58)error stop 'first random draw'
  call r%start(2_wide**64-1,1)
  call r%next_case(tc)
  if(tc%boolean(0.0d0))error stop 'impossible'
  if(.not.tc%boolean(1.0d0))error stop 'forced'
  if(tc%integer(-100_wide,100_wide)/=-88)error stop 'unsigned seed'
  call r%start(16633418762892719438_wide,32)
  do i=1,13
     call r%next_case(tc)
     tail=tc%integer(72057594037927934_wide,1152921504606846979_wide)
  end do
  if(tail/=208145950648348608_wide)error stop 'rounded inverse CDF tail'
  do i=0,31
     if(check(in_range,int(i,wide),100)/=0)error stop 'bad interval'
  end do
  if(check(always_zero,0_wide,32)/=2)error stop 'negative control'
  call r%start(6746062367690147287_wide,31)
  do i=1,15
     call r%next_case(tc)
     tail=tc%integer(-2_wide**65,-2_wide**64-1)
  end do
  if(tail/=-25896504526037352448_wide)error stop 'negative inverse CDF tail'
  call r%start(1_wide,12)
  call r%next_case(tc)
  call r%next_case(tc)
  tail=tc%integer(limit-2_wide**96,limit)
  if(tail/=170141183401243958097540682648397171333_wide)error stop 'high product limbs'
  call counted_checks()
  call dependent_checks()
  call product_checks()
  print '(a)', 'Fortran properties passed'
end program
