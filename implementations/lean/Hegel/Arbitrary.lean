import Hegel.Gen
namespace Hegel.Gen
/-- Choose from a finite array. An empty array is a configuration error. -/
def element (values : Array α) : Gen α :=
  withEnumeration (fun _ ↦ if values.isEmpty then none else some values.toList) <|
  withSpan "lean.element" do
  if h : 0 < values.size then
    let i ← fin values.size h
    return values[i]
  else invalid "Gen.element requires at least one value"

def oneOf (choices : Array (Gen α)) : Gen α :=
  withEnumeration (fun _ ↦ do
    let values ← choices.toList.mapM enumerate
    return values.flatten) <| withSpan "lean.oneOf" do
  let selected ← element choices
  selected

def option (gen : Gen α) : Gen (Option α) :=
  oneOf #[pure none, some <$> gen]

def pair (a : Gen α) (b : Gen β) : Gen (α × β) := withSpan "lean.pair" do
  return (← a, ← b)


def mapMaybe (f : α → Option β) (gen : Gen α) (attempts := 3) : Gen β := do
  for _ in [:attempts] do
    if let some y := f (← withSpan "attempt" gen) then return y
  throw .overrun

def filter (predicate : α → Bool) (gen : Gen α) (attempts := 3) : Gen α :=
  mapMaybe (fun x => if predicate x then some x else none) gen attempts

private def more (lo hi i : Nat) (stop := false) : Gen Bool := ofRun fun ref => do
  if lo == hi then return i < lo
  let forced := stop || i < lo || i >= hi
  let gap := min (Float.ofNat (max lo 5)) (Float.ofNat (hi-lo)/2)
  let p := 1 - 1 / (2+gap)
  let s ← ref.get
  let mut rng := s.rng
  let mut x : Bool := i < lo
  if forced && s.replaying then
    pure ()
  else if let some tape := s.available then
    match tape[s.nodes.size]? with
    | some (.boolean b) =>
      if !forced then x := b
      else if b != x && rng.isNone then throw .overrun
    | _ =>
      if rng.isNone then throw .overrun
      x := !forced || i < lo
  else if let some stream := s.rng then
    if !forced then
      let (w,r) := Internal.word.run stream.root
      x := w.toNat%256 >= max 1 (min 255 (Internal.magnitude (256*(1-p))))
      rng := some {stream with root := r}
  ref.set {s with rng, nodes := s.nodes.push (.continuation x p forced)}
  return x

def array (gen : Gen α) (minSize : Nat := 0) (maxSize : Nat := 64) : Gen (Array α) := do
  if minSize > maxSize then invalid "Invalid size bounds"
  let first ← ofRun fun ref => do return (← ref.get).nodes.isEmpty
  let mut values := #[]
  for i in [:maxSize+1] do
    if !(← more minSize maxSize i) then break
    values := values.push (← gen)
  if first then
    ofRun fun ref => do
      ref.modify fun s => {s with arrayBounds := some (minSize,maxSize,s.nodes.size)}
  return values

/-- Retain distinct values in draw order, including all attempts on the tape. -/
def uniqueArray [BEq α] (gen : Gen α) (lo hi : Nat) : Gen (Array α) := do
  if lo > hi then invalid "Invalid size bounds"
  let mut xs := #[]
  let mut retries := 0
  -- At most hi successes, max 3 (2*hi) + 1 misses and a terminal decision.
  for _ in [:hi + max 3 (2*hi) + 2] do
    let exhausted := retries > max 3 (2*xs.size)
    if exhausted && xs.size < lo then throw .overrun
    if !(← more lo hi xs.size exhausted) then return xs
    let x ← gen
    if xs.contains x then retries := retries + 1
    else xs := xs.push x
  invalid "Distinct draw limit exceeded"

/-- Sample positions without replacement. The optional transformation runs at each pick. -/
def selectMap (xs : Array α) (lo hi : Nat) (f : α → Gen β)
    (ordered := false) : Gen (Array β) := do
  let hi := min hi xs.size
  if lo > hi then invalid "Invalid selection size"
  let mut left := Array.range xs.size
  let mut out : Array (Nat × β) := #[]
  for _ in [:xs.size] do
    if !(← more lo hi out.size) then break
    let k ← nat 0 (left.size-1)
    let some i := left[k]? | invalid "Invalid position"
    let some x := xs[i]? | invalid "Invalid selection"
    left := left.eraseIdx! k
    out := out.push (i, ← f x)
  if ordered then out := out.qsort (·.1 < ·.1)
  return out.map Prod.snd

def list (gen : Gen α) (minSize : Nat := 0) (maxSize : Nat := 64) : Gen (List α) :=
  Array.toList <$> array gen minSize maxSize

def vector (gen : Gen α) (n : Nat) : Gen (Vector α n) := do
  let xs ← array gen n n
  if h : xs.size = n then return ⟨xs,h⟩
  else invalid "Length mismatch"

end Hegel.Gen

namespace Hegel

/-- A default generator parameterized by a size budget. Instances should document
how they use the budget; it is not a bound on the number of engine evaluations. -/
class Arbitrary (α : Type) where
  arbitrary : Nat → Gen α

