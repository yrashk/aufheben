import Hegel
import Lean.Data.Json

open Lean Hegel Hegel.Property Hegel.Internal

private def getVal (p : Json) (key : String) := p.getObjValD key
private def text (p : Json) (key : String) := ((getVal p key).getStr?).toOption.getD ""
private def flag (p : Json) (key : String) := getVal p key == .bool true

private def number (j : Json) : Option Int := do
  if let .ok n := j.getInt? then return n
  let .arr #[.str "integer",.str digits] := j | none
  digits.toInt?

private def wire (i : Int) : Json :=
  if i.natAbs >= 2^63 then .arr #[.str "integer",.str (toString i)] else toJson i

-- Round the input decimal once, including halfway values and subnormals.
private def readFloat (j : Json) : Option Float := do
  if let .arr #[.str "float",bits] := j then
    let n ← number bits
    guard (0 <= n && n < 2^64)
    return Float.ofBits n.toNat.toUInt64
  let .num ⟨m,e⟩ := j | none
  guard (e <= 2048)
  let n := m.natAbs
  let d := 10^e
  if n == 0 then return 0
  let offset := Int.ofNat d.log2 - Int.ofNat n.log2
  let less := (n <<< offset.toNat) < (d <<< (-offset).toNat)
  let k := min 1074 (52 + offset + if less then 1 else 0)
  let numerator := n <<< k.toNat
  let denominator := d <<< (-k).toNat
  let q := numerator / denominator
  let r := numerator % denominator
  let rounded := q + if 2*r > denominator || (2*r == denominator && q%2 == 1) then 1 else 0
  let x := rounded.toUInt64.toFloat.scaleB (-k)
  return if m < 0 then -x else x

private def probability (j : Json) : Option Float := do
  let .num ⟨m,e⟩ := j | none
  guard (m >= 0 && e <= 2048 && m.toNat <= 10^e)
  readFloat j

private def decimal (p : Float) : Json := Id.run do
  if p == 0 then return .num 0
  let bits := p.abs.toBits.toNat
  let exp := bits >>> 52
  let m := bits % 2^52 + if exp == 0 then 0 else 2^52
  let e := 1075 - max 1 exp
  let digits := (m * 5^e) <<< (exp - 1075)
  let cut := min e ((toString digits).length - 18)
  let ten := 10^cut
  let n := Int.ofNat ((digits+ten/2)/ten)
  return .num ⟨if p < 0 then -n else n,e-cut⟩

private def floatJson (x : Float) : Json :=
  if x.isFinite && x.toBits != 0x8000000000000000 then decimal x
  else .arr #[.str "float",wire x.toBits.toNat]

private def floatDraw (x : UInt64) : Json :=
  let digits := (List.range 16).reverse.map fun i =>
    let d := x.toNat / 16^i % 16
    Char.ofNat (if d < 10 then 48+d else 87+d)
  .arr #[.str "f64",.str (String.ofList digits)]

private def binaryJson (xs : ByteArray) : Json := .arr #[.str "bytes", .str (base64 xs)]

