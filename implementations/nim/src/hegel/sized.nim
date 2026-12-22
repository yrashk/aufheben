# Hegel GLOBAL_CONSTANTS_STRINGS, shared with the Python port, see LICENSE.hegel.
import std/[unicode,base64,strutils]
const constants = staticRead("strings.json")
let strings = parseJson(constants)

proc sized(tc:TestCase,p:JsonNode):JsonNode =
  let a = p["minimum"].asInt
  let b = p["maximum"].asInt
  let r = tc.rng
  let binary = p["kind"].str == "binary"
  let constraints = %*{"min_size":a,"max_size":b}
  proc length():int =
    if a == b: return a
    let u = r.unit
    if u == 0: return b
    min(b,a+int(ln(u)/ln(probability(a,b))))
  var pool:seq[string]
  var order:seq[int]
  proc scalar(i:int):string =
    let code = if order.len > 0: order[i]
               elif i < 43: 48+i
               elif i < 91: 90-i
               elif i < 0xd800: i
               else: i+0x800
    Rune(code).toUTF8
  if binary:
    pool.add(repeat('\0',a))
    if a == 0 and b > 0: pool.add("\0")
    if 1 in a..b: pool.add("\xff")
  else:
    var chars:seq[int]
    if not p.hasKey("alphabet"):
      constraints["intervals"] = %*[[0,0xd7ff],[0xe000,0x10ffff]]
    else:
      chars = p["alphabet"].str.toRunes.mapIt(it.int).sorted.deduplicate(true)
      if chars.len == 0:
        if a > 0: raise newException(ValueError,"empty alphabet")
        return %""
      let intervals = newJArray()
      for x in chars:
        if intervals.len > 0 and intervals[^1][1].asInt == x-1:
          intervals[^1].elems[1] = %x
        else: intervals.add(%*[x,x])
      constraints["intervals"] = intervals
      let first = chars.lowerBound(48)
      let stop = min(chars.len,chars.lowerBound(90)+1)
      order = chars[first..<stop] & chars[0..<first].reversed & chars[stop..^1]
    pool.add(repeat(scalar(0),a))
    if a == 0 and b > 0: pool.add("")
    for n in 1..2:
      if n in a..b: pool.add(repeat(scalar(0),n))
    for s in strings:
      if s.str.runeLen in a..b and (chars.len == 0 or s.str.toRunes.allIt(it.int in chars)):
        pool.add(s.str)
  var value = ""
  if r == nil: value = pool[0]
  elif r.unit < min(0.5,pool.len.float*0.01): value = pool[r.index(pool.len)]
  elif binary:
    for i in 0..<length(): value.add(char((r.word shr 32) and 255))
  else:
    let n = if order.len > 0: order.len else: 0x110000-0x800
    var subset:seq[string]
    for i in 0..r.index(min(10,n)):
      let j = if n <= 256: r.index(n)
              elif r.unit < 0.2: 256+r.index(n-256)
              else: r.index(256)
      subset.add(scalar(j))
    for i in 0..<length(): value.add(subset[r.index(subset.len)])
  result = if binary: %*["bytes",encode(value)] else: %value
  let kind = if binary: "bytes" else: "string"
  tc.nodes.add(%*{"type":kind,"value":result,"was_forced":false,"constraints":constraints})
