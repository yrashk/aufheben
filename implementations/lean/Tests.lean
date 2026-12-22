import Tests.Replay
import Tests.Registered

open Hegel Hegel.Property

private def ensure (b : Bool) (msg : String) : IO Unit :=
  unless b do throw (IO.userError msg)

private def thresholds : Property Unit := do
  let limit ← forAll (Gen.int 1 64)
  let seed ← draw Gen.uint64
  let witness : Property Unit := do
    let x ← forAll (Gen.int 0 256)
    assertThat (x < limit) "threshold"
  let report ← io (check "inner" witness {seed := some seed})
  let some bug := report.failures[0]? | Hegel.Property.failure "missed threshold"
  let reproduced ← io (replay bug.blob witness)
  assertThat (reproduced.status == .failed && reproduced.annotations == #[s!"value = {limit}"])
    "wrong minimum"
  let fixed ← io (replay bug.blob (do
    let x ← draw (Gen.int 0 256)
    assertThat (x <= limit) "threshold"))
  assertThat (fixed.status == .passed) "fixed property still failed"

private def wide : Property Unit := do
  let bound ← draw (Gen.nat 127 1024)
  let high := (2 : Int)^bound
  let v ← draw (Gen.intRange (-high) high)
  assertThat (Gen.decodeInt (Gen.encodeInt v.val) == v.val) "signed encoding"
  let values := #[Internal.Value.integer v.val, .boolean true, .integer (-high-1), .integer high]
  assertThat (Internal.decode (Internal.encode values) == some values) "tape round trip"

private def probes : IO Unit := do
  let calls ← IO.mkRef #[]
  let prop : Property Unit := do
    let n ← draw (Gen.int (-170) (-1))
    calls.modify (·.push n)
    assume (n%5 == 0)
    assertThat (n > -26) "neighbor"
  let r ← check "reflected" prop {seed := some 52, maxExamples := 1}
  let xs ← calls.get
  ensure (r.outcome == .failed && xs.extract 41 44 == #[-35,-34,-3] && xs.back? == some (-30))
    "missed the reflected neighbor"
  let seen ← IO.mkRef #[]
  let _ ← checkObserved "coarse" (do
    let n ← draw (Gen.int 0 2)
    assertThat (n > 1) "zero") {seed := some 1, maxExamples := 1} fun e => do
      if e.phase == "shrink" then seen.modify (·.push e.accepted)
  ensure ((← seen.get) == #[false,false]) "zero inspection was marked accepted"
  let edge := (2 : Int)^127
  let mismatch ← check "signed width" (do
    let x ← forAll (Gen.int (edge-1) edge)
    assertThat (x < edge) "wide") {seed := some 0, maxExamples := 1}
  ensure (mismatch.failures[0]?.map (·.annotations) == some #[s!"value = {edge}"])
    "incorrect boundary sample"
  let wrong ← replay mismatch.failures[0]!.blob (do let _ ← draw Gen.bool)
  ensure (wrong.status == .overrun) "wrong tape type accepted"
  for suppress in [true,false] do
    let filtered ← check "all rejected" (do
      let n ← draw (Gen.int 1 1)
      assume (n%2 == 0)) {
        seed := some 1, maxExamples := 10
        suppressHealthCheck := if suppress then #[.filterTooMuch] else #[] }
    ensure (filtered.stats.invalid == (if suppress then 459 else 50) &&
      filtered.message == (if suppress then "Unsatisfiable" else "FilterTooMuch"))
      "incorrect rejection limit"

  -- F141. Copying either endpoint onto the other collapses the third interval.
  let triples ← IO.mkRef (#[] : Array (Int × Int × Int))
  let dependent : Property Unit := do
    let a ← draw (Gen.int 0 1)
    let b ← draw (Gen.int 0 1)
    let c ← draw (Gen.int (min a b) (max a b))
    assertThat (min a b <= c && c <= max a b) "outside the dependent interval"
    triples.modify (·.push (a,b,c))
  let checked ← check "dependent" dependent {seed := some 15755400384264957320, maxExamples := 11}
  ensure (checked.isSuccess && (← triples.get).extract 9 11 == #[(1,0,0),(1,1,1)])
    "dependent copy changed the next case"
  let stale ← replay (Internal.encode #[.integer 0,.integer 0,.integer 1]) dependent
  ensure (stale.status == .overrun) "explicit replay repaired the third draw"

  let last ← IO.mkRef ([] : List Nat)
  let counted : Property Unit := do
    let n ← draw (Gen.nat 0 2)
    let values ← draw (Gen.array (Gen.nat 0 2) n n)
    last.set (n :: values.toList)
  let report ← check "counted" counted {seed := some 4, maxExamples := 11}
  ensure (report.isSuccess && (← last.get) == [2,2,1]) "mutation needs a fresh suffix"
  let short := Internal.encode #[.integer 2,.integer 2]
  let incomplete ← replay short counted
  ensure (incomplete.status == .overrun) "explicit replay invented a suffix"

  for minimum in [:11] do
    let prop : Property Unit := do
      let xs ← draw (Gen.countedIntegers 10 true)
      last.set xs.toList
      assertThat (xs[0]! < minimum) "count"
    let found ← check "count" prop {seed := some 1, maxExamples := 128}
    let some bug := found.failures[0]? | throw (IO.userError "missed count")
    ensure ((← last.get) == minimum :: List.replicate minimum 0) "wrong count minimum"
    if minimum == 6 then
      ensure (bug.blob == "AXicjcWxCQAADAJB00Rw/4EVXMAv/oiky75gwArCAFs=") "dynamic encoding"
    ensure ((← replay bug.blob prop).status == .failed) "missing count replay"
    let fixed ← replay bug.blob (do let _ ← draw (Gen.countedIntegers 10 true))
    ensure (fixed.status == .passed) "fixed count still failed"

  let sized : Property Unit := do
    let values ← draw (Gen.sizedArray (Gen.nat 0) 30)
    last.set (values.size :: values.toList)
  let dynamic ← check "sized" sized {seed := some 64, maxExamples := 11}
  ensure (dynamic.isSuccess && (← last.get) ==
    [28,1,0,1,1,1,0,1,1,0,1,1,0,1,1,0,0,0,0,1,0,1,0,0,1,1,0,1,1])
    "changed bounds corrupted the suffix"
  let invalid ← replay (Internal.encode #[.integer 2,.integer 30,.integer 0]) sized
  ensure (invalid.status == .overrun) "explicit replay repaired an invalid element"

def main : IO UInt32 := do
  Tests.Replay.run
  probes
  check! "nested thresholds" thresholds {seed := some 33, maxExamples := 32}
  check! "wide round trip" wide {seed := some 41, maxExamples := 64}
  runTests (hegel_suite% in Tests.Registered)
