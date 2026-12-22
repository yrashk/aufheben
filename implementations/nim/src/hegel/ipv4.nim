# Ordered (network, maximum offset) pairs from Hegel special.rs.
const networks = [
    (0x00000000.int, 16777215), (0x0a000000.int, 16777215), (0x64400000.int, 4194303),
    (0x7f000000.int, 16777215), (0xa9fe0000.int, 65535), (0xac100000.int, 1048575),
    (0xc0000000.int, 255), (0xc0000000.int, 7), (0xc0000008.int, 0),
    (0xc0000009.int, 0), (0xc000000a.int, 0), (0xc00000aa.int, 0),
    (0xc00000ab.int, 0), (0xc0000200.int, 255), (0xc01fc400.int, 255),
    (0xc034c100.int, 255), (0xc0586300.int, 255), (0xc0a80000.int, 65535),
    (0xc0af3000.int, 255), (0xc6120000.int, 131071), (0xc6336400.int, 255),
    (0xcb007100.int, 255), (0xf0000000.int, 268435455), (0xffffffff.int, 0)
]

proc ipv4(tc:TestCase,p:JsonNode):JsonNode =
  proc integer(lo,hi:int):int =
    result = tc.rng.integer(lo,hi)
    tc.nodes.add(intNode(lo,hi,result))
  var address = 0
  if p.hasKey("base"):
    let base = p["base"].asInt
    address = integer(base, base + (1 shl (32-p["prefix"].asInt))-1)
  elif integer(0,1) == 0:
    for i in 0..3: address = address*256+integer(0,255)
  else:
    let (base,limit) = networks[integer(0,networks.high)]
    address = base + integer(0,limit)
  %([24,16,8,0].mapIt($((address shr it) and 255)).join("."))
