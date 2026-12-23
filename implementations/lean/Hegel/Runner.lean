import Hegel.CloneShrink
import Hegel.ListShrink
import Hegel.Counted
import Hegel.Gen
import Hegel.Shrink
import Hegel.Report.Types

namespace Hegel

inductive Outcome where
  | passed | failed | error | nondeterministic
  deriving Repr, BEq, Inhabited

inductive CaseStatus where
  | passed | discarded | overrun | failed | error
  deriving Repr, BEq, Inhabited

structure CaseResult where
  status : CaseStatus
  origin : String := ""
  message : String := ""
  annotations : Array String := #[]
  notes : Array Note := #[]
  events : Array PoolEvent := #[]
  cleanupDiagnostics : Array CleanupDiagnostic := #[]
  labels : Array String := #[]
  covers : Array CoverEntry := #[]
  features : Array (String × FeatureValue) := #[]
  observations : Array (String × FeatureValue) := #[]
  arguments : Array (Option String × String) := #[]
  maxTarget : Option Float := none
  deriving Repr, Inhabited

def CaseResult.toEvidence (result : CaseResult) : FailureEvidence :=
  let matched := result.notes.find? fun note =>
    note.isFailure && (note.source.map (·.origin == result.origin) |>.getD true)
  -- Fall back to the terminal failure note when `Property.signature` overrode `result.origin`.
  let note := matched.orElse fun _ => result.notes.reverse.find? (·.isFailure)
  let diff := note.bind fun note => match note.kind with
    | .failure diff | .branchFailure diff => diff
    | _ => none
  {
    message := result.message, notes := result.notes, events := result.events
    source := note.bind (·.source), diff }

def CaseResult.replayReason (result : CaseResult) (expectedOrigin : String) : Option ReplayReason :=
  match result.status with
  | .passed => some .unexpectedSuccess
  | .discarded => some .unexpectedDiscard
  | .overrun => some .exhaustedChoices
  | .error => some (.reconstructionAborted result.message)
  | .failed => if result.origin == expectedOrigin then none else some (.changedOrigin result.origin)

structure Failure where
  origin : String
  blob : String
  message : String
  annotations : Array String
  evidence : FailureEvidenceStatus := .diverged .missingReplayData
  notes : Array Note := #[]
  trace : Trace := {}
  cleanupDiagnostics : Array CleanupDiagnostic := #[]
  deriving Repr, Inhabited

structure Report where
  name : String
  outcome : Outcome
  /-- Body executions during the campaign, including shrinking; excludes final report replay. -/
  evaluations : Nat := 0
  failures : Array Failure := #[]
  message : String := ""
  stats : Stats := {}
  engineOutput : String := ""
  cleanupDiagnostics : Array CleanupDiagnostic := #[]
  reproduction : Reproduction := .unstored
  labels : Array LabelStat := #[]
  covers : Array CoverStat := #[]
  features : Array FeatureSummary := #[]
  healthWarnings : Array HealthWarning := #[]
  deriving Repr, Inhabited

/-- Pluggable sink receiving every evaluated test case and the finished report. -/
structure ObservationSink where
  onCase : ObservationCase → IO Unit
  onFinish : Report → IO Unit := fun _ => pure ()

def Report.isSuccess (report : Report) : Bool := report.outcome == .passed

def engineVersion : IO String := pure "aufheben-lean-0.1"

def Report.render (r : Report) :=
  s!"{r.name}: {reprStr r.outcome} {r.message} {reprStr r.failures}"

open Internal

structure Event where
  spans : SpanGroups := #[]
  phase : String
  result : CaseResult
  nodes : Array Node
  accepted : Bool := false
  arrayBounds : Option (Nat × Nat × Nat) := none
  counted : Option (Nat × Bool) := none
  deriving Inhabited

abbrev Observer := Event → IO Unit

