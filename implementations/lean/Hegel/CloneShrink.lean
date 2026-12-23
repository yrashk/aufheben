import Hegel.Tape

/- Ordered stream passes follow the independently executable Julia port.
   Work in signed distances from the nearest legal zero, so even intervals
   far outside the machine word range retain exact integer ordering. -/
namespace Hegel.Internal.CloneShrink

private abbrev Row := Array Int
private abbrev Probe := Row → Nat → Bool → IO Bool

private structure State where
  best : Row
  checkpoint : Row
  changed : Std.HashSet Nat := ∅
  seen : Std.HashMap Row Bool
  lo : Int
  hi : Int
  second : Int
  origin : Int
  direction : Int
  depth : Nat
  probe : Probe

private abbrev M := StateT State IO

private def rank (x : Int) := 2*x.natAbs - (if x > 0 then 1 else 0)
private def best : M Row := do return (← get).best
private def slot (i : Nat) : M Int := do return (← best)[i]!
private def upper (s : State) (i : Nat) := if i == 0 then s.hi else s.second
private def restore (s : State) (xs : Row) := xs.map fun x => s.origin + s.direction*x

private inductive Mode where
  | reduce | inspect | probe | continuation
  deriving BEq

private def attempt (xs : Row) (mode := Mode.reduce) : M Bool := do
  let s ← get
  for i in [:xs.size] do
    if xs[i]! < s.lo || xs[i]! > upper s i then return false
  let lower := (xs.map rank).toList < (s.best.map rank).toList
  if !lower && mode == .reduce then return false
  let eligible := lower && mode != .inspect
  let failed ← match s.seen[xs]? with
    | some b => if mode == .continuation then s.probe (restore s xs) s.depth eligible else pure b
    | none => s.probe (restore s xs) s.depth eligible
  modify fun t => {t with seen := t.seen.insert xs failed}
  unless eligible && failed do return false
  let mut changed := s.changed
  for i in [:xs.size] do
    if xs[i]! != s.checkpoint[i]! then changed := changed.insert i
  modify fun t => {t with best := xs, changed}
  return true

private def replace (i : Nat) (v : Int) (mode := Mode.reduce) : M Bool := do
  let xs ← best
  if xs[i]! == v then return true
  attempt (xs.set! i v) mode

private def position (s : State) (x : Int) : Nat :=
  let paired := (min (-s.lo) s.hi).toNat
  if x.natAbs <= paired then rank x else x.natAbs + paired

private def valueAt (s : State) (j : Nat) : Int :=
  let paired := (min (-s.lo) s.hi).toNat
  if j <= 2*paired then
    if j%2 == 1 then Int.ofNat ((j+1)/2) else -Int.ofNat (j/2)
  else if s.hi > -s.lo || s.lo == 0 then Int.ofNat (j-paired) else -Int.ofNat (j-paired)

private def neighbor (i : Nat) (delta anchor : Int) : M Unit := do
  let s ← get
  let j : Int := position s anchor + delta
  if 0 <= j && j <= upper s i - s.lo then discard <| replace i (valueAt s j.toNat) .probe

private partial def stable (pass : M Unit) : M Unit := do
  repeat
    let before ← best
    pass
    if before == (← best) then break

private partial def schedule (passes : Array (M Unit)) : M Unit := do
  let mut improved := #[]
  let mut idle := #[]
  for pass in passes do
    let before ← best
    pass
    if before == (← best) then idle := idle.push pass else improved := improved.push pass
  unless improved.isEmpty do schedule (improved ++ idle)

private partial def search (f : Nat → M Bool) : M Unit := do
  let mut k := 1
  while ← f k do k := if k < 5 then k+1 else 2*k
  if k <= 5 then return
  let mut a := k/2
  while k-a > 1 do
    let mid := (a+k)/2
    if ← f mid then a := mid else k := mid

