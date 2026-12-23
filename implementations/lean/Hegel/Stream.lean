import Std

namespace Hegel.Internal

structure Root where
  a : UInt64
  b : UInt64
  c : UInt64
  d : UInt64
  deriving Inhabited

abbrev Random := StateM Root

def seeded (seed : UInt64) : Root :=
  let mix (i : UInt64) :=
    let x := seed + i * 0x9e3779b97f4a7c15
    let y := (x ^^^ (x >>> 30)) * 0xbf58476d1ce4e5b9
    let z := (y ^^^ (y >>> 27)) * 0x94d049bb133111eb
    z ^^^ (z >>> 31)
  ⟨mix 1, mix 2, mix 3, mix 4⟩

def word : Random UInt64 := fun ⟨a,b,c,d⟩ =>
  let rot (v k : UInt64) := (v <<< k) ||| (v >>> (64-k))
  let x := c ^^^ a
  let y := d ^^^ b
  (rot (a+d) 23 + a, ⟨a ^^^ y, b ^^^ x, x ^^^ (b <<< 17), rot y 45⟩)

def unitFloat : Random Float := do
  return ((← word) >>> 11).toFloat / 9007199254740992

private partial def gamma (shape : Float) : Random Float := do
  if shape < 1 then
    let g ← gamma (shape+1)
    return g * (← unitFloat).pow (1/shape)
  let d := shape - 1/3
  repeat
    let r := (-2 * (1 - (← unitFloat)).log).sqrt
    let x := r * (6.283185307179586 * (← unitFloat)).cos
    let t := 1 + 1 / (9*d).sqrt * x
    if t <= 0 then continue
    let v := t*t*t
    let u ← unitFloat
    if u < 1 - 0.0331*x*x*x*x || u == 0 || u.log < 0.5*x*x+d*(1-v+v.log) then
      return d*v

structure Stream where
  root : Root
  a : Float
  b : Float
  c : Float
  floatWeights : Array Float
  deriving Inhabited

private def weights : Random (Float × Float × Float × Array Float) := do
  let a ← gamma 0.08
  let b ← gamma 0.8
  let c ← gamma 0.12
  let d ← gamma 2.2
  let total := a+b+c+d
  let mut ws := #[]
  for i in [:17] do
    let w ← gamma (if i == 16 then 4 else if i >= 9 && i <= 13 then 0.125 else 0.25)
    ws := ws.push w
  let sum := ws.foldl (· + ·) 0
  return (a/total,b/total,c/total,ws.map (· / sum))

def child : Random Stream := do
  let seed := Root.mk (← word) (← word) (← word) (← word)
  let ((a,b,c,ws),root) := weights.run seed
  return ⟨root,a,b,c,ws⟩

def index (n : Nat) : Random Nat := do
  let x := n * ((← word) >>> 32).toNat
  if x % 2^32 > 2^32 - n then
    return (x + n * ((← word) >>> 32).toNat / 2^32) / 2^32
  return x / 2^32

private def uniform (n : Nat) : Random Nat := do
  let product : Random Nat := do
    let lo := (← word).toNat
    let hi := (← word).toNat
    return (lo + (hi <<< 64))*n
  let x ← product
  if x % 2^128 > 2^128 - n then return (x + ((← product) >>> 128)) >>> 128
  return x >>> 128

private def edge : Float := 0.4544300216602538
private def beta : Float := 0.09113995667949251
private def alpha : Float := 1.5128493557095921
private def right : Float := 0.6996197804195076

private def cdf (x : Float) : Float :=
  if x.abs <= 256 then edge + beta*((x+256)/512)
  else
    let z := (1+x.abs).log2 / 13
    let p := 0.5 + (if x < 0 then -0.5 else 0.5)*(z/(2+z*z).sqrt)
    if x < 0 then alpha*p else edge+beta+alpha*(p-right)

-- SunPro positive tail reduction, see LICENSE.expm1.
private def tail (v : Float) : Float :=
  let k := (v * 1.4426950408889634).round
  let hi := v - k*0.6931471803691238
  let lo := k*1.9082149292705877e-10
  let x := hi-lo
  let c := hi-x-lo
  let h := 0.5*x*x
  let poly := ([-2.0109921818362437e-7,4.008217827329362e-6,-7.936507578674879e-5,
    0.0015873015872548146,-0.03333333333333313,1] : List Float).foldl (fun p a => a+h*p) 0
  let t := 3-poly*0.5*x
  let e := x*(h*((poly-t)/(6-x*t))-c)-c-h
  let scale := Float.pow 2 k
  if k > 56 then (x-e+1)*scale-1
  else if k < 20 then (x-e+(1-1/scale))*scale
  else (x-(e+1/scale)+1)*scale

