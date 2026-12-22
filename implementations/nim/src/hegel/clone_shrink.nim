# Nested shrinking follows the pass order used by the portable clone programs.
type
  Tape = seq[JsonNode]
  Probe = proc(xs:Tape,level:int,eligible:bool):bool
  Pass = proc() {.closure.}

proc chain(xs:Tape,depth:int):Tape =
  result = xs
  for i in 1..depth: result = @[%*{"clone":result}]

proc probeTree(p,trace:JsonNode,tape:Tape,eligible=false):bool {.discardable.} =
  let e = initCase(nil,tape,true).event(p,"shrink")
  result = e["verdict"].str == "fail"
  e["accepted"] = %(eligible and result)
  trace.add(e)

proc reduceLeaf(probe:Probe,nodes:Tape,r:Stream,depth:int,child=false):Tape =
  let bounds = nodes.mapIt(it["constraints"])
  let a = bounds[0]["min_value"].asBig
  let b = bounds[0]["max_value"].asBig
  let pair = nodes.len == 2
  let zero = initBigInt(0)
  if pair and bounds[0] != bounds[1] and (a != zero or bounds[1]["min_value"].asBig != zero):
    raise newException(ValueError,"unsupported child bounds")
  let origin = clamp(zero,a,b)
  let reflected = b < zero
  proc restore(x:int):JsonNode =
    number(if reflected: origin-initBigInt(x) else: origin+initBigInt(x))
  proc distance(x:BigInt):int =
    let v = number(if reflected: origin-x else: x-origin).asInt
    if v < -(high(int) div 8) or v > high(int) div 8:
      raise newException(ValueError,"unsupported clone search distance")
    v
  let lo = if reflected: 0 else: distance(a)
  let hi = if reflected: distance(a) else: distance(b)
  let second = if pair and origin == zero: distance(bounds[1]["max_value"].asBig) else: hi
  proc upper(i:int):int = (if i == 0: hi else: second)
  var best = nodes.mapIt(distance(it["value"].asBig))
  var checkpoint = best
  var changed: set[0..1]
  var outcomes = initTable[seq[int],bool]()
  outcomes[best] = true

  # A completed probe can be reused. Interrupted deletions remain observable.
  proc attempt(xs:seq[int],mode="reduce"):bool {.discardable.} =
    for i,x in xs:
      if x notin lo..upper(i): return false
    let lower = better(xs,best)
    if not lower and mode == "reduce": return false
    if mode == "continuation" or xs notin outcomes:
      if mode == "probe": discard r.spawn
      outcomes[xs] = probe(xs.mapIt(restore(it)),depth,lower and mode != "inspect")
    result = lower and mode != "inspect" and outcomes[xs]
    if result:
      best = xs
      for i,x in best:
        if checkpoint[i] != x: changed.incl(i)

  proc replace(i,x:int,mode="reduce"):bool {.discardable.} =
    if best[i] == x: return true
    var xs = best
    xs[i] = x
    attempt(xs,mode)

  let paired = min(-lo,hi)
  proc position(x:int):int = (if abs(x) <= paired: rank(x) else: abs(x)+paired)
  proc at(j:int):int =
    if j <= 2*paired:
      if j mod 2 == 1: (j+1) div 2 else: -(j div 2)
    elif hi > -lo or lo == 0: j-paired
    else: paired-j
  proc neighbor(i,delta,anchor:int) =
    let j = position(anchor)+delta
    if j in 0..upper(i)-lo: replace(i,at(j),"probe")

  proc offset() =
    if changed.card < 2 or 0 in best: return
    let base = best[0..^1]
    let limit = min(abs(base[0]),abs(base[1]))
    for factor in [1,-1]:
      if factor < 0 and lo >= 0: break
      search(proc(k:int):bool = k <= limit and attempt(base.mapIt(factor*(it-sgn(it)*k))))
    changed = {}
    checkpoint = best

  proc binary() =
    while true:
      let before = best[0..^1]
      for i in 0..<best.len:
        proc lower(v:int):bool =
          if replace(i,v) or (v > 0 and replace(i,-v)):
            offset()
            return true
        minimize(proc():int = abs(best[i]),lower,
                 proc(v:int):bool = replace(i,if best[i]<0: -v else: v))
      if before == best: return

  proc bisect() =
    while true:
      let before = best[0..^1]
      for i in 0..<best.len:
        var left = 0
        var right = if reflected: 0 else: best[i]
        while right-left > 1:
          let mid = left+(right-left) div 2
          if replace(i,mid): right = mid
          else: left = mid
      if before == best: return

  proc shorten() =
    for i in 0..<best.len:
      neighbor(i,1,best[i])
      replace(i,at(upper(i)-lo),"probe")

  proc mutate() =
    let anchors = best[0..^1]
    for i,x in anchors:
      for k in 1..5:
        neighbor(i,k,x)
        neighbor(i,-k,x)

  proc remove(level:int) =
    if level > 0:
      for i in 1..9: discard probe(@[],level,false)

  # Explicit slices preserve the pre-pass values across closure calls.
  # A borrowed view of best would hide improvements and skip later passes.
  proc schedule(steps:seq[Pass]) =
    var passes = steps
    while true:
      var improved,idle:seq[Pass]
      for step in passes:
        let before = best[0..^1]
        step()
        if before == best: idle.add(step)
        else: improved.add(step)
      if improved.len == 0: return
      passes = improved & idle

  proc scalar() =
    proc individual() =
      bisect()
      let x = best[0]
      if x != 0: replace(0,x-sgn(x),"inspect")
    proc trivial() = discard replace(0,0)
    proc deletion() = remove(depth)
    proc positive() =
      if best[0] < 0: replace(0,-best[0])
    schedule(@[Pass(trivial),deletion,positive,binary,bisect,individual,shorten,mutate])

  proc pairedPasses() =
    proc groups() =
      while best[0] == best[1] and best[0] != 0:
        let before = best[0..^1]
        proc group(v:int):bool = attempt(@[v,v])
        discard group(0)
        let x = best[0]
        let d = if x < 0: -1 else: 1
        search(proc(k:int):bool = group(d*(abs(x) shr k)))
        for step in [2,1]:
          if best[0] != 0: search(proc(k:int):bool = group(best[0]-d*k*step))
        if best == before: break

    proc trivial() =
      while true:
        let before = best[0..^1]
        replace(0,0)
        replace(1,0)
        if before == best: return

    proc reorder() =
      let x = best[0]
      let y = best[1]
      if rank(y) >= rank(x): return
      if x <= second: attempt(@[y,x])
      else:
        for i in 1..2:
          if attempt(@[y,min(1,second)],"continuation"): break

    proc deletions() =
      proc cut(xs:seq[int]) =
        discard probe(xs.mapIt(restore(if it > hi: min(1,hi) else: it)),depth,false)
      cut(@[])
      cut(@[best[1]])
      cut(@[best[0]])
      for width in countdown(8,1): cut(if width == 1: @[best[1]] else: @[])

    proc signs() =
      for i in 0..1:
        replace(i,0)
        if best[i] < 0: replace(i,-best[i])

    proc transfer() =
      while true:
        let x = best[0]
        let y = best[1]
        if x == 0 or attempt(@[0,x+y]): return
        var left = 0
        var right = abs(x)
        while right-left > 1:
          let mid = left+(right-left) div 2
          let v = mid*sgn(x)
          if attempt(@[v,x+y-v]): right = mid
          else: left = mid
        if best == @[x,y]: return

    proc together() =
      let x = best[0]
      let y = best[1]
      let d = if x < 0: 1 else: -1
      search(proc(k:int):bool = k <= abs(x) and attempt(@[x+d*k,y+d*k]))

    proc bump() =
      let x = best[0]
      let y = best[1]
      let j = position(x)
      if j == 0: return
      if x < 0: attempt(@[-x,-y])
      for v in @[0,at(j-1)].deduplicate:
        attempt(@[v,y])
        attempt(@[v,0])
        var improved = false
        for delta in [1,2,4]:
          let k = position(y)+delta
          if k <= second-lo and attempt(@[v,at(k)]):
            improved = true
            break
        if improved: continue
        for k in [1,2,4,8,16,32,64,128]:
          if k > second-lo: break
          attempt(@[v,at(k-1)])
          attempt(@[v,at(k)])
        attempt(@[v,at(second-lo)])

    proc zeros() =
      attempt(@[0,0])
      trivial()
    schedule(@[Pass(groups),trivial,reorder,deletions,zeros,signs,binary,bisect,
               offset,transfer,together,bump,shorten,mutate])

  proc visit(level:int) =
    if level == depth:
      if pair: pairedPasses()
      else: scalar()
      return
    proc descend() =
      while true:
        let before = best[0..^1]
        visit(level+1)
        if best == before: return
    proc deletion() = remove(level)
    proc empty() = discard probe(@[],level+1,false)
    schedule(@[Pass(deletion),empty,descend])

  visit(if child: depth else: 0)
  best.mapIt(restore(it))

