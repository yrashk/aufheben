import Hegel.Tape

/- Ordered reduction of a single bounded array of nonnegative integers.
   Passes follow the shared portable list algorithm in the TypeScript port. -/
namespace Hegel.Internal.ListShrink

abbrev Row := Array Nat

structure Shape where
  lo : Nat
  hi : Nat
  bound : Nat
  initial : Row
  deriving Inhabited

-- Require exactly one choice per element and a common integer interval.
def recognize (bounds : Option (Nat × Nat × Nat)) (nodes : Array Node) : Option Shape := do
  let (lo,hi,stop) ← bounds
  guard (stop == nodes.size && (lo < hi || lo == 2 && hi == 2))
  let fixed := lo == hi
  let .integer _ 0 bound ← nodes[1]? | none
  let mut xs := #[]
  for i in [:nodes.size] do
    if !fixed && i%2 == 0 then
      let .continuation b _ forced := nodes[i]! | none
      guard (b == (i+1 < nodes.size) && forced == (i/2 < lo || i/2 == hi))
    else
      let .integer x 0 high := nodes[i]! | none
      guard (high == bound)
      xs := xs.push x.toNat
  guard (if fixed then xs.size == 2 else nodes.size == 2*xs.size+1)
  return ⟨lo,hi,bound.toNat,xs⟩

private structure State extends Shape where
  root : Root
  test : Tape → Bool → IO Bool
  best : Row
  checkpoint : Row
  changed : Std.HashSet Nat := ∅
  seen : Std.HashMap Row Bool
  exhausted : Std.HashSet Tape := ∅
  improvements : Nat := 0

private abbrev M := StateT State IO

private def tape (s : State) (xs : Row) : Tape := Id.run do
  if s.lo == s.hi then return xs.map fun x => .integer (Int.ofNat x)
  let mut ts := #[]
  for x in xs do ts := (ts.push (.boolean true)).push (.integer x)
  return ts.push (.boolean false)

private inductive Mode where
  | reduce | inspect | probe | continuation
  deriving BEq

private def attempt (xs : Row) (mode := Mode.reduce) : M Bool := do
  let s ← get
  if s.improvements >= 500 || xs.size < s.lo then return false
  let better := xs.size < s.best.size || xs.size == s.best.size && xs.toList < s.best.toList
  if !better && mode == .reduce then return false
  let eligible := better && mode != .inspect
  let fails ← match s.seen[xs]? with
    | some b => if mode == .continuation then s.test (tape s xs) eligible else pure b
    | none => do
      if mode == .probe then modify fun t => {t with root := (child.run s.root).2}
      s.test (tape s xs) eligible
  modify fun t => {t with seen := t.seen.insert xs fails}
  unless eligible && fails do return false
  let mut changed := s.changed
  if xs.size != s.checkpoint.size then changed := ∅
  else
    for i in [:xs.size] do
      if xs[i]! != s.checkpoint[i]! then changed := changed.insert i
  modify fun t => {t with best := xs, changed, improvements := t.improvements+1}
  return true

private def best : M Row := do return (← get).best
private def slot (i : Nat) : M Nat := do return (← best)[i]!

private def replace (i x : Nat) (mode := Mode.reduce) : M Bool := do
  let xs ← best
  if xs[i]! == x then return true
  if x > (← get).bound then return false
  attempt (xs.set! i x) mode

private partial def stable (pass : M Unit) : M Unit := do
  repeat
    let before ← best
    pass
    if before == (← best) then break

private partial def search (f : Nat → M Bool) : M Unit := do
  let mut k := 1
  while ← f k do k := if k < 5 then k+1 else 2*k
  if k <= 5 then return
  let mut a := k/2
  while k-a > 1 do
    let m := (a+k)/2
    if ← f m then a := m else k := m

private def offset : M Unit := do
  let s ← get
  let active := s.changed.toList.filter fun i => s.best[i]! > 0
  if active.length < 2 then return
  let cap := active.foldl (fun n i => min n s.best[i]!) s.bound
  search fun k => do
    if k > cap then return false
    attempt (active.foldl (fun xs i => xs.modify i (· - k)) s.best)
  modify fun t => {t with changed := ∅, checkpoint := t.best}

