# Included by generation.nim. Scalar and nonnegative list sum shrink passes.

proc search(attempt: proc(k:int):bool) =
  var k = 1
  while attempt(k):
    k = if k < 5: k+1 else: k*2
  if k > 5:
    var a = k div 2
    while k-a > 1:
      let mid = (a+k) div 2
      if attempt(mid): a = mid
      else: k = mid

iterator factors(value:int): int =
  var n = value
  var d = 2
  while d <= 1000 and d*d <= n:
    if n mod d == 0:
      yield d
      while n mod d == 0: n = n div d
    inc d
  if n > 1: yield n

proc minimize(current: proc():int, attempt, prefix: proc(v:int):bool) =
  discard attempt(0)
  discard attempt(1)
  let initial = current()
  let size = fastLog2(initial)+1
  search(proc(k:int):bool = k < size and attempt(initial mod (1 shl (size-k))))
  let initialByteSource = current()
  if initialByteSource > 255:
    discard attempt(initialByteSource shr (fastLog2(initialByteSource)-7))
    discard attempt(initialByteSource and 255)
  while current() > 0:
    let before = current()
    search(proc(k:int):bool = attempt(before shr k))
    for d in [3,5,7,10]:
      if current() >= d: discard attempt(current() div d)
    for d in factors(current()):
      if d > 7: discard attempt(current() div d)
    for radix in [10,2]:
      let n = current()
      var power = radix
      while power < n and n mod power == 0:
        if (n div power) mod radix != 0:
          discard attempt(power)
          break
        power *= radix
    for step in [2,1]:
      let base = current()
      search(proc(k:int):bool = base >= k*step and attempt(base-k*step))
    if before == current(): break
  let distance = current()
  let bits = fastLog2(distance)+1
  var keep = 2
  var stride = 1
  while bits > 8 and keep < bits:
    if prefix(distance shr (bits-keep)): break
    if keep >= 8 and (keep and (keep-1)) == 0: stride = keep div 2
    keep += stride

proc rank(x:int):int = 2*abs(x)-ord(x>0)
proc better(xs,ys:seq[int]):bool =
  if xs.len != ys.len: return xs.len < ys.len
  for i,x in xs:
    if x != ys[i]: return rank(x) < rank(ys[i])

