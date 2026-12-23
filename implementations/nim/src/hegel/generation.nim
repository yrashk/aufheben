import std/[json, tables, sets, algorithm, sequtils, math, options]
import stream, wire, bigints

type
  Span = tuple[a,b: int]
  Interrupted = object of ValueError
  TestCase* = ref object
    rng*: Stream
    prefix: seq[JsonNode]
    nodes*: seq[JsonNode]
    strict: bool
    depth: int
    spans: JsonNode
    children: seq[(int,TestCase)]
    groups: OrderedTable[string, seq[Span]]

proc initCase*(r: Stream, prefix: seq[JsonNode] = @[], strict=false): TestCase =
  TestCase(rng: r, prefix: prefix, strict:strict)

include clones

template span(tc: TestCase, name: string, body: untyped) =
  block:
    let key = name
    let slot = tc.groups.mgetOrPut(key, @[]).len
    tc.groups[key].add((tc.nodes.len, 0))
    try:
      body
    finally:
      tc.groups[key][slot].b = tc.nodes.len

proc intNode*(lo, hi, v: int | BigInt): JsonNode =
  %*{"type": "integer", "value": number(v), "was_forced": false,
     "constraints": {"min_value": number(lo), "max_value": number(hi),
                     "shrink_towards": 0, "weights": nil}}

proc boolNode*(q: float, v, forced: bool): JsonNode =
  %*{"type": "boolean", "value": v, "was_forced": forced, "constraints": {"p": q}}

proc rawInteger(tc: TestCase, lo, hi: int, dependent = false): int =
  if tc.nodes.len < tc.prefix.len:
    let x = tc.prefix[tc.nodes.len]
    let center = clamp(0, lo, hi)
    if x.kind != JBool and x.asInt in lo..hi:
      result = x.asInt
    elif dependent or lo == hi: result = center
    elif center < hi: result = center+1
    else: result = center-1
  else: result = tc.rng.integer(lo, hi)
  tc.nodes.add(intNode(lo, hi, result))

proc integer(tc: TestCase, lo, hi: int, dependent = false): int =
  tc.span("int"):
    result = tc.rawInteger(lo, hi, dependent)

proc unsignedChoice(tc: TestCase, lo, hi: uint64): uint64 =
  tc.span("int"):
    if tc.nodes.len < tc.prefix.len:
      let x = tc.prefix[tc.nodes.len].asSeed
      result = if x in lo..hi: x else: lo
    else:
      result = tc.rng.integer(lo,hi)
    tc.nodes.add(%*{"type":"integer","value":unsigned(result),"was_forced":false,
      "constraints":{"min_value":unsigned(lo),"max_value":unsigned(hi),"weights":nil,"shrink_towards":0}})

proc unsignedDraw(tc: TestCase, lo, hi: uint64): uint64 =
  tc.span("integer"):
    result = tc.unsignedChoice(lo,hi)

proc flag(tc: TestCase, q: float, forced = -1, collection = false): bool =
  if forced >= 0: result = forced == 1
  elif tc.nodes.len < tc.prefix.len: result = tc.prefix[tc.nodes.len] != %false
  elif tc.rng != nil:
    if collection: result = tc.rng.coin(q)
    else: result = tc.rng.word < uint64(q * 18446744073709551616.0)
  tc.nodes.add(boolNode(q, result, forced >= 0))

proc probability*(a,b: int): float =
  if a == b: 0.99 else: 1.0 - 1.0/(2.0 + min(max(a,5).float, (b-a)/2))

proc forceSlot(tc: TestCase, value: bool) =
  # A forced decision occupies one position independent of the recorded kind.
  # Fill a missing final stop, but never fill a gap left by a required draw.
  if tc.strict:
    let i = tc.nodes.len
    if i == tc.prefix.len: tc.prefix.add(%value)
    elif i < tc.prefix.len: tc.prefix[i] = %value

proc more(tc: TestCase, p: JsonNode, i: int, stop = false): bool =
  let a = p["minimum"].asInt
  let b = p["maximum"].asInt
  if a == b: return i < a
  let forced = if stop or i >= b: 0 elif i < a: 1 else: -1
  if forced >= 0: tc.forceSlot(forced == 1)
  tc.flag(probability(a,b), forced, true)

proc label(p: JsonNode): string =
  result = p["kind"].str
  case result
  of "weighted": result = "boolean"
  of "branch", "tuple":
    for child in p["parts"]: result.add("(" & child.label & ")")
  of "sequence": result.add("(" & p["element"].label & ")")
  else: discard

proc intDraw(tc: TestCase, lo, hi: int, dependent = false): int =
  tc.span("integer"):
    result = tc.integer(lo, hi, dependent)

