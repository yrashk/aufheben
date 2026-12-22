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
  let minimum = p{"minimum"}.getInt
  let fixed = lists and minimum == maximum
  let q = probability(minimum,maximum)
  var best: seq[int]
  for node in trace[^1]["choice_nodes"]:
    if node["type"].str == "integer": best.add(if reflected: origin-node["value"].asInt else: node["value"].asInt-origin)
  let coarse = not lists and p["lo"].asInt == 0 and best[0] <= 10
  var checkpoint = best
  var changed = initHashSet[int]()
  var seen = toHashSet([best])

  proc nodes(xs:seq[int]):seq[JsonNode] =
    for i,x in xs:
      if lists and not fixed: result.add(boolNode(q,true,i < minimum))
      result.add(intNode(p["lo"].asInt,p["hi"].asInt,restore(x)))
    if lists and not fixed: result.add(boolNode(q,false,xs.len == maximum))

  proc sample(xs:seq[int], phase:string):JsonNode =
    let draws = if lists: %*[xs]
                elif p["kind"].str == "affine": %*[p["offset"].asInt+p["scale"].asInt*restore(xs[0])]
                else: %*[restore(xs[0])]
    result = %*{"phase":phase,"draws":draws,"verdict":verdict(p,draws),"choice_nodes":nil}
    if phase != "unreported": result["choice_nodes"] = %nodes(xs)

  for i in 0..<5: trace.add(sample(best,"unreported"))

  proc attempt(xs:seq[int],mode="reduce"):bool {.discardable.} =
    if xs.len < minimum: return false
    let lower = xs.better(best)
    if not lower and mode == "reduce": return false
    let e = sample(xs,"shrink")
    result = lower and mode != "inspect" and e["verdict"].str == "fail"
    if xs notin seen or mode == "continuation":
      if mode == "probe": discard rng.spawn
      seen.incl(xs)
      e["accepted"] = %(result and not (coarse and xs[0] == 0))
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

  proc neighbor(i,anchor,delta:int,mode:string) =
    let paired = min(-lo,hi)
    let distance = abs(anchor)
    let j = (if distance <= paired: rank(anchor) else: distance+paired)+delta
    if j >= 0 and j <= hi-lo:
      let x = if j > 2*paired: (if hi > -lo: j-paired else: paired-j)
              elif j mod 2 == 1: (j+1) div 2
              else: -(j div 2)
      replace(i,x,mode)

  proc byIndex(i,delta:int,mode="inspect") = neighbor(i,best[i],delta,mode)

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
    let base = best[places[0]]
    search(proc(k:int):bool = group(base shr min(k,63)))
    for step in [2,1]:
      search(proc(k:int):bool = group(best[places[0]]-k*step))

  proc duplicates() =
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
  var partials: seq[seq[JsonNode]]
  proc raw(ts:seq[JsonNode]) =
    var xs: seq[int]
    for i,x in ts:
      if i mod 2 != 0: xs.add(if x.kind == JBool: ord(x.bval) else: x.asInt)
      elif not truth(x) and xs.len >= minimum:
        attempt(xs)
        return
    let ns = nodes(xs)
    var partial = ns[0..^2]
    if ts.len mod 2 == 1: partial.add(boolNode(q,true,xs.len < minimum))
    for v in seen:
      let vs = nodes(v)
      if vs.len >= partial.len and vs[0..<partial.len] == partial: return
    for path in partials:
      if path.len > partial.len and path[0..<partial.len] == partial: return
    if partial notin partials: partials.add(partial)
    trace.add(%*{"phase":"shrink","draws":[],"choice_nodes":partial,
                 "verdict":"interrupted","accepted":false})

  proc deleteSpans() =
    while true:
      let old = best[0..^1]
      var k = 0
      var previous = -1
      while k < 2*best.len:
        let i = k div 2
        let shorter = best[0..<i] & best[i+1..^1]
        if shorter.len >= minimum: attempt(shorter)
        elif previous != i:
          previous = i
          raw(tape(shorter))
        inc k
      if old == best: break

  proc chunks() =
    var ts = tape(best)
    let n = ts.len
    for k in countdown(5,1):
      for i in 0..n-k: raw(ts[0..<i] & ts[i+k..^1])
    for k in countdown(n-1,1):
      for i in countdown(n-k-1,0):
        var shorter = ts[0..<i] & ts[i+k..^1]
        raw(shorter)
        if i > 0 and truth(ts[i-1]):
          shorter[i-1] = if ts[i-1].kind == JBool: %false else: %(ts[i-1].asInt-1)
          raw(shorter)
    if minimum == 2 and best.len == 2: raw(ts[2..^1])
    ts = tape(best)
    var k = ts.len
    while k > 0:
      var i = 0
      while i+k <= ts.len:
        if not truth(ts[i]): inc i
        else:
          var copy = ts
          for j in i..<i+k: copy[j] = if ts[j].kind == JBool: %false else: %0
          var forced = i+k == ts.len and best.len == maximum
          for j in 0..<minimum:
            if i <= 2*j and 2*j < i+k: forced = true
          if not forced: raw(copy)
          i += k
      k = k div 2

  proc coordinated() =
    let n = best.len
    proc two(i,x,j,y:int):bool {.discardable.} =
      var xs = best
      xs[i] = x
      xs[j] = y
      attempt(xs)
    while true:
      let start = best
      for gap in 1..<min(8,n):
        for i in countdown(n-gap-1,0):
          let j = i+gap
          let a = best[i]
          let b = best[j]
          if a <= hi-b and two(i,0,j,a+b): continue
          var left = 0
          var right = a
          while right-left > 1:
            let mid = left+(right-left) div 2
            let delta = a-mid
            if delta <= hi-b and two(i,mid,j,b+delta): right = mid
            else: left = mid
      if start == best: break
    for i in 0..<n:
      for j in i+1..<min(n,i+4):
        let x = best[i]
        let y = best[j]
        search(proc(k:int):bool = k <= min(x,y) and two(i,x-k,j,y-k))
    if fixed:
      # Adjacent integers have no continuation flag between them.
      let a = best[0]
      let b = best[1]
      if a > 0:
        for v in [0,a-1]:
          two(0,v,1,b)
          var improved = false
          for k in [1,2,4]:
            if k <= hi-b and two(0,v,1,b+k):
              improved = true
              break
          if not improved:
            var k = 1
            while k <= min(128,hi):
              two(0,v,1,k-1)
              two(0,v,1,k)
              k *= 2
            two(0,v,1,hi)
      return
    if n < maximum and attempt(best[0..^2]): return
    # Odd gaps lower an integer next to a continuation flag.
    for gap in 1..3:
      for i in 0..<n:
        if gap == 1 and attempt(best[0..<i]): return
        if best[i] == 0: continue
        for v in @[0,best[i]-1].deduplicate:
          if gap == 2:
            if i+1 == n: continue
            let b = best[i+1]
            var improved = false
            for k in [1,2,4]:
              if k <= hi-b and two(i,v,i+1,b+k):
                improved = true
                break
            if improved: continue
            var k = 1
            while k <= min(128,hi):
              two(i,v,i+1,k-1)
              two(i,v,i+1,k)
              k *= 2
            two(i,v,i+1,hi)
          else:
            var xs = best
            xs[i] = v
            if gap == 1: attempt(xs)
            let size = i+(gap+1) div 2
            if size < n and attempt(xs[0..<size]): return
            if size == n and n < maximum:
              for k in 0..<3: raw(tape(xs)[0..^2] & @[%true])

  proc redistribute() =
    var remaining = hi
    for value in best:
      if value > remaining:
        coordinated()
        return
      remaining -= value
    if best.len > 1:
      while true:
        let old = best[0..^1]
        for gap in 1..<min(8,best.len):
          for i in countdown(best.len-gap-1,0):
            var xs = best
            xs[i+gap] += xs[i]
            xs[i] = 0
            attempt(xs)
        if old == best: break
    if best.len in 2..<maximum: attempt(best[0..^2])
    for k in 1..<best.len: attempt(best[0..<k])
    for target in @[0,best[^1]-1].deduplicate:
      if target >= 0:
        let lowered = best[0..^2] & @[target]
        attempt(lowered)
        if best.len < maximum:
          for i in 0..<3: raw(tape(lowered)[0..^2] & @[%true])

  proc bisect() =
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

  proc scalar() =
    proc mutate() =
      let anchor = best[0]
      for d in 1..5:
        neighbor(0,anchor,d,"probe")
        neighbor(0,anchor,-d,"probe")
    proc shorten() =
      byIndex(0,1,"probe")
      replace(0,if hi > -lo: hi else: lo,"probe")
    proc individual() =
      bisect()
      let x = best[0]
      if x != 0: discard replace(0, (if x > 0: x-1 else: x+1), "inspect")
    proc zero() = discard replace(0,0)
    proc flip() =
      if best[0] < 0: replace(0,-best[0])
    # Bind deletion and individual minimization bisect independently.
    type Step = proc() {.closure.}
    var passes: seq[Step] = @[zero,flip,binary,bisect,individual,shorten,mutate]
    while true:
      var improved, idle: seq[Step]
      for step in passes:
        let previous = best[0]
        step()
        if previous == best[0]: idle.add(step)
        else: improved.add(step)
      if improved.len == 0: break
      passes = improved & idle

  if not lists: scalar()
  if lists:
    for i in 0..<best.len:
      if best[i] <= 10: replace(i,0,"inspect")
  if fixed:
    if minimum != 2 or lo != 0: raise newException(ValueError,"expected nonnegative pair")
    attempt(@[0,0])
  var early = false
  var afterDelete = false
  var groupsFirst = false
  while lists:
    let original = best[0..^1]
    if early: binary()
    if fixed:
      duplicates()
    elif lists:
      if groupsFirst:
        duplicates()
        deleteSpans()
        if best.len < original.len: groupsFirst = false
      else:
        deleteSpans()
        let beforeGroups = best
        duplicates()
        groupsFirst = original.len == best.len and beforeGroups != best
    if afterDelete: binary()
    if minimum > 0: attempt(newSeq[int](minimum))
    for i in 0..<best.len:
      replace(i,0)
      if best[i] < 0: replace(i,-best[i])
    if fixed:
      if attempt(best.sorted):
        for i in 0..1: replace(i,0)
      let tail = best[1]
      if not seen.toSeq.anyIt(it[0] == tail):
        for repeat in 1..2:
          trace.add(%*{"phase":"shrink","draws":[],"choice_nodes":nodes(@[tail]),
                       "verdict":"interrupted","accepted":false})
    elif lists and best.len > 1:
      attempt(best.sorted)
      chunks()
    let before = best[0..^1]
    if not early and not afterDelete: binary()
    afterDelete = minimum > 1 and original.len > minimum and best.len == minimum and before != best
    early = original.len == best.len and best.len > 1 and before != best
    bisect()
    lowerOffset()
    if fixed: coordinated()
    elif lists and best.len > 0: redistribute()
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
        if extended.len == best.len+8:
          var prefix = nodes(extended)
          prefix[^1] = boolNode(q,true,false)
          trace.add(%*{"phase":"shrink","draws":[],"choice_nodes":prefix,
                       "verdict":"interrupted","accepted":false})
          break
    for i in 0..<best.len:
      for delta in 1..5:
        byIndex(i,delta)
        byIndex(i,-delta)
    if original == best: break
  let final = sample(best,"final")
  trace.add(final)
  %*{"status":"fail","draws":final["draws"],"blob":blob(tape(best))}