proc siblings(p,trace:JsonNode,r:Stream,nodes:Tape):Tape =
  if p["steps"].elems[0..1] != @[%*["clone",0],%*["clone",0]]:
    raise newException(ValueError,"unsupported sibling creation schedule")
  let leaves = nodes.mapIt(it["value"][0])
  let bounds = leaves.mapIt(it["constraints"])
  var best = leaves.mapIt(it["value"])
  var outcomes = initTable[Tape,bool]()
  outcomes[best] = true

  proc records(pair:Tape):Tape =
    for x in pair:
      result.add(if x == nil: %*{"clone":[]} else: %*{"clone":[x]})

  proc structural(first:bool) =
    let a = best[0]
    let b = best[1]
    var donor = b
    if first:
      let lo = bounds[0]["min_value"].asBig
      let hi = bounds[0]["max_value"].asBig
      let zero = initBigInt(0)
      if b.asBig < lo or b.asBig > hi:
        var d = clamp(zero,lo,hi)
        let source = clamp(zero,bounds[1]["min_value"].asBig,bounds[1]["max_value"].asBig)
        if b.asBig != source: d += initBigInt(ord(d<hi)-ord(d==hi and hi>lo))
        donor = number(d)
    var known = false
    for pair in outcomes.keys:
      if pair[0] == donor: known = true
    if not known:
      for i in 1..2: probeTree(p,trace,records(@[b]))
    let empty:JsonNode = nil
    if a == b: probeTree(p,trace,records(@[empty,empty]))
    for pair in [@[empty,empty],@[empty,b],@[a,empty]]:
      probeTree(p,trace,records(pair))

  proc descend() =
    for i in 0..1:
      proc probe(xs:Tape,level:int,eligible:bool):bool =
        var pair = best
        pair[i] = if xs.len == 0: nil else: xs[0]
        if xs.len > 0 and pair in outcomes: return outcomes[pair]
        result = probeTree(p,trace,records(pair),eligible)
        if xs.len > 0: outcomes[pair] = result
      let leaf = leaves[i].copy
      leaf["value"] = best[i]
      let reduced = reduceLeaf(probe,@[leaf],r,1,true)
      best[i] = reduced[0]

  structural(true)
  let original = best[0..^1]
  while true:
    let previous = best[0..^1]
    descend()
    if previous == best: break
  if original != best:
    descend()
    structural(false)
  records(best)

proc reduceClones(p,trace:JsonNode,r:Stream,initial:Tape):Tape =
  if initial.len == 2 and initial.allIt(it["type"].str == "clone" and
      it["value"].len == 1 and it["value"][0]["type"].str == "integer"):
    return siblings(p,trace,r,initial)
  var nodes = initial
  var depth = 0
  while nodes.len == 1 and nodes[0]["type"].str == "clone":
    nodes = nodes[0]["value"].elems
    inc depth
  if depth == 0 or nodes.len notin 1..2 or not nodes.allIt(it["type"].str == "integer"):
    raise newException(ValueError,"unsupported clone shrink schedule")
  proc probe(xs:Tape,level:int,eligible:bool):bool =
    probeTree(p,trace,chain(xs,level),eligible)
  chain(reduceLeaf(probe,nodes,r,depth),depth)
