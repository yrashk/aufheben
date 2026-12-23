import std/[os,json,strutils,unicode,base64]
import aufheben, hegel/[stream,wire,generation]
from ../worker import replayResponse

block:
  # A 31-item reduction of seed 713414 still needs a seven-bit header rebalance.
  var values: seq[JsonNode]
  for n in [-63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769,
            2983, -8, 12456, 27038, -2876, -371, 6469, 2019, -407,
            -29, -20379, -24741, 335, -981, -32768, 20419, -571,
            17403, 8989, -3263]:
    values.add(number(n))
  let saved = "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTU" &
              "H/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOham" &
              "Lf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="
  doAssert blob(values) == saved
  doAssert choices(saved) == values

block:
  # The old zlib fallback saved a different envelope just above 1,024 bytes.
  for saved in ["AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER",
                "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"]:
    let xs = choices(saved)
    doAssert xs.len == 1
    doAssert blob(xs) == saved

let root = currentSourcePath.parentDir.parentDir.parentDir.parentDir / "fixtures"
var matched, calls, blobs = 0
for path in walkDirRec(root):
  if not path.endsWith(".json"): continue
  let corpus = parseFile(path)
  doAssert corpus["schema"] in [%2, %"oracle-values-1"] and corpus["runs"].len > 0
  for run in corpus["runs"]:
    let p = run["program"]
    let budget = run{"budget"}.getInt(corpus["settings"]["test_cases"].asInt)
    let actual = generate(p,seeded(run["seed"].asSeed),budget)
    for key in ["trace","result"]:
      doAssert actual[key] == run[key], path & " run " & $matched & " " & key
    inc matched
    calls += actual["trace"].len
    if run["result"]["status"].str == "fail":
      let encoded = run["result"]["blob"].str
      doAssert replay(p,encoded) == run["trace"][^1]
      doAssert blob(choices(encoded)) == encoded
      inc blobs
doAssert matched > 0 and blobs > 0
echo matched, " runs, ", calls, " calls, ", blobs, " failure replays"

integers().check(proc(x:int):bool =
  number(x).asInt == x and choices(blob(@[number(x)])) == @[number(x)], cases=1024)
integers(-100,100).map(proc(x:int):int = x*x).check(proc(x:int):bool = x in 0..10000)
doAssert not booleans(0).sample(123)
doAssert booleans(1).sample(123)
doAssert choices(blob(@[number(low(int)),number(high(int))])) == @[number(low(int)),number(high(int))]
var caught = false
try: integers().check(proc(x:int):bool = x != 0)
except PropertyFailure: caught = true
doAssert caught
let p = %*{"kind":"integer","lo":0,"hi":10,"fail_at":5}
doAssert replay(p,blob(@[%5,%2]))["draws"] == %*[5]
for bad in ["",blob(@[%11]),blob(@[%true])]:
  caught = false
  try: discard replay(p,bad)
  except ValueError: caught = true
  doAssert caught
text(3,12).check(proc(s:string):bool = s.runeLen in 3..12 and validateUtf8(s) == -1)
binary(7,7).check(proc(s:seq[byte]):bool = s.len == 7)
for width in [32,64]:
  floats(-1.0,1.0,width).check(proc(x:float):bool =
    x >= -1.0 and x <= 1.0 and (width == 64 or float(float32(x)) == x))
