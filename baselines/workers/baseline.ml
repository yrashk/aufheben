open Hegel
module J = Yojson.Safe
module U = Yojson.Safe.Util

exception Counterexample

let field o k = U.member k o
let number o k = U.to_int (field o k)
let flag o k = field o k = `Bool true
let event draws verdict = `Assoc ["draws", `List draws; "verdict", `String verdict]
let contains s needle =
  let n = String.length needle in
  let rec loop i =
    i + n <= String.length s && (String.sub s i n = needle || loop (i+1))
  in loop 0

let check req =
  let p = field req "program" in
  let n = number p in
  let settings = {
    (Settings.create ~test_cases:(number req "budget") ~seed:(number req "seed") ()) with
    database = Disabled; derandomize = false; verbosity = Quiet;
    phases = [Generate; Shrink]; report_multiple_failures = false;
    stop_on_first_failure = true; print_blob = false;
    suppress_health_check = if flag p "suppress_filter" then [Filter_too_much] else []
  } in
  let failure_blobs = match field req "blob" with `String blob -> [blob] | _ -> [] in
  let events = ref [] in
  let body tc =
    let prior = !events in
    events := event [] "interrupted" :: prior;
    let ints () = integers ~min_value:(n "lo") ~max_value:(n "hi") () in
    let one x = [`Int x], x in
    let draws, x =
      match U.to_string (field p "kind") with
      | "boolean" -> [`Bool (draw tc (booleans ()))], 0
      | "weighted" -> [`Bool (draw tc (booleans ~p:(U.to_number (field p "p")) ()))], 0
      | "integer" -> one (draw tc (ints ()))
      | "affine" -> one (draw_silent tc (map (fun x -> x * n "scale" + n "offset") (ints ())))
      | "dependent" ->
        let a = draw tc (ints ()) in
        let b = draw tc (ints ()) in
        let c = draw tc (integers ~min_value:(min a b) ~max_value:(max a b) ()) in
        [`Int a; `Int b; `Int c], a
      | "list" ->
        (* F06 control. Leaf maps are fused. A composite adds a grouping span. *)
        let raw = ints () in
        let elements = if flag req "group_elements"
          then with_printer (Generators.printer raw) (composite (fun child -> draw_silent child raw))
          else if flag req "map_elements"
          then with_printer (Generators.printer raw) (map Fun.id raw)
          else raw in
        let xs = draw tc (lists elements ~min_size:(n "minimum") ~max_size:(n "maximum") ()) in
        [`List (List.map (fun x -> `Int x) xs)], List.fold_left (+) 0 xs
      | kind -> invalid_arg kind
    in
    let reject = (flag p "even_only" && x mod 2 <> 0) ||
                 (field p "multiple_of" <> `Null && x mod n "multiple_of" <> 0) in
    let fail = field p "fail_at" <> `Null && x >= n "fail_at" &&
               (field p "fail_through" = `Null || x <= n "fail_through") in
    events := event draws (if reject then "reject" else if fail then "fail" else "pass") :: prior;
    if reject then assume tc false;
    if fail then raise Counterexample
  in
  let status =
    try run_hegel_test ~settings ~failure_blobs body; "pass" with
    | Counterexample -> "fail"
    | Failure msg when contains msg "FilterTooMuch" -> "health_check"
    | Failure msg when contains msg "Unsatisfiable" -> "unsatisfiable"
  in
  `Assoc ["trace", `List (List.rev !events); "status", `String status]

let emit x = print_endline (J.to_string x)
let () =
  emit (`Assoc ["binding", `String Hegel.version; "compiler", `String Sys.ocaml_version]);
  try while true do
    let line = read_line () in
    try emit (check (J.from_string line))
    with exn -> emit (`Assoc ["error", `String (Printexc.to_string exn)])
  done with End_of_file -> ()