private partial def minimize (i : Nat) : M Unit := do
  let lower : Nat → M Bool := fun x => do
    if ← replace i x then
      offset
      return true
    return false
  discard <| lower 0
  discard <| lower 1
  let n ← slot i
  search fun k => do
    if k >= width n then return false
    lower (n % (2^(width n-k)))
  let x ← slot i
  if x > 255 then
    discard <| lower (x >>> (width x-8))
    discard <| lower (x % 256)
  while (← slot i) > 0 do
    let before ← slot i
    search fun k => lower (before >>> k)
    for d in [3,5,7,10] do
      let v ← slot i
      if v >= d then discard <| lower (v/d)
    let mut rest ← slot i
    for d in [2:1001] do
      if d*d > rest then break
      if rest%d == 0 then
        if d > 7 then discard <| lower ((← slot i)/d)
        while rest%d == 0 do rest := rest/d
    if rest > 7 then discard <| lower ((← slot i)/rest)
    for d in [10,2] do
      let v ← slot i
      let mut u := v
      while u > 0 && u%d == 0 do u := u/d
      if u > 1 && u < v then discard <| lower (v/u)
    for d in [2,1] do
      let base ← slot i
      search fun k => do
        if k*d > base then return false
        lower (base-k*d)
    if before == (← slot i) then break
  let base ← slot i
  let bits := width base
  if bits > 8 then
    let mut step := 1
    let mut k := 2
    while k < bits do
      if ← replace i (base >>> (bits-k)) then break
      if k >= 8 && (k &&& (k-1)) == 0 then step := k/2
      k := k+step

private def binary : M Unit := stable do
  for i in [:(← best).size] do minimize i

private def group (places : Array Nat) : M Unit := do
  let lower : Nat → M Bool := fun v => do
    let xs ← best
    attempt (places.foldl (fun ys i => ys.set! i v) xs)
  discard <| lower 0
  let v ← slot places[0]!
  search fun k => lower (v >>> k)
  for d in [2,1] do
    search fun k => do
      let x ← slot places[0]!
      if d*k > x then return false
      lower (x-k*d)

private def duplicates : M Unit := do
  if (← best).size < 2 then return
  discard <| attempt #[]
  stable do
    let snapshot ← best
    for x in snapshot.toList.eraseDups do
      if x == 0 then continue
      let places := (Array.range snapshot.size).filter (fun i => snapshot[i]! == x)
      if places.size < 2 then continue
      group places
      if 3 <= places.size && places.size <= 8 then
        for skip in places do
          let xs ← best
          if places.any (fun i => xs[i]! != x) then break
          group (places.filter (· != skip))

private def numeric : Value → Nat
  | .integer n => n.toNat
  | .boolean b => if b then 1 else 0
  | .floating _ | .clone _ | .bytes _ | .text _ | .rawText _ => 0

-- Decode shifted slots up to the first stop or the end of the proposal.
-- An interrupted path predicts strict prefixes but can itself recur.
private def raw (ts : Tape) : M Unit := do
  let s ← get
  let mut xs := #[]
  for i in [:ts.size] do
    if i%2 == 1 then xs := xs.push (numeric ts[i]!)
    else if numeric ts[i]! == 0 && xs.size >= s.lo then
      discard <| attempt xs
      return
  let mut path := (tape s xs).pop
  if ts.size%2 == 1 then path := path.push (.boolean true)
  for (seq,_) in s.seen do
    if (tape s seq).extract 0 path.size == path then return
  for old in s.exhausted do
    if old.size > path.size && old.extract 0 path.size == path then return
  modify fun t => {t with exhausted := t.exhausted.insert path}
  discard <| s.test path false

private def cut (xs : Array α) (i k : Nat) := xs.extract 0 i ++ xs.extract (i+k) xs.size

private def deleteSpans : M Unit := stable do
  let s ← get
  let mut previous := none
  for k in [:2*s.best.size] do
    let i := k/2
    let xs ← best
    if i >= xs.size then break
    let shorter := cut xs i 1
    if shorter.size >= s.lo then discard <| attempt shorter
    else if previous != some i then
      previous := some i
      raw (tape s shorter)

private def forced (s : State) (i : Nat) := i%2 == 0 && (i/2 < s.lo || i/2 == s.hi)

