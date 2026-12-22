## The wire format tags magnitudes at least 2^63 as decimal strings.
import std/[json, strutils, base64]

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

proc appendCount(s: var string, n: int) =
  for i in 0..3: s.add(char((n shr (8*i)) and 255))

proc blob*(tape: seq[JsonNode]): string =
  var data = "\0"
  data.appendCount(tape.len)
  for v in tape:
    if v.kind == JBool:
      data.add(char(1))
      data.add(char(ord(v.bval)))
    else:
      let x = v.asInt
      var mag = if x < 0: not x else: x
      var width = 1
      while mag > 127:
        inc width
        mag = mag shr 8
      data.add("\0\n")
      data.appendCount(width)
      for i in 0..<width: data.add(char((x shr (8*i)) and 255))
  encode(data)

proc choices*(encoded: string): seq[JsonNode] =
  let data = decode(encoded)
  var pos = 0
  proc read(n: int): uint64 =
    if pos+n > data.len: raise newException(ValueError, "truncated blob")
    for i in 0..<n:
      result = result or (data[pos+i].uint64 shl (8*i))
    pos += n
  if read(1) != 0: raise newException(ValueError, "expected deterministic raw blob")
  let count = read(4).int
  for i in 0..<count:
    case read(2)
    of 1: result.add(%false)
    of 257: result.add(%true)
    of 2560:
      let size = read(4).int
      if size notin 1..8: raise newException(ValueError, "invalid integer width")
      let shift = 64-8*size
      result.add(number(cast[int](read(size) shl shift) shr shift))
    else: raise newException(ValueError, "unsupported choice kind")
  if pos != data.len: raise newException(ValueError, "trailing blob bytes")
