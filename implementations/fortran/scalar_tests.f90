program scalar_tests
  use aufheben, only: wide
  use scalar_windows
  use recordings, only: callback_choice, encode_callback, decode_callback
  implicit none
  type(scalar_window) :: p
  type(attempt),allocatable :: steps(:)
  type(callback_choice),allocatable :: choices(:)
  integer(wide) :: final
  logical :: ok
  character(:),allocatable :: blob

  p=scalar_window(lo=-50,hi=70,first=5)
  call reduce_window(p,47_wide,steps,final)
  if(final/=5.or.count(steps%accepted)/=3)error stop 'signed search'
  if(any(pack(steps%raw,steps%accepted)/=[15,7,5]))error stop 'accepted sequence'

  ! At seed 7713 the third valid call has source -366 and projects to 384.
  p=scalar_window(lo=-496,hi=-6,scale=-1,offset=18,first=88,last=514,divisor=3,even=.true.)
  if(p%verdict(-464_wide)/='reject'.or.p%verdict(-495_wide)/='reject')error stop 'intersection'
  call reduce_window(p,-366_wide,steps,final)
  if(final/=-96.or.size(steps)/=24.or.count(steps%accepted)/=2)error stop 'reflected search'
  if(any(pack(steps%raw,steps%accepted)/=[-186,-96]))error stop 'reflected order'
  blob=encode_callback([callback_choice(final,p%lo,p%hi,.false.)])
  if(blob/='AAEAAAAACgEAAACg')error stop 'raw recording'
  call decode_callback(blob,choices,ok)
  if(.not.ok)error stop 'bad recording'
  if(p%verdict(choices(1)%value)/='fail')error stop 'reproduction'
  p%first=115
  if(p%verdict(choices(1)%value)/='pass')error stop 'repaired predicate'
  ! A 513-digit product collapses to zero. Keep the raw choice for replay.
  p%factor="4"//repeat("0",511)
  p%bias="12"//repeat("0",511)
  p%modulus="170141183460469231731687303715884105727"
  p%lower="0"
  p%upper="0"
  if(p%image("-3")/="0".or.p%verdict(-3_wide)/="fail")error stop "cancellation"
  p%lower=""
  if(p%verdict(-3_wide)/="pass")error stop "removed predicate"
  if(p%classify("-"//p%modulus)/="reject")error stop "odd multiple"
  if(p%classify("-510423550381407695195061911147652317182")/="reject")error stop "even nonmultiple"
  if(p%classify("-340282366920938463463374607431768211454")/="pass")error stop "even multiple"
end program
