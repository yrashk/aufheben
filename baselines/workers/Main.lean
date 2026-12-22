import Hegel
import Lean.Data.Json

open Lean Hegel Hegel.Property

def field {α : Type} [FromJson α] (p : Json) (key : String) (fallback : α) : α :=
  (p.getObjValAs? α key).toOption.getD fallback

def evaluate (p : Json) : Property (Json × Int) := do
  let lo := field p "lo" (0 : Int)
  let hi := field p "hi" (0 : Int)
  let ints := Gen.int lo hi
  match field p "kind" "" with
  | "integer" =>
    let v ← draw ints
    return (toJson [v], v)
  | "affine" =>
    let v ← draw ((fun n => n * field p "scale" (0 : Int) + field p "offset" (0 : Int)) <$> ints)
    return (toJson [v], v)
  | "dependent" =>
    let a ← draw ints
    let b ← draw ints
    let c ← draw (Gen.int (min a b) (max a b))
    return (toJson [a,b,c], a)
  | "list" =>
    let xs ← draw (Gen.list ints (field p "minimum" 0) (field p "maximum" 0))
    return (toJson [xs], xs.sum)
  | "boolean" | "weighted" =>
    let v ← draw (Gen.bool (field p "p" 0.5))
    return (toJson [v], 0)
  | _ => Hegel.Property.failure "unsupported"

def event (values : Json) (verdict : String) : Json :=
  Json.mkObj [("draws", values), ("verdict", toJson verdict)]

def body (p : Json) (events : IO.Ref (Array Json)) : Property Unit := do
  io (events.modify (·.push (event (.arr #[]) "interrupted")))
  let (values, x) ← evaluate p
  let multiple := field p "multiple_of" (1 : Int)
  let rejected := (field p "even_only" false && x % 2 != 0) || x % multiple != 0
  let failed := field p "fail_at" (x+1) <= x && x <= field p "fail_through" x
  let verdict := if rejected then "reject" else if failed then "fail" else "pass"
  io (events.modify fun es => es.pop.push (event values verdict))
  assume (!rejected)
  if failed then Hegel.Property.failure "baseline" "counterexample"

def runRequest (req : Json) : IO Json := do
  let p ← IO.ofExcept (req.getObjVal? "program")
  let seed ← IO.ofExcept (req.getObjValAs? Nat "seed")
  let budget ← IO.ofExcept (req.getObjValAs? Nat "budget")
  let settings : Settings := {
    maxExamples := budget.toUInt64, seed := some seed.toUInt64, database := none
    reportMultipleFailures := false, phases := #[.generate, .shrink], printBlob := false
    suppressHealthCheck := if field p "suppress_filter" false then #[.filterTooMuch] else #[] }
  let events ← IO.mkRef #[]
  let prop := body p events
  let status ← match req.getObjValAs? String "blob" with
    | .ok blob => do
      let result ← replay blob prop settings
      pure (if result.status == .failed then "fail" else "error")
    | .error _ => do
      let report ← Hegel.check "baseline" prop settings
      match report.outcome with
      | .passed => pure "pass"
      | .failed => pure "fail"
      | _ => pure (if report.message.contains "FilterTooMuch" then "health_check"
                   else if report.message.contains "Unsatisfiable" ||
                           report.message.startsWith "No valid examples completed;" then "unsatisfiable"
                   else report.message)
  return Json.mkObj [("trace", .arr (← events.get)), ("status", toJson status)]

def main : IO Unit := do
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  stdout.putStrLn (Json.mkObj [("core", toJson (← engineVersion)), ("compiler", toJson Lean.versionString)]).compress
  stdout.flush
  repeat
    let line ← stdin.getLine
    if line.isEmpty then break
    let output ← runRequest (← IO.ofExcept (Json.parse line))
    stdout.putStrLn output.compress
    stdout.flush