proc shrinkCounted(p, trace: JsonNode, rng: Stream): JsonNode =
  let initial = trace[^1]["draws"].elems.mapIt(it.asInt)
  let n = initial[0]
  let hi = p["hi"].asInt
  proc bound(k: int): int =
    if p{"sized"}.getBool: hi div max(k,1) else: hi
  proc probe(xs: seq[int], accepted = false) =
    let nodes = newJArray()
    for i,x in xs:
      nodes.add(intNode(0, if i == 0: hi else: bound(xs[0]), x))
    let status = if xs.len == xs[0]+1: verdict(p,%xs) else: "interrupted"
    trace.add(%*{"phase":"shrink","accepted":accepted,"draws":xs,
                 "choice_nodes":nodes,"verdict":status})
  for _ in 1..5:
    trace.add(%*{"phase":"unreported","draws":initial,
                 "choice_nodes":nil,"verdict":"fail"})
  # A filter can remove the lower endpoint or the entire failure window.
  let empty = verdict(p,%*[0]) == "fail"
  let single = not empty and verdict(p,%*[1,0]) == "fail"
  let pair = not empty and not single and verdict(p,%*[2,0,0]) == "fail"
  let triple = hi == 3 and n == 3 and not (empty or single or pair)
  if p["lo"].asInt != 0 or (not empty and (hi > 10 or not (single or pair or triple))):
    raise newException(ValueError, "unsupported counted minimum")
  if triple:
    var tapes = toHashSet([initial])
    proc fresh(xs: seq[int], accepted = false) =
      if xs in tapes: return
      tapes.incl(xs)
      probe(xs,accepted)
    probe(@[0])
    for k in 1..2:
      fresh(@[k] & initial[1..k])
      for _ in 1..3:
        let child = rng.spawn
        var xs = @[k]
        for _ in 1..k: xs.add(child.integer(0,bound(k)))
        tapes.incl(xs)
        probe(xs)
    for i in 1..3:
      var xs = initial
      xs[i] = 0
      fresh(xs)
    # Retry the count group after reducing a duplicate among the elements.
    var tail = initial[1..3]
    while true:
      if 3 in tail:
        for k in 1..2:
          fresh(@[k] & tail[0..<k].mapIt(if it == 3: k else: it))
      var duplicate = 0
      for x in tail:
        if x != 0 and tail.countIt(it == x) > 1: duplicate = x
      if duplicate == 0: break
      tail = tail.mapIt(if it == duplicate: 0 else: it)
      fresh(@[3] & tail,true)
    if 0 notin tail: fresh(@[3,0,0,tail[^1]],true)
    fresh(@[3,0,0,0],true)
    # Completed prefixes predict an overrun during chunk deletion.
    if not tapes.anyIt(it[0] == 2 and it[1] == 0): fresh(@[2,0])
    fresh(@[2,0,0])
    fresh(@[1,0])
    if bound(3) >= 2: fresh(@[1,2])
    for i in 1..2:
      var xs = @[2,0,0]
      xs[i] = 1
      fresh(xs)
    for i in 1..2:
      for v in 2..bound(3):
        var xs = @[2,0,0]
        xs[i] = v
        fresh(xs)
    for vs in [@[1,bound(3)],toSeq(2..<bound(3))]:
      for i in 1..3:
        for v in vs:
          var xs = @[3,0,0,0]
          xs[i] = v
          fresh(xs)
    trace.add(initCase(nil,@[%3,%0,%0,%0]).event(p,"final"))
    return %*{"status":"fail","draws":[3,0,0,0],"blob":blob(@[%3,%0,%0,%0])}
  if pair:
    let a = initial[1]
    let b = initial[2]
    probe(@[0])
    probe(@[1,a])
    var seen = toHashSet([a])
    # Three random continuations follow the passing count of one.
    for _ in 1..3:
      let v = rng.spawn.integer(0,hi)
      seen.incl(v)
      probe(@[1,v])
    if n > 2: probe(@[2,a,b],true)
    if a != 0: probe(@[2,0,b])
    if b != 0: probe(@[2,a,0])
    proc shorter(v: int) =
      if v > bound(2) or v in seen: return
      seen.incl(v)
      probe(@[1,v])
    if a == 2: shorter(1)
    if a != 0 and b != 0: probe(@[2,0,0],true)
    for v in [0,1,2,4,3,7,8,bound(2)]: shorter(v)
    var visited = [toHashSet([0,a]),toHashSet([0,b])]
    proc change(i,v: int, extend: bool) =
      if v in visited[i]: return
      visited[i].incl(v)
      if extend: discard rng.spawn
      probe(if i == 0: @[2,v,0] else: @[2,0,v])
    for sweep in 1..(if a+b == 0: 1 else: 2):
      for k in @[3,hi].deduplicate:
        if k notin 3..hi: continue
        let child = rng.spawn
        var xs = @[k,0,0]
        for _ in 3..k: xs.add(child.integer(0,bound(k)))
        probe(xs)
      for i in 0..1:
        for v in [1,bound(2)]: change(i,v,true)
      for round in 1..6:
        for k in 3..min(7,hi):
          if k != 3 and k != hi and not (k == n and a+b == 0):
            probe(@[k,0,0])
          if bound(k) != bound(2):
            for attempt in 1..5:
              let child = rng.spawn
              probe(@[k,child.integer(0,bound(k)),child.integer(0,bound(k))])
        for i in 0..1:
          for v in 1..min(bound(2),5): change(i,v,false)
    trace.add(initCase(nil,@[%2,%0,%0]).event(p,"final"))
    return %*{"status":"fail","draws":[2,0,0],"blob":blob(@[%2,%0,%0])}
  if single:
    let x = initial[1]
    probe(@[0])
    if n > 1: probe(@[1,x],true)
    if x != 0: probe(@[1,0])
    var known = toHashSet([0,x])
    proc element(v: int, extend: bool) =
      if v in known: return
      known.incl(v)
      if extend: discard rng.spawn
      probe(@[1,v])
    for sweep in 1..(if x == 0: 1 else: 2):
      for k in @[2,hi].deduplicate:
        if k notin 2..hi: continue
        let child = rng.spawn
        var xs = @[k,0]
        for _ in 2..k: xs.add(child.integer(0,bound(k)))
        probe(xs)
      element(1,true)
      element(hi,true)
      for _ in 1..6:
        for k in 2..min(6,hi):
          if k != 2 and k != hi and not (k == n and x == 0):
            probe(@[k,0])
          # Changed element bounds trigger five attempts to continue
          # within the two-choice incumbent.
          if bound(k) != hi:
            for attempt in 1..5: probe(@[k,rng.spawn.integer(0,bound(k))])
        for v in 1..min(hi,5): element(v,false)
    trace.add(initCase(nil,@[%1,%0]).event(p,"final"))
    return %*{"status":"fail","draws":[1,0],"blob":blob(@[%1,%0])}
  if n > 10:
    # Probe small elements first, then zero each duplicate group.
    for i,x in initial:
      if x in 1..10:
        var candidate = initial
        candidate[i] = 0
        probe(candidate)
    var best = initial
    for x in initial.deduplicate:
      if x == 0 or initial.count(x) < 2: continue
      if x == n: break
      for v in best.mitems:
        if v == x: v = 0
      probe(best,true)
    probe(@[0],true)
  elif n > 0: probe(@[0])
  for sweep in 1..(if n > 10: 2 else: 1):
    for k in @[1,hi].deduplicate:
      if k notin 1..hi: continue
      let child = rng.spawn
      var xs = @[k]
      for _ in 1..min(k,16): xs.add(child.integer(0,bound(k)))
      probe(xs)
    # No continuation budget on these six stochastic passes.
    for _ in 1..6:
      for k in 2..min(5,hi-1):
        if k != n: probe(@[k])
  trace.add(initCase(nil,@[%0]).event(p,"final"))
  %*{"status":"fail","draws":[0],"blob":blob(@[%0])}
