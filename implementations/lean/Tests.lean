import Hegel.Clones
import Hegel.Floats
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

private def listThresholds : Property Unit := do
  let minimum ← draw (Gen.nat 1 4)
  let bound ← draw (Gen.int 2 12)
  let threshold ← draw (Gen.int 1 bound)
  let seed ← draw Gen.uint64
  let witness (limit : Int) : Property Unit := do
    let xs ← draw (Gen.array (Gen.int 0 bound) minimum (minimum+3))
    assertThat (xs.foldl (· + ·) 0 < limit) "list sum"
  let report ← io (check "list" (witness threshold) {seed := some seed})
  let some bug := report.failures[0]? | Hegel.Property.failure "missed list failure"
  let reproduced ← io (replay bug.blob (witness threshold))
  let fixed ← io (replay bug.blob (witness (threshold+1)))
  assertThat (reproduced.status == .failed && fixed.status == .passed) "wrong minimum sum"

private def wide : Property Unit := do
  let bound ← draw (Gen.nat 127 1024)
  let high := (2 : Int)^bound
  let v ← draw (Gen.intRange (-high) high)
  assertThat (Gen.decodeInt (Gen.encodeInt v.val) == v.val) "signed encoding"
  let values := #[Internal.Value.integer v.val, .boolean true, .integer (-high-1), .integer high]
  assertThat (Internal.decode (Internal.encode values) == some values) "tape round trip"

