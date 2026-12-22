import Hegel.Tape
namespace Hegel

inductive Phase where
  | explicit | reuse | generate | target | shrink
  deriving Repr, BEq, Inhabited

def Phase.mask : Phase → UInt32
  | .explicit => 1
  | .reuse => 2
  | .generate => 4
  | .target => 8
  | .shrink => 16

inductive Backend where
  | auto | default | urandom
  deriving Repr, BEq, Inhabited

def Backend.code : Backend → UInt32
  | .auto => 0
  | .default => 1
  | .urandom => 2

inductive Verbosity where
  | quiet | normal | verbose | debug
  deriving Repr, BEq, Inhabited

def Verbosity.code : Verbosity → UInt32
  | .normal => 0
  | .quiet => 1
  | .verbose => 2
  | .debug => 3

inductive HealthCheck where
  | filterTooMuch | tooSlow | testCasesTooLarge | largeInitialTestCase
  deriving Repr, BEq, Inhabited

def HealthCheck.mask : HealthCheck → UInt32
  | .filterTooMuch => 1
  | .tooSlow => 2
  | .testCasesTooLarge => 4
  | .largeInitialTestCase => 8

structure Settings where
  maxExamples : UInt64 := 100
  statefulStepCount : Nat := 50
  seed : Option UInt64 := none
  derandomize : Bool := false
  database : Option System.FilePath := none
  databaseKey : Option String := none
  phases : Array Phase := #[.explicit, .reuse, .generate, .target, .shrink]
  backend : Backend := .default
  verbosity : Verbosity := .quiet
  reportMultipleFailures : Bool := false
  /-- Original bitmask API, combined with the typed list below. -/
  suppressHealthChecks : UInt32 := 0
  suppressHealthCheck : Array HealthCheck := #[]
  maxCloneDepth : Nat := 32
  showStatistics : Bool := false
  unboundedChoices : Bool := false
  printBlob : Bool := true
  /-- When true, any unmet `Property.cover` fails an otherwise passing campaign. -/
  failOnUncovered : Bool := false
  /-- Directory for OpenPBTStats JSONL observation traces (compatible with Tyche). -/
  observationsDir : Option System.FilePath := none
  /-- File path where each finished `Report` is appended as a JSON line. -/
  reportJsonPath : Option System.FilePath := none
  deriving Repr, Inhabited

def Settings.validate (s : Settings) : Except String Unit := do
  if s.maxExamples == 0 || s.database.isSome || s.reportMultipleFailures ||
      s.backend == .urandom || s.showStatistics || s.observationsDir.isSome ||
      s.reportJsonPath.isSome || s.failOnUncovered then
    throw "Unsupported settings or empty budget"

namespace Internal
abbrev SpanGroups := Array (String × Array (Nat × Nat))

structure Session where
  spans : SpanGroups := #[]
  rng : Option Stream
  tape : Option Tape
  nodes : Array Node := #[]
  arrayBounds : Option (Nat × Nat × Nat) := none
  counted : Option (Nat × Bool) := none
  deriving Inhabited
-- A generated mutation supplies a prefix and a fresh child stream.
-- Explicit replay and shrinking have a strict tape and no stream.
def Session.available (s : Session) : Option Tape := do
  let tape ← s.tape
  if s.rng.isSome && s.nodes.size >= tape.size then none else some tape

abbrev Session.type := IO.Ref Session
end Internal
open Internal

/-- Test-case control flow is distinct from a counterexample and an engine error. -/
inductive Abort where
  | discard
  | overrun
  | failure (origin message : String)
  | error (message : String)
  | recursionLeafRetry
  | recursionMispriced
  deriving Repr

/-- A generator retains a lazy finite enumeration alongside its native execution. -/
structure Gen (α : Type) where
  run : Session.type → EIO Abort α
  finiteValues : Unit → Option (List α) := fun _ ↦ none
  /-- Applicative spines execute without nested tuple wrappers. -/
  runSpine : Session.type → EIO Abort α := run
  apLeaves : Nat := 1

instance : CoeFun (Gen α) (fun _ ↦ Session.type → EIO Abort α) := ⟨Gen.run⟩

namespace Gen

def ofRun (run : Session.type → EIO Abort α) : Gen α := ⟨run, fun _ ↦ none, run, 1⟩

def enumerate (gen : Gen α) : Option (List α) := gen.finiteValues ()

def withEnumeration (values : Unit → Option (List α)) (gen : Gen α) : Gen α :=
  { gen with finiteValues := values }

private def runInSpan (_ : Session.type) (_ : String) (action : EIO Abort α) := action

