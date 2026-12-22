## SplitMix64, xoshiro256++ and per-case distributions.
## Derived from Hegel and Aufheben's Racket port. See LICENSE.hegel.
import std/[math, bitops, algorithm, sequtils]

static: doAssert sizeof(int) == 8

type Stream* = ref object
  words: array[4, uint64]
  ints: array[4, float]
  floats*: array[17, float]

proc seeded*(seed: uint64): Stream =
  result = Stream()
  for i in 0..3:
    var z = seed + (i+1).uint64 * 0x9e3779b97f4a7c15'u64
    z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9'u64
    z = (z xor (z shr 27)) * 0x94d049bb133111eb'u64
    result.words[i] = z xor (z shr 31)

proc word*(r: Stream): uint64 =
  template w: untyped = r.words
  result = w[0] + rotateLeftBits(w[0]+w[3], 23)
  let t = w[1] shl 17
  w[2] = w[2] xor w[0]
  w[3] = w[3] xor w[1]
  w[1] = w[1] xor w[2]
  w[0] = w[0] xor w[3]
  w[2] = w[2] xor t
  w[3] = rotateLeftBits(w[3], 45)

proc unit*(r: Stream): float = float(r.word shr 11) / 9007199254740992.0
proc index*(r: Stream, n: int): int =
  let product = n.uint64 * (r.word shr 32)
  let low = product and 0xffffffff'u64
  result = int(product shr 32)
  if low > (1'u64 shl 32)-n.uint64:
    result += int((low + ((n.uint64 * (r.word shr 32)) shr 32)) shr 32)

proc coin*(r: Stream, p: float): bool =
  int(r.word and 255) >= clamp(int(256*(1-p)), 1, 255)

proc gamma(r: Stream, a: float): float =
  if a < 1:
    let larger = r.gamma(a+1)
    return larger * pow(r.unit, 1/a)
  let d = a - 1/3
  let c = 1/sqrt(9*d)
  while true:
    let radius = sqrt(-2*ln(1-r.unit))
    let x = radius * cos(2*PI*r.unit)
    let t = 1+c*x
    if t <= 0: continue
    let v = t*t*t
    let u = r.unit
    if u < 1-0.0331*x*x*x*x or ln(u) < 0.5*x*x + d*(1-v+ln(v)):
      return d*v

proc spawn*(r: Stream): Stream =
  result = Stream()
  for x in result.words.mitems: x = r.word
  var total = 0.0
  for i, a in [0.08, 0.8, 0.12, 2.2]:
    result.ints[i] = result.gamma(a)
    total += result.ints[i]
  for x in result.ints.mitems: x /= total
  total = 0
  for i in 0..16:
    let a = if i == 16: 4.0 elif i in 9..13: 0.125 else: 0.25
    result.floats[i] = result.gamma(a)
    total += result.floats[i]
  for x in result.floats.mitems: x /= total

proc specialValues(): seq[int] =
  for i in -8..8: result.add(i)
  for i in 4..13:
    let n = 1 shl i
    result.add([-n, 1-n, n-1, n])
  for i in [15, 31]: result.add([-(1 shl i), (1 shl i)-1])
  result.add([low(int), high(int)])
  result.sort()

proc diffuseValues(): seq[int] =
  var bases = @[510510, 6469693230.int, 304250263527210.int]
  for i in 16..62: bases.add(1 shl i)
  var f = 1
  for i in 1..20:
    f *= i
    if i >= 9: bases.add(f)
  var ten = 10000
  for i in 5..18:
    ten *= 10
    bases.add(ten)
  for n in bases:
    for v in n-1..n+1: result.add([v, -v])
  result.add([low(int), low(int)+1, high(int)])
  result.sort()
  result = result.deduplicate(true)

let special = specialValues()
let diffuse = diffuseValues()

proc outer(x: float): float =
  let z = log2(1+abs(x))/13
  0.5 + (if x < 0: -0.5 else: 0.5) * (z/sqrt(2+z*z))

let left = outer(-256)
let right = outer(256)
let density = 0.35355339059327423 * pow(1.0 + pow(log2(257.0)/13, 2)/2, -1.5) / (13*257*ln(2.0))
let alpha = 1/(512*density+(1-(right-left)))
let beta = alpha*density*512
let edge = alpha*left

proc cdf(x: float): float =
  if x < -256: return alpha*outer(x)
  if x <= 256: return edge + beta*((x+256)/512)
  edge + beta + alpha*(outer(x)-right)

# SunPro reduction for the positive inverse-CDF tail. See LICENSE.expm1.
proc tailExpm1(v: float): float =
  let k = round(v * 1.4426950408889634)
  let hi = v - k * 0.6931471803691238
  let lo = k * 1.9082149292705877e-10
  let x = hi - lo
  let c = hi - x - lo
  let h = 0.5 * x * x
  var poly = 0.0
  for a in [-2.0109921818362437e-7, 4.008217827329362e-6, -7.936507578674879e-5,
            0.0015873015872548146, -0.03333333333333313, 1.0]:
    poly = a + h * poly
  let t = 3.0 - poly * 0.5 * x
  let e = x * (h * ((poly - t) / (6.0 - x * t)) - c) - c - h
  let scale = pow(2.0, k)
  if k > 56: return (x - e + 1.0) * scale - 1.0
  if k < 20: return (x - e + (1.0 - 1.0 / scale)) * scale
  (x - (e + 1.0 / scale) + 1.0) * scale

proc inverse(u: float): float =
  if u > edge and u < edge+beta: return -256 + 512*((u-edge)/beta)
  let p = if u <= edge: u/alpha else: right+(u-edge-beta)/alpha
  let y = 13*((2*p-1)/sqrt(2*p*(1-p)))
  (if y < 0: -1.0 else: 1.0) * tailExpm1(abs(y)*ln(2.0))

proc mulHigh(a,b:uint64):uint64 =
  const mask = 0xffffffff'u64
  let x = a and mask
  let y = b and mask
  let u = a shr 32
  let v = b shr 32
  let t = u*y + ((x*y) shr 32)
  u*v + (t shr 32) + (((t and mask) + x*v) shr 32)

proc uniform128(r:Stream, n:uint64):uint64 =
  # High 128 bits of a 128 by 64 bit product, retaining the low limbs
  # to correct the rare rounding carry with another sample.
  proc product():tuple[hi,mid,lo:uint64] =
    let a = r.word
    let b = r.word
    let mid = b*n + mulHigh(a,n)
    (mulHigh(b,n) + uint64(mid < b*n), mid, a*n)
  let (hi,mid,lo) = product()
  result = hi
  if mid == high(uint64) and lo > 0'u64-n:
    result += uint64(lo + product().hi < lo)

let unsignedSpecial = special.filterIt(it >= 0).mapIt(uint64(it))
let unsignedDiffuse = diffuse.filterIt(it >= 0).mapIt(uint64(it)) &
  @[1'u64 shl 63, (1'u64 shl 63)+1, 9999999999999999999'u64,
    10000000000000000000'u64, 10000000000000000001'u64, high(uint64)]

