import Hegel.Gen

namespace Hegel
open Internal

/-- Stream zero is the current case. Each clone appends a child in creation order. -/
inductive StreamStep where
  | clone (source : Nat)
  | int (source : Nat) (lo hi : Int)
  | boolean (source : Nat)
  deriving Repr

abbrev StreamDraw := Int ⊕ Bool

private def fork (parent : Session.type) : EIO Abort Session.type := do
  let s ← parent.get
  let mut tape := none
  if let some xs := s.available then
    let some (.clone bytes) := xs[s.nodes.size]? | throw .overrun
    let some records := decodeRecords bytes | throw .overrun
    tape := some records
  let mut source := s.rng
  let mut rng := none
  if let some r := source then
    -- Spawn a fresh root, retaining the parent's distribution parameters.
    let split : Random Root := do return ⟨← word, ← word, ← word, ← word⟩
    let (childRoot, next) := split.run r.root
    rng := some {r with root := childRoot}
    source := some {r with root := next}
  parent.set {s with rng := source, nodes := s.nodes.push (.clone #[] #[] none)}
  IO.mkRef {rng, tape, replaying := s.replaying}

/-- Children own a local cursor. Finalize their records from leaves to root,
including partially consumed children when a shrink attempt overruns. -/
def Gen.streams (steps : Array StreamStep) (maxDepth := 100)
    (record : StreamDraw → BaseIO Unit := fun _ => pure ()) : Gen (Array StreamDraw) :=
  Gen.ofRun fun root => do
    let mut streams := #[root]
    let mut depths := #[0]
    let mut links : Array (Nat × Nat) := #[]
    let mut draws := #[]
    let mut interrupted : Option (Nat × String) := none
    for step in steps do
      let i := match step with
        | .clone i | .int i .. | .boolean i => i
      let some parent := streams[i]? | throw (.error "Unknown stream")
      match step with
      | .clone _ =>
        if depths[i]! >= maxDepth then throw (.error "Clone depth exceeded")
        let slot := (← parent.get).nodes.size
        let .ok child ← (fork parent).toBaseIO | do
          interrupted := some (i, "")
          break
        links := links.push (i,slot)
        depths := depths.push (depths[i]! + 1)
        streams := streams.push child
      | _ =>
        let (label, gen) : String × Gen StreamDraw := match step with
          | .int _ a b => ("integer", Sum.inl <$> Gen.int a b)
          | _ => ("boolean", Sum.inr <$> Gen.bool)
        match ← ((Gen.withSpan label gen).run parent).toBaseIO with
        | .ok x =>
          record x
          draws := draws.push x
        | .error .overrun =>
          interrupted := some (i,label)
          break
        | .error e => throw e
    for j in [:links.size] do
      let k := links.size - j
      let (parent,slot) := links[k-1]!
      let some session := streams[k]? | throw .overrun
      let nodes := (← session.get).nodes
      let missing := interrupted.bind fun (i,label) =>
        if i == k && !label.isEmpty then some label else none
      let node := Node.clone nodes (encodeRecords (nodes.map Node.value)).data missing
      let some dest := streams[parent]? | throw .overrun
      dest.modify fun s => {s with nodes := s.nodes.set! slot node}
    if interrupted.isSome then throw .overrun
    return draws

end Hegel