private def offset : M Unit := do
  let s ← get
  if s.changed.size < 2 || s.best.contains 0 then return
  let distance := min s.best[0]!.natAbs s.best[1]!.natAbs
  for factor in (if s.lo < 0 then [1,-1] else [1] : List Int) do
    search fun k => do
      if k > distance then return false
      attempt (s.best.map fun x => factor*(x-x.sign*k))
  modify fun t => {t with changed := ∅, checkpoint := t.best}

private def lower (i v : Nat) : M Bool := do
  if (← replace i v) || (v > 0 && (← replace i (-Int.ofNat v))) then
    offset
    return true
  return false

private partial def minimize (i : Nat) : M Unit := do
  let magnitude := fun (_ : Unit) => do return (← slot i).natAbs
  discard <| lower i 0
  discard <| lower i 1
  let initial ← magnitude ()
  search fun k => do
    if k >= width initial then return false
    lower i (initial % (2^(width initial-k)))
  let x ← magnitude ()
  if x > 255 then
    discard <| lower i (x >>> (width x-8))
    discard <| lower i (x%256)
  while (← magnitude ()) > 0 do
    let before ← magnitude ()
    search fun k => lower i (before >>> k)
    for d in [3,5,7,10] do
      if (← magnitude ()) >= d then discard <| lower i ((← magnitude ())/d)
    let mut n ← magnitude ()
    for d in [2:1001] do
      if d*d > n then break
      if n%d == 0 then
        if d > 7 then discard <| lower i ((← magnitude ())/d)
        while n%d == 0 do n := n/d
    if n > 7 then discard <| lower i ((← magnitude ())/n)
    for radix in [10,2] do
      let v ← magnitude ()
      let mut power := radix
      while power < v && v%power == 0 do
        if (v/power)%radix != 0 then
          discard <| lower i power
          break
        power := power*radix
    for step in [2,1] do
      let base ← magnitude ()
      search fun k => do
        if k*step > base then return false
        lower i (base-k*step)
    if (← magnitude ()) == before then break
  let distance ← magnitude ()
  let bits := width distance
  let mut keep := 2
  let mut step := 1
  while bits > 8 && keep < bits do
    let v := Int.ofNat (distance >>> (bits-keep))
    if ← replace i (if (← slot i) < 0 then -v else v) then break
    if keep >= 8 && keep &&& (keep-1) == 0 then step := keep/2
    keep := keep+step

private def binary : M Unit := stable do
  for i in [:(← best).size] do minimize i

private def bisect : M Unit := stable do
  for i in [:(← best).size] do
    let mut a : Int := 0
    let x ← slot i
    let mut b := if (← get).direction < 0 then 0 else x
    while b-a > 1 do
      let mid := (a+b)/2
      if ← replace i mid then b := mid else a := mid

private def shorten : M Unit := do
  for i in [:(← best).size] do
    neighbor i 1 (← slot i)
    let s ← get
    discard <| replace i (valueAt s (upper s i-s.lo).toNat) .probe

private def mutate : M Unit := do
  let base ← best
  for i in [:base.size] do
    for k in [1:6] do
      neighbor i k base[i]!
      neighbor i (-Int.ofNat k) base[i]!

-- Deletion attempts are interrupted, so they never enter the complete-tape cache.
private def deletes (level : Nat) : M Unit := do
  if level > 0 then
    for _ in [:9] do discard <| (← get).probe #[] level false

private def individual : M Unit := do
  bisect
  let x ← slot 0
  if x != 0 then discard <| replace 0 (x-x.sign) .inspect

private def scalar : M Unit := do
  let depth := (← get).depth
  let trivial : M Unit := do discard <| replace 0 0
  let sign : M Unit := do
    let x ← slot 0
    if x < 0 then discard <| replace 0 (-x)
  schedule #[trivial, deletes depth, sign, binary, bisect, individual, shorten, mutate]

