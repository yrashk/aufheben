# Raw binary64 choices and width-specific returned bits.
import std/options
const
  mantissa = (1'u64 shl 52)-1
  signBit = 1'u64 shl 63
  maxDouble = cast[float](0x7fefffffffffffff'u64)
  maxSingle = float(cast[float32](0x7f7fffff'u32))

proc bits(x:float, narrow=false):uint64 =
  if narrow: cast[uint32](float32(x)).uint64 else: cast[uint64](x)
proc real(n:uint64, narrow=false):float =
  if narrow: float(cast[float32](uint32(n))) else: cast[float](n)
proc finite(x:float):bool = abs(x) <= maxDouble
proc tagged(x:float):JsonNode =
  floatNode(x.bits)

proc drawFloat(tc:TestCase,p:JsonNode):JsonNode =
  let r = tc.rng
  let narrow = p["width"].asInt == 32
  let (e,m,largest) = if narrow: (127,23,maxSingle) else: (1023,52,maxDouble)
  let normal = pow(2.0,float(1-e))
  let tiny = pow(2.0,float(1-e-m))
  # Excluding zero skips both signs. The sampling neighbor below has
  # different semantics for negative zero in a binary64 domain.
  proc inward(x:float):float =
    if not x.finite: raise newException(ValueError,"missing open endpoint")
    if x == 0: return tiny
    real(if x < 0: bits(x,narrow)-1 else: bits(x,narrow)+1,narrow)

  var lo = p{"lo"}.getFloat(-Inf)
  var hi = p{"hi"}.getFloat(Inf)
  if p{"lo_open"}.getBool: lo = inward(lo)
  if p{"hi_open"}.getBool: hi = -inward(-hi)
  if lo > hi: raise newException(ValueError,"empty float interval")
  let nanOK = p{"allow_nan"}.getBool(lo == -Inf and hi == Inf)
  let infOK = p{"allow_infinity"}.getBool(lo == -Inf or hi == Inf)
  let snm = p{"snm"}.getFloat(if lo < normal and hi > -normal: tiny else: normal)
  proc simplestPositive(a,b:float):float =
    if ceil(a) <= b: return ceil(a)
    let l = bits(a)
    var h = bits(b)
    while (h and mantissa) != 0 and (h and (h-1)) >= l:
      h = h and (h-1)
    real(h)
  if lo.bits == 0 and hi.bits == signBit: raise newException(ValueError,"empty float interval")
  var simplest = if hi == 0: hi else: 0.0
  if lo > 0: simplest = simplestPositive(max(lo,snm),hi)
  elif hi < 0: simplest = -simplestPositive(max(-hi,snm),-lo)
  proc valid(x:float):bool =
    if x.isNaN: return nanOK
    if not x.finite and not infOK: return false
    if x < lo or x > hi: return false
    if x == 0:
      return if x.bits == signBit: lo.bits != 0 else: hi.bits != signBit
    abs(x) >= snm
  proc flip():bool = r.word shr 63 != 0
  proc pick(xs:varargs[float]):Option[float] =
    var pool:seq[uint64]
    for x in xs:
      if valid(x) and x.bits notin pool: pool.add(x.bits)
    if pool.len > 0: return some(real(pool[r.index(pool.len)]))
  proc signed(i:int):Option[float] =
    var start,finish:float
    case i
    of 1: (start,finish) = (normal,real(bits(0.1)-1))
    of 2: (start,finish) = (tiny,normal-tiny)
    of 6: (start,finish) = (pow(2.0,e.float),largest)
    of 7,8:
      let k = if i == 7: (1+e) div 2 else: (1-e) div 2
      start = pow(2.0,float(k-(if i == 7: 1 else: 2)))
      finish = real(bits(pow(2.0,float(k+1)))-1)
    else: (start,finish) = (snm,maxDouble)
    let first = flip()
    for neg in [first,not first]:
      let a = max(snm,if neg: -hi else: lo)
      let b = min(maxDouble,if neg: -lo else: hi)
      if a > b: continue
      template found(value:float) =
        let v = value
        return some(if neg: -v else: v)
      case i
      of 4,5:
        let shift = if i == 5: 0.5 else: 0.0
        let l = max(if i == 5: 0.0 else: 1.0,ceil(a-shift))
        let h = min(float(if i == 5: (1 shl m)-1 else: 1 shl (m+1)),floor(b-shift))
        if l <= h:
          let j = if l == 0: 0 else: fastLog2(l.uint64)+1
          let top = if h == 0: 0 else: fastLog2(h.uint64)+1
          let k = j+r.index(top+1-j)
          let power = 1'u64 shl k
          found(r.between(max(l.uint64,power shr 1),min(h.uint64,power-1)).float+shift)
      of 3,14:
        let l = bits(a,narrow)
        let h = bits(min(b,largest),narrow)
        if i == 3:
          let one = bits(1.0,narrow)
          let span = 1'u64 shl (m-1-r.index(m))
          var sides = [(one,one+span-1),(one-2*span+1,one-1)]
          if flip(): sides.reverse()
          for (x,y) in sides:
            if max(l,x) <= min(h,y):
              found(real(r.between(max(l,x),min(h,y)),narrow))
        else:
          let left = max(1'u64,(l+(1'u64 shl m)-1) shr m)
          let right = h shr m
          if left <= right:
            let endpoint = r.between(left,right) shl m
            found(real(endpoint-uint64(flip() and endpoint > l),narrow))
      else:
        let l = bits(max(start,a))
        let h = bits(min(finish,b))
        if l <= h:
          let base = r.between(l shr 52,h shr 52) shl 52
          found(real(r.between(max(base,l),min(base+mantissa,h))))

  proc successor(x:float):float =
    if not narrow and x.bits == signBit: return 0.0
    if x == 0: return tiny
    real(if x < 0: bits(x,narrow)-1 else: bits(x,narrow)+1,narrow)

  proc category(i:int):Option[float] =
    case i
    of 0: return pick(lo,hi,successor(lo),lo+1,hi-1,-successor(-hi))
    of 1..8,14: return signed(i)
    of 9:
      if nanOK:
        let sign = uint64(flip()) shl 63
        let payload = if flip(): 1'u64 shl 51 else: r.between(1,mantissa)
        return some(real(sign or 0x7ff0000000000000'u64 or payload))
    of 10: return pick(Inf,-Inf)
    of 11: return pick(largest,-largest)
    of 12:
      let limit = float(1 shl (m+1))
      return pick(limit,-limit)
    of 13: return pick(0.0,-0.0)
    of 15:
      let decimal = flip()
      let q = if decimal: uint64(10 ^ (1+r.index(8))) else: 2*r.between(1,500)+1
      var n = r.between(1,if decimal: 100*q else: 300'u64)
      if n mod (if decimal: 5'u64 else: q) == 0: inc n
      let x = (if flip(): -n.float else: n.float)/q.float
      if valid(x): return some(x)
      if valid(-x): return some(-x)
      if finite(hi-lo):
        let d = 2*r.between(1,500)+1
        return some(lo+(hi-lo)*(r.between(1,d-1).float/d.float))
    else: discard

  proc sample():float =
    if tc.nodes.len < tc.prefix.len:
      let x = real(tc.prefix[tc.nodes.len].floatBits)
      if not valid(x): raise newException(ValueError,"incompatible float")
      return x
    if r == nil: return simplest
    let u = r.unit
    var acc = 0.0
    for i,w in r.floats:
      acc += w
      if u < acc:
        let v = category(i)
        if v.isSome and valid(v.get): return v.get
        break
    if flip():
      let v = signed(16)
      if v.isSome: return v.get
    let t = r.unit
    let x = max(lo,-maxDouble)*(1-t)+min(hi,maxDouble)*t
    if valid(x): x else: simplest

  let raw = sample()
  let constraints = %*{"min_value":tagged(lo),"max_value":tagged(hi),"allow_nan":nanOK,
    "allow_infinity":infOK,"smallest_nonzero_magnitude":snm}
  tc.nodes.add(%*{"type":"float","value":tagged(raw),"constraints":constraints,"was_forced":false})
  var x = raw
  if narrow and raw.finite:
    x = real(bits(raw,true),true)
    if not x.finite:
      let a = max(lo,-maxSingle)
      let b = min(hi,maxSingle)
      x = real(bits(a+(b-a)*((raw.bits and mantissa).float/mantissa.float),true),true)
  %*["f64",toHex(x.bits,16).toLowerAscii]
