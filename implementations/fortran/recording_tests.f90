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

  ! Pinned Rust strings for a tie and a one-byte saving. Input uses the
  ! opposite wrapping so returning the original string cannot pass.
  call check_encoding('AXicY2QAAi5VBjgwrTsuELnotUntMf6Iha+Ma47yhS94aVR9hDds/gtDRgDhgg35', &
       'AAEAAAAACiUAAAAAAAAAAAAANX7HEFmi6zR9xg9YoeozfMUOV6DpMnvEDVaf6DEB')
  call check_encoding('AAEAAAAACiUAAAAAAAAAAAAAADV+xxBZous0fcYPWKHqM3zFDleg6TJ7xA1Wn+gB', &
       'AXicY2QAAi5VBgQwrTsuELnotUntMf6Iha+Ma47yhS94aVR9hDds/gtGANOKDcg=')

  ! Shift by eight bits across the fixed/dynamic boundary.
  call check_encoding('AXicY2QAAi5VBuIAIwAH8AAy')
  call check_encoding('AXicjcAxAQAAAAFBvwqif0QiODSOThQISwAz')

  ! Both signs of a repeated marker at distance 999, filling 1,024 bytes.
  call check_encoding('AXic7dOxDQAABEXBJzpTm1pNKUaQfzucMaIcjCURkX9O8wYH1AIH')
  call check_encoding('AXic7dM5DQAACAPAEjZM45qRZyRIID0PJxgWCmQtXkT0z2ne3K/yOg==')
contains
  subroutine check_encoding(input,expected)
    character(*),intent(in) :: input
    character(*),intent(in),optional :: expected
    character(*),parameter :: bound=repeat('9',2442)
    character(:),allocatable :: value,saved,reopened,resaved
    logical :: valid
    call replay_integer(input,'-'//bound,bound,value,saved,valid)
    if(.not.valid)error stop 'input rejected'
    if(present(expected))then
       if(saved/=expected)error stop 'wrong recording bytes'
    else
       if(saved/=input)error stop 'changed canonical input'
    end if
    call replay_integer(saved,value,value,reopened,resaved,valid)
    if(.not.valid)error stop 'could not replay output'
    if(value/=reopened.or.resaved/=saved)error stop 'unstable re-encoding'
  end subroutine
end program
