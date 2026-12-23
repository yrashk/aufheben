import Hegel.Gen

namespace Hegel.Internal.Floats

def inf := Float.ofBits 0x7ff0000000000000
private def largest := Float.ofBits 0x7fefffffffffffff
private def sign : UInt64 := 0x8000000000000000
private def mask : Nat := 2^52-1

structure Domain where
  lo : Float
  hi : Float
  normal : Float
  tiny : Float
  maximum : Float
  minimum : Float
  m : Nat
  e : Int
  allowNaN : Bool
  allowInfinity : Bool
  deriving Inhabited

def domain (width : Nat) (lo hi : Float) : Option Domain := do
  let small := width == 32
  guard (small || width == 64)
  guard (lo <= hi && !(lo.toBits == 0 && hi.toBits == sign))
  guard (!small || (lo.toFloat32.toFloat == lo && hi.toFloat32.toFloat == hi))
  let normal := if small then (1 : Float).scaleB (-126) else Float.ofBits 0x0010000000000000
  let tiny := if small then (1 : Float).scaleB (-149) else Float.ofBits 1
  let maximum := if small then (Float32.ofBits 0x7f7fffff).toFloat else largest
  return ⟨lo,hi,normal,tiny,maximum,if lo < normal && hi > -normal then tiny else normal,
    if small then 23 else 52,if small then 127 else 1023,lo == -inf && hi == inf,lo == -inf || hi == inf⟩

def valid (d : Domain) (x : Float) : Bool :=
  if x.isNaN then d.allowNaN
  else if x.isInf && !d.allowInfinity then false
  else if x < d.lo || x > d.hi then false
  else if x == 0 then if x.toBits == sign then d.lo.toBits != 0 else d.hi.toBits != sign
  else x.abs >= d.minimum

private def positive (a b : Float) : Float := Id.run do
  if a.ceil <= b then return a.ceil
  let mut n := b.toBits
  for _ in [:52] do
    let next := n &&& (n-1)
    if n.toNat % 2^52 == 0 || next < a.toBits then break
    n := next
  return Float.ofBits n

private def simplest (d : Domain) : Float :=
  if d.lo > 0 then positive (max d.lo d.minimum) d.hi
  else if d.hi < 0 then -positive (max (-d.hi) d.minimum) (-d.lo)
  else if d.hi == 0 then d.hi else 0

private def native (d : Domain) (x : Float) : Nat :=
  if d.m == 52 then x.toBits.toNat else x.toFloat32.toBits.toNat

private def real (d : Domain) (n : Nat) : Float :=
  if d.m == 52 then Float.ofBits n.toUInt64 else (Float32.ofBits n.toUInt32).toFloat

private def up (d : Domain) (x : Float) : Float :=
  if d.m == 52 && x.toBits == sign then 0
  else if x == 0 then d.tiny
  else real d (if x < 0 then native d x - 1 else native d x + 1)

private def flip : Random Bool := do return (← word) >= sign

-- Lemire-style multiply-high with the same second-word carry as the reference.
private def between (a b : Nat) : Random Nat := do
  let n := b-a+1
  let x := (← word).toNat * n
  if x % 2^64 > 2^64 - n then
    return a + ((x + (((← word).toNat * n) >>> 64)) >>> 64)
  return a + (x >>> 64)

private def pick (d : Domain) (xs : Array Float) : Random (Option Float) := do
  let mut pool : Array Float := #[]
  for x in xs do
    if valid d x && !(pool.any fun y => y.toBits == x.toBits) then pool := pool.push x
  if pool.isEmpty then return none
  return pool[← index pool.size]?

private inductive Mode where
  | band (lo hi : Float)
  | integral (half : Bool)
  | nearOne
  | power

