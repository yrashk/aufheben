import Hegel.Stream

namespace Hegel.Internal.Shrink

structure State where
  origin : Int
  reflected : Bool
  coarse : Bool
  left : Nat
  right : Nat
  best : Nat
  neg : Bool
  seen : Std.HashMap Int Bool
  test : Int → Bool → IO Bool

abbrev M := StateT State IO

def restore (s : State) (n : Nat) (neg : Bool) : Int :=
  if neg || s.reflected then s.origin-n else s.origin+n

inductive Mode where
  | reduce | probe | inspect
  deriving BEq

def attempt (n : Nat) (negative := false) (mode := Mode.reduce) : M Bool := do
  let s ← get
  let neg := negative && n != 0
  if n > (if neg then s.left else s.right) then return false
  if n == s.best && neg == s.neg then return true
  let better := n < s.best || (n == s.best && !neg && s.neg)
  if !better && mode == .reduce then return false
  let x := restore s n neg
  let fails ← match s.seen[x]? with
    | some b => pure b
    | none => do
      let b ← s.test x (better && mode != .inspect && !(s.coarse && x == 0))
      modify fun t => { t with seen := t.seen.insert x b }
      pure b
  if better && mode != .inspect && fails then
    modify fun t => { t with best := n, neg }
    return true
  return false

def mag (n : Nat) : M Bool := do
  if ← attempt n then return true
  if n == 0 then return false
  attempt n true

inductive Search where
  | mask | shift | step (byAmount : Nat)

def candidate (kind : Search) (base k : Nat) : M Bool := do
  match kind with
  | .mask =>
    if k >= width base then return false
    mag (base % (2^(width base-k)))
  | .shift =>
    if k > width base then return false
    mag (base >>> k)
  | .step d =>
    if k*d > base then return false
    mag (base-k*d)

partial def search (kind : Search) : M Unit := do
  let base := (← get).best
  let mut k := 1
  while ← candidate kind base k do
    k := if k < 5 then k+1 else k*2
  if k > 5 then
    let mut a := k/2
    while k-a > 1 do
      let m := (a+k)/2
      if ← candidate kind base m then a := m else k := m

partial def minimize : M Unit := do
  discard <| mag 0
  discard <| mag 1
  search .mask
  let x := (← get).best
  if x > 255 then
    discard <| mag (x >>> (width x-8))
    discard <| mag (x % 256)
  while (← get).best > 0 do
    let before := (← get).best
    search .shift
    for d in [3,5,7,10] do
      let n := (← get).best
      if n >= d then discard <| mag (n/d)
    let mut n := (← get).best
    for d in [2:1001] do
      if d*d > n then break
      if n%d == 0 then
        if d > 7 then discard <| mag ((← get).best/d)
        while n%d == 0 do n := n/d
    if n > 7 then discard <| mag ((← get).best/n)
    for d in [10,2] do
      let mut v := (← get).best
      while v > 0 && v%d == 0 do v := v/d
      if v > 1 && v < (← get).best then discard <| mag ((← get).best/v)
    search (.step 2)
    search (.step 1)
    if before == (← get).best then break
  let bits := width (← get).best
  if bits > 8 then
    let mut step := 1
    let mut k := 2
    while k < bits do
      let s ← get
      if ← attempt (s.best >>> (bits-k)) s.neg then break
      if k >= 8 && (k &&& (k-1)) == 0 then step := k/2
      k := k+step

def neighbor (base : Nat) (neg : Bool) (delta : Int) : M Unit := do
  let s ← get
  let paired := min s.left s.right
  let rank := base + min base paired - (if base <= paired && !neg && base > 0 then 1 else 0)
  let pos := Int.ofNat rank + delta
  if pos < 0 || pos.toNat > s.left + s.right then return
  let j := pos.toNat
  if j > paired*2 then discard <| attempt (j-paired) (s.left >= s.right) .probe
  else discard <| attempt (j/2+j%2) (j%2 == 0) .probe

inductive Pass where
  | zero | sign | magnitude | bind | individual | shorten | mutate
  deriving BEq

partial def applyPass (p : Pass) : M Unit := do
  let s ← get
  let old := s.best
  match p with
  | .zero => discard <| attempt 0
  | .sign => if s.neg then discard <| attempt old
  | .magnitude => minimize
  | .bind | .individual =>
    if !s.neg && !s.reflected then
      let mut a := 0
      let mut b := old
      while b-a > 1 do
        let m := (a+b)/2
        if ← attempt m then b := m else a := m
    if p == .individual && old == (← get).best && old != 0 then
      discard <| attempt (old-1) s.neg .inspect
  | .shorten =>
    neighbor old s.neg 1
    discard <| attempt (max s.left s.right) (s.left >= s.right) .probe
  | .mutate =>
    for d in [1:6] do
      neighbor old s.neg d
      neighbor old s.neg (-Int.ofNat d)

private def same (a b : State) := a.best == b.best && a.neg == b.neg

partial def sweep : M Int := do
  let mut passes : Array Pass := #[.zero,.sign,.magnitude,.bind,.individual,.shorten,.mutate]
  repeat
    let mut active := #[]
    let mut idle := #[]
    for p in passes do
      let start ← get
      repeat
        let prev ← get
        applyPass p
        if p == .mutate || same prev (← get) then break
      if same start (← get) then idle := idle.push p else active := active.push p
    if active.isEmpty then
      let s ← get
      return restore s s.best s.neg
    passes := active ++ idle

def reduce (x lo hi : Int) (test : Int → Bool → IO Bool) : IO Int := do
  let origin := max lo (min hi 0)
  let reflected := hi < 0
  let (result,_) ← sweep.run {
    origin, reflected, test, coarse := lo == 0 && x <= 10
    left := if reflected then 0 else (origin-lo).toNat
    right := if reflected then (origin-lo).toNat else (hi-origin).toNat
    best := (x-origin).natAbs, neg := !reflected && x < origin
    seen := (∅ : Std.HashMap Int Bool).insert x true }
  return result

end Hegel.Internal.Shrink
