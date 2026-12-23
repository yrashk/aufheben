import ./short_deflate
## The wire format tags magnitudes at least 2^63 as decimal strings.
import std/[json, strutils, base64, unicode, options, math]
import bigints

proc number*(n: int): JsonNode =
  if n == low(int): %*["integer", $n] else: %n

proc unsigned*(n: uint64): JsonNode =
  if n > uint64(high(int)): %*["integer", $n] else: %int(n)

proc asInt*(n: JsonNode): int =
  if n.kind == JInt: return n.num
  if n == number(low(int)): return low(int)
  raise newException(ValueError, "expected signed 64-bit value")

proc asSeed*(n: JsonNode): uint64 =
  if n.kind == JInt and n.num >= 0: return n.num.uint64
  if n.kind == JArray and n.len == 2 and n[0].getStr == "integer":
    let v = parseBiggestUInt(n[1].getStr)
    if n == unsigned(v): return v
  raise newException(ValueError, "invalid u64 seed")

proc number*(n: BigInt): JsonNode =
  if n <= initBigInt(low(int)) or n > initBigInt(high(int)): %*["integer", $n]
  else: %toInt[int](n).get

proc asBig*(n: JsonNode): BigInt =
  if n.kind == JInt: return initBigInt(n.num)
  if n.kind == JArray and n.len == 2 and n[0].getStr == "integer":
    let v = initBigInt(n[1].getStr)
    if number(v) == n: return v
  raise newException(ValueError,"invalid signed integer")

proc floatNode*(bits: uint64): JsonNode =
  let x = cast[float](bits)
  if x.isNaN or abs(x) == Inf or bits == 1'u64 shl 63: %*["float",unsigned(bits)]
  else: %x

proc floatBits*(n: JsonNode): uint64 =
  if n.kind == JFloat: return cast[uint64](n.fnum)
  if n.kind == JArray and n.len == 2 and n[0].getStr == "float": return n[1].asSeed
  raise newException(ValueError,"invalid float choice")

proc appendCount(s: var string, n: int) =
  for i in 0..3: s.add(char((n shr (8*i)) and 255))

{.passL: "-lz".}
const maxBody = 64 shl 20
proc compress2(dst:pointer, size:var culong, src:pointer, length:culong,
               level:cint):cint {.importc, header:"<zlib.h>".}
proc uncompress2(dst:pointer, size:var culong, src:pointer,
                 length:var culong):cint {.importc, header:"<zlib.h>".}

proc unpack(data:string):string =
  if data.len < 2: raise newException(ValueError, "missing zlib stream")
  var capacity = 256
  while true:
    result = newString(capacity+1)
    var size = culong(capacity)
    var length = culong(data.len-1)
    let status = uncompress2(addr result[1],size,unsafeAddr data[1],length)
    if status == 0:
      result.setLen(int(size)+1)
      return
    if status != -5 or capacity >= maxBody:
      raise newException(ValueError, "invalid compressed replay")
    capacity *= 2

proc writeTape(data:var string,tape:seq[JsonNode]) =
  data.appendCount(tape.len)
  for v in tape:
    if v.kind == JObject and v.hasKey("clone"):
      data.add(char(5))
      data.writeTape(v["clone"].elems)
    elif v.kind == JBool:
      data.add(char(1))
      data.add(char(ord(v.bval)))
    elif v.kind == JFloat or (v.kind == JArray and v[0].getStr == "float"):
      data.add(char(2))
      let raw = v.floatBits
      for i in 0..7: data.add(char((raw shr (8*i)) and 255))
    elif v.kind == JArray and v[0].getStr == "bytes":
      let raw = decode(v[1].str)
      data.add(char(3))
      data.appendCount(raw.len)
      data.add(raw)
    elif v.kind == JObject and v.hasKey("rawText"):
      let raw = decode(v["rawText"].str)
      if raw.len mod 4 != 0: raise newException(ValueError,"short text")
      data.add(char(4))
      data.appendCount(raw.len div 4)
      data.add(raw)
    elif v.kind == JString:
      if validateUtf8(v.str) != -1: raise newException(ValueError,"invalid text")
      data.add(char(4))
      data.appendCount(v.str.runeLen)
      for c in v.str.runes: data.appendCount(int(c))
    else:
      let x = v.asBig
      let negative = x < initBigInt(0)
      let mag = if negative: not x else: x
      let width = (mag.fastLog2+1) div 8 + 1
      data.add("\0\n")
      data.appendCount(width)
      for i in 0..<width:
        let octet = toInt[uint8]((mag shr (8*i)) and initBigInt(255)).get
        data.add(char(if negative: not octet else: octet))