private def probes : IO Unit := do
  let motif : Int := 91020243411355680035258945
  let distant := motif + motif * 2^32400 + 2^32680
  let saved := "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
  ensure (Internal.encode #[.integer distant] == saved) "copy across 4050 bytes"
  ensure (Internal.decode saved == some #[.integer distant]) "read distant copy"
  let edge : Int := 0x01000100010001000100
  ensure (Internal.encode #[.integer (edge + edge * 2^8032 + 2^8112)] ==
    "AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER") "1025-byte recording"
  let signed : Array Int := #[-63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769, 2983, -8, 12456, 27038, -2876, -371, 6469, 2019, -407, -29, -20379, -24741, 335, -981, -32768, 20419, -571, 17403, 8989, -3263]
  ensure (Internal.encode (signed.map Internal.Value.integer) ==
    "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=")
    "seven-bit header for a reduced signed list"
  ensure (Internal.encode #[.integer ((2 : Int)^1087)] == "AXiczcAxAQAADMKw7p1qXlyDDHLUmxkiUycBFQ==") "147-byte dynamic encoding"
  let x := (2 : Int)^480
  let nested := Internal.encodeRecords #[.integer x, .integer (x+1)]
  ensure (Internal.encode #[.clone nested.data] == "AXicpcwxDQBACMDA9pNf8IR/W5DgAG7oWIH/OkRy4yxkzwI8IgCa") "adjacent child integers"
  let y := (2 : Int)^1024
  let repeated := Internal.encodeRecords #[.integer y, .integer y]
  ensure (Internal.encode #[.clone repeated.data] == "AXiczc6xDQAACMOwFImFr/kcvmgzZLaArh+z+FMI4wDkCQEh") "long repeated child integers"
  -- A true flag followed by one surrogate endpoint or an oversized word.
  for blob in ["AAIAAAABAQQBAAAAANgAAA==", "AAIAAAABAQQBAAAA/98AAA==",
               "AAIAAAABAQQBAAAAAAARAA==", "AAIAAAABAQQBAAAA/////w=="] do
    let before ← replay blob (do
      let b ← draw Gen.bool
      assertThat (!b) "flag")
    ensure (before.status == .failed) "unused text prevented replay"
    let consumed ← replay blob (do
      let _ ← draw Gen.bool
      let _ ← draw (Gen.text 1 1 none))
    ensure (consumed.status == .overrun) "drew non-scalar text"
  ensure (Internal.decode "AAIAAAABAQQBAAAAANgA" == none) "accepted truncated text"
  let blob := "AXicfcahAQAABATAe5H99xU17QaJjhd1sAkyAFI="
  let listSum (threshold : Int) : Property Unit := do
    let xs ← draw (Gen.array (Gen.int 0 2) 5 7)
    assertThat (xs == #[0,0,0,2,2]) "wrong list"
    assertThat (xs.foldl (· + ·) 0 < threshold) "list sum"
  ensure ((← replay blob (listSum 4)).status == .failed) "missed list failure"
  ensure ((← replay blob (listSum 5)).status == .passed) "stale list failure"
  let sumBelow (lo hi : Nat) (bound threshold : Int) : Property Unit := do
    let xs ← draw (Gen.array (Gen.int 0 bound) lo hi)
    assertThat (xs.foldl (· + ·) 0 < threshold) "list sum"
  let events ← IO.mkRef (#[] : Array Event)
  let observe : Observer := fun e => events.modify (·.push e)
  let reduced ← checkObserved "list" (sumBelow 5 7 2 4)
    {seed := some 4347296510, maxExamples := 9} observe
  ensure ((← events.get).size == 164 && reduced.failures[0]?.map (·.blob) == some blob)
    "list reduction missed the coordinated minimum"
  events.set #[]
  let _ ← checkObserved "list progress" (sumBelow 3 5 3 9)
    {seed := some 1451900, maxExamples := 3} observe
  let progress ← events.get
  let proposals := (progress.extract 131 137).map fun e => e.nodes.map Internal.Node.value
  let triple (a b c : Int) : Array Internal.Value :=
    #[.boolean true,.integer a,.boolean true,.integer b,.boolean true,.integer c,.boolean false]
  ensure (progress.size == 198 && progress[130]?.map (·.accepted) == some true &&
    proposals == #[triple 3 0 3, triple 3 1 3, triple 3 3 0,
                   triple 3 3 1, triple 3 3 2, triple 1 1 1])
    "wrong list pass order after a deletion"
  for (threshold,count) in [(1,58),(2,63)] do
    events.set #[]
    let _ ← checkObserved "partial cuts" (sumBelow 3 4 2 threshold)
      {seed := some 1451875, maxExamples := 1} observe
    let trace ← events.get
    ensure (trace.size == count) "unexpected partial cut count"
    for e in trace.extract 36 39 do
      ensure (e.phase == "shrink" && e.result.status == .overrun && !e.accepted &&
        e.nodes.map Internal.Node.value == #[.boolean true,.integer 0,.boolean true,.integer 2,.boolean true])
        "interrupted list proposal"
  events.set #[]
  let _ ← checkObserved "fixed pair" (sumBelow 2 2 5 1) {seed := some 0, maxExamples := 32} observe
  let pair ← events.get
  ensure (pair.size == 21 && pair.back!.nodes.map Internal.Node.value == #[.integer 0,.integer 1])
    "fixed pair minimum"
  events.set #[]
  let _ ← checkObserved "pair order" (sumBelow 2 2 9 7)
    {seed := some 8802065995614469676, maxExamples := 3} observe
  let reordered ← events.get
  let attempts := (reordered.extract 33 37).map fun e => e.nodes.map Internal.Node.value
  ensure (reordered.size == 37 && attempts ==
    #[#[.integer 0,.integer 1], #[.integer 7], #[.integer 7], #[.integer 0,.integer 7]])
    "sorting promoted fixed-pair probes"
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

  -- Fair and weighted Booleans enter the same copy group. The middle
  -- choice remains forced, even when the outer choices are candidates.
  let flags ← IO.mkRef (#[] : Array (Bool × Bool × Bool))
  let probeFlags : Property Unit := do
    let a ← draw (Gen.withSpan "boolean" Gen.bool)
    let b ← draw (Gen.withSpan "boolean" (Gen.bool 0))
    let c ← draw (Gen.withSpan "boolean" Gen.bool)
    flags.modify (·.push (a,b,c))
  let booleans ← check "Boolean copy" probeFlags {seed := some 0, maxExamples := 11}
  ensure (booleans.isSuccess && (← flags.get)[10]? == some (false,false,false))
    "weighted Boolean changed the copy schedule"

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

  let byTotal : Property Unit := do
    let choices ← draw (Gen.countedIntegers 8 true)
    let total := (choices.extract 1 choices.size).foldl (· + ·) 0
    assume (total % 7 == 0)
    last.set [total]
  let spare := Internal.encode #[.integer 2, .integer 3, .integer 4, .integer 8]
  ensure ((← replay spare byTotal).status == .passed && (← last.get) == [7])
    "the count and spare reading must stay outside the total"

  let meter (shared : Bool) : Property Unit := do
    let xs ← draw (Gen.countedIntegers 10 shared)
    last.set xs.toList
    assertThat ((xs.extract 1 xs.size).foldl (· + ·) 0 < 13) "total"
  let opts : Settings := {seed := some 275, maxExamples := 1, phases := #[.generate]}
  let history ← IO.mkRef (#[] : Array String)
  let found ← checkObserved "meter" (meter false) opts (fun e => history.modify (·.push e.phase))
  ensure ((← last.get) == [3,7,3,3] && found.failures.size == 1 &&
    (← history.get) == #["generate","unreported","unreported","unreported","unreported","final"])
    "wrong unshrunk total history"
  ensure ((← check "meter" (meter true) opts).isSuccess && (← last.get) == [3,2,1,1])
    "shared limit did not repair total"

  let positive : Property Unit := do
    let xs ← draw (Gen.countedIntegers 10 false)
    last.set xs.toList
    assertThat ((xs.extract 1 xs.size).foldl (· + ·) 0 == 0) "positive"
  for seed in [38,275] do
    let unitResult ← check "unit" positive {seed := some seed, maxExamples := 1}
    ensure (unitResult.failures.size == 1 && (← last.get) == [1,1]) "lost unit reading"

  let emptyTotal : Property Unit := do
    let xs ← draw (Gen.countedIntegers 10 false)
    last.set xs.toList
    let total := (xs.extract 1 xs.size).foldl (· + ·) 0
    assume (total % 13 == 0)
    assertThat (total > 13) "total"
  let shrunk ← check "total" emptyTotal {seed := some 275, maxExamples := 1}
  ensure (shrunk.failures.size == 1 && (← last.get) == [0]) "empty total did not fail"

  let wide : Property Unit := do
    let xs ← draw (Gen.countedIntegers 2147483647 true)
    last.set xs.toList
  let pair := Internal.encode #[.integer 2, .integer 1, .integer 1073741823]
  ensure ((← replay pair wide).status == .passed && (← last.get) == [2,1,1073741823])
    "small counts must work with wide replay bounds"
  let outside := Internal.encode #[.integer 2, .integer 1, .integer 1073741824]
  ensure ((← replay outside wide).status == .overrun) "sized bound lost during replay"
  let missing := Internal.encode #[.integer 2147483647]
  ensure ((← replay missing wide).status == .overrun) "missing suffix accepted"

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

private def collectionChecks : IO Unit := do
  -- F158. Sampling a singleton still consumes a choice. Give each logical
  -- generator one span in addition to the underlying primitive span.
  let rows ← IO.mkRef (#[] : Array (Array (Bool × String)))
  let pair := Gen.pair (Gen.withSpan "boolean" Gen.bool) (Gen.element #["v0"])
  let p : Property Unit := do
    let xs ← draw (Gen.array pair 0 3)
    rows.modify (·.push xs)
  let r ← check "record mutation" p {seed := some 7681369315912972329, maxExamples := 31}
  ensure (r.isSuccess && (← rows.get)[14]? == some #[(true,"v0"),(true,"v0"),(false,"v0")])
    "singleton sample changed the mutation order"

  let unique := Gen.uniqueArray (Gen.int 0 3) 2 5
  let distinct : Property Unit := do
    let xs ← draw unique
    assertThat (xs.size >= 2 && xs.size <= 4 && xs.toList.eraseDups == xs.toList) "duplicates"
  let tested ← check "distinct" distinct {seed := some 17, maxExamples := 80}
  ensure (tested.isSuccess && tested.stats.valid == 80 && tested.stats.invalid > 0)
    "duplicate retries were not interrupted"
  let forced : Property Unit := do
    let xs ← draw (Gen.uniqueArray (Gen.int 0 2) 1 2)
    assertThat (xs == #[1]) "unexpected distinct integers"
  let attempts := Array.flatten (Array.replicate 5 #[Internal.Value.boolean true,.integer 1])
  -- Four duplicate retries force the stop. Earlier stops still need a flag.
  for suffix in [#[], #[.boolean false], #[.boolean true], #[.integer 1]] do
    let ok ← replay (Internal.encode (attempts ++ suffix)) forced
    ensure (ok.status == .passed) "forced stop mismatch"
  let short ← replay (Internal.encode (attempts.extract 0 8)) forced
  ensure (short.status == .overrun) "missing ordinary stop"

  let filtered : Property Unit := do
    let x ← draw (Gen.filter (fun n => n%2 == 1) (Gen.int 0 6))
    assertThat (x == 3) "wrong match"
  let success ← replay (Internal.encode #[.integer 0,.integer 2,.integer 3]) filtered
  let exhausted ← replay (Internal.encode #[.integer 0,.integer 2,.integer 4,.integer 3]) filtered
  ensure (success.status == .passed && exhausted.status == .overrun) "filter exceeded three attempts"

  let positions : Property Unit := do
    let xs ← draw (Gen.selectMap #["a","b","a"] 2 2 pure true)
    assertThat (xs == #["a","a"]) "position reused"
  ensure ((← replay (Internal.encode #[.integer 2,.integer 0]) positions).status == .passed)
    "equal elements at different positions were merged"
  ensure ((← replay (Internal.encode #[.integer 2,.integer 2]) positions).status == .overrun)
    "stale population index accepted"

private def binaryTrees : IO Unit := do
  let shape : Property Unit := do
    let (count,height) ← draw (Gen.binaryTree 5 7 (pure (1,0) : Gen (Nat × Nat))
      (fun (n,d) (m,e) => (n+m, 1 + max d e)))
    assertThat (1 <= count && count <= 7 && height <= 5) "tree limits"
  check! "binary trees" shape {seed := some 1451980, maxExamples := 128}

  -- F166. The first leaf is discarded and the next pair sums to three.
  let sum (depth leaves : Nat) (lo hi : Int) : Property Unit := do
    let leaf := Gen.withSpan "integer" (Gen.int lo hi)
    let x ← forAll (Gen.binaryTree depth leaves leaf (· + ·))
    assertThat (x != 3) "tree"
  let observed := fun (_ : Event) => pure ()
  let completed ← replayObserved "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
    (sum 2 11 (-3) 3) {} observed
  ensure (completed.result.status == .failed && completed.nodes.size == 11)
    "lost a complete retry"

  -- F168. The target and all attempts share one outer span.
  let rows ← IO.mkRef #[]
  let report ← checkObserved "tree spans" (sum 1 127 1 1)
    {seed := some 3812040369152456223, maxExamples := 12} (fun e => rows.modify (·.push e))
  let events ← rows.get
  ensure (report.isSuccess && events.size == 12 && events[11]!.result.annotations == #["value = 1"])
    "root span changed callback twelve"

  -- F169. A third stop is forced, so it can be synthesized on short tapes.
  let xs : Internal.Tape := #[.boolean false,.integer 1,.boolean true,
    .boolean false,.integer 2,.boolean true,.boolean false,.integer 3]
  for suffix in [#[], #[.boolean true], #[.integer 2]] do
    let e ← replayObserved (Internal.encode (xs ++ suffix)) (sum 0 1 1 3) {} observed
    ensure (e.result.status == .failed && e.nodes.map Internal.Node.value == xs.push (.boolean false))
      "forced stop not reconstructed"
  for n in [2,5] do
    let result ← replay (Internal.encode (xs.extract 0 n)) (sum 0 1 1 3)
    ensure (result.status == .overrun) "accepted missing ordinary stop"

private def addressLaws : Property Unit := do
  let x ← draw (Gen.ipv4In 0xc0000200 24)
  let y ← draw Gen.ipv6
  let v ← draw (Gen.nat 1 5)
  let z ← draw (Gen.uuid v)
  assertThat (x / 256 == 0xc00002 && y < 2^128) "address bounds"
  assertThat (z / 2^76 % 16 == v && z / 2^62 % 4 == 2) "UUID version or variant"

private def sizedLaws : Property Unit := do
  let bs ← draw (Gen.binary 1 260)
  let s ← draw (Gen.text 2 6 (some "🙂🙂"))
  let c ← draw (Gen.character 0xd7ff 0xe000 "utf-8" "A" "")
  assertThat (1 <= bs.size && bs.size <= 260) "binary bounds"
  assertThat (2 <= s.length && s.length <= 6 && s.toList.all (· == '🙂')) "scalar length"
  assertThat ([65,0xd7ff,0xe000].contains c.toNat) "scalar filter"

private def floatLaws : Property Unit := do
  let x ← draw (Gen.float {min := -1, max := 1, excludeMin := true, excludeMax := true, allowInfinity := false, allowNaN := false})
  let y ← draw (Gen.floatWidth 0.5 1.5 32)
  assertThat (-1 < x && x < 1) "exclusive binary64 interval"
  assertThat (0.5 <= y && y <= 1.5 && y.toFloat32.toFloat == y) "binary32 projection"

private def floatReplay : IO Unit := do
  let prop := fun (fixed : Bool) => (do
    let x ← draw (Gen.floatWidth (width := 32))
    assertThat (fixed || x.toBits != 0x47ed891d20000000) "overflow mapped" : Property Unit)
  let r ← check "float replay" (prop false) {seed := some 9, maxExamples := 1}
  let some f := r.failures[0]? | throw (IO.userError "missing float failure")
  ensure (f.blob == "AAEAAAACNQXqTEdiT84=") "lost raw binary64 choice"
  ensure ((← replay f.blob (prop false)).status == .failed) "no float reproduction"
  ensure ((← replay f.blob (prop true)).status == .passed) "stale float predicate"
  let bounded : Property Unit := do
    let _ ← draw (Gen.floatWidth (lo := 0) (width := 32))
    Hegel.Property.failure "counterexample"
  ensure ((← replay f.blob bounded).status == .overrun) "accepted out-of-range raw choice"
  for bits in [0x8000000000000000,0x7ff0000000000123,0xfff8000000000123] do
    let blob := Internal.encode #[.floating bits]
    let result ← replay blob (do
      let y ← draw (Gen.floatBits)
      assertThat (y == bits) "changed payload")
    ensure (result.status == .passed) "changed sign or NaN payload"

private def streamThresholds : Property Unit := do
  let seed ← draw Gen.uint64
  let limit ← draw (Gen.int 1 8)
  let plan := #[StreamStep.clone 0, .clone 1, .int 2 0 10, .int 2 0 10]
  let witness (bound : Int) : Property Unit := do
    let #[.inl x, .inl y] ← draw (Gen.streams plan) | Hegel.Property.failure "bad stream"
    assertThat (x+y < bound) "sum"
  let r ← io (check "child sum" (witness limit) {seed := some seed, maxExamples := 64})
  let some bug := r.failures[0]? | Hegel.Property.failure "no child counterexample"
  let again ← io (replay bug.blob (witness limit))
  let fixed ← io (replay bug.blob (witness (limit+1)))
  assertThat (again.status == .failed && fixed.status == .passed) "wrong child minimum"
  let shorter ← io (replay bug.blob (do
    let _ ← draw (Gen.streams (plan.extract 0 3))
    pure ()))
  assertThat (shorter.status == .passed) "replay must allow an unused child suffix"

def main : IO UInt32 := do
  check! "child sums" streamThresholds {seed := some 1452731, maxExamples := 32}
  floatReplay
  check! "float widths" floatLaws {seed := some 1452097, maxExamples := 128}
  check! "byte and text fields" sizedLaws {seed := some 1452056, maxExamples := 128}
  check! "address fields" addressLaws {seed := some 1452041, maxExamples := 128}
  binaryTrees
  collectionChecks
  Tests.Replay.run
  probes
  check! "nested thresholds" thresholds {seed := some 33, maxExamples := 32}
  check! "list thresholds" listThresholds {seed := some 190, maxExamples := 32}
  check! "wide round trip" wide {seed := some 41, maxExamples := 64}
  runTests (hegel_suite% in Tests.Registered)