private def execute (prop : Property Unit) (settings : Settings) (phase : String)
    (observe : Observer) (stream : Option Stream := none) (tape : Option Tape := none)
    (accept : Option String := none) : IO Event := do
  let session ← IO.mkRef ({rng := stream, tape, replaying := phase == "final"} : Session)
  let notes ← IO.mkRef #[]
  let action ← (prop {session,settings,annotations := notes}).toBaseIO
  let annotations ← notes.get
  let result : CaseResult := match action with
    | .ok _ => {status := .passed, annotations}
    | .error .discard => {status := .discarded, annotations}
    | .error .overrun => {status := .overrun, annotations}
    | .error (.failure origin message) => {status := .failed, origin, message, annotations}
    | .error (.error message) => {status := .error, message, annotations}
    | .error _ => {status := .error, message := "Unexpected recursion control"}
  let event : Event := {
    spans := (← session.get).spans
    phase, result, nodes := (← session.get).nodes
    arrayBounds := (← session.get).arrayBounds
    counted := (← session.get).counted
    accepted := result.status == .failed && accept == some result.origin }
  observe event
  return event

def replayObserved (blob : String) (property : Property Unit) (settings : Settings)
    (observe : Observer) : IO Event := do
  let some tape := decode blob | throw (IO.userError "Invalid reproduction blob")
  execute property settings "final" observe none (some tape)

def replay (blob : String) (property : Property Unit) (settings : Settings := {}) : IO CaseResult := do
  return (← replayObserved blob property settings (fun _ => pure ())).result

