program recording_tests
  use recordings
  implicit none
  character(:),allocatable :: x,blob,blob2
  logical :: ok

  call replay_integer('AAEAAAAAAP8=','-1','-1',x,blob,ok)
  if(.not.ok)error stop 'signed byte'
  call replay_integer(blob,'-1','-1',x,blob2,ok)
  if(.not.ok)error stop 'canonical replay'
  if(x/='-1'.or.blob/=blob2)error stop 'canonical bytes'
  call replay_integer('AAEAAAAABf8=','-1','-1',x,blob,ok)
  if(ok)error stop 'wrong signedness accepted'
  call replay_integer('AAEAAAAABf8=','255','255',x,blob,ok)
  if(.not.ok)error stop 'unsigned byte'
  if(x/='255')error stop 'unsigned value'
  call replay_integer('AXicY2QAAi4mIFH/HwACZwGN','-200','200',x,blob,ok)
  if(ok)error stop 'damaged checksum accepted'
  call replay_integer('AXicY2QAAi4mIFH/HwACZwGMWA==','-200','200',x,blob,ok)
  if(.not.ok)error stop 'trailing data rejected'
  if(x/='-129')error stop 'compressed negative'
  call replay_integer('AXicY2QAAi5RIMHIgAkYAQNlACM=','0','2'//repeat('0',48),x,blob,ok)
  if(.not.ok)error stop 'wide integer rejected'
  if(x/='1461501637330902918203684832716283019655932542977')error stop 'wide value'
end program