private def groups : M Unit := stable do
  if (← slot 0) != (← slot 1) || (← slot 0) == 0 then return
  discard <| attempt #[0,0]
  let x ← slot 0
  let d : Int := if x < 0 then -1 else 1
  search fun k => do
    let v := d * Int.ofNat (x.natAbs >>> k)
    attempt #[v,v]
  for step in [2,1] do
    if (← slot 0) != 0 then
      search fun k => do
        let v := (← slot 0) - d*k*step
        attempt #[v,v]

private def trivial : M Unit := stable do
  discard <| replace 0 0
  discard <| replace 1 0

private def reorder : M Unit := do
  let s ← get
  let x := s.best[0]!
  let y := s.best[1]!
  if rank y >= rank x then return
  if x <= s.second then discard <| attempt #[y,x]
  else
    for _ in [:2] do
      if ← attempt #[y,min 1 s.second] .continuation then break

private def cuts : M Unit := do
  let s ← get
  let cut := fun (xs : Row) => do
    let xs := if !xs.isEmpty && xs[0]! > s.hi then #[min 1 s.hi] else xs
    discard <| s.probe (restore s xs) s.depth false
  cut #[]
  cut #[s.best[1]!]
  cut #[s.best[0]!]
  for k in [:8] do cut (s.best.extract (8-k) 2)

private def signs : M Unit := do
  for i in [:2] do
    discard <| replace i 0
    let x ← slot i
    if x < 0 then discard <| replace i (-x)