-- Decode integral magnitudes beyond a machine word without saturating.
def magnitude (x : Float) : Nat :=
  let bits := x.toBits.toNat
  let exp := (bits >>> 52) % 2048
  if exp < 1023 then 0
  else ((bits % 2^52 + 2^52) <<< (exp - 1023)) >>> 52

private def sample (a b : Float) : Random Int := do
  let u := a + (← unitFloat)*(b-a)
  let v := if u > edge && u < edge+beta then (-256+512*((u-edge)/beta)).round
    else
      let p := if u <= edge then u/alpha else right+(u-edge-beta)/alpha
      let y := 13*((2*p-1)/(2*p*(1-p)).sqrt)
      let n := (tail (y.abs * (Float.log 2))).round
      if y < 0 then -n else n
  return if v < 0 then -Int.ofNat (magnitude v) else Int.ofNat (magnitude v)

def width (n : Nat) := if n == 0 then 0 else n.log2+1

private partial def bytes (room : Nat) : Random Nat := do
  let bits := width room
  let mut n := 0
  for i in [0:bits:8] do
    n := n + ((((← word) >>> 32).toNat % 256) <<< i)
  let x := n % 2^bits
  if x <= room then return x
  bytes room

private def large (lo hi : Int) : Random Int := do
  let center := min hi (max lo 0)
  let l := (center-lo).toNat
  let r := (hi-center).toNat
  let extent := max l r
  let upper := min (Float.ofBits 0x7fefffffffffffff) (Float.ofNat extent)
  let v ← sample (cdf (-0.5)) (cdf (upper+0.5))
  let bits := min (width extent) (width v.toNat)
  let base := 2^(bits-1)
  let n ← if bits == 0 then pure 0 else do
    pure (base + (← bytes (min (base-1) (extent-base))))
  if n > l then return center+n
  if n > r then return center-n
  return if (← word) >>> 63 == 1 then center-n else center+n

private def ordered (xs : List Int) := xs.eraseDups.mergeSort

private def common : List Int := Id.run do
  let mut xs := (List.range 17).map fun i => Int.ofNat i - 8
  for k in [4:14] do
    let x : Int := 2^k
    xs := [x,x-1,-x,1-x] ++ xs
  for k in [15,31,63] do
    let x : Int := 2^k
    xs := [-x,x-1] ++ xs
  return ordered xs

private def diffuse : List Int := Id.run do
  let mut xs : List Int := [510510,6469693230,304250263527210,32589158477190044730]
  for k in [16:66] do xs := 2^k :: xs
  let mut fact : Int := 1
  for k in [1:21] do
    fact := fact * k
    if k >= 5 && k <= 19 then xs := 10^k :: xs
    if k >= 9 then xs := fact :: xs
  return ordered (xs.flatMap fun x => [x-1,x,x+1,1-x,-x,-x-1])

def integer (s : Stream) (lo hi : Int) : Random Int := do
  if lo == hi then return lo
  let u ← unitFloat
  let span := (hi-lo).toNat
  let big := lo < -(2^127) || hi >= 2^127
  let inside := fun (x : Int) => lo <= x && x <= hi
  let mut pool := []
  if !big && span < 256 then
    let xs := ordered ([lo,hi] ++ common.filter inside ++ diffuse.filter inside)
    if u < min 0.5 (0.01 * Float.ofNat xs.length) then pool := xs
  else if u < s.a then pool := [lo,hi,lo+1,hi-1].eraseDups
  else
    if u < s.a+s.b then pool := common.filter inside
    if pool.isEmpty && u < s.a+s.b+s.c then
      if big then
        for i in [1:min 128 (width span)+1] do
          let x : Int := 2^i
          if inside x then pool := x :: pool
          if inside (-x) then pool := -x :: pool
        pool := pool.mergeSort
      else pool := diffuse.filter inside
  if !pool.isEmpty then return pool[← index pool.length]!
  if big then return ← large lo hi
  let a := cdf (Float.ofInt lo-0.5)
  let b := cdf (Float.ofInt hi+0.5)
  if b-a < 1e-13 then return lo + (← uniform (span+1))
  return max lo (min hi (← sample a b))

end Hegel.Internal
