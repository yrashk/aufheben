# Hegel GLOBAL_CONSTANTS_STRINGS, shared with the Python port, see LICENSE.hegel.
import std/[unicode,base64,strutils]
const constants = staticRead("strings.json")
let strings = parseJson(constants)

proc scalarIntervals(p:JsonNode):seq[array[2,int]] =
  var pieces:seq[array[2,int]]
  if p.hasKey("alphabet"):
    for c in p["alphabet"].str.runes: pieces.add([c.int,c.int])
  elif p["kind"].str == "characters":
    let limit = case p["codec"].str
      of "ascii": 127
      of "latin-1": 255
      of "utf-8": 0x10ffff
      else: raise newException(ValueError,"unknown codec")
    let lo = p["min_codepoint"].asInt
    let hi = min(limit,p["max_codepoint"].asInt)
    let excluded = p["exclude_characters"].str.toRunes.mapIt(it.int).sorted
    for pair in [[lo,min(hi,0xd7ff)],[max(lo,0xe000),hi]]:
      var start = pair[0]
      for x in excluded:
        if x in start..pair[1]:
          if x > start: pieces.add([start,x-1])
          start = x+1
      if start <= pair[1]: pieces.add([start,pair[1]])
    for c in p["include_characters"].str.runes:
      if c.int > limit or c.int in excluded: raise newException(ValueError,"invalid inclusion")
      pieces.add([c.int,c.int])
  else:
    return @[[0,0xd7ff],[0xe000,0x10ffff]]
  pieces.sort(proc(a,b:array[2,int]):int = cmp(a[0],b[0]))
  for pair in pieces:
    if result.len > 0 and result[^1][1]+1 >= pair[0]:
      result[^1][1] = max(result[^1][1],pair[1])
    else: result.add(pair)

proc sized(tc:TestCase,p:JsonNode):JsonNode =
  let a = if p["kind"].str == "characters": 1 else: p["minimum"].asInt
  let b = if p["kind"].str == "characters": 1 else: p["maximum"].asInt
  let r = tc.rng
  let binary = p["kind"].str == "binary"
  let constraints = %*{"min_size":a,"max_size":b}
  proc length():int =
    if a == b: return a
    let u = r.unit
    if u == 0: return b
    min(b,a+int(ln(u)/ln(probability(a,b))))
  var pool:seq[string]
  let intervals = if binary: @[] else: scalarIntervals(p)
  proc below(cp:int):int =
    for pair in intervals: result += clamp(cp-pair[0],0,pair[1]-pair[0]+1)
  let count = below(0x110000)
  let first = below(48)
  let stop = min(count,below(90)+1)
  proc allowed(cp:int):bool = intervals.anyIt(cp in it[0]..it[1])
  proc scalar(i:int):string =
    var j = if i < stop-first: i+first elif i < stop: stop-1-i else: i
    for pair in intervals:
      if j <= pair[1]-pair[0]: return Rune(pair[0]+j).toUTF8
      j -= pair[1]-pair[0]+1
    raise newException(ValueError,"invalid scalar index")
  if binary:
    pool.add(repeat('\0',a))
    if a == 0 and b > 0: pool.add("\0")
    if 1 in a..b: pool.add("\xff")
  else:
    if count == 0:
      if a > 0: raise newException(ValueError,"empty alphabet")
      return %""
    constraints["intervals"] = %intervals
    pool.add(repeat(scalar(0),a))
    if a == 0 and b > 0: pool.add("")
    for n in 1..2:
      if n in a..b: pool.add(repeat(scalar(0),n))
    for s in strings:
      if s.str.runeLen in a..b and s.str.toRunes.allIt(allowed(it.int)):
        pool.add(s.str)
  var value = ""
  if tc.nodes.len < tc.prefix.len:
    let x = tc.prefix[tc.nodes.len]
    if binary:
      if x.kind != JArray or x.len != 2 or x[0].getStr != "bytes":
        raise newException(ValueError,"expected bytes")
      value = decode(x[1].str)
      if value.len notin a..b: raise newException(ValueError,"invalid byte length")
    elif x.kind == JString and x.str.runeLen in a..b and x.str.toRunes.allIt(allowed(it.int)):
      value = x.str
    else: raise newException(ValueError,"incompatible text")
  elif r == nil: value = pool[0]
  elif r.unit < min(0.5,pool.len.float*0.01): value = pool[r.index(pool.len)]
  elif binary:
    for i in 0..<length(): value.add(char((r.word shr 32) and 255))
  else:
    let n = count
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