private def transfer : M Unit := stable do
  let x ← slot 0
  let y ← slot 1
  if x == 0 || (← attempt #[0,x+y]) then return
  let mut a := 0
  let mut b := x.natAbs
  while b-a > 1 do
    let mid := (a+b)/2
    let v := x.sign * mid
    if ← attempt #[v,x+y-v] then b := mid else a := mid

private def together : M Unit := do
  let x ← slot 0
  let y ← slot 1
  let d : Int := if x < 0 then 1 else -1
  search fun k => do
    if k > x.natAbs then return false
    attempt #[x+d*k,y+d*k]

private def bump : M Unit := do
  let s ← get
  let x := s.best[0]!
  let y := s.best[1]!
  let j := position s x
  if j == 0 then return
  if x < 0 then discard <| attempt #[-x,-y]
  let cap := (s.second-s.lo).toNat
  for v in [0,valueAt s (j-1)].eraseDups do
    discard <| attempt #[v,y]
    discard <| attempt #[v,0]
    let mut moved := false
    for d in [1,2,4] do
      let k := position s y + d
      if k <= cap && (← attempt #[v,valueAt s k]) then
        moved := true
        break
    if moved then continue
    for k in [1,2,4,8,16,32,64,128] do
      if k > cap then break
      discard <| attempt #[v,valueAt s (k-1)]
      discard <| attempt #[v,valueAt s k]
    discard <| attempt #[v,valueAt s cap]

private partial def visit (level : Nat) : M Unit := do
  let s ← get
  if level == s.depth then
    if s.best.size == 1 then scalar
    else
      let zero : M Unit := do
        discard <| attempt #[0,0]
        trivial
      schedule #[groups,trivial,reorder,cuts,zero,signs,binary,bisect,offset,
                 transfer,together,bump,shorten,mutate]
  else
    let emptyChild : M Unit := do discard <| s.probe #[] (level+1) false
    schedule #[deletes level, emptyChild, stable (visit (level+1))]

private structure Leaf where
  value : Int
  lo : Int
  hi : Int
  deriving Inhabited

private def leaf (n : Node) : Option Leaf :=
  match n with
  | .integer x lo hi => some ⟨x,lo,hi⟩
  | _ => none

private def reduceLeaf (xs : Array Leaf) (depth : Nat) (probe : Probe) (child := false) : IO Row := do
  let a := xs[0]!.lo
  let b := xs[0]!.hi
  let origin := min b (max a 0)
  let direction : Int := if b < 0 then -1 else 1
  let lo := if b < 0 then 0 else a-origin
  let hi := if b < 0 then b-a else b-origin
  let second := if xs.size == 2 && origin == 0 then xs[1]!.hi else hi
  let initial := xs.map fun n => direction*(n.value-origin)
  let s : State := {best := initial, checkpoint := initial, seen := (∅ : Std.HashMap Row Bool).insert initial true,
                    lo, hi, second, origin, direction, depth, probe}
  let (_,final) ← (visit (if child then depth else 0)).run s
  return restore final final.best

private def wrap (xs : Row) : Value :=
  .clone (encodeRecords (xs.map Value.integer)).data

private def chain (xs : Row) (depth : Nat) : Tape := Id.run do
  let mut values := xs.map Value.integer
  for _ in [:depth] do values := #[.clone (encodeRecords values).data]
  return values

private abbrev Test := Tape → Bool → IO Bool

-- Sibling positions follow creation order even if the callback reads them
-- in reverse. Cache only complete pairs, never a missing child.
private partial def siblings (xs : Array Leaf) (test : Test) : IO Tape := do
  let initial := xs.map (·.value)
  let current ← IO.mkRef initial
  let outcomes ← IO.mkRef ((∅ : Std.HashMap Row Bool).insert initial true)
  let records := fun (pair : Row) => pair.map (fun x => wrap #[x])
  let structural := fun (first : Bool) => do
    let pair ← current.get
    let a := pair[0]!
    let b := pair[1]!
    let mut donor := b
    if first then
      let lo := xs[0]!.lo
      let hi := xs[0]!.hi
      if b < lo || b > hi then
        donor := min hi (max 0 lo)
        let source := min xs[1]!.hi (max 0 xs[1]!.lo)
        if b != source then
          if donor < hi then donor := donor+1
          else if hi > lo then donor := donor-1
    unless (← outcomes.get).toList.any (fun (row,_) => row[0]! == donor) do
      for _ in [:2] do discard <| test (records #[b]) false
    let empty := wrap #[]
    if a == b then discard <| test #[empty,empty] false
    discard <| test #[empty,empty] false
    discard <| test #[empty,wrap #[b]] false
    discard <| test #[wrap #[a],empty] false
  let descend : IO Unit := do
    for i in [:2] do
      let pair ← current.get
      let probe : Probe := fun values _ eligible => do
        if values.isEmpty then return ← test ((records pair).set! i (wrap #[])) false
        let proposed := pair.set! i values[0]!
        if let some b := (← outcomes.get)[proposed]? then return b
        let failed ← test (records proposed) eligible
        outcomes.modify fun table => table.insert proposed failed
        return failed
      let x := {xs[i]! with value := pair[i]!}
      let result ← reduceLeaf #[x] 1 probe true
      current.set (pair.set! i result[0]!)
  structural true
  repeat
    let before ← current.get
    descend
    if before == (← current.get) then break
  if initial != (← current.get) then
    descend
    structural false
  return records (← current.get)

/-- Reduce a scalar or pair below a chain of clones, or two scalar siblings.
    Other graphs keep the verified original tape. -/
def reduce (nodes : Array Node) (test : Test) : IO Tape := do
  let original := nodes.map Node.value
  if let #[.clone #[a] .., .clone #[b] ..] := nodes then
    if let some xs := #[a,b].mapM leaf then return ← siblings xs test
  let mut inner := nodes
  let mut depth := 0
  for _ in [:100] do
    let #[.clone children ..] := inner | break
    inner := children
    depth := depth+1
  if depth == 0 || inner.isEmpty || inner.size > 2 then return original
  let some xs := inner.mapM leaf | return original
  if xs.size == 2 && !(xs[0]!.lo == 0 && xs[1]!.lo == 0) &&
      (xs[0]!.lo != xs[1]!.lo || xs[0]!.hi != xs[1]!.hi) then return original
  let probe : Probe := fun row level eligible => test (chain row level) eligible
  return chain (← reduceLeaf xs depth probe) depth

end Hegel.Internal.CloneShrink