unsignedIntegers(1'u64 shl 63).check(proc(x:uint64):bool =
  x >= (1'u64 shl 63) and unsigned(x).asSeed == x)

let tail = %*{"kind":"integer","lo": -2305843009213693952,"hi": -2251799813685248}
let tailRun = generate(tail, seeded(11941615908667851908'u64), 31)
doAssert tailRun["trace"][29]["draws"][0].asInt == -427015873581530304

block dependentUnsigned:
  let a = 1'u64 shl 63
  let p = %*{"kind":"dependent","lo":unsigned(a),"hi":unsigned(a+1)}
  for budget in [1,11]:
    let trace = generate(p,seeded(8783901038519388651'u64),budget)["trace"]
    let first = if budget == 1: a+1 else: a
    doAssert trace[^1]["draws"] == %*[unsigned(first),unsigned(a+1),unsigned(a+1)]

let pairTape = @[%true,%2,%true,%2,%false]
let pairBlob = "AXicY2VgYGBkZOBiBNJMCAYDAAH9ACU="
doAssert blob(pairTape) == pairBlob and choices(pairBlob) == pairTape

characters(maxCodepoint=0).check(proc(x:string):bool = x == "\0")
characters(minCodepoint=97,maxCodepoint=98,includeCharacters="😀",
           excludeCharacters="b").check(proc(x:string):bool = x in ["a","😀"])
for invalid in [characters(codec="ascii",includeCharacters="😀"),
                characters(includeCharacters="a",excludeCharacters="a")]:
  caught = false
  try: discard invalid.sample(123)
  except ValueError: caught = true
  doAssert caught

block mixedReplay:
  type Mixed = (float,(seq[byte],string))
  for (n,tape) in [(1,"AAMAAAACAAAAAAAA8D8DAQAAAAAEAQAAAEL2AQA="),
                   (32,"AXicxcoxDQAwCADBb6mQOiHBvxgmZgIGGLnktxfg0lzlM3s1WZzVEvEfKJw=")]:
    let g = pairs(floats(0.5,1.5,width=32),pairs(binary(n,n),text(n,n)))
    var reproduced = false
    try:
      g.reproduce(proc(v:Mixed):bool =
        doAssert v == (1.0,(newSeq[byte](n),repeat("🙂",n)))
        false, tape)
    except PropertyFailure as e:
      doAssert choices(e.blob) == choices(tape)
      reproduced = true
    doAssert reproduced
    var passed = false
    try: g.reproduce(proc(v:Mixed):bool = true, tape)
    except ValueError: passed = true
    doAssert passed
    let bad = pairs(floats(),pairs(binary(n+1,n+1),text()))
    var rejected = false
    try: bad.reproduce(proc(v:Mixed):bool = false, tape)
    except ValueError: rejected = true
    doAssert rejected
    var early = false
    try: floats().reproduce(proc(v:float):bool = false, tape)
    except PropertyFailure: early = true
    doAssert early

block wideReplay:
  type WidePair = (BigInt, bool)
  for width in [63,64,127,128,129,255,511,1024,2048]:
    let edge = initBigInt(1) shl width
    let g = bigIntegers(-edge,edge)
    g.check(proc(x:BigInt):bool = x >= -edge and x <= edge,seed=37,cases=100)
    for v in [edge,-edge]:
      let gen = pairs(bigIntegers(v,v),booleans())
      let fails = proc(x:WidePair):bool = x[0] != v
      var encoded = ""
      try: gen.check(fails, seed=37, cases=1)
      except PropertyFailure as e: encoded = e.blob
      doAssert encoded.len > 0
      var reproduced = false
      try: gen.reproduce(fails,encoded)
      except PropertyFailure as e: reproduced = e.blob == encoded
      doAssert reproduced
  for bits in [0x8000000000000000'u64,0xfff8123456789abc'u64,0x7ff0000000000000'u64]:
    var reproduced = false
    try:
      floats().reproduce(proc(x:float):bool = cast[uint64](x) != bits, blob(@[floatNode(bits)]))
    except PropertyFailure: reproduced = true
    doAssert reproduced

block malformedReplay:
  doAssert choices(encode(parseHexStr("00010000000102"))) == @[%true]
  for item in ["0200", "030200000001", "040100000000d800", "000b00", "01"]:
    let encoded = encode(parseHexStr("0001000000" & item))
    var rejected = false
    try: discard choices(encoded)
    except ValueError: rejected = true
    doAssert rejected

block unusedText:
  let first = %*{"kind":"boolean"}
  let both = %*{"kind":"tuple","parts":[first,{"kind":"text","minimum":1,"maximum":1,"alphabet":"a"}]}
  for cp in ["00d80000", "00001100", "ffffffff"]:
    let encoded = encode(parseHexStr("000200000001010401000000" & cp))
    let tape = choices(encoded)
    doAssert choices(blob(tape)) == tape
    doAssert replay(first,encoded)["draws"] == %*[true]
    var rejected = false
    try: discard replay(both,encoded)
    except ValueError: rejected = true
    doAssert rejected

block fixedPairOrder:
  let p = %*{"kind":"list","lo":0,"hi":9,"minimum":2,"maximum":2,"fail_at":7}
  let trace = generate(p,seeded(8802065995614469676'u64),3)["trace"]
  doAssert trace.len == 37 and trace[33]["draws"] == %*[[0,1]]
  for i in 34..35:
    doAssert trace[i]["verdict"].str == "interrupted"
  doAssert trace[^1]["draws"] == %*[[0,7]]

block fixedPairShrink:
  let p = %*{"kind":"list","lo":0,"hi":9,"minimum":2,"maximum":2,"fail_at":12}
  for seed in 1..16:
    let run = generate(p,seeded(uint64(seed)),128)
    let failure = run["result"]["blob"].str
    doAssert choices(failure) == @[%3,%9]
    doAssert replay(p,failure) == run["trace"][^1]
    if seed == 1:
      for index in [10,11]:
        let probe = run["trace"][index]
        doAssert probe["verdict"].str == "interrupted"
        doAssert probe["choice_nodes"].len == 1 and probe["draws"].len == 0

block repeatedListDeletion:
  for threshold in [1,2]:
    let p = %*{"kind":"list","lo":0,"hi":2,"minimum":3,"maximum":4,"fail_at":threshold}
    let run = generate(p,seeded(1451875),1)
    doAssert run["result"]["draws"] == %*[[0,0,threshold]]
    doAssert replay(p,run["result"]["blob"].str) == run["trace"][^1]
    for i in 36..38:
      let event = run["trace"][i]
      doAssert event["verdict"].str == "interrupted"
      doAssert event["draws"].len == 0 and not event["accepted"].getBool
      var values: seq[JsonNode]
      for node in event["choice_nodes"]: values.add(node["value"])
      doAssert values == @[%true,%0,%true,%2,%true]

block passOrderAfterDeletion:
  let p = %*{"kind":"list","lo":0,"hi":3,"minimum":3,"maximum":5,"fail_at":9}
  let run = generate(p,seeded(1451900),3)
  let trace = run["trace"]
  doAssert trace.len == 198
  doAssert trace[130]["accepted"].getBool and trace[130]["draws"] == %*[[3,3,3]]
  # Value passes improved the previous sweep. Keep their order before
  # the idle duplicate-group pass, even after shortening the tape.
  for i,values in [[3,0,3],[3,1,3],[3,3,0],[3,3,1],[3,3,2],[1,1,1]]:
    doAssert trace[131+i]["draws"] == %*[values]
  doAssert replay(p,run["result"]["blob"].str) == trace[^1]

block treeRetryReplay:
  let p = %*{"kind":"tree","depth":2,"leaves":11,"lo": -3,"hi":3}
  # The first leaf, -2, is discarded by the finish marker at index 4.
  let encoded = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
  let tape = choices(encoded)
  let expected = generate(p,seeded(15998078693349660331'u64),1)["trace"][0]
  expected["phase"] = %"final"
  expected["verdict"] = %"fail"
  doAssert expected["draws"] == %*[[3,0]]
  let response = replayResponse(p,blob(tape & @[%true]))
  doAssert response["event"] == expected
  doAssert choices(response["blob"].str) == tape
  var rejected = false
  try: discard replayResponse(p,blob(tape[0..^2]))
  except ValueError: rejected = true
  doAssert rejected

block forcedTreeReplay:
  let p = %*{"kind":"tree","depth":0,"leaves":1,"lo":1,"hi":3}
  let canonical = @[%false,%1,%true,%false,%2,%true,%false,%3,%false]
  for tail in [newSeq[JsonNode](), @[%true], @[%2]]:
    var stale = canonical[0..^2] & tail
    stale[0] = %3
    let response = replayResponse(p,blob(stale))
    doAssert response["event"]["draws"] == %*[3]
    doAssert choices(response["blob"].str) == canonical

block listThresholdReplay:
  let p = %*{"kind":"list","lo":0,"hi":3,"minimum":3,"maximum":5,"fail_at":9}
  let run = generate(p,seeded(1451900),3)
  let encoded = run["result"]["blob"].str
  let tape = choices(encoded)
  let expected = run["trace"][^1].copy()
  doAssert replayResponse(p,encoded)["event"] == expected
  p["fail_at"] = %10
  expected["verdict"] = %"pass"
  let response = replayResponse(p,blob(tape & @[%1]))
  doAssert response["event"] == expected
  doAssert response["blob"].str == encoded

  proc mustReject(program: JsonNode, saved: string) =
    var rejected = false
    try: discard replayResponse(program,saved)
    except ValueError: rejected = true
    doAssert rejected
  mustReject(p,blob(tape[0..^2]))
  p["hi"] = %2
  mustReject(p,encoded)
  p["hi"] = %3
  p["even_only"] = %true
  mustReject(p,encoded)
  p.delete("even_only")
  p.delete("fail_at")
  mustReject(p,encoded)
  let scalar = %*{"kind":"integer","lo":0,"hi":3,"fail_at":2}
  let passed = replayResponse(scalar,blob(@[%1,%3]))
  doAssert passed["event"]["verdict"].str == "pass"
  doAssert passed["blob"].str == blob(@[%1])
  mustReject(scalar,blob(@[%4]))

block repeatedRedistribution:
  let p = %*{"kind":"list","lo":0,"hi":2,"minimum":5,"maximum":7,"fail_at":4}
  let run = generate(p,seeded(4347296510'u64),9)
  # The first sweep moves the ones to the right. A second sweep must
  # combine the middle two before trying to lower both ends together.
  for i,values in [[0,1,1,0,2], [0,1,0,1,2], [0,0,1,1,2], [0,0,0,2,2]]:
    let event = run["trace"][89+i]
    doAssert event["accepted"].getBool and event["draws"] == %*[values]
  doAssert run["trace"].len == 164
  doAssert replay(p,run["result"]["blob"].str) == run["trace"][^1]

block counted:
  let p = %*{"kind":"counted","lo":0,"hi":2}
  let trace = generate(p,seeded(4),11)["trace"]
  doAssert trace[^2]["draws"] == %*[1,2]
  doAssert trace[^1]["draws"] == %*[2,2,1]
  var rejected = false
  try: discard replay(p,blob(@[%2,%2]))
  except ValueError: rejected = true
  doAssert rejected
  p["hi"] = %30
  p["sized"] = %true
  let last = generate(p,seeded(64),11)["trace"][^1]["draws"]
  doAssert last.elems[0..2] == @[%28,%1,%0]
  p["multiple_of"] = %3
  integers(1,32).check(proc(hi:int):bool =
    p["hi"] = %hi
    for e in generate(p,seeded(hi.uint64),12)["trace"]:
      let n = e["draws"][0].asInt
      if e["draws"].len != n+1: return false
      for i in 1..n:
        if e["draws"][i].asInt notin 0..(hi div max(1,n)): return false
      if e["verdict"].str != (if n mod 3 == 0: "pass" else: "reject"): return false
    true, seed=48, cases=32)

block countedShrink:
  for hi in [16,17]:
    let p = %*{"kind":"counted","lo":0,"hi":hi,"fail_at":0}
    let output = generate(p,seeded(0),1)
    doAssert output["result"]["draws"] == %*[0]
    doAssert replay(p,output["result"]["blob"].str) == output["trace"][^1]
    var probes: seq[JsonNode]
    for e in output["trace"]:
      if e["phase"].str == "shrink" and e["draws"][0].asInt == hi:
        probes.add(e["draws"])
        doAssert e["choice_nodes"].len == 17
        doAssert e["verdict"].str == (if hi == 16: "fail" else: "interrupted")
    doAssert probes.len == 2 and probes[0] != probes[1]

block countedBounds:
  for sized in [true,false]:
    let p = %*{"kind":"counted","lo":0,"hi":2,"fail_at":1,"sized":sized}
    let output = generate(p,seeded(510982787),32)
    doAssert output["result"]["draws"] == %*[1,0]
    doAssert replay(p,output["result"]["blob"].str) == output["trace"][^1]
    doAssert output["trace"].len == (if sized: 73 else: 13)
    var partial = 0
    for e in output["trace"]:
      if e["verdict"].str == "interrupted": inc partial
    doAssert partial == (if sized: 60 else: 0)

block countedContinuations:
  let p = %*{"kind":"counted","lo":0,"hi":4,"fail_at":2}
  let output = generate(p,seeded(0),32)
  doAssert output["result"]["draws"] == %*[2,0,0]
  doAssert replay(p,output["result"]["blob"].str) == output["trace"][^1]
  doAssert output["trace"].len == 29
  for i,xs in [@[1,1],@[1,1],@[1,3],@[1,3],@[2,1,0]]:
    doAssert output["trace"][8+i]["draws"] == %xs

block countedFilterWindow:
  let p = %*{"kind":"counted","lo":0,"hi":2,"fail_at":1,"multiple_of":2}
  let output = generate(p,seeded(0),1)
  doAssert output["trace"].len == 17
  doAssert output["result"]["draws"] == %*[2,0,0]
  doAssert replay(p,output["result"]["blob"].str) == output["trace"][^1]
  p["fail_through"] = %1
  doAssert generate(p,seeded(0),1)["result"]["status"].str == "pass"
  let three = %*{"kind":"counted","lo":0,"hi":3,"fail_at":2,"multiple_of":3}
  let triple = generate(three,seeded(0),1)
  doAssert triple["trace"].len == 31
  doAssert triple["result"]["draws"] == %*[3,0,0,0]
  doAssert replay(three,triple["result"]["blob"].str) == triple["trace"][^1]
  for (hi,calls,fours) in [(8,309,0),(9,386,60)]:
    let wide = %*{"kind":"counted","lo":0,"hi":hi,"fail_at":3,"sized":true}
    let outp = generate(wide,seeded(0),32)
    doAssert outp["trace"].len == calls
    doAssert outp["result"]["draws"] == %*[3,0,0,0]
    doAssert replay(wide,outp["result"]["blob"].str) == outp["trace"][^1]
    var partial = 0
    for e in outp["trace"]:
      if e["verdict"].str == "interrupted" and e["draws"][0].asInt == 4: inc partial
    doAssert partial == fours
  for (minimum,calls) in [(4,120),(5,127),(6,134)]:
    let longCase = %*{"kind":"counted","lo":0,"hi":9,"fail_at":minimum}
    let run = generate(longCase,seeded(0),32)
    doAssert run["trace"].len == calls
    doAssert run["result"]["draws"] == %(@[minimum] & newSeq[int](minimum))
    doAssert replay(longCase,run["result"]["blob"].str) == run["trace"][^1]
  for (minimum,calls) in [(7,146),(8,149),(9,167),(10,182)]:
    let longCase = %*{"kind":"counted","lo":0,"hi":10,"fail_at":minimum}
    let run = generate(longCase,seeded(1),32)
    doAssert run["trace"].len == calls
    doAssert run["result"]["draws"] == %(@[minimum] & newSeq[int](minimum))
    doAssert replay(longCase,run["result"]["blob"].str) == run["trace"][^1]
  three["hi"] = %11
  three["multiple_of"] = %11
  var unsupported = false
  try: discard generate(three,seeded(16),1)
  except ValueError: unsupported = true
  doAssert unsupported

block shortReplayBoundary:
  for (n,expected) in [(5,"AXicY2MAAi5GIMEKoRjwUQAH/wBO"),
                       (6,"AXicjcWxCQAADAJB00Rw/4EVXMAv/oiky75gwArCAFs=")]:
    var tape = @[%n]
    for _ in 1..n: tape.add(%0)
    doAssert blob(tape) == expected
    doAssert choices(expected) == tape
    if n == 6: doAssert choices("AXicY2cAAi5GIMEGoRiIoAAKwgBb") == tape

block signed128Boundary:
  let edge = initBigInt(1) shl 127
  for negative in [false,true]:
    let target = if negative: -edge-initBigInt(1) else: edge
    let lower = if negative: -edge-initBigInt(258) else: edge-initBigInt(3)
    let upper = if negative: -edge+initBigInt(2) else: edge+initBigInt(257)
    let p = %*{"kind":"integer","lo":number(lower),"hi":number(upper),
               "fail_at":number(if negative: lower else: edge)}
    if negative: p["fail_through"] = number(target)
    let run = generate(p,seeded(1),64)
    doAssert run["result"]["draws"] == %*[number(target)]
    let encoded = run["result"]["blob"].str
    doAssert replay(p,encoded) == run["trace"][^1]
    p["fail_at"] = number(target+initBigInt(1))
    doAssert replay(p,encoded)["verdict"].str == "pass"

block cloneReplay:
  let g = cloned(cloned(pairs(integers(1,10),booleans())))
  proc roundtrip(seed:int):bool =
    let expected = g.sample(seed.uint64)
    proc different(x:(int,bool)):bool = x != expected
    try: g.check(different,seed.uint64,1)
    except PropertyFailure as original:
      try: g.reproduce(different,original.blob)
      except PropertyFailure as again: return again.blob == original.blob
  integers(0,1 shl 30).check(roundtrip,73,128)
  for record in [%1, %*{"clone":[]}, %*{"clone":[false]}, %*{"clone":[2]}]:
    var rejected = false
    try: cloned(integers(0,1)).reproduce(proc(x:int):bool = false,blob(@[record]))
    except ValueError: rejected = true
    doAssert rejected

block cloneShrink:
  let p = %*{"kind":"streams","lo":0,"hi":1,"steps":[["clone",0],["int",1]],
             "fail_at":0,"shrink":true}
  for (seed,calls,interruptions) in [(0,18,10),(1,46,38)]:
    let run = generate(p,seeded(seed.uint64),1)
    doAssert run["trace"].len == calls
    var partial = 0
    for e in run["trace"]:
      if e["verdict"].str == "interrupted": inc partial
    doAssert partial == interruptions
    doAssert run["result"]["draws"] == %*[0]
    doAssert replay(p,run["result"]["blob"].str) == run["trace"][^1]
  p["steps"].add(%*["int",1])
  p["hi"] = %10
  p["fail_at"] = %4
  let pair = generate(p,seeded(1),1)
  doAssert pair["trace"].len == 70
  let cut = pair["trace"][10]
  doAssert cut["draws"] == %*[6] and cut["verdict"].str == "interrupted"
  let spans = cut["choice_nodes"][0]["constraints"]["spans"]
  doAssert spans.len == 4
  for i in 0..3:
    doAssert spans[i][1].asInt == i div 2 and spans[i][2].asInt == 1
  p["steps"] = %*[["clone",0],["clone",0],["int",1],["int",2]]
  p["hi"] = %100
  let left = generate(p,seeded(1),1)
  swap(p["steps"].elems[2],p["steps"].elems[3])
  let right = generate(p,seeded(1),1)
  doAssert left["result"]["blob"] == right["result"]["blob"]
  doAssert left["result"]["draws"] == %*[0,4]
  doAssert right["result"]["draws"] == %*[4,0]
  doAssert right["trace"][9]["draws"] == %*[14]

block addressReplay:
  let ipv6 = %*{"kind":"ipv6","mixed":false}
  let finalHost = %*["integer","2658455991569831745807614120560689151"]
  let limit = %*["integer","2658455991569831745807614120560689152"]
  let fields = @[%1,%18,finalHost]
  let response = replayResponse(ipv6, blob(fields & @[%true]))
  doAssert response["event"]["draws"] == %*["fdffffffffffffffffffffffffffffff"]
  doAssert response["event"]["choice_nodes"][2]["value"] == finalHost
  doAssert choices(response["blob"].str) == fields
  for bad in [@[%1,%18], @[%1,%18,limit], @[%0,%(-1),%0], @[%0,%true,%0]]:
    var rejected = false
    try: discard replayResponse(ipv6, blob(bad))
    except ValueError: rejected = true
    doAssert rejected
  let mixed = %*{"kind":"ipv6","mixed":true}
  doAssert replayResponse(mixed,blob(@[%0,%0,%50,%95,%246,%57]))["event"]["draws"] == %*["50.95.246.57"]
  let uuid = %*{"kind":"uuid","version":0,"allow_nil":true}
  let nilReplay = replayResponse(uuid,blob(@[%true,%0,%0]))
  doAssert choices(nilReplay["blob"].str) == @[%true]
  doAssert nilReplay["event"]["draws"] == %*["00000000000000000000000000000000"]

# A 300-byte V1 body. The 258-byte match takes no extra length bits.
block:
  let expected = "AXic7cABEQAAAMHAOVH07yiCAl6AI24rL0sAKQ=="
  let tape = @[%*["bytes",base64.encode(newString(291))]]
  doAssert blob(tape) == expected
  doAssert choices(expected) == tape

block changedChildPredicate:
  let p = %*{"kind":"streams","steps":[["clone",0],["int",1],["int",1,0,1]],"lo":0,"hi":0,"shrink":true,"fail_at":0}
  let saved = generate(p,seeded(0),1)["result"]["blob"].str
  let expected = replayResponse(p,saved)
  p["fail_at"] = %1
  expected["event"]["verdict"] = %"pass"
  doAssert replayResponse(p,saved) == expected
  p.delete("fail_at")
  try:
    discard replayResponse(p,saved)
    doAssert false
  except ValueError: discard

# Forced and fair Boolean positions share a label during the first copy.
block:
  let pair = %*{"kind":"tuple","parts":[{"kind":"weighted","p":0.0},{"kind":"boolean"}]}
  let run = generate(pair,seeded(2),11)
  doAssert run["trace"][10]["draws"] == %*[[false,true]]

block translatedTriples:
  for bits in [200, 500, 1153]:
    let anchor = initBigInt(1) shl bits
    let p = %*{"kind":"dependent", "lo":number(anchor), "hi":number(anchor+initBigInt(256))}
    let trace = generate(p,seeded(688),31)["trace"]
    for i, offsets in [[0,0,0],[132,210,184],[105,61,102]]:
      for j, offset in offsets:
        doAssert trace[i]["draws"][j].asBig == anchor + initBigInt(offset)

block:
  let packet = "AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="
  let p = %*{"kind":"counted-sum","lo":0,"hi":66,"sized":true,
             "fail_at":34,"multiple_of":17}
  let e = replayResponse(p, packet)["event"]
  doAssert e["draws"] == %*[2,1,33] and e["verdict"].str == "fail"
  p["fail_at"] = %35
  doAssert replayResponse(p, packet)["event"]["verdict"].str == "pass"
  p["multiple_of"] = %3
  doAssertRaises(ValueError): discard replayResponse(p, packet)

block:
  let p = %*{"kind":"counted-sum","lo":0,"hi":10,"fail_at":13,"shrink":false}
  let run = generate(p,seeded(275),1)
  doAssert run["result"]["draws"] == %*[3,7,3,3]
  doAssert run["trace"].len == 6
  for i in 1..4:
    doAssert run["trace"][i]["phase"].str == "unreported"
    doAssert run["trace"][i]["choice_nodes"].kind == JNull
  p["sized"] = %true
  doAssert generate(p,seeded(275),1)["result"]["status"].str == "pass"
  p["shrink"] = %true
  doAssertRaises(ValueError): discard generate(p,seeded(275),1)

block:
  let p = %*{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}
  let r = generate(p,seeded(275),1)
  doAssert r["trace"][6]["draws"] == %*[0]
  doAssert r["trace"][6]["accepted"] == %false
  doAssert r["result"]["blob"].str == "AAEAAAAACgEAAAAA"

block:
  let p = %*{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}
  let r = generate(p,seeded(38),1)
  doAssert r["trace"][7]["accepted"] == %true
  doAssert r["trace"][8]["verdict"].str == "pass"
  doAssert r["result"]["draws"] == %*[1,1]
  let lowered = generate(p,seeded(275),1)
  doAssert lowered["trace"][9]["verdict"].str == "interrupted"
  doAssert lowered["trace"][11]["accepted"] == %true
  doAssert lowered["result"]["draws"] == %*[1,1]
  doAssertRaises(ValueError): discard generate(p,seeded(2),1)

block callbackReduction:
  proc failedTape[T](g: Generator[T], p: Property[T], seed: uint64,
                     shrink = true): seq[JsonNode] =
    var encoded = ""
    try: g.check(p, seed = seed, cases = 1, shrink = shrink)
    except PropertyFailure as failure: encoded = failure.blob
    doAssert encoded.len != 0
    var repeated = false
    try: g.reproduce(p, encoded)
    except PropertyFailure as failure: repeated = failure.blob == encoded
    doAssert repeated
    doAssertRaises(ValueError):
      g.reproduce(proc(x: T): bool = true, encoded)
    choices(encoded)

  let small = integers(0, 10)
  proc underTwo(x: int): bool = x < 2
  doAssert small.failedTape(underTwo, 275, false) == @[%3]
  doAssert small.failedTape(underTwo, 275) == @[%2]
  doAssert integers(-100, -1).failedTape(proc(x: int): bool = x > -17, 0) == @[%(-17)]
  let squares = small.map(proc(x: int): int = x * x)
  doAssert squares.failedTape(proc(x: int): bool = x < 4, 275) == @[%2]
  let nested = cloned(pairs(integers(2, 10), booleans()))
  doAssert nested.failedTape(proc(x: (int, bool)): bool = false, 42) == @[%*{"clone":[2,false]}]
  doAssert booleans(1).failedTape(proc(x: bool): bool = false, 0) == @[%true]

  let edge = initBigInt(1) shl 129
  let wide = bigIntegers(edge, edge + initBigInt(1000))
  doAssert wide.failedTape(proc(x: BigInt): bool = false, 0) == @[number(edge)]
  let hi = high(uint64)
  doAssert unsignedIntegers(hi-100,hi).failedTape(proc(x: uint64): bool = false, 42) ==
    @[unsigned(hi-100)]

  let rawText = text(3, 12)
  doAssert rawText.failedTape(proc(x: string): bool = false, 5) == @[%"000"]
  doAssert binary(3,12).failedTape(proc(x: seq[byte]): bool = false, 5) == @[%*["bytes","AAAA"]]
  let real = floats(0.0,64.0)
  var seed = 0'u64
  while seed < 100 and real.sample(seed) <= 3.5: inc seed
  doAssert seed < 100
  doAssert real.failedTape(proc(x: float): bool = x < 3.5, seed) == @[%3.5]

  let letters = characters(minCodepoint = ord('a'), maxCodepoint = ord('z'))
  doAssert letters.failedTape(proc(x: string): bool = false, 5) == @[%"a"]
  let postage = integers(1, 500)
  proc limited(grams: int): bool = grams <= 200
  try:
    postage.check(limited, seed = 17, cases = 64)
    doAssert false
  except PropertyFailure as failure:
    doAssert failure.blob == "AAEAAAAACgIAAADJAA=="
  let partial = small.map(proc(n: int): int =
    if n == 0: raise newException(ValueError, "map rejected zero")
    n)
  doAssertRaises(ValueError):
    partial.check(underTwo, seed = 275, cases = 1)

  proc packet(n: int): Generator[seq[int]] = integers(1, n+1).repeated(n)
  let packets = integers(0, 10).flatMap(packet)
  proc short(xs: seq[int]): bool = xs.len < 2
  let longTape = packets.failedTape(short, 275, false)
  doAssert longTape.len == 4 and longTape[0] == %3
  doAssert packets.failedTape(short, 275) == @[%2, %1, %1]
  doAssertRaises(ValueError): discard integers().repeated(-1)
  let nestedPackets = cloned(packets)
  var start = 0'u64
  while start < 100 and nestedPackets.sample(start).len < 3: inc start
  doAssert start < 100
  doAssert nestedPackets.failedTape(short, start) == @[%*{"clone":[2,1,1]}]
  proc dependentText(n: int): Generator[string] = text(n, n)
  let words = integers(0, 10).flatMap(dependentText)
  doAssert words.failedTape(proc(s: string): bool = s.runeLen < 2, 275) == @[%2, %"00"]

  let readings = integers(0, 10).flatMap(proc(n: int): Generator[seq[int]] =
    integers(0, 10).repeated(n))
  proc empty(xs: seq[int]): bool = xs.len == 0
  doAssert readings.failedTape(empty, 275, false) == @[%3, %7, %3, %3]
  doAssert readings.failedTape(empty, 275) == @[%1, %0]

  let packetWithMarker = pairs(readings, integers(99, 99))
  proc emptyPacket(v: (seq[int], int)): bool = v[0].len == 0 or v[1] != 99
  doAssert packetWithMarker.failedTape(emptyPacket, 275) == @[%1, %0, %99]
