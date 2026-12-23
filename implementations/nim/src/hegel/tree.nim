# Binary recursive generators. Keep the arity estimate across retries.
type Retry = object of CatchableError

proc forcedTreeStop(tc: TestCase) =
  # A forced stop occupies one position independent of the recorded kind.
  # Fill a missing final stop, but never fill a gap left by a required draw.
  if tc.strict:
    let i = tc.nodes.len
    if i == tc.prefix.len: tc.prefix.add(%false)
    elif i < tc.prefix.len: tc.prefix[i] = %false

proc profile(target,depth:int,tail:float):tuple[boundary:int,middle,reachable:float] =
  const grow = 0.95
  if depth == 0: return (0,tail,1.0)
  proc level(x:float):float = (1-grow)+grow*2*x
  var lo = (1-tail)/(1-tail*2)
  var hi = level(lo)
  var boundary = 0
  while hi < target.float and boundary < min(depth,4096):
    let nxt = level(hi)
    if nxt-hi < 1e-9: break
    lo = hi
    hi = nxt
    inc boundary
  if hi <= target.float: return (boundary,grow,hi)
  if lo >= target.float: return (boundary,tail,lo)
  (boundary,tail+(grow-tail)*((target.float-lo)/(hi-lo)),target.float)

proc tree(tc:TestCase,p:JsonNode):JsonNode =
  let maximum = p["leaves"].asInt
  let depth = p["depth"].asInt
  var target = 1
  if maximum >= 2:
    var large:bool
    tc.span("bool"): large = tc.flag(0.75)
    if large:
      tc.span("int"):
        if tc.nodes.len < tc.prefix.len:
          let x = tc.prefix[tc.nodes.len]
          target = if x.kind == JInt and x.asInt in 2..maximum: x.asInt else: min(3,maximum)
        elif tc.rng == nil: target = 2
        else: target = tc.rng.between(2,maximum.uint64).int
        tc.nodes.add(intNode(2,maximum,target))
  var reprices, leaves, attempt = 0
  # Each completed branch has two children. The smoothed arity
  # (0.5 + children)/(0.25 + branches) therefore stays at two.
  proc price(budget:int):float =
    let n = max(2,budget).float
    (n-1)/(n*(2+attempt).float-1)
  proc subtree(level:int):JsonNode =
    let effective = max(1,target shr attempt)
    var q = 0.0
    if level < depth:
      if effective == 1: q = price(2)
      else:
        let tail = price(2)
        let spec = profile(effective,depth,tail)
        q = if level < spec.boundary: 0.95 elif level == spec.boundary: spec.middle else: tail
    var branch:bool
    if q == 0: tc.forcedTreeStop()
    tc.span("bool"): branch = tc.flag(q,if q == 0: 0 else: -1)
    if not branch:
      if leaves >= maximum: raise newException(Retry,"leaf limit")
      inc leaves
      return number(tc.intDraw(p["lo"].asInt,p["hi"].asInt))
    tc.span("pair"):
      result = newJArray()
      for i in 0..1:
        tc.span("tree"): result.add(subtree(level+1))
  while attempt < 9:
    leaves = 0
    try:
      result = subtree(0)
      let effective = max(1,target shr attempt)
      let forced = reprices >= 2
      var retry = leaves*2 < effective and effective.float <= 2*profile(effective,depth,0).reachable
      # The retry decision survives on replay even when there is no RNG.
      if forced:
        tc.forcedTreeStop()
        retry = false
      elif tc.nodes.len < tc.prefix.len: retry = tc.prefix[tc.nodes.len] != %false
      elif tc.rng == nil: retry = false
      tc.span("bool"): tc.nodes.add(boolNode(0.5,retry,forced))
      if not retry: return
      inc reprices
    except Retry: discard
    inc attempt
  raise newException(Interrupted,"tree retries")
