open Hegel
module J = Yojson.Safe
open J.Util

let get p key = member key p
let num = function
  | `Int x -> Z.of_int x
  | `Intlit x | `List [`String "integer"; `String x] -> Z.of_string x
  | _ -> invalid_arg "expected integer"
let encode n =
  if Z.numbits n >= 64 then `List [`String "integer"; `String (Z.to_string n)]
  else if Z.fits_int n then `Int (Z.to_int n) else `Intlit (Z.to_string n)

let node choice =
  let kind,value,forced,constraints = match choice with
    | Continuation (p,x,f) -> "boolean", `Bool x, f, ["p",`Float p]
    | Boolean (p,x) -> "boolean", `Bool x, p=0. || p=1., ["p",`Float p]
    | Integer (lo,hi,x) ->
      "integer", encode x, false, ["min_value",encode lo; "max_value",encode hi;
        "shrink_towards",`Int 0; "weights",`Null]
  in
  `Assoc ["type",`String kind; "value",value; "was_forced",`Bool forced;
          "constraints",`Assoc constraints]

let rec scalar tc p =
  let field = get p in
  match field "kind" with
  | `String "dependent" ->
    let gen = Generators.wide_integers ~lo:(num (field "lo")) ~hi:(num (field "hi")) in
    let a = draw tc gen in
    let b = draw tc gen in
    let c = draw tc (Generators.wide_integers ~lo:(Z.min a b) ~hi:(Z.max a b)) in
    `List [encode a; encode b; encode c]
  | `String "sample" -> draw_silent tc (Generators.sampled_from (to_list (field "values")))
  | `String "constant" -> draw_silent tc (Generators.just (field "value"))
  | `String "tuple" -> `List (List.map (scalar tc) (to_list (field "parts")))
  | `String "sequence" ->
    let element = field "element" in
    let collect gen encode =
      let xs = draw tc (Generators.lists gen ~min_size:(to_int (field "minimum"))
                         ~max_size:(to_int (field "maximum")) ()) in
      `List (List.map encode xs)
    in
    (match get element "kind" with
     | `String "boolean" -> collect (Generators.booleans ()) (fun b -> `Bool b)
     | `String "sample" ->
       let options = Array.of_list (to_list (get element "values")) in
       collect (Generators.sample_index (Array.length options)) (Array.get options)
     | _ -> invalid_arg "unsupported sequence element")
  | `String "list" ->
    let gen = Generators.wide_integers ~lo:(num (field "lo")) ~hi:(num (field "hi")) in
    let xs = draw tc (Generators.lists gen ~group_elements:(field "group_elements" <> `Bool false) ~min_size:(to_int (field "minimum"))
                       ~max_size:(to_int (field "maximum")) ()) in
    `List (List.map encode xs)
  | `String "boolean" -> `Bool (draw tc (Generators.booleans ()))
  | `String "weighted" -> `Bool (draw tc (Generators.booleans ~p:(to_number (field "p")) ()))
  | `String ("integer" | "affine") ->
    let g = Generators.wide_integers ~lo:(num (field "lo")) ~hi:(num (field "hi")) in
    if field "kind" = `String "affine" then
      let f x = Z.add (Z.mul x (num (field "scale"))) (num (field "offset")) in
      encode (draw_silent tc (Generators.map f g))
    else encode (draw tc g)
  | _ -> invalid_arg "unsupported generator"

exception Failed of string

let run req =
  let field = get (get req "program") in
  let replay = match get req "op" with
    | `String "replay" -> true
    | `Null | `String "run" -> false
    | _ -> invalid_arg "unsupported operation"
  in
  let history = ref [] in
  let body tc =
    let x = try scalar tc (get req "program") with
      | Did_not_reproduce when phase tc = Shrink ->
        history := `Assoc ["draws",`List []; "choice_nodes",`List (List.map node (choices tc));
          "phase",`String "shrink"; "verdict",`String "interrupted";
          "accepted",`Bool false] :: !history;
        raise Did_not_reproduce
    in
    let score () =
      if field "kind" = `String "list" then
        List.fold_left (fun total v -> Z.add total (num v)) Z.zero (to_list x)
      else num x
    in
    let multiple n = Z.equal (Z.rem (score ()) n) Z.zero in
    let reject = (field "even_only" = `Bool true && not (multiple (Z.of_int 2))) ||
      (field "multiple_of" <> `Null && not (multiple (num (field "multiple_of")))) in
    let fail = if field "fail_at" = `Null then replay else
      Z.geq (score ()) (num (field "fail_at")) &&
      (field "fail_through" = `Null || Z.leq (score ()) (num (field "fail_through"))) in
    let verdict = if reject then "reject" else if fail then "fail" else "pass" in
    let name = match phase tc with
      | Generate -> "generate" | Shrink -> "shrink"
      | Unreported -> "unreported" | Final -> "final"
    in
    let nodes = if phase tc = Unreported then `Null else `List (List.map node (choices tc)) in
    let extra = if phase tc = Shrink then
        ["accepted",`Bool (eligible tc && fail && not reject)] else [] in
    let draws = if field "kind" = `String "dependent" then x else `List [x] in
    let event = `Assoc (["draws",draws; "choice_nodes",nodes;
      "phase",`String name; "verdict",`String verdict] @ extra) in
    history := event :: !history;
    assume tc (not reject);
    if fail then raise (Failed (failure_blob tc))
  in
  let seed = if replay then 0L else Z.to_int64_unsigned (num (get req "seed")) in
  let test_cases = Option.value ~default:32 (to_int_option (get req "budget")) in
  let settings = Settings.with_seed64 ~test_cases
    ~suppress_filter:(field "suppress_filter" = `Bool true) seed in
  let failure_blobs = if replay then [to_string (get req "blob")] else [] in
  let result fields = `Assoc ["trace",`List (List.rev !history); "result",`Assoc fields] in
  match run_hegel_test ~settings ~failure_blobs body with
  | () -> result ["status",`String "pass"]
  | exception Filter_too_much ->
    result ["status",`String "health_check"; "check",`String "filter_too_much"]
  | exception Unsatisfiable -> result ["status",`String "unsatisfiable"]
  | exception Failed blob when replay ->
    `Assoc ["event",List.hd !history; "blob",`String blob]
  | exception Failed blob ->
    let last = List.hd !history in
    if get last "phase" <> `String "final" then invalid_arg "unsupported shrink";
    result ["status",`String "fail"; "draws",get last "draws"; "blob",`String blob]

let verify path =
  let runs = ref 0 and skipped = ref 0 and calls = ref 0 and replays = ref 0 in
  let verify_file file =
    let corpus = J.from_file file in
    List.iter (fun item ->
      let p = get item "program" and trace = get item "trace" and result = get item "result" in
      let rec simple p = match get p "kind" with
        | `String ("boolean"|"weighted"|"integer"|"affine"|"dependent") -> true
        | `String ("list"|"constant"|"sample") -> true
        | `String "sequence" ->
          (match get (get p "element") "kind" with
           | `String ("boolean"|"sample") -> true | _ -> false)
        | `String "tuple" -> List.for_all simple (to_list (get p "parts"))
        | _ -> false in
      let simple = simple p in
      let check expected actual =
        if not (J.equal expected actual) then failwith (file ^ " " ^ J.to_string p ^ " " ^
          J.to_string (get item "seed") ^ " " ^ J.to_string actual)
      in
      if simple && get result "status" = `String "fail" then (
        let reply = run (`Assoc ["op",`String "replay"; "program",p; "blob",get result "blob"]) in
        check (List.hd (List.rev (to_list trace))) (get reply "event");
        check (get result "blob") (get reply "blob");
        incr replays);
      if simple then (
        let budget = match get item "budget" with
          | `Null -> get (get corpus "settings") "test_cases" | x -> x in
        let reply = run (`Assoc ["program",p; "seed",get item "seed"; "budget",budget]) in
        check trace (get reply "trace");
        check result (get reply "result");
        incr runs; calls := !calls + List.length (to_list trace))
      else incr skipped) (to_list (get corpus "runs"))
  in
  let rec visit file =
    if Sys.is_directory file then Array.iter (fun name -> visit (Filename.concat file name)) (Sys.readdir file)
    else if Filename.check_suffix file ".json" then verify_file file
  in
  visit path;
  Printf.printf "%d runs, %d calls, %d failure replays, %d skipped\n" !runs !calls !replays !skipped

let () =
  if Array.length Sys.argv > 1 then verify Sys.argv.(1) else
  Seq.iter (fun line ->
    let out = try run (J.from_string line)
      with e -> `Assoc ["error",`String (Printexc.to_string e)] in
    print_endline (J.to_string out)) (Seq.of_dispenser (fun () -> In_channel.input_line stdin))
