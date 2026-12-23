import Hegel.Stream

namespace Hegel.Internal.Counted

abbrev Row := Array Nat
private def zeros (k : Nat) : Row := #[k] ++ Array.replicate k 0
private def limit (hi : Nat) (sized : Bool) (k : Nat) :=
  if sized then hi / max 1 k else hi

private structure Search where
  high : Nat
  sized : Bool
  root : IO.Ref Root
  best : IO.Ref Row
  known : IO.Ref (Std.HashSet Row)
  run : Row → Bool → IO Bool

-- An explicit continuation allowance consumes a child stream even if
-- the supplied prefix already fills the request.
private def Search.probe (s : Search) (xs : Row) (extra := 0) (accept := false) : IO Row := do
  let mut ys := xs
  if extra > 0 then
    let (stream,next) := child.run (← s.root.get)
    s.root.set next
    let mut r := stream.root
    for _ in [:min extra (xs[0]!+1-xs.size)] do
      let (x,t) := (integer stream 0 (limit s.high s.sized xs[0]!)).run r
      r := t
      ys := ys.push x.toNat
  if ← s.run ys accept then
    let best ← s.best.get
    if ys.size == ys[0]!+1 && ys.toList < best.toList then s.best.set ys
  return ys

private def Search.attempt (s : Search) (xs : Row) (accept := false) (extra := 0) : IO Unit := do
  if !(← s.known.get).contains xs then
    s.known.modify (·.insert xs)
    discard <| s.probe xs extra accept

private def many (s : Search) (original : Row) (bound : Nat) : IO Unit := do
  let size := original[0]!
  for i in [1:size+1] do s.attempt (original.set! i 0)
  let mut current := original
  -- Try groups of equal elements in first-occurrence order.
  for _ in [:size+1] do
    let before := current
    for x in before.toList.eraseDups do
      if x == 0 || current.toList.count x < 2 then continue
      if x == size then
        for k in [size/2,size-2,size-1] do
          s.attempt ((current.extract 0 (k+1)).map fun v => if v == size then k else v)
      if current.toList.tail.count x >= 2 then
        current := (current.map fun v => if v == x then 0 else v).set! 0 size
        s.attempt current true
    if before == current then break
  for i in [1:size+1] do
    current := current.set! i 0
    s.attempt current true

  -- Shorter counts, redistribution, then lowering and bumping elements.
  for i in [max 1 (size-8):size] do
    let xs := (zeros (size-1)).extract 0 (i+1)
    if !(← s.known.get).toList.any (fun t => t.extract 0 xs.size == xs) then s.attempt xs
  for k in [1,size-2^size.log2,size/2,size/3,size/5,size/7,size/10,size-2,size-1] do
    if k > 0 then s.attempt (zeros k)
  let mut halves := #[]
  let mut k := size/2
  for _ in [:size] do
    if k >= size then break
    halves := halves.push k
    s.attempt (zeros k)
    k := max (k+1) ((size+k)/2)
  for i in [1:min size 8] do
    for j in halves do
      if i <= j && size-j <= bound then s.attempt ((zeros j).set! i (size-j))
  for i in [1:min size 4] do
    for x in [2,4,3,7,8,bound] do
      if x <= bound then s.attempt ((zeros (size-1)).set! i x)

private def positive (s : Search) (initial : Row) : IO Unit := do
  let n := initial[0]!
  let hi := s.high
  let mut prior : Array Row := #[]
  for i in [1:n] do
    prior := prior.push (← s.probe ((initial.extract 0 (i+1)).set! 0 i) 0 true)
    if (← s.best.get)[0]! == i then break
    for _ in [:3] do prior := prior.push (← s.probe #[i] 16)
    if (← s.best.get)[0]! == i then break
  let original ← s.best.get
  let size := original[0]!
  let bound := limit hi s.sized size
  if size == 1 then
    s.known.modify (·.insert original)
    let x := original[1]!
    if x != 0 then discard <| s.probe #[1,0]
    if x > 1 && (← s.best.get)[1]! != 0 then
      if x != n then
        for _ in [:2] do discard <| s.probe #[x]
      discard <| s.probe #[1,1] 0 true
  else if size == 2 then
    let a := original[1]!
    let b := original[2]!
    let mut seen := (prior.filter (·[0]! == 1)).map (·[1]!)
    if a != 0 then discard <| s.probe #[2,0,b]
    if b != 0 then discard <| s.probe #[2,a,0]
    if a == 2 && !seen.contains 1 then
      seen := seen.push 1
      discard <| s.probe #[1,1]
    if a != 0 && b != 0 then discard <| s.probe #[2,0,0] 0 true
    for x in [0,1,2,4,3,7,8,bound] do
      if x <= bound && !seen.contains x then
        seen := seen.push x
        discard <| s.probe #[1,x]
    s.known.set {#[2,a,0],#[2,0,b]}
  else
    s.known.set (Std.HashSet.ofList (initial :: prior.toList))
    many s original bound
  let base ← s.best.get
  let start := if base == #[1,1] then 2 else 1
  let changed := original != base
  for _ in [:(if changed then 2 else 1)] do
    for k in [size+1,hi].eraseDups do
      if size < k && k <= hi then discard <| s.probe (base.set! 0 k) 16
    for i in [1:size+1] do
      for x in [start,bound] do if x <= bound then s.attempt ((zeros size).set! i x) false 16
    for _ in [:6] do
      for delta in [1:6] do
        let k := size+delta
        if k <= hi then
          if delta != 1 && k != hi && (k != n || changed) then
            discard <| s.probe (base.set! 0 k)
          if limit hi s.sized k != bound then
            for _ in [:5] do discard <| s.probe #[k] size
        if size >= 3 && delta < size then s.attempt (zeros (size-delta))
      for i in [1:size+1] do
        for x in [start:min (start+4) bound + 1] do s.attempt ((zeros size).set! i x)

def reduce (initial : Row) (hi : Nat) (sized : Bool) (parent : Root)
    (run : Row → Bool → IO Bool) : IO Row := do
  let n := initial[0]!
  let s : Search := ⟨hi,sized,← IO.mkRef parent,← IO.mkRef initial,← IO.mkRef ∅,run⟩
  if n > 10 then
    -- Inspect isolated zeroes without adopting them before the duplicate pass.
    for i in [:initial.size] do
      if 0 < initial[i]! && initial[i]! <= 10 then discard <| s.run (initial.set! i 0) false
    for x in initial.toList.eraseDups do
      if x == 0 || initial.toList.count x < 2 then continue
      if x == n then break
      discard <| s.probe ((← s.best.get).map fun y => if y == x then 0 else y) 0 true
  if n > 0 then discard <| s.probe #[0] 0 (n > 10)
  if (← s.best.get)[0]! == 0 then
    for _ in [:(if n > 10 then 2 else 1)] do
      if hi > 0 then discard <| s.probe #[1] 16
      if hi > 1 then discard <| s.probe #[hi] 16
      for _ in [:6] do
        for k in [2:min hi 6] do
          if k != n then discard <| s.probe #[k]
  else if hi <= 10 then positive s initial
  s.best.get

end Hegel.Internal.Counted
