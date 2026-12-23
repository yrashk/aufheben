# Ordered (network, host bits) pairs from Hegel special.rs.
const networks6 = [
    ("00000000000000000000000000000001", 0),
    ("00000000000000000000000000000000", 0),
    ("00000000000000000000ffff00000000", 32),
    ("0064ff9b000000000000000000000000", 32),
    ("0064ff9b000100000000000000000000", 80),
    ("01000000000000000000000000000000", 64),
    ("20010000000000000000000000000000", 105),
    ("20010000000000000000000000000000", 96),
    ("20010001000000000000000000000001", 0),
    ("20010001000000000000000000000002", 0),
    ("20010002000000000000000000000000", 80),
    ("20010003000000000000000000000000", 96),
    ("20010004011200000000000000000000", 80),
    ("20010010000000000000000000000000", 100),
    ("20010020000000000000000000000000", 100),
    ("20010db8000000000000000000000000", 96),
    ("20020000000000000000000000000000", 112),
    ("2620004f800000000000000000000000", 80),
    ("fc000000000000000000000000000000", 121),
    ("fe800000000000000000000000000000", 118),
]

proc encoded(value:Wide):JsonNode =
  if value.hi == 0: return unsigned(value.lo)
  # Base-10 doubling keeps the wire value exact without floating conversion.
  var digits = @[0]
  for limb in [value.hi,value.lo]:
    for bit in countdown(63,0):
      var carry = int((limb shr bit) and 1)
      for d in digits.mitems:
        let x = d*2 + carry
        d = x mod 10
        carry = x div 10
      if carry > 0: digits.add(carry)
  %*["integer",digits.reversed.mapIt($it).join("")]

proc host(tc:TestCase,n:int):Wide =
  let hi = hostMask(n)
  if tc.nodes.len < tc.prefix.len:
    let x = tc.prefix[tc.nodes.len].asBig
    if x < initBigInt(0) or x >= (initBigInt(1) shl n):
      raise newException(ValueError,"host field outside network")
    result.hi = toInt[uint64](x shr 64).get
    result.lo = toInt[uint64](x and initBigInt(high(uint64))).get
  else:
    result = tc.rng.hostValue(n)
  tc.nodes.add(%*{"type":"integer","value":encoded(result),"was_forced":false,
    "constraints":{"min_value":0,"max_value":encoded(hi),"weights":nil,"shrink_towards":0}})

proc ipv6(tc:TestCase,p:JsonNode):JsonNode =
  proc integer(hi:int):int =
    tc.rawInteger(0,hi)
  if p["mixed"].getBool and integer(1) == 0: return tc.ipv4(p)
  var address:Wide
  if integer(1) == 0:
    address.hi = tc.host(64).lo
    address.lo = tc.host(64).lo
  else:
    let (base,n) = networks6[integer(networks6.high)]
    address = tc.host(n)
    address.hi = address.hi or fromHex[uint64](base[0..<16])
    address.lo = address.lo or fromHex[uint64](base[16..^1])
  %(toHex(address.hi,16) & toHex(address.lo,16)).toLowerAscii