proc blob*(tape: seq[JsonNode]): string =
  var data = "\0"
  data.writeTape(tape)
  if data.len-1 <= 8192:
    let compressed = shortDeflate(data[1..^1])
    if compressed.len > 0:
      return encode(if compressed.len < data.len-1: "\1" & compressed else: data)
  # Only need enough room to tell whether the compressed form wins.
  if data.len-1 <= maxBody:
    var packed = newString(data.len)
    var size = culong(data.len-1)
    let status = compress2(addr packed[1],size,addr data[1],size,6)
    if status == 0 and int(size) < data.len-1:
      packed[0] = char(1)
      packed.setLen(int(size)+1)
      return encode(packed)
  encode(data)

proc choices*(encoded: string): seq[JsonNode] =
  let envelope = decode(encoded)
  let data = if envelope.len > 0 and envelope[0] == char(1): unpack(envelope) else: envelope
  var pos = 0
  proc read(n: int): uint64 =
    if pos+n > data.len: raise newException(ValueError, "truncated blob")
    for i in 0..<n:
      result = result or (data[pos+i].uint64 shl (8*i))
    pos += n
  if read(1) != 0: raise newException(ValueError, "expected deterministic raw blob")
  proc records(depth: int): seq[JsonNode] =
    if depth > 100: raise newException(ValueError, "clone depth")
    let count = read(4).int
    for i in 0..<count:
      case read(1)
      of 1:
        let x = read(1)
        result.add(%(x != 0))
      of 5: result.add(%*{"clone": records(depth+1)})
      of 2: result.add(floatNode(read(8)))
      of 3:
        let n = int(read(4))
        if n > data.len-pos: raise newException(ValueError,"short byte string")
        result.add(%*["bytes",encode(data[pos..<pos+n])])
        pos += n
      of 4:
        let n = int(read(4))
        if n > (data.len-pos) div 4: raise newException(ValueError,"short text")
        let start = pos
        var text = ""
        var valid = true
        for j in 0..<n:
          let cp = int(read(4))
          if cp > 0x10ffff or cp in 0xd800..0xdfff:
            # Length is already checked. Keep the field opaque for an
            # unused suffix, never as a string which could satisfy a draw.
            pos = start + n*4
            valid = false
            break
          text.add(Rune(cp).toUTF8)
        if valid: result.add(%text)
        else: result.add(%*{"rawText": encode(data[start..<pos])})
      of 0:
        let sub = int(read(1))
        if sub > 10: raise newException(ValueError,"invalid integer tag")
        let size = if sub == 10: int(read(4)) else: 1 shl (sub mod 5)
        if size > data.len-pos: raise newException(ValueError,"invalid integer width")
        if size == 0:
          result.add(number(0))
          continue
        let last = if sub in 5..9: 0 else: data[pos+size-1].ord
        var limbs = newSeq[uint32]((size+3) div 4)
        for j in 0..<size:
          var octet = uint32(read(1))
          if last >= 128: octet = octet xor 255
          limbs[j div 4] = limbs[j div 4] or (octet shl (8*(j mod 4)))
        let mag = initBigInt(limbs)
        result.add(number(if last >= 128: not mag else: mag))
      else: raise newException(ValueError, "unsupported choice kind")
  result = records(0)
