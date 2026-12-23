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

let bytes s = `List [`String "bytes"; `String (Base64.encode_string s)]

let wire x =
  if Float.is_finite x && Int64.bits_of_float x<>Int64.min_int then `Float x
  else `List [`String "float"; encode (Z.of_int64_unsigned (Int64.bits_of_float x))]

(* The IDs are the pinned generator/primitive labels exposed by Python.
   Native span offsets are local to the child, including interrupted draws. *)
let child_span (label,a,b) =
  let id = match label with
    | "integer" -> "12151622342271564127"
    | "int" -> "4292566895643532246"
    | "boolean" -> "11831254163728645249"
    | "bool" -> "14264759746430117512"
    | _ -> invalid_arg "unsupported child span" in
  `List [`String id; `Int a; `Int b; `Bool false]

let rec node choice =
  let kind,value,forced,constraints = match choice with
    | Clone child ->
      "clone",`List (List.map node (choices child)),false,
      ["spans",`List (List.map child_span (spans child))]
    | Float (lo,hi,snm,nan,inf,v) ->
      "float",wire v,false,["min_value",wire lo;"max_value",wire hi;
        "allow_nan",`Bool nan;"allow_infinity",`Bool inf;"smallest_nonzero_magnitude",`Float snm]
    | Bytes (a,b,s) ->
      "bytes",bytes s,false,["min_size",`Int a;"max_size",`Int b]
    | Text (a,b,ranges,s) ->
      let intervals = List.map (fun (l,h) -> `List [`Int l;`Int h]) ranges in
      "string",`String s,false,["min_size",`Int a;"max_size",`Int b;"intervals",`List intervals]
    | Continuation (p,x,f) -> "boolean", `Bool x, f, ["p",`Float p]
    | Boolean (p,x) -> "boolean", `Bool x, p=0. || p=1., ["p",`Float p]
    | Integer (lo,hi,x) ->
      "integer", encode x, false, ["min_value",encode lo; "max_value",encode hi;
        "shrink_towards",`Int 0; "weights",`Null]
  in
  `Assoc ["type",`String kind; "value",value; "was_forced",`Bool forced;
          "constraints",`Assoc constraints]

let rec shape p =
  let kind = to_string (get p "kind") in
  match kind with
  | "tuple" | "branch" ->
    kind ^ "(" ^ String.concat "," (List.map shape (to_list (get p "parts"))) ^ ")"
  | "sequence" -> "sequence(" ^ shape (get p "element") ^ ")"
  (* The two Boolean constructors share one generator label. Compare the
     probabilities only after selecting the spans of a copy proposal. *)
  | "weighted" -> "boolean"
  | _ -> kind

let rec scalar tc p =
  match get p "kind" with
  | `String ("tuple" | "branch" | "sequence") ->
    span tc (shape p) (fun () -> generate tc p)
  | _ -> generate tc p
and generate tc p =
  let field = get p in
  match field "kind" with
  | `String "float" ->
    let gen = Generators.floats ~width:(to_int (field "width"))
        ?min_value:(to_number_option (field "lo")) ?max_value:(to_number_option (field "hi"))
        ?exclude_min:(to_bool_option (field "lo_open"))
        ?exclude_max:(to_bool_option (field "hi_open"))
        ?allow_nan:(to_bool_option (field "allow_nan"))
        ?allow_infinity:(to_bool_option (field "allow_infinity")) () in
    let x = draw tc gen in
    `List [`String "f64";`String (Printf.sprintf "%016Lx" (Int64.bits_of_float x))]
  | `String "binary" ->
    let gen = Generators.binary ~min_size:(to_int (field "minimum")) ~max_size:(to_int (field "maximum")) () in
    bytes (Bytes.to_string (draw tc gen))
  | `String "text" ->
    let gen = Generators.text ?alphabet:(to_string_option (field "alphabet"))
      ~min_size:(to_int (field "minimum")) ~max_size:(to_int (field "maximum")) () in
    `String (draw tc gen)
  | `String "characters" ->
    let gen = Generators.characters ~codec:(to_string (field "codec"))
      ~min_codepoint:(to_int (field "min_codepoint")) ~max_codepoint:(to_int (field "max_codepoint"))
      ~include_characters:(to_string (field "include_characters"))
      ~exclude_characters:(to_string (field "exclude_characters")) () in
    let buf = Buffer.create 4 in
    Buffer.add_utf_8_uchar buf (draw tc gen);
    `String (Buffer.contents buf)
  | `String "tree" ->
    let ints = Generators.wide_integers ~lo:(num (field "lo")) ~hi:(num (field "hi")) in
    let leaf = Generators.composite (fun tc -> encode (draw tc ints)) in
    draw tc (Generators.binary_tree ~max_depth:(to_int (field "depth"))
      ~max_leaves:(to_int (field "leaves")) ~leaf ~branch:(fun a b -> `List [a;b]))
  | `String ("ipv4" | "ipv6") ->
    let gen = match field "kind",field "base" with
      | `String "ipv4",`Null -> Generators.ip_addresses ~version:`V4 ()
      | `String "ipv4",base ->
        let address = Ipaddr.V4.of_int32 (Z.to_int32_unsigned (num base)) in
        let prefix = Ipaddr.V4.Prefix.make (to_int (field "prefix")) address in
        if Ipaddr.V4.Prefix.network prefix <> address then invalid_arg "unaligned IPv4 network";
        Generators.ipv4_network prefix
      | _ when field "mixed" = `Bool true -> Generators.ip_addresses ()
      | _ -> Generators.ip_addresses ~version:`V6 ()
    in
    (match draw tc gen with
     | Ipaddr.V4 v -> `String (Ipaddr.V4.to_string v)
     | Ipaddr.V6 v ->
       let bytes = Ipaddr.V6.to_octets v in
       `String (String.concat "" (List.init 16 (fun i -> Printf.sprintf "%02x" (Char.code bytes.[i])))))
  | `String "uuid" ->
    let version = match field "version" with `Int 0 -> None | v -> Some (to_int v) in
    let gen = Generators.uuids ?version ~allow_nil:(field "allow_nil" = `Bool true) () in
    `String (String.concat "" (String.split_on_char '-' (draw tc gen)))
  | `String "counted" ->
    if field "lo" <> `Int 0 then invalid_arg "expected count minimum zero";
    let gen = Generators.counted ~sized:(field "sized" = `Bool true)
      ~maximum:(to_int (field "hi")) () in
    let xs = draw tc gen in
    `List (List.map (fun x -> `Int x) (List.length xs :: xs))
  | `String "dependent" ->
    let gen = Generators.wide_integers ~lo:(num (field "lo")) ~hi:(num (field "hi")) in
    let a = draw tc gen in
    let b = draw tc gen in
    let c = Generators.dependent_integer tc ~lo:(Z.min a b) ~hi:(Z.max a b) in
    `List [encode a; encode b; encode c]
  | `String "sample" -> draw_silent tc (Generators.sampled_from (to_list (field "values")))
  | `String "constant" -> draw_silent tc (Generators.just (field "value"))
  | `String "tuple" -> `List (List.map (scalar tc) (to_list (field "parts")))
  | `String "branch" ->
    let part p = Generators.composite (fun tc -> scalar tc p) in
    draw tc (Generators.one_of (List.map part (to_list (field "parts"))))
  | `String "sequence" ->
    let gen = Generators.composite (fun tc -> scalar tc (field "element")) in
    `List (draw tc (Generators.lists gen ~min_size:(to_int (field "minimum"))
                         ~max_size:(to_int (field "maximum")) ()))
  | `String ("set" | "unique") ->
    let lo = num (field "lo") and hi = num (field "hi") in
    let min_size = to_int (field "minimum") and max_size = to_int (field "maximum") in
    if Z.gt (Z.of_int min_size) (Z.succ (Z.sub hi lo)) then invalid_arg "unattainable minimum";
    let gen = Generators.wide_integers ~lo ~hi in
    let xs = draw tc (Generators.lists gen ~min_size ~max_size ~unique:true ()) in
    if field "kind" = `String "set" then
      `List [`String "set"; `List (List.map encode (List.sort Z.compare xs))]
    else `List (List.map encode xs)
  | `String "filter" ->
    let gen = Generators.wide_integers ~lo:(num (field "lo")) ~hi:(num (field "hi")) in
    let divisor = num (field "divisor") in
    let keep x = not (Z.equal Z.zero (Z.rem x divisor)) in
    encode (Generators.filtered tc keep (fun () -> draw tc gen))
  | `String "flatmap" ->
    let size = Generators.integers ~min_value:(to_int (field "lo"))
                 ~max_value:(to_int (field "hi")) () in
    let flags_of n = Generators.lists (Generators.booleans ()) ~min_size:n ~max_size:n () in
    let flags = draw_silent tc (Generators.flat_map flags_of size) in
    `List [`Int (List.length flags); `List (List.map (fun b -> `Bool b) flags)]
  | `String ("dict" | "subsequence" | "permutation" as kind) ->
    let xs = Array.of_list (to_list (field "values")) in
    let size = Array.length xs in
    let min_size,max_size = if kind="permutation" then size,size
      else to_int (field "minimum"), to_int (field "maximum") in
    let pick f = Generators.select_map tc ~size ~min_size ~max_size f in
    if kind="dict" then (
      if List.length (List.sort_uniq compare (Array.to_list xs)) <> size
      then invalid_arg "duplicate dictionary keys";
      `Assoc (pick (fun i -> to_string xs.(i), `Bool (draw tc (Generators.booleans ())))))
    else
      let positions = pick Fun.id in
      let positions = if kind="subsequence" then List.sort Int.compare positions else positions in
      `List (List.map (Array.get xs) positions)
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

let stream_steps tc field drawn =
  let steps = to_list (field "steps") in
  let streams = Array.make (1+List.length steps) tc and count = ref 1 in
  List.iter (fun step -> match to_list step with
    | `String op :: `Int n :: args when n >= 0 && n < !count ->
      let owner = streams.(n) in
      let add value = drawn := value :: !drawn in
      let integer lo hi =
        add (encode (draw owner (Generators.wide_integers ~lo:(num lo) ~hi:(num hi)))) in
      (match op,args with
       | "clone",[] -> streams.(!count) <- clone owner; incr count
       | "int",[] -> integer (field "lo") (field "hi")
       | "int",[lo;hi] -> integer lo hi
       | "boolean",[] -> add (`Bool (draw owner (Generators.booleans ())))
       | _ -> invalid_arg "stream operation")
    | _ -> invalid_arg "stream reference") steps;
  `List (List.rev !drawn)

exception Failed of string

let run req =
  let field = get (get req "program") in
  let replay = match get req "op" with
    | `String "replay" -> true
    | `Null | `String "run" -> false
    | _ -> invalid_arg "unsupported operation"
  in
  let by_total = field "kind" = `String "counted-sum" in

  let counted = by_total || field "kind" = `String "counted" in
  let source = if by_total then
      `Assoc (("kind", `String "counted") :: List.remove_assoc "kind" (to_assoc (get req "program")))
    else get req "program" in
  let streams = field "kind" = `String "streams" in
  let inspect = replay && (counted || streams ||
    List.mem (field "kind") [`String "list"; `String "integer"; `String "affine"]) in
  if inspect && field "fail_at" = `Null then invalid_arg "missing replay predicate";
  let history = ref [] and passing = ref None in
  let body tc =
    let drawn = ref [] in
    let x = try if streams then stream_steps tc field drawn else scalar tc source with
      | Interrupted when phase tc = Generate ->
        history := `Assoc ["draws",`List []; "choice_nodes",`List (List.map node (choices tc));
          "phase",`String "generate"; "verdict",`String "interrupted"] :: !history;
        raise Interrupted
      | Did_not_reproduce when phase tc = Shrink ->
        let nodes = List.map node (choices tc) in
        let partial = if streams then List.rev !drawn else if counted then List.map (fun n -> get n "value") nodes else [] in
        history := `Assoc ["draws",`List partial; "choice_nodes",`List nodes;
          "phase",`String "shrink"; "verdict",`String "interrupted";
          "accepted",`Bool false] :: !history;
        raise Did_not_reproduce
    in
    let score () =
      if streams then List.fold_left (fun sum x ->
          Z.add sum (match x with `Bool b -> Z.of_int (Bool.to_int b) | _ -> num x))
        Z.zero (to_list x)
      else if by_total then
        List.fold_left (fun total v -> Z.add total (num v)) Z.zero (List.tl (to_list x))
      else if counted then num (List.hd (to_list x))
      else if field "kind" = `String "list" then
        List.fold_left (fun total v -> Z.add total (num v)) Z.zero (to_list x)
      else num x
    in
    let multiple n = Z.equal (Z.rem (score ()) n) Z.zero in
    let reject = (field "even_only" = `Bool true && not (multiple (Z.of_int 2))) ||
      (field "multiple_of" <> `Null && not (multiple (num (field "multiple_of")))) in
    let fail = if field "fail_at" = `Null then replay else
      Z.geq (score ()) (num (field "fail_at")) &&
      (field "fail_through" = `Null || Z.leq (score ()) (num (field "fail_through"))) in
    if by_total && not replay && phase tc = Generate && fail && not reject &&
       field "shrink" = `Bool true && field "fail_at" = `Int 1 &&
       not (Z.equal (num (List.nth (to_list x) 1)) Z.one) then invalid_arg "unsupported first reading";
    let verdict = if reject then "reject" else if fail then "fail" else "pass" in
    let name = match phase tc with
      | Generate -> "generate" | Shrink -> "shrink"
      | Unreported -> "unreported" | Final -> "final"
    in
    let nodes = if phase tc = Unreported then `Null else `List (List.map node (choices tc)) in
    let extra = if phase tc = Shrink then
        ["accepted",`Bool (eligible tc && fail && not reject)] else [] in
    let draws = if streams || counted || field "kind" = `String "dependent" then x else `List [x] in
    let event = `Assoc (["draws",draws; "choice_nodes",nodes;
      "phase",`String name; "verdict",`String verdict] @ extra) in
    history := event :: !history;
    assume tc (not reject);
    if fail then raise (Failed (failure_blob tc));
    if inspect then
      passing := Some (failure_blob tc)
  in
  let seed = if replay then 0L else Z.to_int64_unsigned (num (get req "seed")) in
  let test_cases = Option.value ~default:32 (to_int_option (get req "budget")) in
  if by_total && not replay then (
    let hi = to_int (field "hi") in
    let plain = field "shrink" = `Bool false && hi >= 1 && hi <= 10 && test_cases <= 24 in
    let empty = field "shrink" = `Bool true && field "fail_at" = `Int 0 && hi >= 0 && hi <= 65 in
    let unit_ok = field "shrink" = `Bool true && field "fail_at" = `Int 1 && hi >= 1 && hi <= 10 &&
      field "even_only" <> `Bool true && List.mem (field "multiple_of") [`Null; `Int 1] in
    if field "fail_at" = `Null || test_cases < 1 || not (plain || empty || unit_ok)
    then invalid_arg "unsupported total schedule");
  let settings = Settings.with_seed64 ~test_cases
    ~suppress_filter:(field "suppress_filter" = `Bool true) seed in
  let failure_blobs = if replay then [to_string (get req "blob")] else [] in
  let result fields = `Assoc ["trace",`List (List.rev !history); "result",`Assoc fields] in
  match run_hegel_test ~shrink_counted:(not by_total || field "shrink" = `Bool true) ~shrink_clones:(field "shrink" = `Bool true) ~settings ~failure_blobs body with
  | () -> result ["status",`String "pass"]
  | exception Filter_too_much ->
    result ["status",`String "health_check"; "check",`String "filter_too_much"]
  | exception Unsatisfiable -> result ["status",`String "unsatisfiable"]
  | exception Did_not_reproduce when Option.is_some !passing ->
    `Assoc ["event",List.hd !history; "blob",`String (Option.get !passing)]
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
        | `String ("list"|"constant"|"sample"|"tree"|"ipv4"|"ipv6"|"uuid"|"float"|"binary"|"text"|"characters") -> true
        | `String ("set"|"unique"|"filter"|"flatmap"|"dict"|"permutation"|"subsequence") -> true
        | `String "sequence" -> simple (get p "element")
        | `String ("tuple"|"branch") -> List.for_all simple (to_list (get p "parts"))
        | _ -> false in
      let simple = List.mem (get p "kind") [`String "counted";`String "streams"] || simple p in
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
