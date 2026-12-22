import std/[os,json,strutils,unicode]
import aufheben, hegel/[stream,wire,generation]

let root = currentSourcePath.parentDir.parentDir.parentDir.parentDir / "fixtures"
var matched, calls, blobs, skipped = 0
for path in walkDirRec(root):
  if not path.endsWith(".json"): continue
  let corpus = parseFile(path)
  doAssert corpus["schema"] in [%2, %"oracle-values-1"] and corpus["runs"].len > 0
  for run in corpus["runs"]:
    let p = run["program"]
    if p["kind"].str in ["float"]:
      inc skipped
      continue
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
echo matched, " runs, ", calls, " calls, ", blobs, " failure replays, ", skipped, " skipped"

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