private def childSpans (nodes : Array Node) (missing : Option String) : Json := Id.run do
  let mut spans := #[]
  for i in [:nodes.size + 1] do
    let kind := match nodes[i]? with
      | some (.integer ..) => "integer"
      | some (.boolean ..) => "boolean"
      | some _ => ""
      | none => missing.getD ""
    if kind.isEmpty then continue
    let labels := if kind == "integer" then ["12151622342271564127","4292566895643532246"]
                  else ["11831254163728645249","14264759746430117512"]
    for label in labels do
      spans := spans.push (.arr #[.str label,toJson i,toJson (min nodes.size (i+1)),.bool false])
  return .arr spans

private partial def nodeJson : Node → Json
  | .clone children _ missing => Json.mkObj [
      ("type",.str "clone"),("value",.arr (children.map nodeJson)),("was_forced",.bool false),
      ("constraints",Json.mkObj [("spans",childSpans children missing)])]
  | .floating x lo hi minimum => Json.mkObj [
      ("type",.str "float"),("value",if (Float.ofBits x).isNaN then .arr #[.str "float",wire x.toNat] else floatJson (Float.ofBits x)),("was_forced",.bool false),
      ("constraints",Json.mkObj [("min_value",floatJson lo),("max_value",floatJson hi),
        ("smallest_nonzero_magnitude",floatJson minimum),("allow_nan",.bool (lo.isInf && hi.isInf)),
        ("allow_infinity",.bool (lo.isInf || hi.isInf))])]
  | .bytes x lo hi => Json.mkObj [
      ("type",.str "bytes"),("value",binaryJson (ByteArray.mk x)),("was_forced",.bool false),
      ("constraints",Json.mkObj [("min_size",toJson lo),("max_size",toJson hi)])]
  | .text x lo hi xs => Json.mkObj [
      ("type",.str "string"),("value",.str x),("was_forced",.bool false),
      ("constraints",Json.mkObj [("min_size",toJson lo),("max_size",toJson hi),("intervals",toJson xs)])]
  | .integer x lo hi => Json.mkObj [
      ("type",.str "integer"),("value",wire x),("was_forced",.bool false),
      ("constraints",Json.mkObj [("min_value",wire lo),("max_value",wire hi),
        ("shrink_towards",toJson 0),("weights",.null)])]
  | .continuation x p forced => Json.mkObj [("type",.str "boolean"),("value",.bool x),
      ("was_forced",.bool forced),("constraints",Json.mkObj [("p",decimal p)])]
  | .boolean x p => Json.mkObj [
      ("type",.str "boolean"),("value",.bool x),("was_forced",.bool (p == 0 || p == 1)),
      ("constraints",Json.mkObj [("p",decimal p)])]

private def eventJson (draws : Json) (e : Event) : Json :=
  let verdict := match e.result.status with
    | .passed => "pass" | .failed => "fail" | .discarded => "reject" | _ => "interrupted"
  let nodes := if e.phase == "unreported" then Json.null else .arr (e.nodes.map nodeJson)
  Json.mkObj <| [("phase",.str e.phase),("draws",draws),("verdict",.str verdict),
                 ("choice_nodes",nodes)] ++
    (if e.phase == "shrink" then [("accepted",.bool e.accepted)] else [])

private def scalar (p : Json) : Option (Gen Json) := do
  match text p "kind" with
  | "float" =>
    let width ← (getVal p "width").getNat?.toOption
    let lo ← if getVal p "lo" == .null then some (-Floats.inf) else readFloat (getVal p "lo")
    let hi ← if getVal p "hi" == .null then some Floats.inf else readFloat (getVal p "hi")
    let lo := if flag p "lo_open" then Gen.floatStep width true lo else lo
    let hi := if flag p "hi_open" then Gen.floatStep width false hi else hi
    let _ ← Floats.domain width lo hi
    return floatDraw <$> Gen.floatBits lo hi width
  | "boolean" => return toJson <$> Gen.bool
  | "weighted" =>
    let prob ← probability (getVal p "p")
    return toJson <$> Gen.bool prob
  | "integer" | "affine" =>
    let lo ← number (getVal p "lo")
    let hi ← number (getVal p "hi")
    guard (lo <= hi)
    let ints := Gen.int lo hi
    if text p "kind" == "integer" then return wire <$> ints
    let a ← number (getVal p "scale")
    let b ← number (getVal p "offset")
    return (fun x => wire (a*x+b)) <$> Gen.withSpan "integer" ints
  | _ => none

private def sizes (p : Json) : Option (Nat × Nat) := do
  let lo ← (getVal p "minimum").getNat?.toOption
  let hi ← (getVal p "maximum").getNat?.toOption
  guard (lo <= hi && hi <= 1024)
  return (lo,hi)

-- Labels depend on structure, never scalar bounds or the contents of a sample.
private def recipe (p : Json) : Nat → Option (String × Gen Json)
  | 0 => none
  | fuel+1 => do
    let kind := text p "kind"
    let wrap := fun (label : String) (g : Gen Json) => (label, Gen.withSpan label g)
    let flags := Gen.withSpan "boolean" Gen.bool
    match kind with
    | "constant" => return wrap kind (pure (getVal p "value"))
    | "sample" =>
      let .arr xs := getVal p "values" | none
      guard (!xs.isEmpty)
      return wrap kind do return xs[← Gen.nat 0 (xs.size-1)]!
    | "tuple" | "branch" =>
      let .arr xs := getVal p "parts" | none
      let children ← xs.mapM (fun x => recipe x fuel)
      let label := kind ++ "(" ++ String.intercalate "," (children.toList.map Prod.fst) ++ ")"
      let gs := children.map Prod.snd
      if kind == "branch" then
        guard (!gs.isEmpty)
        return wrap label do
          let some selected := gs[← Gen.nat 0 (gs.size-1)]? | Gen.invalid "Invalid branch"
          selected
      return wrap label (Json.arr <$> gs.mapM id)
    | "sequence" =>
      guard (getVal p "fail_at" == .null)
      let (lo,hi) ← sizes p
      let (label,g) ← recipe (getVal p "element") fuel
      return wrap ("sequence(" ++ label ++ ")") (Json.arr <$> Gen.array g lo hi)
    | "permutation" | "subsequence" | "dict" =>
      let .arr xs := getVal p "values" | none
      let (lo,hi) ← if kind == "permutation" then some (xs.size,xs.size) else sizes p
      guard (lo <= xs.size)
      if kind == "dict" then
        let keys ← xs.mapM (fun x => x.getStr?.toOption)
        guard (keys.toList.eraseDups.length == keys.size)
        let pairs := Gen.selectMap keys lo hi (fun k => do return (k, Json.bool (← flags)))
        return wrap kind ((fun a => Json.mkObj a.toList) <$> pairs)
      return wrap kind (Json.arr <$> Gen.selectMap xs lo hi pure (kind == "subsequence"))
    | "list" | "unique" | "set" | "flatmap" | "filter" =>
      guard (getVal p "fail_at" == .null)
      let a ← number (getVal p "lo")
      let b ← number (getVal p "hi")
      guard (a <= b)
      let ints := Gen.withSpan "integer" (Gen.int a b)
      if kind == "filter" then
        let d ← number (getVal p "divisor")
        guard (d != 0)
        return wrap kind (wire <$> Gen.filter (fun n => n % d != 0) ints)
      if kind == "flatmap" then
        guard (a >= 0 && b <= 1024)
        return wrap kind do
          let n ← ints
          return .arr #[wire n,toJson (← Gen.array flags n.toNat n.toNat)]
      let (lo,hi) ← sizes p
      if kind == "list" then return wrap kind (Json.arr <$> Gen.array (wire <$> ints) lo hi)
      guard (lo <= (b-a+1).toNat)
      return wrap kind do
        let values ← Gen.uniqueArray ints lo hi
        if kind == "set" then return .arr #[.str "set",.arr ((values.qsort (· < ·)).map wire)]
        return .arr (values.map wire)
    -- Choose copy spans by generator type, then compare probabilities.
    -- Normalize here so enclosing tuple labels agree as well.
    | "weighted" => return wrap "boolean" (← scalar p)
    | _ => return wrap kind (← scalar p)

private def hex128 (n : Nat) : Json := .str <| String.ofList <|
  (List.range 32).reverse.map fun i =>
    let d := n / 16^i % 16
    Char.ofNat (if d < 10 then 48+d else 87+d)

private def dotted (n : UInt32) : Json :=
  .str <| String.intercalate "." <| [3,2,1,0].map fun i => toString (n.toNat / 256^i % 256)

private def generator (p : Json) (replaying := false) : Option (Gen Json) := do
  if text p "kind" == "binary" then
    let (a,b) ← sizes p
    return binaryJson <$> Gen.binary a b
  if text p "kind" == "text" then
    let (a,b) ← sizes p
    return Json.str <$> Gen.text a b (getVal p "alphabet").getStr?.toOption
  if text p "kind" == "characters" then
    let a ← (getVal p "min_codepoint").getNat?.toOption
    let b ← (getVal p "max_codepoint").getNat?.toOption
    return (fun c => Json.str (String.singleton c)) <$> Gen.character a b (text p "codec")
      (text p "include_characters") (text p "exclude_characters")
  if text p "kind" == "ipv4" then
    if getVal p "base" == .null then return dotted <$> Gen.ipv4
    let base ← (getVal p "base").getNat?.toOption
    let bits ← (getVal p "prefix").getNat?.toOption
    guard (base < 2^32 && bits <= 32 && base % 2^(32-bits) == 0)
    return dotted <$> Gen.ipv4In base.toUInt32 bits
  if text p "kind" == "ipv6" then
    if flag p "mixed" then return Sum.elim dotted hex128 <$> Gen.ipAddress
    return hex128 <$> Gen.ipv6
  if text p "kind" == "uuid" then
    let version ← (getVal p "version").getNat?.toOption
    guard (version <= 5 && (version == 0 || !flag p "allow_nil"))
    return hex128 <$> Gen.uuid version (flag p "allow_nil")
  if text p "kind" == "tree" then
    let lo ← number (getVal p "lo")
    let hi ← number (getVal p "hi")
    let depth ← (getVal p "depth").getNat?.toOption
    let leaves ← (getVal p "leaves").getNat?.toOption
    guard (lo <= hi && leaves > 0 && leaves < 2^64 && depth <= 1024)
    let leaf := Gen.withSpan "integer" (wire <$> Gen.int lo hi)
    return Gen.binaryTree depth leaves leaf fun a b => .arr #[a,b]
  if text p "kind" == "dependent" then
    let lo ← number (getVal p "lo")
    let hi ← number (getVal p "hi")
    guard (lo <= hi)
    return do
      let a ← Gen.int lo hi
      let b ← Gen.int lo hi
      let c ← Gen.int (min a b) (max a b)
      return .arr #[wire a, wire b, wire c]
  if ["counted", "counted-sum"].contains (text p "kind") then
    let hi ← number (getVal p "hi")
    guard (number (getVal p "lo") == some 0 && hi >= 0 && (hi <= 1024 || replaying && hi < 2^63))
    return toJson <$> Gen.countedIntegers hi.toNat (flag p "sized")
  if text p "kind" == "list" && getVal p "fail_at" != .null then
    let (lo,hi) ← sizes p
    guard (lo < hi || lo == 2 && hi == 2)
    guard (number (getVal p "lo") == some 0)
    let threshold ← number (getVal p "fail_at")
    guard (threshold > 0)
    return (← recipe (p.setObjVal! "fail_at" .null) 33).2
  return (← recipe p 33).2

private def streams (p : Json) (draws : IO.Ref Json) : Option (Gen Json) := do
  let .arr steps := getVal p "steps" | none
  let plan ← steps.mapM fun step => do
    let .arr args := step | none
    let source ← ((← args[1]?).getNat?).toOption
    match args[0]? with
    | some (.str "clone") => return StreamStep.clone source
    | some (.str "boolean") => return StreamStep.boolean source
    | some (.str "int") =>
      let lo ← number (args[2]?.getD (getVal p "lo"))
      let hi ← number (args[3]?.getD (getVal p "hi"))
      guard (lo <= hi)
      return StreamStep.int source lo hi
    | _ => none
  let record := fun (x : StreamDraw) => draws.modify fun values =>
    let val := match x with
      | .inl n => wire n
      | .inr b => Json.bool b
    match values with
    | .arr xs => Json.arr (xs.push val)
    | _ => Json.arr #[val]
  return (fun xs => wire (xs.foldl (fun n x => n + Sum.elim id (fun b => if b then 1 else 0) x) 0))
    <$> Gen.streams plan 100 record

private def body (p : Json) (g : Gen Json) (reproducing : Bool)
    (draws : IO.Ref Json) : Property Unit := do
  draws.set (.arr #[])
  let value ← draw g
  if text p "kind" != "streams" then
    draws.set (if ["counted", "counted-sum", "dependent"].contains (text p "kind") then value else .arr #[value])
  let mut subject := value
  if text p "kind" == "counted" then
    subject := (value.getArrVal? 0).toOption.getD Json.null
  if ["list", "counted-sum"].contains (text p "kind") && getVal p "fail_at" != .null then
    let .arr xs := value | Hegel.Property.failure "expected an integer list"
    let readings := if text p "kind" == "counted-sum" then xs.extract 1 xs.size else xs
    let some ints := readings.mapM number | Hegel.Property.failure "expected integer choices"
    subject := wire (ints.foldl (· + ·) 0)
  if let some x := number subject then
    if flag p "even_only" then assume (x%2 == 0)
    if let some k := number (getVal p "multiple_of") then assume (x%k == 0)
    if let some lo := number (getVal p "fail_at") then
      let hi := (number (getVal p "fail_through")).getD x
      if lo <= x && x <= hi then Hegel.Property.failure "counterexample"
      return
  if reproducing && getVal p "fail_at" == .null then Hegel.Property.failure "counterexample"

private def err (message : String) := Json.mkObj [("error",.str message)]

private def run (req : Json) (defaultBudget := 32) : IO Json := do
  let p := getVal req "program"
  let op := text req "op"
  -- Replay needs the list generator and a fresh evaluation of the sum.
  if op == "replay" && ["list", "integer", "affine", "counted", "counted-sum", "streams"].contains (text p "kind") &&
      getVal p "fail_at" == .null then
    return err "missing failure threshold"
  let sumReplay := op == "replay" && text p "kind" == "list" && getVal p "fail_at" != .null
  if sumReplay && (number (getVal p "fail_at")).isNone then return err "invalid threshold"
  let recipeInput := if sumReplay then p.setObjVal! "fail_at" .null else p
  let draws ← IO.mkRef Json.null
  let branching := text p "kind" == "streams"
  let some g := (if branching then streams p draws else generator recipeInput (op == "replay")) | return err "unsupported"
  unless ["","run","replay"].contains op do return err "unsupported operation"
  let seed := ((number (getVal req "seed")).getD 0).toNat
  let budget := ((getVal req "budget").getNat?).toOption.getD defaultBudget
  let byTotal := text p "kind" == "counted-sum"
  let unitSum := byTotal && op != "replay" && flag p "shrink" && number (getVal p "fail_at") == some 1
  if byTotal && op != "replay" then
    let some hi := number (getVal p "hi") | return err "missing maximum"
    let some lower := number (getVal p "fail_at") | return err "missing threshold"
    let plain := getVal p "shrink" == .bool false && hi >= 1 && hi <= 10 && budget <= 24
    let empty := flag p "shrink" && lower == 0 && hi <= 65
    let unitOK := unitSum && hi >= 1 && hi <= 10 && !flag p "even_only" &&
      (number (getVal p "multiple_of")).getD 1 == 1
    unless budget >= 1 && (plain || empty || unitOK) do return err "unsupported total schedule"
  let settings : Settings := {
    phases := if (byTotal || branching) && !flag p "shrink" then #[.generate] else ({} : Settings).phases
    seed := some seed.toUInt64, maxExamples := budget.toUInt64
    suppressHealthCheck := if flag p "suppress_filter" then #[.filterTooMuch] else #[] }
  let events ← IO.mkRef #[]
  let observe := fun (e : Event) => do
    let mut values ← draws.get
    if e.result.status == .overrun && e.counted.isSome then
      values := .arr (e.nodes.filterMap fun
        | .integer x .. => some (wire x)
        | _ => none)
    events.modify fun xs => xs.push (eventJson values e)
  let prop := body p g (op == "replay") draws
  if op == "replay" then
    let e ← replayObserved (text req "blob") prop settings observe
    if e.result.status != .failed && e.result.status != .passed then
      return err "replay mismatch"
    return Json.mkObj [("event",(← events.get)[0]!),("blob",.str (encode (e.nodes.map Node.value)))]
  let report ← checkObserved "portable" prop settings observe
  if unitSum then
    for e in ← events.get do
      if text e "phase" == "generate" && text e "verdict" == "fail" then
        let .arr xs := getVal e "draws" | return err "invalid packet"
        unless xs[1]? == some (wire 1) do return err "unsupported first reading"
  let mut result := Json.mkObj [("status",.str "pass")]
  if let some f := report.failures[0]? then
    result := Json.mkObj [("status",.str "fail"),("blob",.str f.blob),("draws",← draws.get)]
  else if report.message == "FilterTooMuch" then
    result := Json.mkObj [("status",.str "health_check"),("check",.str "filter_too_much")]
  else if report.message == "Unsatisfiable" then
    result := Json.mkObj [("status",.str "unsatisfiable")]
  else if !report.isSuccess then return err report.message
  return Json.mkObj [("trace",.arr (← events.get)),("result",result)]

-- JsonNumber erases the sign of zero. Preserve negative-zero tokens before parsing.
private def parseWire (s : String) : Except String Json := do
  if !s.contains "-0" then return ← Json.parse s
  let mut quoted := false
  let mut escaped := false
  let mut out := ""
  let mut token := ""
  for c in (s.push ' ').toList do
    if !quoted && (c.isDigit || "-+.eE".toList.contains c) then
      token := token.push c
      continue
    if !token.isEmpty then
      if token.startsWith "-0" && (token.takeWhile fun a => a != 'e' && a != 'E').toString.toList.all
          (fun a => a == '-' || a == '.' || a == '0') then
        let .num _ ← Json.parse token | throw "invalid negative zero"
        out := out ++ (floatJson (Float.ofBits 0x8000000000000000)).compress
      else out := out ++ token
      token := ""
    if !escaped && c == '"' then quoted := !quoted
    escaped := quoted && !escaped && c == '\\'
    out := out.push c
  Json.parse out

-- JSON's ordinary renderer drops the decimal point on integral float values.
private partial def emit (j : Json) (floating := false) : String :=
  match j with
  | .obj obj =>
    let f := floating || text j "type" == "float"
    "{" ++ String.intercalate "," (obj.toList.map fun (k,v) =>
      (Json.str k).compress ++ ":" ++ emit v (f || k == "p")) ++ "}"
  | .arr xs => "[" ++ String.intercalate "," (xs.toList.map (fun v => emit v false)) ++ "]"
  | .num n =>
    let v := toString n
    if floating && !(v.contains '.') then v ++ ".0" else v
  | _ => j.compress

private def render (j : Json) : String := emit j

-- Compare decimal representations by the exact binary64 values they round to.
private partial def normalizeNodes (nodes : Array Json) : Array Json :=
  nodes.map fun node => Id.run do
    if text node "type" == "clone" then
      if let .arr children := getVal node "value" then
        return node.setObjVal! "value" (.arr (normalizeNodes children))
    let c := getVal node "constraints"
    if text node "type" == "float" then
      let bits := fun (v : Json) => match v with
        | .num _ => (readFloat v).map (fun x => toJson x.toBits.toNat) |>.getD v
        | _ => v
      let c := ["min_value","max_value","smallest_nonzero_magnitude"].foldl
        (fun obj k => obj.setObjVal! k (bits (getVal obj k))) c
      return (node.setObjVal! "constraints" c).setObjVal! "value" (bits (getVal node "value"))
    let some p := probability (getVal c "p") | return node
    return node.setObjVal! "constraints" (c.setObjVal! "p" (toJson p.toBits.toNat))

private def normalize (e : Json) : Json := Id.run do
  let .arr nodes := getVal e "choice_nodes" | return e
  return e.setObjVal! "choice_nodes" (.arr (normalizeNodes nodes))

private def verify (paths : List String) : IO Unit := do
  let mut runs := 0
  let mut calls := 0
  let mut replays := 0
  let mut skipped := 0
  for path in paths do
    let doc ← IO.ofExcept (parseWire (← IO.FS.readFile path))
    let rows ← IO.ofExcept (doc.getObjValAs? (Array Json) "runs")
    let budget := ((getVal (getVal doc "settings") "test_cases").getNat?).toOption.getD 32
    for row in rows, i in [:rows.size] do
      let p := getVal row "program"
      if text p "kind" != "streams" && (generator p).isNone then
        skipped := skipped+1
        continue
      let actual ← IO.ofExcept (Json.parse (render (← run row budget)))
      let trace ← IO.ofExcept (row.getObjValAs? (Array Json) "trace")
      let found ← IO.ofExcept (actual.getObjValAs? (Array Json) "trace")
      let result := getVal row "result"
      for a in trace, b in found, k in [:trace.size] do
        if normalize a != normalize b then
          throw (IO.userError s!"{path} row {i} call {k}: expected {a.compress}, got {b.compress}")
      if trace.size != found.size || result != getVal actual "result" then
        throw (IO.userError s!"{path} row {i} result or callback count mismatch")
      runs := runs+1
      calls := calls+trace.size
      if let .str blob := getVal result "blob" then
        let r ← run (Json.mkObj [("op",.str "replay"),("blob",.str blob),("program",p)])
        if normalize (getVal r "event") != normalize trace.back! || text r "blob" != blob then
          throw (IO.userError s!"{path} row {i} replay mismatch")
        replays := replays+1
  if runs == 0 then throw (IO.userError "No supported cases")
  IO.println s!"{runs} runs, {calls} callbacks, {replays} replays, {skipped} unsupported"

def main (args : List String) : IO Unit := do
  if !args.isEmpty then return ← verify args
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  repeat
    let line ← stdin.getLine
    if line.isEmpty then break
    try
      let req ← IO.ofExcept (parseWire line)
      stdout.putStrLn (render (← run req))
    catch ex => stdout.putStrLn (err (toString ex)).compress
    stdout.flush