instance : Monad Gen where
  pure value := { run := fun _ ↦ pure value, finiteValues := fun _ ↦ some [value], apLeaves := 0 }
  bind gen f := ofRun fun session ↦ runInSpan session "lean.flatMap" do
    let value ← gen session
    (f value) session
  map f gen := {
    run := fun session ↦ runInSpan session "lean.mapped" (f <$> gen session)
    finiteValues := fun _ ↦ (enumerate gen).map (List.map f)
    apLeaves := gen.apLeaves
  }
  seq gf ga :=
    let spine := fun session ↦ do
      let f ← gf.runSpine session
      let value ← (ga ()) session
      return f value
    { run := fun session ↦
        if gf.apLeaves + (ga ()).apLeaves < 2 then spine session
        else runInSpan session "lean.tuple" (spine session)
      runSpine := spine
      finiteValues := fun _ ↦ do
        let fs ← enumerate gf
        let xs ← enumerate (ga ())
        return fs.flatMap fun f ↦ xs.map f
      apLeaves := gf.apLeaves + (ga ()).apLeaves }

instance : MonadExceptOf Abort Gen where
  throw e := ofRun fun _ ↦ throw e
  tryCatch gen handler := ofRun fun session ↦ try gen session catch e => handler e session

instance : MonadLiftT BaseIO Gen where
  monadLift action := ofRun fun _ ↦ action

instance : MonadFinally Gen where
  tryFinally' action finalizer := ofRun fun session ↦ do
    let result ← (action session).toBaseIO
    let after ← (finalizer result.toOption session).toBaseIO
    match result, after with
    | .error e, _ => throw e
    | .ok _, .error e => throw e
    | .ok value, .ok value' => return (value, value')

def invalid (message : String) : Gen α := throw (.error message)
/-- Discard the current case without reporting a counterexample. -/
def assume (condition : Bool) : Gen Unit :=
  unless condition do throw .discard

def discard : Gen α := throw .discard