private def repeatCuts (ts : Tape) : M Unit := do
  let s ← get
  let mut cuts : Std.HashSet (Nat × Nat) := ∅
  for k in [4,3,2,1] do
    let mut last : Std.HashMap Tape Nat := ∅
    for i in [:ts.size+1-k] do
      let window := ts.extract i (i+k)
      let prev := last[window]?
      last := last.insert window i
      if let some j := prev then
        if i-j >= 2 && (Array.range k).all (fun x => forced s (j+x) == forced s (i+x)) then
          cuts := cuts.insert (j,i)
  for (a,b) in cuts.toList.mergeSort (fun p q => p.1 > q.1 || p.1 == q.1 && p.2 > q.2) do
    let current := tape s (← best)
    if b <= current.size then raw (cut current a (b-a))

private partial def chunks : M Unit := do
  let s ← get
  let ts := tape s s.best
  for k in [5,4,3,2,1] do
    for i in [:ts.size+1-k] do raw (cut ts i k)
  for d in [:min 8 (ts.size-1)] do
    let k := min 8 (ts.size-1) - d
    for j in [:ts.size-k] do
      let i := ts.size-k-1-j
      let shorter := cut ts i k
      raw shorter
      if i > 0 && numeric ts[i-1]! > 0 then
        raw (shorter.set! (i-1) (.integer (numeric ts[i-1]! - 1)))
  repeatCuts ts
  let slots := tape s (← best)
  let mut k := slots.size
  while k > 0 do
    let mut i := 0
    while i+k <= slots.size do
      if numeric slots[i]! == 0 then i := i+1
      else
        if !(Array.range k).any (fun j => forced s (i+j)) then
          let mut zeroed := slots
          for j in [i:i+k] do zeroed := zeroed.set! j (.integer 0)
          raw zeroed
        i := i+k
    k := k/2

private def two (i x j y : Nat) : M Bool := do
  attempt (((← best).set! i x).set! j y)

private def targets (x : Nat) : List Nat := if x > 1 then [0,x-1] else [0]

private def openTail (xs : Row) : M Unit := do
  let ts := tape (← get) xs
  for _ in [:3] do raw (ts.set! (ts.size-1) (.boolean true))

-- Transfer mass towards the right, retaining the sum when possible.
private partial def transfer : M Unit := stable do
  let s ← get
  let n := s.best.size
  for gap in [1:min 8 n] do
    for off in [:n-gap] do
      let j := n-1-off
      let i := j-gap
      let total := (← slot i)+(← slot j)
      if total <= s.bound then
        if ← two i 0 j total then continue
      let mut left := 0
      let mut right ← slot i
      while right-left > 1 do
        let mid := (left+right)/2
        if total-mid <= s.bound then
          if ← two i mid j (total-mid) then
            right := mid
            continue
        left := mid

private def neighbor (i v : Nat) : M Unit := do
  let s ← get
  let j := i+1
  if j >= s.best.size then return
  let b := s.best[j]!
  if s.lo == s.hi then discard <| two i v j b
  for k in [1,2,4] do
    if b+k <= s.bound then
      if ← two i v j (b+k) then return
  for d in [:8] do
    let k := 2^d
    if k > s.bound then break
    discard <| two i v j (k-1)
    discard <| two i v j k
  discard <| two i v j s.bound

private def coordinated : M Unit := do
  let s ← get
  let n := s.best.size
  for i in [:n] do
    for j in [i+1:min n (i+4)] do
      let x ← slot i
      let y ← slot j
      search fun k => do
        if k > min x y then return false
        two i (x-k) j (y-k)
  if n < s.hi then
    if ← attempt (← best).pop then return
  -- Gaps count continuation bits as well as integer choices.
  for gap in (if s.lo == s.hi then [2] else [1,2,3]) do
    for i in [:n] do
      if gap == 1 then
        if ← attempt ((← best).extract 0 i) then return
      let a ← slot i
      if a == 0 then continue
      for v in targets a do
        if gap == 2 then neighbor i v
        else
          let xs := (← best).set! i v
          if gap == 1 then discard <| attempt xs
          let size := i + (if gap == 1 then 1 else 2)
          if size < n then
            if ← attempt (xs.extract 0 size) then return
          if size == n && n < s.hi then openTail xs