proc shrink(p,trace:JsonNode, rng:Stream): JsonNode =
  let lists = p["kind"].str == "list"
  let reflected = not lists and p["hi"].asInt < 0
  let origin = if lists: 0 else: clamp(0,p["lo"].asInt,p["hi"].asInt)
  proc restore(x:int):int =
    if reflected: origin-x else: origin+x
  let lo = if reflected: 0 else: p["lo"].asInt - origin
  let hi = if reflected: origin-p["lo"].asInt else: p["hi"].asInt - origin
  let maximum = p{"maximum"}.getInt
  let q = probability(p{"minimum"}.getInt,maximum)
  var best: seq[int]
  for node in trace[^1]["choice_nodes"]:
    if node["type"].str == "integer": best.add(if reflected: origin-node["value"].asInt else: node["value"].asInt-origin)
  var checkpoint = best
  var changed = initHashSet[int]()
  var seen = toHashSet([best])

  proc nodes(xs:seq[int]):seq[JsonNode] =
    for x in xs:
      if lists: result.add(boolNode(q,true,false))
      result.add(intNode(p["lo"].asInt,p["hi"].asInt,restore(x)))
    if lists: result.add(boolNode(q,false,xs.len == maximum))

  proc sample(xs:seq[int], phase:string):JsonNode =
    let draws = if lists: %*[xs]
                elif p["kind"].str == "affine": %*[p["offset"].asInt+p["scale"].asInt*restore(xs[0])]
                else: %*[restore(xs[0])]
    result = %*{"phase":phase,"draws":draws,"verdict":verdict(p,draws),"choice_nodes":nil}
    if phase != "unreported": result["choice_nodes"] = %nodes(xs)

  for i in 0..<5: trace.add(sample(best,"unreported"))

  proc attempt(xs:seq[int],mode="reduce"):bool {.discardable.} =
    let lower = xs.better(best)
    if not lower and mode == "reduce": return false
    let e = sample(xs,"shrink")
    result = lower and mode != "inspect" and e["verdict"].str == "fail"
    if xs notin seen or mode == "continuation":
      if mode == "probe": discard rng.spawn
      seen.incl(xs)
      e["accepted"] = %result
      trace.add(e)
    if result:
      best = xs
      if best.len == checkpoint.len:
        for i,x in best:
          if x != checkpoint[i]: changed.incl(i)
      else: changed.clear()

  proc replace(i,x:int,mode="reduce"):bool {.discardable.} =
    if best[i] == x: return true
    if x notin lo..hi: return false
    var xs = best
    xs[i] = x
    attempt(xs,mode)

  proc byIndex(i,delta:int,mode="inspect") =
    let paired = min(-lo,hi)
    let distance = abs(best[i])
    let j = (if distance <= paired: rank(best[i]) else: distance+paired)+delta
    if j >= 0 and j <= hi-lo:
      let x = if j > 2*paired: (if hi > -lo: j-paired else: paired-j)
              elif j mod 2 == 1: (j+1) div 2
              else: -(j div 2)
      replace(i,x,mode)

  proc lowerOffset() =
    let active = toSeq(changed).filterIt(best[it] > 0)
    if active.len > 1:
      let base = best[0..^1]
      let offset = active.mapIt(base[it]).min
      search(proc(k:int):bool =
        if k > offset: return false
        var xs = base
        for i in active: xs[i] -= k
        attempt(xs))
      changed.clear()
      checkpoint = best

  proc binary() =
    while true:
      let old = best[0..^1]
      for i in 0..<best.len:
        proc lower(v:int):bool =
          if replace(i,v) or (v > 0 and replace(i,-v)):
            lowerOffset()
            return true
        minimize(proc():int = abs(best[i]),lower,proc(v:int):bool = replace(i,if best[i] < 0: -v else: v))
      if old == best: break

  proc reduceGroup(places:seq[int]) =
    proc group(v:int):bool =
      if v < 0: return false
      var xs = best
      for i in places: xs[i] = v
      attempt(xs)
    discard group(0)
    while true:
      let v = best[places[0]]
      discard group(v div 2)
      for step in [2,1]:
        search(proc(k:int):bool = group(best[places[0]]-k*step))
      if best[places[0]] == v: break

  proc deleteAndGroup() =
    while true:
      let old = best[0..^1]
      var k = 0
      while k < 2*best.len:
        let i = k div 2
        attempt(best[0..<i] & best[i+1..^1])
        inc k
      if old == best: break
    if best.len > 1:
      attempt(@[])
      while true:
        let snapshot = best[0..^1]
        for value in snapshot.deduplicate:
          let places = toSeq(0..<best.len).filterIt(snapshot[it] == value)
          if value != 0 and places.len > 1:
            reduceGroup(places)
            if places.len in 3..8:
              for skip in places:
                if places.anyIt(best[it] != value): break
                reduceGroup(places.filterIt(it != skip))
        if best == snapshot: break

  proc tape(xs:seq[int]):seq[JsonNode] = nodes(xs).mapIt(it["value"])
  proc truth(v:JsonNode):bool =
    if v.kind == JBool: v.bval else: v.asInt != 0
  proc raw(ts:seq[JsonNode]) =
    var xs: seq[int]
    for i,x in ts:
      if i mod 2 != 0: xs.add(if x.kind == JBool: ord(x.bval) else: x.asInt)
      elif not truth(x):
        attempt(xs)
        return
    let ns = nodes(xs)
    var partial = ns[0..^2]
    if ts.len mod 2 == 1: partial.add(ns[0])
    for v in seen:
      let vs = nodes(v)
      if vs.len >= partial.len and vs[0..<partial.len] == partial: return
    trace.add(%*{"phase":"shrink","draws":[],"choice_nodes":partial,
                 "verdict":"interrupted","accepted":false})

  proc chunks() =
    var ts = tape(best)
    let n = ts.len
    for k in countdown(4,1):
      for i in 0..n-k: raw(ts[0..<i] & ts[i+k..^1])
    for k in countdown(n-1,1):
      for i in countdown(n-k-1,0):
        var shorter = ts[0..<i] & ts[i+k..^1]
        raw(shorter)
        if i > 0 and truth(ts[i-1]):
          shorter[i-1] = if ts[i-1].kind == JBool: %false else: %(ts[i-1].asInt-1)
          raw(shorter)
    ts = tape(best)
    var k = ts.len
    while k > 0:
      var i = 0
      while i+k <= ts.len:
        if not truth(ts[i]): inc i
        else:
          var copy = ts
          for j in i..<i+k: copy[j] = if ts[j].kind == JBool: %false else: %0
          raw(copy)
          i += k
      k = k div 2

  proc pairPasses() =
    while true:
      let start = best
      var left = 0
      var right = start[0]
      while right-left > 1:
        let mid = left+(right-left) div 2
        let delta = start[0]-mid
        if delta <= hi-start[1] and attempt(@[mid,start[1]+delta]):
          right = mid
        else: left = mid
      if start == best: break
    let x = best[0]
    let y = best[1]
    search(proc(k:int):bool = k <= min(x,y) and attempt(@[x-k,y-k]))
    let a = best[0]
    let b = best[1]
    let lower = @[0,a-1].deduplicate
    for v in lower:
      attempt(@[v,b])
      attempt(@[v])
    attempt(@[a])
    attempt(@[a,0])
    attempt(@[a,b-1])
    for v in lower:
      var improved = false
      for k in [1,2,4]:
        if k <= hi-b and attempt(@[v,b+k]):
          improved = true
          break
      if improved: continue
      var n = 1
      while n <= min(128,hi):
        attempt(@[v,n-1])
        attempt(@[v,n])
        n *= 2
      attempt(@[v,hi])

  proc redistribute() =
    if maximum == 2 and best.len == 2 and best[0] > hi-best[1]:
      pairPasses()
      return
    if best.len > 1:
      while true:
        let old = best[0..^1]
        for i in countdown(best.len-2,0):
          let total = best[i]+best[i+1]
          if total <= hi: attempt(best[0..<i] & @[0,total] & best[i+2..^1])
        if old == best: break
    if best.len in 2..<maximum: attempt(best[0..^2])
    for k in 1..<best.len: attempt(best[0..<k])
    for target in @[0,best[^1]-1].deduplicate:
      if target >= 0:
        let lowered = best[0..^2] & @[target]
        attempt(lowered)
        if best.len < maximum:
          for i in 0..<3: raw(tape(lowered)[0..^2] & @[%true])

  if lists:
    for i in 0..<best.len:
      if best[i] <= 10: replace(i,0,"inspect")
  var early = false
  while true:
    let original = best[0..^1]
    if early: binary()
    if lists: deleteAndGroup()
    for i in 0..<best.len:
      replace(i,0)
      if best[i] < 0: replace(i,-best[i])
    if lists and best.len > 1:
      attempt(best.sorted)
      chunks()
    let before = best[0..^1]
    if not early: binary()
    early = original.len == best.len and best.len > 1 and before != best
    while true:
      let old = best[0..^1]
      for i in 0..<best.len:
        var a = 0
        var b = if reflected: 0 else: best[i]
        while b-a > 1:
          let mid = a+(b-a) div 2
          if replace(i,mid): b = mid
          else: a = mid
      if old == best: break
    lowerOffset()
    if lists and best.len > 0: redistribute()
    for i in 0..<best.len:
      byIndex(i,1,"probe")
      replace(i,if hi > -lo: hi else: lo,"probe")
    if lists and best.len in 1..<maximum:
      let r = rng.spawn
      var extended = best
      while true:
        extended.add(r.integer(lo,hi))
        if extended.len == maximum or not r.coin(q):
          attempt(extended,"continuation")
          break
    for i in 0..<best.len:
      for delta in 1..5:
        byIndex(i,delta)
        byIndex(i,-delta)
    if original == best: break
  let final = sample(best,"final")
  trace.add(final)
  %*{"status":"fail","draws":final["draws"],"blob":blob(tape(best))}