include sized
include tree
include ipv4
include ipv6
import std/bitops
include floats

proc draw*(tc: TestCase, p: JsonNode): JsonNode =
  template lo: int = p["lo"].asInt
  template hi: int = p["hi"].asInt
  let kind = p["kind"].str
  if kind in ["integer","boolean","weighted"]: tc.primitive(kind)
  tc.span(p.label):
    case kind
    of "text","binary","characters": result = tc.sized(p)
    of "ipv4": result = tc.ipv4(p)
    of "uuid":
      if p["allow_nil"].getBool and tc.flag(0.1): return %repeat("0",32)
      var hi = tc.host(64).lo
      var lo = tc.host(64).lo
      let v = uint64(p["version"].getInt)
      if v != 0:
        hi = (hi and not 0xf000'u64) or (v shl 12)
        lo = (lo and 0x3fffffffffffffff'u64) or (1'u64 shl 63)
      elif hi == 0 and lo == 0: lo = 1
      result = %(toHex(hi,16) & toHex(lo,16)).toLowerAscii
    of "ipv6": result = tc.ipv6(p)
    of "tree": result = tc.tree(p)
    of "float": result = tc.drawFloat(p)
    of "constant": result = p["value"]
    of "integer":
      if p["lo"].kind == JInt and p["hi"].kind == JInt:
        result = number(tc.integer(lo,hi))
      else:
        let lower = p["lo"].asBig
        let upper = p["hi"].asBig
        if lower >= initBigInt(low(int)) and upper <= initBigInt(high(int)):
          result = number(tc.integer(lo,hi))
        elif lower >= initBigInt(0) and upper <= initBigInt(high(uint64)):
          result = unsigned(tc.unsignedChoice(p["lo"].asSeed,p["hi"].asSeed))
        else:
          tc.span("int"):
            let x = if tc.nodes.len < tc.prefix.len: tc.prefix[tc.nodes.len].asBig
                    else: tc.rng.integer(lower,upper)
            if x < lower or x > upper: raise newException(ValueError,"incompatible integer")
            result = number(x)
            tc.nodes.add(%*{"type":"integer","value":result,"was_forced":false,
              "constraints":{"min_value":p["lo"],"max_value":p["hi"],"weights":nil,"shrink_towards":0}})
    of "boolean","weighted":
      let q = if kind == "boolean": 0.5 else: p["p"].getFloat
      tc.span("bool"):
        result = %tc.flag(q, if q == 0: 0 elif q == 1: 1 else: -1)
    of "affine":
      result = number(p["offset"].asInt + p["scale"].asInt * tc.intDraw(lo,hi))
    of "sample","branch":
      let items = if kind == "sample": p["values"] else: p["parts"]
      let choice = items[tc.integer(0,items.len-1)]
      result = if kind == "sample": choice else: tc.draw(choice)
    of "tuple":
      result = newJArray()
      for part in p["parts"]: result.add(tc.draw(part))
    of "list","sequence","unique","set":
      result = newJArray()
      var rejected = 0
      while true:
        let stop = rejected > max(3, 2*result.len)
        if stop and result.len < p["minimum"].asInt: raise newException(Interrupted,"short")
        if not tc.more(p, result.len, stop): break
        let x = if kind == "sequence": tc.draw(p["element"]) else: number(tc.intDraw(lo,hi))
        if kind in ["unique","set"] and x in result.elems: inc rejected
        else: result.add(x)
      if kind == "set":
        result.elems.sort(proc(a,b: JsonNode): int = cmp(a.asInt,b.asInt))
        result = %*["set",result]
    of "flatmap":
      let n = tc.intDraw(lo,hi)
      let xs = newJArray()
      for i in 0..<n: xs.add(tc.draw(%*{"kind":"boolean"}))
      result = %*[n,xs]
    of "filter":
      for i in 0..2:
        var x: int
        tc.span("attempt"): x = tc.intDraw(lo,hi)
        if x mod p["divisor"].asInt != 0: return number(x)
      raise newException(Interrupted,"filter")
    of "permutation","subsequence","dict":
      let values = p["values"]
      var left = toSeq(0..<values.len)
      var chosen: seq[int]
      result = if kind == "dict": newJObject() else: newJArray()
      while left.len > 0 and (kind == "permutation" or tc.more(p, chosen.len)):
        let idx = tc.integer(0,left.len-1)
        let j = left[idx]
        left.delete(idx)
        chosen.add(j)
        if kind == "dict": result[values[j].str] = tc.draw(%*{"kind":"boolean"})
      if kind == "subsequence": chosen.sort()
      if kind != "dict":
        for i in chosen: result.add(values[i])
    else: raise newException(ValueError, "unsupported generator " & kind)

proc verdict*(p, draws: JsonNode): string =
  if not (p.hasKey("even_only") or p.hasKey("multiple_of") or p.hasKey("fail_at")):
    return "pass"
  var x = initBigInt(0)
  if p["kind"].str == "list":
    for item in draws[0]: x += item.asBig
  elif p["kind"].str == "counted-sum":
    for i in 1..<draws.len: x += draws[i].asBig
  elif p["kind"].str == "streams":
    for item in draws:
      x += (if item.kind == JBool: initBigInt(ord(item.bval)) else: item.asBig)
  else: x = draws[0].asBig
  if p{"even_only"}.getBool and x mod initBigInt(2) != initBigInt(0): return "reject"
  if p.hasKey("multiple_of") and x mod p["multiple_of"].asBig != initBigInt(0): return "reject"
  if p.hasKey("fail_at") and x >= p["fail_at"].asBig and
      (not p.hasKey("fail_through") or x <= p["fail_through"].asBig): return "fail"
  "pass"

proc event*(tc: TestCase, p: JsonNode, phase = "generate"): JsonNode =
  let draws = newJArray()
  var status: string
  try:
    if p["kind"].str == "streams":
      var streams = @[tc]
      for step in p["steps"]:
        let parent = streams[step[1].asInt]
        case step[0].str
        of "clone": streams.add(parent.child)
        of "int":
          let lo = if step.len == 4: step[2] else: p["lo"]
          let hi = if step.len == 4: step[3] else: p["hi"]
          draws.add(parent.draw(%*{"kind":"integer","lo":lo,"hi":hi}))
        of "boolean": draws.add(parent.draw(%*{"kind":"boolean"}))
        else: raise newException(ValueError,"unsupported stream operation")
    elif p["kind"].str in ["counted", "counted-sum"]:
      let lo = p["lo"].asInt
      let hi = p["hi"].asInt
      let n = tc.intDraw(lo, hi)
      let limit = if p{"sized"}.getBool: hi div max(n, 1) else: hi
      draws.add(number(n))
      for i in 0..<n: draws.add(number(tc.intDraw(lo, limit)))
    elif p["kind"].str == "dependent":
      let lo = p["lo"].asBig
      let hi = p["hi"].asBig
      if lo >= initBigInt(low(int)) and hi <= initBigInt(high(int)):
        let a = tc.intDraw(p["lo"].asInt, p["hi"].asInt)
        let b = tc.intDraw(p["lo"].asInt, p["hi"].asInt)
        let x = tc.intDraw(min(a,b),max(a,b),true)
        for v in [a,b,x]: draws.add(number(v))
      elif lo >= initBigInt(0) and hi <= initBigInt(high(uint64)):
        let a = tc.unsignedDraw(p["lo"].asSeed,p["hi"].asSeed)
        let b = tc.unsignedDraw(p["lo"].asSeed,p["hi"].asSeed)
        let x = tc.unsignedDraw(min(a,b),max(a,b))
        for v in [a,b,x]: draws.add(unsigned(v))
      else:
        proc wideDraw(lower, upper: BigInt): BigInt =
          tc.span("integer"):
            tc.span("int"):
              let i = tc.nodes.len
              if i < tc.prefix.len:
                result = tc.prefix[i].asBig
                if result < lower or result > upper:
                  if tc.strict: raise newException(ValueError,"incompatible integer")
                  result = clamp(initBigInt(0),lower,upper)
              else:
                result = tc.rng.integer(lower,upper)
              tc.nodes.add(intNode(lower,upper,result))
        let a = wideDraw(lo,hi)
        let b = wideDraw(lo,hi)
        let x = wideDraw(min(a,b),max(a,b))
        for v in [a,b,x]: draws.add(number(v))
    else: draws.add(tc.draw(p))
    status = verdict(p, draws)
  except Interrupted: status = "interrupted"
  tc.syncChildren()
  %*{"draws":draws, "verdict":status, "phase":phase, "choice_nodes":tc.nodes}

proc tape*(tc: TestCase): seq[JsonNode] =
  tc.syncChildren()
  values(tc.nodes)

iterator mutations(tc: TestCase, rng: Stream): seq[JsonNode] =
  var groups: seq[seq[Span]]
  for spans in tc.groups.values:
    let unique = spans.sorted.deduplicate(true)
    if unique.len > 1: groups.add(unique)
  if groups.len > 0:
    let vs = tc.tape
    for k in 0..<5:
      let group = groups[rng.index(groups.len)]
      let i = rng.index(group.len)
      var j = rng.index(group.len-1)
      if j >= i: inc j
      let (a,b) = group[min(i,j)]
      let (c,d) = group[max(i,j)]
      if a == b or c == d or tc.nodes[a]["constraints"] != tc.nodes[c]["constraints"]: continue
      if d <= b:
        yield vs[0..<c] & vs[a..^1]
      else:
        let src = if rng.word shr 63 != 0: vs[a..<b] else: vs[c..<d]
        yield vs[0..<a] & src & vs[b..<c] & src & vs[d..^1]

include shrink
include clone_shrink

proc generate*(p: JsonNode, rng: Stream, budget: int): JsonNode =
  if budget <= 0: raise newException(ValueError,"invalid budget")
  if p["kind"].str == "counted-sum":
    let hi = p["hi"].asInt
    let unit = p{"fail_at"}.getInt(-1) == 1 and hi in 1..10 and
               not p{"even_only"}.getBool and p{"multiple_of"}.getInt(1) == 1
    if not p.hasKey("shrink") or p["shrink"].kind != JBool or
        p["lo"].asInt != 0 or not p.hasKey("fail_at") or
        (p["shrink"].getBool and not unit and (hi notin 0..65 or (budget == 1 and hi > 10) or p["fail_at"].asInt != 0)) or
        (not p["shrink"].getBool and (budget > 24 or hi notin 1..10)) or
        p["fail_at"].asBig < initBigInt(0) or
        (p.hasKey("fail_through") and p["fail_through"].asBig < p["fail_at"].asBig) or
        (p.hasKey("multiple_of") and p["multiple_of"].asBig <= initBigInt(0)):
      raise newException(ValueError,"unsupported counted total generation")
  var valid, invalid = 0
  var seen = initHashSet[seq[JsonNode]]()
  let trace = newJArray()
  var done = false
  var outcome = %*{"status":"pass"}
  proc emit(tc: TestCase) =
    let e = tc.event(p)
    trace.add(e)
    seen.incl(tc.tape)
    case e["verdict"].str
    of "pass": inc valid
    of "fail":
      outcome = %*{"status":"fail", "draws":e["draws"]}
      done = true
    else:
      inc invalid
      if valid < 10 and invalid >= 50 and not p{"suppress_filter"}.getBool:
        outcome = %*{"status":"health_check","check":"filter_too_much"}
        done = true
      elif invalid > 458 + 100*valid:
        if valid == 0: outcome = %*{"status":"unsatisfiable"}
        done = true
    if valid >= budget or tc.nodes.len == 0: done = true

  if budget > 1: emit(initCase(nil))
  while not done:
    let tc = initCase(rng.spawn)
    emit(tc)
    if not done and valid >= 10 and trace[^1]["verdict"].str == "pass":
      for proposal in tc.mutations(rng):
        if proposal notin seen:
          emit(initCase(rng.spawn, proposal))
          if done: break
  if outcome["status"].str == "fail":
    if p["kind"].str == "streams" or (p["kind"].str == "counted-sum" and not p["shrink"].getBool):
      let shrinking = p{"shrink"}.getBool
      let initial = trace[^1]["choice_nodes"].elems
      var tape = values(initial)
      for i in 1..(4+ord(shrinking)):
        let e = initCase(nil,tape,true).event(p,"unreported")
        if e["verdict"].str != "fail": raise newException(ValueError,"unstable failure")
        e["choice_nodes"] = newJNull()
        trace.add(e)
      if shrinking: tape = reduceClones(p,trace,rng,initial)
      trace.add(initCase(nil,tape,true).event(p,"final"))
      if trace[^1]["verdict"].str != "fail": raise newException(ValueError,"unstable failure")
      outcome["draws"] = trace[^1]["draws"]
      outcome["blob"] = %blob(tape)
    elif p["kind"].str in ["counted","counted-sum"]: outcome = shrinkCounted(p,trace,rng)
    else: outcome = shrink(p,trace,rng)
  %*{"trace": trace, "result": outcome}

proc validatePrefix(tc: TestCase) =
  let used = tc.tape
  if not validPrefix(used,tc.prefix):
    raise newException(ValueError,"invalid choice shape or value")

proc replay*(p:JsonNode, encoded:string): JsonNode =
  let prefix = choices(encoded)
  let tc = initCase(nil,prefix,true)
  result = tc.event(p,"final")
  if result["verdict"].str == "interrupted": raise newException(ValueError,"invalid replay")
  tc.validatePrefix()

proc checkedTape*(tc: TestCase): string =
  tc.validatePrefix()
  blob(tc.tape)
