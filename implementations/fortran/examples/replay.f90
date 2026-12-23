program replay
  use recordings
  implicit none
  character(:),allocatable :: value,canonical
  logical :: ok

  call replay_integer('AAEAAAAAAP8=', '-1', '255', value, canonical, ok)
  if(.not.ok)error stop 'signed recording rejected'
  print '(a)',value
  call replay_integer('AAEAAAAABf8=', '-1', '255', value, canonical, ok)
  if(.not.ok)error stop 'unsigned recording rejected'
  print '(a)',value
end program