private def finish (name : String) (prop : Property Unit) (opts : Settings)
    (initial : Event) (observe : Observer) (root : Root) : IO Report := do
  let mut tape := initial.nodes.map Node.value
  let origin := initial.result.origin
  let flaky : Report := {name, outcome := .nondeterministic, message := "Flaky"}
  let branching := initial.nodes.any fun n => n matches .clone ..
  let confirmations := if branching && !opts.phases.contains .shrink then 4 else 5
  for _ in [:confirmations] do
    let e ← execute prop opts "unreported" observe none (some tape)
    if e.result.replayReason origin |>.isSome then return flaky
  if opts.phases.contains .shrink && branching then
    tape ← CloneShrink.reduce initial.nodes fun ys eligible => do
      let e ← execute prop opts "shrink" observe none (some ys)
        (if eligible then some origin else none)
      return (e.result.replayReason origin).isNone
  else if opts.phases.contains .shrink && initial.counted.isSome then
    let (hi,sized) := initial.counted.get!
    let xs := tape.filterMap fun
      | .integer x => some x.toNat
      | _ => none
    if xs.size == tape.size && xs.size == xs[0]?.getD 0 + 1 then
      let best ← Counted.reduce xs hi sized root fun ys eligible => do
        let e ← execute prop opts "shrink" observe none (some (ys.map fun x => .integer (Int.ofNat x)))
          (if eligible then some origin else none)
        return (e.result.replayReason origin).isNone
      tape := best.map fun x => .integer (Int.ofNat x)
  else if opts.phases.contains .shrink && initial.nodes.size == 1 then
    if let .integer x lo hi := initial.nodes[0]! then
      let n ← Shrink.reduce x lo hi fun v eligible => do
        let e ← execute prop opts "shrink" observe none (some #[.integer v])
          (if eligible then some origin else none)
        return (e.result.replayReason origin).isNone
      tape := #[.integer n]
  else if opts.phases.contains .shrink then
    if let some shape := ListShrink.recognize initial.arrayBounds initial.nodes then
      tape ← ListShrink.reduce shape root fun ys eligible => do
        let e ← execute prop opts "shrink" observe none (some ys)
          (if eligible then some origin else none)
        return (e.result.replayReason origin).isNone
  let final ← execute prop opts "final" observe none (some tape)
  let c := final.result
  if (c.replayReason origin).isSome then return flaky
  let f : Failure := {
    origin, blob := encode tape, annotations := c.annotations
    message := c.message, evidence := .reconstructed c.toEvidence }
  return {name, outcome := .failed, failures := #[f], message := c.message}

private structure Copies where
  seen : Std.HashSet Tape := ∅
  source : Array Node := #[]
  remaining : Nat := 0
  ranges : Array (Array (Nat × Nat)) := #[]

private def groups (e : Event) : Array (Array (Nat × Nat)) := Id.run do
  let mut result := #[]
  for (_,ranges) in e.spans do
    if ranges.size < 2 then continue
    let sorted := ranges.qsort fun (i,j) (k,l) => i < k || (i == k && j < l)
    let mut distinct := #[]
    for span in sorted do
      if distinct.back? != some span then distinct := distinct.push span
    if distinct.size > 1 then result := result.push distinct
  return result

private def compatible (x y : Node) : Bool :=
  match x,y with
  | .floating _ a b m, .floating _ c d n => a.toBits == c.toBits && b.toBits == d.toBits && m == n
  | .bytes _ a b, .bytes _ c d => a == c && b == d
  | .text _ a b s, .text _ c d t => a == c && b == d && s == t
  | .integer _ a b, .integer _ c d => a == c && b == d
  | .boolean _ p, .boolean _ q | .continuation _ p _, .continuation _ q _ => p == q
  | _,_ => false

private def proposal (c : Copies) : Random (Option Tape × Nat) := do
  for k in [:c.remaining] do
    let spans := c.ranges[← index c.ranges.size]!
    let i ← index spans.size
    let j ← index (spans.size-1)
    let j := if j >= i then j+1 else j
    let (a,b) := spans[min i j]!
    let (d,f) := spans[max i j]!
    if a == b || d == f || !compatible c.source[a]! c.source[d]! then continue
    let xs := c.source.map Node.value
    let tape ← if f <= b then pure (xs.extract 0 d ++ xs.extract a xs.size)
      else do
        let donor := if (← word) >>> 63 == 1 then xs.extract a b else xs.extract d f
        pure (xs.extract 0 a ++ donor ++ xs.extract b d ++ donor ++ xs.extract f xs.size)
    if !c.seen.contains tape then return (some tape, c.remaining-k-1)
  return (none,0)

private def generate (name : String) (prop : Property Unit) (opts : Settings)
    (observe : Observer) : IO Report := do
  let error := fun msg => ({name, outcome := .error, message := msg} : Report)
  if let .error msg := opts.validate then return error msg
  if !opts.phases.contains .generate then return error "Generation is disabled"
  let seed ← match opts.seed with
    | some n => pure n
    | none => do
      if opts.derandomize then pure 0
      else pure ((← IO.getRandomBytes 8).data.foldl (fun x b => x*256+b.toUInt64) 0)
  let mut root := seeded seed
  let mut copies : Copies := {}
  let mut valid := 0
  let mut invalid := 0
  let suppress := opts.suppressHealthCheck.contains .filterTooMuch || opts.suppressHealthChecks &&& 1 != 0
  while valid < opts.maxExamples.toNat do
    let ((tape,remaining),r) := (proposal copies).run root
    copies := {copies with remaining}
    root := r
    let mut stream := none
    if valid+invalid != 0 || opts.maxExamples == 1 then
      let (s,next) := child.run root
      root := next
      stream := some s
    let e ← execute prop opts "generate" observe stream tape
    copies := {copies with seen := copies.seen.insert (e.nodes.map Node.value)}
    if valid >= 9 && tape.isNone && e.result.status == .passed then
      let ranges := groups e
      copies := {copies with source := e.nodes, ranges, remaining := if ranges.isEmpty then 0 else 5}
    match e.result.status with
    | .passed =>
      valid := valid+1
      if e.nodes.isEmpty then break
    | .failed => return ← finish name prop opts e observe root
    | .discarded | .overrun =>
      invalid := invalid+1
      if !suppress && valid < 10 && invalid >= 50 then return error "FilterTooMuch"
      if invalid > 458+100*valid then
        if valid == 0 then return error "Unsatisfiable"
        break
    | _ => return error e.result.message
  return {name, outcome := .passed}

def checkObserved (name : String) (property : Property Unit) (settings : Settings)
    (observe : Observer) : IO Report := do
  let count ← IO.mkRef 0
  let stats ← IO.mkRef ({} : Stats)
  let report ← generate name property settings fun e => do
    if e.phase != "final" then count.modify (·+1)
    if e.phase == "generate" then
      match e.result.status with
      | .passed => stats.modify fun s => {s with valid := s.valid+1}
      | .discarded | .overrun => stats.modify fun s => {s with invalid := s.invalid+1}
      | _ => pure ()
    observe e
  return {report with evaluations := ← count.get, stats := ← stats.get}

def check (name : String) (property : Property Unit) (settings : Settings := {}) : IO Report :=
  checkObserved name property settings fun _ => pure ()

def check! (name : String) (property : Property Unit) (settings : Settings := {}) : IO Unit := do
  let r ← check name property settings
  unless r.isSuccess do throw (IO.userError r.render)

end Hegel
