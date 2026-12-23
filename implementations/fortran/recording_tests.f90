program recording_tests
  use recordings
  use iso_fortran_env, only: int64
  implicit none
  character(:),allocatable :: x,blob,blob2
  logical :: ok
  character(*),parameter :: saved='AXicY2YAAi5GIMEOoTgZuJiAVAMDAAP6ALY='
  character(*),parameter :: flag='AAMAAAAACgEAAAAHAAoBAAAACQEB'
  ! Seed 713414 reduced to 31 elements. Two header symbols would need eight bits.
  character(*),parameter :: bounded= &
       'AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQByd'// &
       'VBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhT'// &
       'W4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw='
  character(*),parameter :: stops='AAUAAAABAAAKAQAAAP8BAAAKAQAAAAQBAA=='
  character(*),parameter :: full='AAQAAAAACgEAAAD/AAoBAAAA/wEBAAoBAAAABA=='
  character(*),parameter :: two='AAUAAAABAQAKAQAAAP8BAQAKAQAAAAQBAA=='
  type(recorded_integer) :: values(3),signed_list(31)
  integer :: used

  integer(int64),allocatable :: readings(:)
  integer(int64) :: upper
  character(*),parameter :: pair='AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=='

  if(record_small_integers([2,1,33,66])/=pair)error stop 'small integer encoding'
  if(record_small_integers([3,0,0,0])/='AXicY2EAAi5GIMEMoRhQKQADtAA0')error stop 'triple encoding'
  if(record_small_integers([2,0,0])/='AXicY2YAAi5GIMEEoaA8BgACLAAn')error stop 'pair encoding'
  if(record_small_integers([1,0])/='AAIAAAAACgEAAAABAAoBAAAAAA==')error stop 'singleton encoding'
  if(record_small_integers([0])/='AAEAAAAACgEAAAAA')error stop 'empty sample encoding'
  call replay_counted(pair,0_int64,66_int64,.true.,readings,upper,blob,ok)
  if(.not.ok)error stop 'counted replay'
  if(counted_total(readings)/=34)error stop 'count and trailing value excluded'
  if(counted_total([2_int64,huge(upper),huge(upper)])/2/=huge(upper))error stop 'wide reading total'
  if(upper/=33.or.lbound(readings,1)/=0.or.size(readings)/=3)error stop 'counted shape'
  if(any(readings/=[2,1,33]).or.blob/='AXicY2YAAi5GIMEEoRghlCIAAlUASQ==')error stop 'counted prefix'
  call replay_counted(blob,0_int64,65_int64,.true.,readings,upper,blob2,ok)
  if(ok)error stop 'shared bound exceeded'
  call replay_counted(blob,0_int64,65_int64,.false.,readings,upper,blob2,ok)
  if(.not.ok.or.upper/=65)error stop 'plain counted replay'
  call replay_counted('AXicY2IAAi5GBjjFDAABCAAc',0_int64,huge(upper),.true.,readings,upper,blob,ok)
  if(.not.ok)error stop 'zero count'
  if(counted_total(readings)/=0)error stop 'empty sum'
  if(size(readings)/=1.or.blob/='AAEAAAAACgEAAAAA')error stop 'zero retained an element'
  call replay_counted('AAIAAAAACgEAAAACAAoBAAAAAQ==',0_int64,66_int64,.false.,readings,upper,blob,ok)
  if(ok)error stop 'missing reading'
  call replay_counted('AAEAAAAACgQAAAD///9/',0_int64,huge(upper),.false.,readings,upper,blob,ok)
  if(ok)error stop 'oversized count'

  ! Both new distance codes. The repeated 65,600 is 5,579 and 8,171 bytes
  ! away respectively. The second recording fills exactly 8,192 bytes.
  call check_distance(700, &
       'AXic7dihFcAgFAPAQN2fqqN1sHa3wnssgMCdycXF5+tJasbbU9fwTku1Uc4yJ5+QJEmSJEmSJHddV+4PBiB47Q==')
  call check_distance(1024, &
       'AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4')
  call replay_counted('AXic7cWxDQAwCAOwUDHx/8HlDuTFrk4yb0lnaitJkiRJkiRJkiRJB/rwGDAW', &
       0_int64,1024_int64,.true.,readings,upper,blob,ok)
  if(.not.ok)error stop 'full counted sample'
  if(upper/=1.or.size(readings)/=1025.or.any(readings(1:)/=1))error stop 'shared full sample'
  call replay_counted('AXic7cWxEQAgCASwh6Ni/4HVNbw0SU+S7UtNtt6SJEmSJEmSJEmS/ukAeS4wJA==', &
       0_int64,1025_int64,.true.,readings,upper,blob,ok)
  if(ok)error stop 'count above 1024'

  call replay_list(bounded,'-32768','32767',signed_list,blob,ok)
  if(.not.ok)error stop 'signed list replay'
  if(blob/=bounded)error stop 'length-limited Huffman header'

  call replay_list(saved,'0','9',values(:2),blob,ok)
  if(.not.ok)error stop 'shorter list'
  if(values(1)%value/='7'.or.values(2)%value/='9')error stop 'wrong prefix'
  if(blob/='AAIAAAAACgEAAAAHAAoBAAAACQ==')error stop 'unexpected prefix bytes'
  call replay_list(flag,'0','9',values(:2),blob2,ok)
  if(.not.ok)error stop 'unused Boolean'
  if(blob2/=blob)error stop 'retained Boolean'
  call replay_list(flag,'0','128',values,blob2,ok)
  if(ok)error stop 'consumed Boolean as integer'
  call replay_list(blob,'0','128',values,blob2,ok)
  if(ok)error stop 'invented missing element'
  call replay_list(saved,'0','127',values,blob,ok)
  if(ok)error stop 'last element out of range'
  call replay_list(saved,'0','128',values,blob,ok)
  if(.not.ok)error stop 'full list'
  if(blob/=saved)error stop 'changed full list'
  call replay_list(saved,'0','9',values(:0),blob,ok)
  if(.not.ok)error stop 'empty list'
  if(blob/='AAAAAAA=')error stop 'empty list bytes'

  ! The same saved false marker is ordinary at one, forced at two.
  call replay_list(stops,'-9','9',values,blob,ok,0,used)
  if(.not.ok.or.used/=0)error stop 'empty variable list'
  if(blob/='AAEAAAABAA==')error stop 'missing ordinary stop'
  call replay_list(stops,'-9','9',values,blob,ok,1,used)
  if(.not.ok.or.used/=1)error stop 'stop at one'
  if(blob/='AAMAAAABAQAKAQAAAP8BAA==')error stop 'first forced flag'
  call replay_list(stops,'-9','9',values,blob,ok,2,used)
  if(.not.ok.or.used/=2)error stop 'override stop'
  if(blob/=two)error stop 'second forced flag'
  ! The first marker is an integer. The last (forced) stop is missing.
  call replay_list(full,'-9','9',values(:2),blob,ok,1,used)
  if(.not.ok.or.used/=2)error stop 'forced stop at maximum'
  if(blob/=two)error stop 'canonical marker tape'
  call replay_list('AAIAAAAACgEAAAD/AAoBAAAA/w==','-9','9',values,blob,ok,1,used)
  if(ok)error stop 'missing decision'
  call replay_list('AAMAAAAACgEAAAD/AAoBAAAA/wAKAQAAAAQ=','-9','9',values,blob,ok,1,used)
  if(ok)error stop 'integer in ordinary decision slot'
  call replay_list('AAMAAAABAAAKAQAAAP8BAQ==','-9','9',values,blob,ok,1,used)
  if(ok)error stop 'missing element'
  call replay_list(full,'-9','3',values(:2),blob,ok,1,used)
  if(ok)error stop 'out of bounds in variable list'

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
  ! The 4,096-byte body repeats A..K at distance 4,050.
  call check_encoding('AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW')
contains
  subroutine check_distance(n,source)
    integer,intent(in)::n
    character(*),intent(in)::source
    integer(int64),allocatable::xs(:)
    integer(int64)::limit
    character(:),allocatable::canonical
    logical::valid
    call replay_counted(source,0_int64,65600_int64,.false.,xs,limit,canonical,valid)
    if(.not.valid)error stop 'long recording rejected'
    if(size(xs)/=n+1.or.xs(0)/=n.or.limit/=65600)error stop 'long recording shape'
    if(xs(1)/=65600.or.xs(n)/=65600.or.any(xs(2:15)/=1).or.any(xs(16:n-1)/=128))error stop 'long readings'
    if(canonical/=source)error stop 'long distance encoding'
  end subroutine

  subroutine check_encoding(input,expected)
    character(*),intent(in) :: input
    character(*),intent(in),optional :: expected
    character(*),parameter :: bound=repeat('9',10000)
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
