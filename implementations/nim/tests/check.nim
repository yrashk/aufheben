import std/[os,json,strutils,unicode]
import aufheben, hegel/[stream,wire,generation]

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
for bad in ["",blob(@[%11]),blob(@[%true]),blob(@[%1,%2])]:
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