proc integer*[T: int | uint64](r: Stream, lo, hi: T): T =
  when T is uint64:
    template pools: untyped = [unsignedSpecial, unsignedDiffuse]
  else:
    template pools: untyped = [special, diffuse]
  if lo > hi: raise newException(ValueError, "empty integer range")
  if lo == hi: return lo
  if r.isNil: return clamp(T(0), lo, hi)
  let u = r.unit
  let width = cast[uint64](hi) - cast[uint64](lo)
  if width < 256:
    var pool = @[lo, hi]
    for xs in pools:
      pool.add(xs[xs.lowerBound(lo)..<xs.upperBound(hi)])
    pool.sort()
    pool = pool.deduplicate(true)
    if u < min(0.5, 0.01*pool.len.float):
      return pool[r.index(pool.len)]
  else:
    var cutoff = r.ints[0]
    if u < cutoff: return [lo, hi, lo+1, hi-1][r.index(4)]
    for i, xs in pools:
      cutoff += r.ints[i+1]
      let a = xs.lowerBound(lo)
      let b = xs.upperBound(hi)
      if u < cutoff and a < b:
        return xs[a+r.index(b-a)]
  let a = cdf(lo.float-0.5)
  let b = cdf(hi.float+0.5)
  if b-a < 1e-13:
    return cast[T](cast[uint64](lo) + r.uniform128(width+1))
  let t = r.unit
  let x = inverse(a + t*(b-a))
  if x >= high(T).float: return hi
  if x <= low(T).float: return lo
  clamp(T(round(x)), lo, hi)

proc between*(r:Stream, a,b:uint64):uint64 =
  let size = b-a+1
  let x = r.word
  if size == 0: return x
  result = a + mulHigh(x,size)
  let rem = x*size
  if rem > 0'u64-size:
    result += uint64(rem+mulHigh(r.word,size) < rem)

type Wide* = tuple[hi,lo:uint64]

proc hostMask*(n:int):Wide =
  if n < 64: return (0'u64,(1'u64 shl n)-1)
  ((1'u64 shl (n-64))-1,high(uint64))

proc hostValue*(r:Stream,n:int):Wide =
  ## IPv6 special ranges only require zero-based masks, with wide
  ## prefixes leaving 80 to 121 bits. All curated values then fit.
  if n <= 64: return (0'u64,r.integer(0'u64,hostMask(n).lo))
  if n < 80 or n > 121: raise newException(ValueError,"unsupported host width")
  if r == nil: return
  let mask = hostMask(n)
  let u = r.unit
  var cutoff = r.ints[0]
  if u < cutoff:
    return [(0'u64,0'u64),mask,(0'u64,1'u64),(mask.hi,mask.lo-1)][r.index(4)]
  cutoff += r.ints[1]
  if u < cutoff: return (0'u64,unsignedSpecial[r.index(unsignedSpecial.len)])
  cutoff += r.ints[2]
  if u < cutoff:
    # The three remaining bases are 2^64, the first primorial above
    # 2^64 and 2^65. The preceding table already includes 2^64-1.
    const lowPart = 14142414403480493114'u64
    const extra = [(1'u64,0'u64),(1'u64,1'u64),
      (1'u64,lowPart-1),(1'u64,lowPart),(1'u64,lowPart+1),
      (1'u64,high(uint64)),(2'u64,0'u64),(2'u64,1'u64)]
    let j = r.index(unsignedDiffuse.len+extra.len)
    if j < unsignedDiffuse.len: return (0'u64,unsignedDiffuse[j])
    return extra[j-unsignedDiffuse.len]
  let upper = pow(2.0,n.float)
  let a = cdf(-0.5)
  let x = round(inverse(a + r.unit*(cdf(upper)-a)))
  if x <= 0: return
  if x >= upper: return mask
  const radix = 18446744073709551616.0
  result.hi = uint64(x/radix)
  result.lo = uint64(x-result.hi.float*radix)

include wide

proc childStream*(r:Stream):Stream =
  if r == nil: return nil
  result = Stream(ints:r.ints, floats:r.floats)
  for i in 0..3: result.words[i] = r.word