/-- Generate using the selected instance and an explicit, reproducible size budget. -/
def arbitrary [Arbitrary α] (size : Nat := 30) : Gen α := Arbitrary.arbitrary size

namespace Gen

/-- Retain a decidable predicate as a kernel-checked proof in each generated value.
Rejected candidates remain rejections, including during shrinking and replay. -/
def subtype (predicate : α → Prop) [DecidablePred predicate] (gen : Gen α)
    (attempts : Nat := 3) : Gen {x : α // predicate x} :=
  mapMaybe (fun x => if h : predicate x then some ⟨x, h⟩ else none) gen attempts

/-- Draw directly from an inclusive natural-number interval and check its evidence. -/
def natRange (lo hi : Nat) : Gen {n : Nat // lo ≤ n ∧ n ≤ hi} := do
  let n ← nat lo hi
  if h : lo ≤ n ∧ n ≤ hi then return ⟨n, h⟩
  else invalid "Engine returned a natural number outside the requested interval"

/-- Draw directly from an inclusive integer interval and check its evidence. -/
def intRange (lo hi : Int) : Gen {n : Int // lo ≤ n ∧ n ≤ hi} := do
  let n ← int lo hi
  if h : lo ≤ n ∧ n ≤ hi then return ⟨n, h⟩
  else invalid "Engine returned an integer outside the requested interval"

/-- Generate dependent data after its index; neither the index nor its evidence
is reconstructed with unchecked casts. -/
def sigma (indices : Gen α) (values : (a : α) → Gen (β a)) : Gen (Sigma β) := do
  let a ← indices
  return ⟨a, ← values a⟩

/-- Bounded recursion for derived generators. Recursive requests are clamped below
the current budget. Delayed edges avoid eagerly expanding recursive trees. -/
def sizedFix (body : (Nat → Gen α) → Nat → Gen α) (size : Nat) : Gen α :=
  match size with
  | 0 => body (fun _ => discard) 0
  | n + 1 => body (fun requested => defer fun _ => sizedFix body (min requested n)) (n + 1)
termination_by size
decreasing_by exact Nat.lt_succ_of_le (Nat.min_le_right _ _)

/-- Split a collection's budget among its elements after choosing the length. -/
def sizedArray (elements : Nat → Gen α) (size : Nat) : Gen (Array α) := do
  let length ← nat 0 size
  array (elements (size / max length 1)) length length

end Gen

instance : Arbitrary Unit := ⟨fun _ => pure ()⟩
instance : Arbitrary Empty := ⟨fun _ => Gen.discard⟩
instance : Arbitrary Bool := ⟨fun _ => Gen.bool⟩
instance : Arbitrary Nat := ⟨fun size => Gen.nat 0 size⟩
instance : Arbitrary Int := ⟨fun size => Gen.int (-Int.ofNat size) size⟩
instance : Arbitrary UInt8 := ⟨fun _ => Gen.uint8⟩
instance : Arbitrary UInt16 := ⟨fun _ => Gen.uint16⟩
instance : Arbitrary UInt32 := ⟨fun _ => Gen.uint32⟩
instance : Arbitrary UInt64 := ⟨fun _ => Gen.uint64⟩
instance : Arbitrary Int8 := ⟨fun _ => Gen.int8⟩
instance : Arbitrary Int16 := ⟨fun _ => Gen.int16⟩
instance : Arbitrary Int32 := ⟨fun _ => Gen.int32⟩
instance : Arbitrary Int64 := ⟨fun _ => Gen.int64⟩
instance [Arbitrary α] : Arbitrary (Option α) :=
  ⟨fun size => Gen.option (arbitrary size)⟩
instance [Arbitrary α] : Arbitrary (List α) :=
  ⟨fun size => Array.toList <$> Gen.sizedArray Arbitrary.arbitrary size⟩
instance [Arbitrary α] : Arbitrary (Array α) :=
  ⟨fun size => Gen.sizedArray Arbitrary.arbitrary size⟩
instance [Arbitrary α] [Arbitrary β] : Arbitrary (α × β) :=
  ⟨fun size => Prod.mk <$> arbitrary (size / 2) <*> arbitrary (size / 2)⟩
instance [Arbitrary α] [Arbitrary β] : Arbitrary (Sum α β) :=
  ⟨fun size => Gen.oneOf #[Sum.inl <$> arbitrary size, Sum.inr <$> arbitrary size]⟩
instance (n : Nat) : Arbitrary (Fin n) :=
  ⟨fun _ => if h : 0 < n then Gen.fin n h else Gen.discard⟩
instance [Arbitrary α] (n : Nat) : Arbitrary (Vector α n) :=
  ⟨fun size => Gen.vector (arbitrary (size / max n 1)) n⟩
instance [Arbitrary α] (predicate : α → Prop) [DecidablePred predicate] :
    Arbitrary {x : α // predicate x} :=
  ⟨fun size => Gen.subtype predicate (arbitrary size)⟩
instance {α : Type} {β : α → Type} [Arbitrary α] [∀ a, Arbitrary (β a)] : Arbitrary (Sigma β) :=
  ⟨fun size => Gen.sigma (arbitrary (size / 2)) (fun _ => arbitrary (size / 2))⟩

end Hegel