private def magnitudeChoice (d : Domain) (a b : Float) (mode : Mode) : Random (Option Float) := do
  let m := d.m
  match mode with
  | .band l h =>
    let lo := (max a l).toBits.toNat
    let hi := (min b h).toBits.toNat
    if lo > hi then return none
    let base := (← between (lo >>> 52) (hi >>> 52)) <<< 52
    return some (Float.ofBits (← between (max lo base) (min hi (base+mask))).toUInt64)
  | .integral half =>
    let shift : Float := if half then 0.5 else 0
    let l := max (a-shift).ceil (if half then 0 else 1)
    let h := min (b-shift).floor (Float.ofNat (if half then 2^m-1 else 2^(m+1)))
    if l > h then return none
    let lo := l.toUInt64.toNat
    let hi := h.toUInt64.toNat
    let k := width lo + (← index (width hi - width lo + 1))
    let n ← between (max lo (2^k / 2)) (min hi (2^k - 1))
    return some (Float.ofNat n + shift)
  | .nearOne =>
    let one := native d 1
    let span := 2^(m-1-(← index m))
    let sides := [(one,one+span-1),(one-2*span+1,one-1)]
    for (x,y) in (if ← flip then sides.reverse else sides) do
      let lo := max x (native d a)
      let hi := min y (native d (min b d.maximum))
      if lo <= hi then return some (real d (← between lo hi))
    return none
  | .power =>
    let lo := native d a
    let hi := native d (min b d.maximum)
    let first := max 1 ((lo + 2^m - 1) >>> m)
    if first > hi >>> m then return none
    let v := (← between first (hi >>> m)) <<< m
    return some (real d (if (← flip) && v > lo then v-1 else v))

private def signed (d : Domain) (mode : Mode) : Random (Option Float) := do
  let first ← flip
  for neg in [first,!first] do
    let a := max d.minimum (if neg then -d.hi else d.lo)
    let b := min largest (if neg then -d.lo else d.hi)
    if a <= b then
      if let some x ← magnitudeChoice d a b mode then
        return some (if neg then -x else x)
  return none

private def category (d : Domain) (i : Nat) : Random (Option Float) := do
  let a := d.lo
  let b := d.hi
  let pow := (1 : Float).scaleB
  let prev := fun (x : Float) => Float.ofBits (x.toBits-1)
  match i with
  | 0 => pick d #[a,b,up d a,a+1,b-1,-up d (-b)]
  | 1 => signed d (.band d.normal (prev 0.1))
  | 2 => signed d (.band d.tiny (d.normal-d.tiny))
  | 3 => signed d .nearOne
  | 4 | 5 => signed d (.integral (i == 5))
  | 6 => signed d (.band (pow d.e) d.maximum)
  | 7 | 8 =>
    let k := (if i == 7 then 1+d.e else 1-d.e) / 2
    signed d (.band (pow (if i == 7 then k-1 else k-2)) (prev (pow (k+1))))
  | 10 => pick d #[inf,-inf]
  | 11 => pick d #[d.maximum,-d.maximum]
  | 12 =>
    let limit := Float.ofNat (2^(d.m+1))
    pick d #[limit,-limit]
  | 13 => pick d #[0,Float.ofBits sign]
  | 14 => signed d .power
  | 15 =>
    let decimal ← flip
    let odd : Random Nat := do return 2*(← between 1 500)+1
    let q ← if decimal then (do return 10^(1+(← index 8))) else odd
    let n ← between 1 (if decimal then 100*q else 300)
    let n := if n % (if decimal then 5 else q) == 0 then n+1 else n
    let v := Float.ofNat n / Float.ofNat q
    let x := if ← flip then -v else v
    if valid d x then return some x
    if valid d (-x) then return some (-x)
    if (b-a).isFinite then
      let den ← odd
      return some (a+(b-a)*(Float.ofNat (← between 1 (den-1)) / Float.ofNat den))
    return none
  | _ => return none

-- Lean's Float.toBits canonicalizes NaNs, so the sampler and tape keep the
-- IEEE payload as an integer through projection and standalone replay.
private def sample (d : Domain) (ws : Array Float) : Random UInt64 := do
  let u ← unitFloat
  let mut cut := 0.0
  for w in ws, i in [:ws.size] do
    cut := cut+w
    if u < cut then
      if i == 9 && d.allowNaN then
        let s := if ← flip then sign else 0
        let payload ← if ← flip then pure (2^51) else between 1 mask
        return s ||| inf.toBits ||| payload.toUInt64
      if let some x ← category d i then
        if valid d x then return x.toBits
      break
  if ← flip then
    if let some x ← signed d (.band d.minimum largest) then return x.toBits
  let t ← unitFloat
  let x := max d.lo (-largest)*(1-t) + min d.hi largest*t
  return (if valid d x then x else simplest d).toBits

def project (d : Domain) (x : Float) : Float := Id.run do
  if d.m == 52 || !x.isFinite then return x
  let small := x.toFloat32.toFloat
  if small.isFinite then return small
  let a := max d.lo (-d.maximum)
  let b := min d.hi d.maximum
  return (a+(b-a)*(Float.ofNat (x.toBits.toNat &&& mask) / Float.ofNat mask)).toFloat32.toFloat