/-- Group draws into a unit that the engine can shrink together. -/
def withSpan (label : String) (gen : Gen α) : Gen α :=
  let run := fun (session : Session.type) => do
    let s ← session.get
    let i := s.spans.findIdx (·.1 == label)
    if i == s.spans.size then session.set {s with spans := s.spans.push (label,#[])}
    let x ← gen session
    session.modify fun t =>
      let spans := t.spans.modify i fun (key, ranges) =>
        (key, ranges.push (s.nodes.size, t.nodes.size))
      {t with spans}
    return x
  { gen with run, runSpine := run }

/-- Delay construction, useful on recursive edges in a strict language. -/
def defer (f : Unit → Gen α) : Gen α := ofRun fun s ↦ f () s

def bool (probability : Float := 0.5) : Gen Bool := withSpan "raw.bool" <| ofRun fun ref => do
  unless probability >= 0 && probability <= 1 do throw (.error "Invalid probability")
  let s ← ref.get
  let mut rng := s.rng
  let mut x := probability == 1
  if let some tape := s.available then
    match tape[s.nodes.size]? with
    | some (.boolean b) =>
      if (probability == 0 && b) || (probability == 1 && !b) then
        if rng.isNone then throw .overrun
      else x := b
    | _ =>
      if rng.isNone then throw .overrun
      x := probability != 0
  else if let some stream := s.rng then
    if probability > 0 && probability < 1 then
      let (w,r) := word.run stream.root
      x := w.toNat < magnitude (probability * 18446744073709551616)
      rng := some { stream with root := r }
  ref.set { s with rng, nodes := s.nodes.push (.boolean x probability) }
  return x

/-- Encode a signed integer in two's-complement little-endian bytes. -/
def encodeInt (n : Int) : ByteArray := Id.run do
  let mut value := n
  let mut bytes := ByteArray.empty
  for _ in [:n.natAbs.log2 / 8 + 2] do
    bytes := bytes.push (value % 256).toNat.toUInt8
    value := value / 256
  return bytes

/-- Decode two's-complement bytes, including engine sign extension. -/
def decodeInt (bytes : ByteArray) : Int := Id.run do
  let mut value : Nat := 0
  for b in bytes.data.reverse do
    value := value * 256 + b.toNat
  if bytes.size > 0 && bytes[bytes.size - 1]! ≥ 128 then
    return (value : Int) - (256 : Int) ^ bytes.size
  return value

def int (lo hi : Int) : Gen Int := withSpan "raw.int" <| ofRun fun ref => do
  if lo > hi then throw (.error "Gen.int: minimum exceeds maximum")
  let s ← ref.get
  let mut rng := s.rng
  let mut x := min hi (max lo 0)
  if let some tape := s.available then
    match tape[s.nodes.size]? with
    | some (.integer n) => if lo <= n && n <= hi then x := n
                           else if rng.isNone then throw .overrun
                           else x := if x < hi then x+1 else max lo (x-1)
    | _ =>
      if rng.isNone then throw .overrun
      x := if x < hi then x+1 else max lo (x-1)
  else if let some stream := s.rng then
    let (v,r) := (integer stream lo hi).run stream.root
    x := v
    rng := some { stream with root := r }
  ref.set { s with rng, nodes := s.nodes.push (.integer x lo hi) }
  return x

def nat (min max : Nat) : Gen Nat := Int.toNat <$> int min max

/-- Return the length followed by that many integers, optionally sharing a size budget. -/
def countedIntegers (hi : Nat) (sized := false) : Gen (Array Nat) := ofRun fun ref => do
  if hi > 1024 then throw (.error "Count upper bound exceeds 1024")
  if (← ref.get).nodes.isEmpty then ref.modify fun s => {s with counted := some (hi,sized)}
  let n ← (nat 0 hi).run ref
  let bound := if sized then hi / max 1 n else hi
  let mut xs := #[n]
  for _ in [:n] do xs := xs.push (← (nat 0 bound).run ref)
  return xs

/-- A generated finite index carries a kernel-checked bound proof. -/
def fin (n : Nat) (_positive : 0 < n) : Gen (Fin n) := do
  let i ← nat 0 (n - 1)
  if h : i < n then return ⟨i, h⟩
  else invalid s!"Engine returned an out-of-range index {i} for Fin {n}"

-- Fixed-width generator spellings from the pinned standard module.
def int8 : Gen Int8 := Int.toInt8 <$> int (-2 ^ 7) (2 ^ 7 - 1)
def int16 : Gen Int16 := Int.toInt16 <$> int (-2 ^ 15) (2 ^ 15 - 1)
def int32 : Gen Int32 := Int.toInt32 <$> int (-2 ^ 31) (2 ^ 31 - 1)
def int64 : Gen Int64 := Int.toInt64 <$> int (-2 ^ 63) (2 ^ 63 - 1)
def uint8 : Gen UInt8 := Nat.toUInt8 <$> nat 0 (2 ^ 8 - 1)
def uint16 : Gen UInt16 := Nat.toUInt16 <$> nat 0 (2 ^ 16 - 1)
def uint32 : Gen UInt32 := Nat.toUInt32 <$> nat 0 (2 ^ 32 - 1)
def uint64 : Gen UInt64 := Nat.toUInt64 <$> nat 0 (2 ^ 64 - 1)
def usize : Gen USize := Nat.toUSize <$> nat 0 (USize.size - 1)
def isize : Gen ISize := Int.toISize <$> int (-(USize.size / 2 : Nat)) (USize.size / 2 - 1)
end Gen

structure Property.Context where
  session : Internal.Session.type
  settings : Settings
  annotations : IO.Ref (Array String)

abbrev PropertyT (m : Type → Type) := ReaderT Property.Context m
abbrev Property := PropertyT (EIO Abort)

namespace Property

def draw (gen : Gen α) : Property α := fun context => gen context.session

def forAllWithLabel (render : α → String) (label : String) (gen : Gen α) : Property α := do
  let x ← draw gen
  (← read).annotations.modify (·.push s!"{label} = {render x}")
  return x

def forAll [Repr α] (gen : Gen α) (label : String := "value") : Property α :=
  forAllWithLabel reprStr label gen

def forAllSilent (gen : Gen α) : Property α := draw gen

def failure (origin : String) (message : String := "Assertion failed") : Property α :=
  throw (.failure origin message)

def assertThat (condition : Bool) (origin : String) (message : String := "Assertion failed") :
    Property Unit := unless condition do failure origin message

def assertEq [BEq α] [Repr α] (actual expected : α) (origin : String) : Property Unit :=
  assertThat (actual == expected) origin s!"Expected {reprStr expected}, got {reprStr actual}"

def assertNe [BEq α] [Repr α] (actual unexpected : α) (origin : String) : Property Unit :=
  assertThat (actual != unexpected) origin s!"Values must differ: {reprStr actual}"

/-- Evaluate a decidable proposition as a test. Passing is not a proof of universal validity. -/
def assertProp (p : Prop) [Decidable p] (origin : String) : Property Unit :=
  assertThat (decide p) origin

def assume (condition : Bool) : Property Unit := draw (Gen.assume condition)

def discard : Property α := throw .discard

def io (action : IO α) (origin : String := "IO exception") : Property α := do
  match ← action.toBaseIO with
  | .ok x => return x
  | .error e => failure origin (toString e)

end Property
end Hegel
