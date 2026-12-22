# This file is included by stream.nim to share the integer distribution.
import bigints
from std/strutils import parseFloat

let bigZero = initBigInt(0)
let bigOne = initBigInt(1)
let signedLimit = bigOne shl 127
let bigSpecial = special.mapIt(initBigInt(it))
let bigDiffuse = block:
  var xs = diffuse.mapIt(initBigInt(it))
  for base in [bigOne shl 63, bigOne shl 64, bigOne shl 65,
               initBigInt("10000000000000000000"), initBigInt("32589158477190044730")]:
    for d in -1..1:
      let n = base + initBigInt(d)
      xs.add([n,-n])
  xs.sort()
  xs.deduplicate(true)

proc rounded(x:float):BigInt =
  # Preserve the full binary64 significand when the sample exceeds int64.
  if abs(x) < 9007199254740992.0: return initBigInt(int(round(x)))
  let bits = cast[uint64](abs(x))
  let mantissa = (bits and 0xfffffffffffff'u64) or (1'u64 shl 52)
  let shift = int(bits shr 52) - 1023 - 52
  result = initBigInt(mantissa) shl shift
  if x < 0: result = -result

proc magnitude(r:Stream,lo,hi:BigInt):BigInt =
  let center = clamp(bigZero,lo,hi)
  let below = center-lo
  let above = hi-center
  let extent = max(below,above)
  let a = cdf(-0.5)
  let b = cdf(min(parseFloat($extent),cast[float](0x7fefffffffffffff'u64))+0.5)
  let sample = rounded(inverse(a+r.unit*(b-a)))
  let width = 1+min(sample.fastLog2,extent.fastLog2)
  var mag = bigZero
  if width > 0:
    let base = bigOne shl (width-1)
    let room = min(base-bigOne,extent-base)
    let bits = room.fastLog2+1
    let mask = (bigOne shl bits)-bigOne
    while true:
      mag = bigZero
      for i in countup(0,bits-1,8):
        mag = mag or (initBigInt((r.word shr 32) and 255) shl i)
      mag = mag and mask
      if mag <= room: break
    mag = base+mag
  if mag <= below and (mag > above or (r.word shr 63) != 0):
    center-mag
  else: center+mag

proc integer*(r:Stream,lo,hi:BigInt):BigInt =
  if lo > hi: raise newException(ValueError,"empty integer range")
  if lo == hi or r.isNil: return clamp(bigZero,lo,hi)
  let wide = lo < -signedLimit or hi >= signedLimit
  let width = hi-lo
  let u = r.unit
  proc within(pool:seq[BigInt]):seq[BigInt] =
    pool[pool.lowerBound(lo)..<pool.upperBound(hi)]
  if not wide and width < initBigInt(256):
    var pool = @[lo,hi] & within(bigSpecial) & within(bigDiffuse)
    pool.sort()
    pool = pool.deduplicate(true)
    if u < min(0.5,0.01*pool.len.float): return pool[r.index(pool.len)]
  else:
    var cutoff = r.ints[0]
    if u < cutoff:
      let pool = @[lo,hi,lo+bigOne,hi-bigOne].deduplicate()
      return pool[r.index(pool.len)]
    cutoff += r.ints[1]
    if u < cutoff:
      let pool = within(bigSpecial)
      if pool.len > 0: return pool[r.index(pool.len)]
    if u < cutoff + r.ints[2]:
      var pool:seq[BigInt]
      if wide:
        for i in 1..min(128,width.fastLog2+1):
          let power = bigOne shl i
          if lo <= power and power <= hi: pool.add(power)
          if lo <= -power and -power <= hi: pool.add(-power)
        pool.sort()
      else: pool = within(bigDiffuse)
      if pool.len > 0: return pool[r.index(pool.len)]
    if wide: return r.magnitude(lo,hi)
  let a = cdf(parseFloat($lo)-0.5)
  let b = cdf(parseFloat($hi)+0.5)
  if b-a >= 1e-13: return clamp(rounded(inverse(a+r.unit*(b-a))),lo,hi)
  # Inclusive 128-bit multiply-high fallback, low word first.
  let n = width+bigOne
  proc product():BigInt =
    let low = initBigInt(r.word)
    (low + (initBigInt(r.word) shl 64))*n
  let size = bigOne shl 128
  var p = product()
  if (p and (size-bigOne)) > size-n: p = p+(product() shr 128)
  lo+(p shr 128)