private def lowerTogether : M Unit := do
  let s ← get
  if s.best.isEmpty then return
  if s.best.size >= 2 then
    if s.lo == s.hi || s.best.foldl (· + ·) 0 > s.bound then return ← coordinated
    if s.best.size < s.hi then discard <| attempt (← best).pop
  for k in [1:(← best).size] do
    let xs ← best
    if k >= xs.size then break
    discard <| attempt (xs.extract 0 k)
  for x in targets (← best).back! do
    let xs ← best
    let lowered := xs.set! (xs.size-1) x
    discard <| attempt lowered
    if xs.size < s.hi then openTail lowered

private partial def bisect : M Unit := stable do
  for i in [:(← best).size] do
    let mut a := 0
    let mut b ← slot i
    while b-a > 1 do
      let mid := (a+b)/2
      if ← replace i mid then b := mid else a := mid

private def extend : M Unit := do
  let s ← get
  if s.best.isEmpty || s.best.size == s.hi then return
  let (stream,next) := child.run s.root
  modify fun t => {t with root := next}
  let mut r := stream.root
  let mut xs := s.best
  let p := 1 - 1 / (2 + min 5 (Float.ofNat (s.hi-s.lo)/2))
  for _ in [:8] do
    let (x,r') := (integer stream 0 s.bound).run r
    r := r'
    xs := xs.push x.toNat
    let mut stop := xs.size == s.hi
    unless stop do
      let (w,r') := word.run r
      r := r'
      stop := w.toNat%256 < max 1 (min 255 (magnitude (256*(1-p))))
    if stop then
      discard <| attempt xs .continuation
      return
  let ts := tape s xs
  discard <| s.test (ts.set! (ts.size-1) (.boolean true)) false

private def zero : M Unit := do
  for i in [:(← best).size] do discard <| replace i 0

private def simplify : M Unit := do
  let s ← get
  if s.lo == s.hi then zero
  else
    if s.lo > 0 then discard <| attempt (Array.replicate s.lo 0)
    stable zero

private def reorder : M Unit := do
  let s ← get
  if s.best.size < 2 then return
  discard <| attempt (s.best.qsort (· < ·))

-- Promoting a successful sort should leave the following probes in place.
private def fixedProbes : M Unit := do
  zero
  let tail ← slot 1
  let t ← get
  if t.improvements < 500 && !t.seen.toList.any (fun e => e.1[0]! == tail) then
    for _ in [:2] do discard <| t.test #[.integer tail] false

private def neighbors : M Unit := do
  let s ← get
  for i in [:s.best.size] do
    discard <| replace i ((← slot i)+1) .probe
    discard <| replace i s.bound .probe
  extend
  for i in [:(← best).size] do
    for d in [1:6] do
      let v ← slot i
      discard <| replace i (v+d) .inspect
      if v >= d then discard <| replace i (v-d) .inspect

private partial def sweep : M Tape := do
  let s ← get
  for i in [:s.best.size] do
    if (← slot i) <= 10 then discard <| replace i 0 .inspect
  -- Fixed pairs have no continuation flags or variable-length deletion passes.
  let mut passes : Array (M Unit) := #[]
  if s.lo == s.hi then discard <| attempt #[0,0]
  else passes := passes.push deleteSpans
  passes := passes ++ #[duplicates, simplify, reorder]
  if s.lo == s.hi then passes := passes.push fixedProbes
  else
    passes := passes.push (do if (← best).size > 1 then chunks)
  passes := passes ++ #[binary, bisect, offset, transfer, lowerTogether, neighbors]
  repeat
    -- Preserve the previous sweep's order within each class of progress.
    let mut shorter := #[]
    let mut improved := #[]
    let mut idle := #[]
    for pass in passes do
      let before ← best
      pass
      let after ← best
      if after.size < before.size then shorter := shorter.push pass
      else if after != before then improved := improved.push pass
      else idle := idle.push pass
    if shorter.isEmpty && improved.isEmpty then return tape s (← best)
    passes := shorter ++ improved ++ idle

def reduce (shape : Shape) (root : Root) (test : Tape → Bool → IO Bool) : IO Tape := do
  let xs := shape.initial
  let (result,_) ← sweep.run {
    toShape := shape, root, test, best := xs, checkpoint := xs,
    seen := (∅ : Std.HashMap Row Bool).insert xs true}
  return result

end Hegel.Internal.ListShrink
