import Hegel.Gen

namespace Hegel.Gen
open Internal

-- The target uses the high half of a 64-bit product. A second word
-- matters only when the first low half can carry across the boundary.
private def uniformTarget (limit : Nat) : Random Nat := do
  let n := limit - 1
  let x := n * (← word).toNat
  if x % 2^64 > 2^64 - n then
    return 2 + (x + n * (← word).toNat / 2^64) / 2^64
  return 2 + x / 2^64

private def treeTarget (limit : Nat) : Gen Nat := withSpan "raw.int" <| ofRun fun ref => do
  let s ← ref.get
  let mut rng := s.rng
  let mut x := 2
  if let some tape := s.available then
    match tape[s.nodes.size]? with
    | some (.integer n) =>
      if 2 <= n && n <= limit then x := n.toNat
      else if rng.isSome then x := min 3 limit
      else throw .overrun
    | _ =>
      if rng.isNone then throw .overrun
      x := min 3 limit
  else if let some stream := rng then
    let (value, root) := (uniformTarget limit).run stream.root
    x := value
    rng := some {stream with root}
  ref.set {s with rng, nodes := s.nodes.push (.integer x 2 limit)}
  return x

-- A forced branch or stop occupies a slot even if that position
-- contains a stale choice or is absent from the recorded tape.
private def treeDecision (stop proposed forced : Bool) : Gen Bool :=
  withSpan "raw.bool" <| ofRun fun ref => do
    let s ← ref.get
    let mut value := false
    unless forced do
      if let some tape := s.available then
        match tape[s.nodes.size]? with
        | some (.boolean b) => value := b
        | _ =>
          if s.rng.isNone then throw .overrun
          value := true
      else value := s.rng.isSome && proposed
    let node : Node := if stop then .continuation value 0.5 forced else .boolean false 0
    ref.set {s with nodes := s.nodes.push node}
    return value

private def grow (x : Float) := (1 - 0.95) + 1.9 * x

-- Interpolate the transition level of the binary branching profile.
private def profile (depth : Nat) (goal tail : Float) : Nat × Float := Id.run do
  let mut low := (1 - tail) / (1 - 2 * tail)
  let mut boundary := 0
  for _ in [:depth] do
    if grow low >= goal then break
    low := grow low
    boundary := boundary + 1
  let middle := if grow low <= goal then 0.95 else if low >= goal then tail
    else tail + (0.95 - tail) * ((goal - low) / (grow low - low))
  return (boundary, middle)

private def retryNeeded (depth used : Nat) (goal : Float) : Bool := Id.run do
  if depth == 0 || 2 * used.toUInt64.toFloat >= goal then return false
  let mut reachable := 1.0
  for _ in [:depth+1] do
    reachable := grow reachable
    if goal <= 2 * reachable then return true
  return false

-- Returning none on leaf overflow keeps partial child spans available
-- for later mutation, without consuming an integer for the extra leaf.
private def treeLeaf (leaf : Gen α) (room : Nat) : Gen (Option (α × Nat)) := do
  if room == 0 then return none
  return some (← leaf, room-1)

private def subtree (leaf : Gen α) (branch : α → α → α)
    (boundary : Nat) (middle tail : Float) (level room : Nat) :
    Nat → Gen (Option (α × Nat))
  | 0 => do
    let _ ← treeDecision false false true
    treeLeaf leaf room
  | n+1 => do
    let p := if level < boundary then 0.95 else if level == boundary then middle else tail
    if ← bool p then
      withSpan "tree.pair" do
        let child := fun budget => withSpan "tree"
          (subtree leaf branch boundary middle tail (level+1) budget n)
        let some (left, rest) ← child room | return none
        let some (right, unused) ← child rest | return none
        return some (branch left right, unused)
    else treeLeaf leaf room

/-- Draw a binary tree with a shared leaf budget. The branch function
    combines values of its two children, drawn from left to right. -/
def binaryTree (depth leaves : Nat) (leaf : Gen α) (branch : α → α → α) : Gen α :=
  withSpan "tree" do
    if leaves == 0 || leaves >= 2^64 then invalid "invalid tree leaf limit"
    let mut target := 1
    if leaves >= 2 then
      if ← bool 0.75 then target ← treeTarget leaves
    let mut retries := 0
    for i in [:9] do
      let goal := (max 1 (target >>> i)).toUInt64.toFloat
      let tail := 1 / (3 + 2*i).toUInt64.toFloat
      let (boundary,middle) := profile depth goal tail
      let some (value,room) ← subtree leaf branch boundary middle tail 0 leaves depth | continue
      if ← treeDecision true (retryNeeded depth (leaves-room) goal) (retries >= 2) then
        retries := retries+1
      else return value
    throw .overrun

end Hegel.Gen