def drawBits (d : Domain) : Gen UInt64 := Gen.ofRun fun ref => do
  let s ← ref.get
  let mut rng := s.rng
  let mut x := (simplest d).toBits
  if let some tape := s.available then
    match tape[s.nodes.size]? with
    | some (.floating bits) =>
      let y := Float.ofBits bits
      if valid d y then x := bits else if rng.isNone then throw .overrun
    | _ => if rng.isNone then throw .overrun
  else if let some stream := rng then
    let (y,r) := (sample d stream.floatWeights).run stream.root
    x := y
    rng := some {stream with root := r}
  ref.set {s with rng, nodes := s.nodes.push (.floating x d.lo d.hi d.minimum)}
  let raw := Float.ofBits x
  return if raw.isFinite then (project d raw).toBits else x

end Hegel.Internal.Floats

namespace Hegel.Gen
open Internal.Floats

/-- Binary64 choice projected to the requested width. Nonfinite payloads stay intact. -/
def floatBits (lo := -inf) (hi := inf) (width := 64) : Gen UInt64 :=
  match domain width lo hi with
  | some d => withSpan "raw.float" (drawBits d)
  | none => invalid "Gen.float: invalid width or bounds"

def floatWidth (lo := -inf) (hi := inf) (width := 64) : Gen Float :=
  Float.ofBits <$> floatBits lo hi width

-- FloatConfig and its empty-range check are retained from alok/hegel-lean 541e32b5.

structure FloatConfig where
  min : Float := -1 / 0
  max : Float := 1 / 0
  allowNaN : Bool := true
  allowInfinity : Bool := true
  excludeMin : Bool := false
  excludeMax : Bool := false

/-- The adjacent representable value in the given width (32 or 64), toward `+∞` or `-∞`.
Infinities and NaN are returned unchanged. -/
private def floatStep (width : Nat) (up : Bool) (x : Float) : Float :=
  if x.isNaN || x.isInf then x
  else if width == 32 then
    let f := x.toFloat32
    let bits := f.toBits
    let next := if f == 0 then (if up then 1 else 0x80000001)
      else if (f > 0) == up then bits + 1 else bits - 1
    (Float32.ofBits next).toFloat
  else
    let bits := x.toBits
    let next := if x == 0 then (if up then 1 else 0x8000000000000001)
      else if (x > 0) == up then bits + 1 else bits - 1
    Float.ofBits next

/-- Reject bounds that leave no permitted value before the engine sees them. The engine
orders `-0.0` before `+0.0`, and an exclusive bound steps to the adjacent value in the
requested width. libhegel 0.43.1 aborts with an internal error ("no valid float for this
choice") on `[+0.0, -0.0]` and on infinity-only ranges with infinities disallowed. -/
def FloatConfig.emptyReason? (c : FloatConfig) (width : Nat := 64) : Option String :=
  if c.min.isNaN || c.max.isNaN then none -- the engine reports NaN bounds itself
  else
    let lo := if c.excludeMin then floatStep width true c.min else c.min
    let hi := if c.excludeMax then floatStep width false c.max else c.max
    let reversed := lo > hi || (lo == 0 && hi == 0 && lo.toBits == 0 && hi.toBits != 0)
    if reversed then
      some "floating-point bounds leave no permitted values"
    else if !c.allowNaN && !c.allowInfinity && (lo == 1 / 0 || hi == -1 / 0) then
      some "floating-point bounds admit only infinities, which are disallowed"
    else none


def float (config : FloatConfig := {}) : Gen Float :=
  match config.emptyReason? with
  | some reason => invalid s!"Gen.float: {reason}"
  | none =>
    let lo := if config.excludeMin then floatStep 64 true config.min else config.min
    let hi := if config.excludeMax then floatStep 64 false config.max else config.max
    let limit := Float.ofBits 0x7fefffffffffffff
    let lo := if config.allowInfinity then lo else max lo (-limit)
    let hi := if config.allowInfinity then hi else min hi limit
    match domain 64 lo hi with
    | none => invalid "Gen.float: invalid bounds"
    | some d => Float.ofBits <$> withSpan "raw.float" (drawBits {d with allowNaN := config.allowNaN, allowInfinity := config.allowInfinity})

end Hegel.Gen
