(* Eleven primitive tests from hegeldev/hegel d5c3c738, frontends/ocaml/test/
   generators/test_generators_primitives.ml. See LICENSE.hegel. *)
module Test_helpers = struct
  let expect_usage_error gen expected =
    match Hegel.run_hegel_test (fun tc -> ignore (Hegel.draw tc gen)) with
    | exception Hegel.Usage_error message -> assert (message = expected)
    | () -> failwith "expected Usage_error"
end
open Hegel
open Generators

(** Test: integers(0, 100) generates values in range. *)
let test_integers_in_range () =
  Hegel.run_hegel_test ~settings:(Hegel.Settings.create ~test_cases:10 ()) (fun tc ->
    let gen = integers ~min_value:0 ~max_value:100 () in
    let v = Hegel.draw tc gen in
    assert (v >= 0 && v <= 100))
;;
(** Test: integers raises when min_value > max_value. *)
let test_integers_min_greater_than_max () =
  Test_helpers.expect_usage_error
    (integers ~min_value:10 ~max_value:5 ())
    "generate_integer requires min_value <= max_value"
;;

(** Test: booleans raises when p is below 0. *)
let test_booleans_probability_too_low () =
  Test_helpers.expect_usage_error
    (booleans ~p:(-0.1) ())
    "requires a probability in [0.0, 1.0]"
;;

(** Test: booleans raises when p is above 1. *)
let test_booleans_probability_too_high () =
  Test_helpers.expect_usage_error
    (booleans ~p:1.1 ())
    "requires a probability in [0.0, 1.0]"
;;

(** Test: booleans ~p:1.0 always draws true. *)
let test_booleans_probability_one_e2e () =
  Hegel.run_hegel_test ~settings:(Hegel.Settings.create ~test_cases:20 ()) (fun tc ->
    let b = Hegel.draw tc (booleans ~p:1.0 ()) in
    assert b)
;;

(** Test: booleans ~p:0.0 always draws false. *)
let test_booleans_probability_zero_e2e () =
  Hegel.run_hegel_test ~settings:(Hegel.Settings.create ~test_cases:20 ()) (fun tc ->
    let b = Hegel.draw tc (booleans ~p:0.0 ()) in
    assert (not b))
;;

exception Witness of int * bool

let test_roundtrip () =
  let settings = Settings.create ~test_cases:256 ~seed:2541 () in
  run_hegel_test ~settings (fun tc ->
    let x = draw tc (integers ()) in
    let b = draw_silent tc (booleans ~p:0.25 ()) in
    let blob = failure_blob tc in
    let fail replay =
      let y = draw replay (integers ()) in
      let flag = draw replay (booleans ~p:0.25 ()) in
      assert (choices tc = choices replay);
      raise (Witness (y, flag))
    in
    match run_hegel_test ~failure_blobs:[blob] fail with
    | exception Witness (y,flag) -> assert (x=y && b=flag)
    | () -> failwith "lost failure")

let test_negative () =
  List.iter (fun blob ->
    match run_hegel_test ~failure_blobs:[blob] (fun tc ->
      ignore (draw tc (booleans ())); failwith "wrongly reproduced") with
    | exception Did_not_reproduce -> ()
    | () -> failwith "missing error")
    ["AAEAAAAAAP8="; "AAIAAAABAf8B"; "AAEAAAAB"]

let test_tail () =
  let settings = Settings.with_seed64 ~test_cases:64 (Int64.of_string "0u15600972722419324628") in
  let count = ref 0 in
  run_hegel_test ~settings (fun tc ->
    let x = draw tc (integers ~min_value:(-144115188075855872)
      ~max_value:(-72057594037927936) ()) in
    if !count = 41 then assert (x = -99020430816561920);
    incr count);
  assert (!count = 64)

let () =
  test_integers_in_range ();
  test_integers_min_greater_than_max ();
  test_booleans_probability_too_low ();
  test_booleans_probability_too_high ();
  test_booleans_probability_zero_e2e ();
  test_booleans_probability_one_e2e ();
  test_roundtrip ();
  test_negative ();
  test_tail ()

exception Minimum of int * string

let test_schedule () =
  let attempts = ref [] and confirmations = ref [] in
  let settings = Settings.create ~seed:1 ~test_cases:32 () in
  let property tc =
    let n = draw tc (integers ~min_value:(-20) ~max_value:20 ()) in
    (match phase tc with
     | Generate | Final -> ()
     | Unreported -> confirmations := n :: !confirmations
     | Shrink -> attempts := (n, eligible tc && n >= 1) :: !attempts);
    if n >= 1 then raise (Minimum (n, failure_blob tc))
  in
  match run_hegel_test ~settings property with
  | exception Minimum (1, blob) ->
    assert (blob = "AAEAAAAACgEAAAAB");
    assert (!confirmations = [2;2;2;2;2]);
    assert (List.rev !attempts =
      [0,false; 1,true; -1,false; -20,false; -2,false; 3,false; -3,false]);
    (match run_hegel_test ~failure_blobs:[blob] property with
     | exception Minimum (1, same) -> assert (same = blob)
     | () -> failwith "expected replayed minimum")
  | () -> failwith "expected minimum"

let test_unstable () =
  let property tc =
    ignore (draw tc (integers ()));
    if phase tc = Generate then failwith "one-shot failure"
  in
  match run_hegel_test property with
  | exception Unstable_failure -> ()
  | () -> failwith "missed unstable callback"

let test_rejected_candidates () =
  let settings = Settings.create ~seed:17 ~test_cases:128 () in
  let rejected = ref false in
  let property tc =
    let n = draw tc (integers ~min_value:0 ~max_value:255 ()) in
    if phase tc = Shrink && n mod 2 <> 0 then rejected := true;
    assume tc (n mod 2 = 0);
    if n >= 9 then raise (Minimum (n, failure_blob tc))
  in
  match run_hegel_test ~settings property with
  | exception Minimum (10, _) -> assert !rejected
  | () -> failwith "expected even failure"

let () =
  test_schedule ();
  test_unstable ();
  test_rejected_candidates ()

let () =
  let settings = Settings.with_seed64 ~suppress_filter:true ~test_cases:8
    (Int64.of_string "0u9573317098187249366") in
  let attempts = ref [] in
  let property tc =
    let n = draw tc (integers ~min_value:32762 ~max_value:32793 ()) in
    if phase tc = Shrink then attempts := n :: !attempts;
    assume tc (n mod 3 = 0);
    if n >= 32764 && n <= 32769 then raise (Minimum (n, failure_blob tc))
  in
  match run_hegel_test ~settings property with
  | exception Minimum (32766, blob) ->
    assert (blob = "AAEAAAAACgIAAAD+fw==");
    assert (List.take 3 !attempts = [32774;32773;32766])
  | () -> failwith "expected mutation to improve the original failure"

exception Pair of int list * string

let fixed_pair hi =
  lists (integers ~min_value:0 ~max_value:hi ()) ~min_size:2 ~max_size:2 ()

let () =
  let settings = Settings.with_seed64 ~test_cases:11 5877597224025531635L in
  let generated = ref [] in
  let property tc =
    let xs = draw tc (fixed_pair 1) in
    if phase tc = Generate then generated := xs :: !generated;
    if xs = [1;1] then raise (Pair (xs, failure_blob tc))
  in
  match run_hegel_test ~settings property with
  | exception Pair ([1;1], blob) ->
    assert (List.length !generated = 11);
    assert (List.take 2 !generated = [[1;1];[1;0]]);
    (match run_hegel_test ~failure_blobs:[blob] property with
     | exception Pair ([1;1], same) -> assert (same = blob)
     | () -> failwith "pair replay passed")
  | () -> failwith "missed pair mutation"

let () =
  for seed = 0 to 31 do
    let threshold = 1 + seed mod 11 in
    let settings = Settings.create ~seed ~test_cases:64 () in
    let property tc =
      let xs = draw tc (fixed_pair 11) in
      if List.fold_left (+) 0 xs >= threshold then raise (Pair (xs, failure_blob tc))
    in
    match run_hegel_test ~settings property with
    | exception Pair (xs, blob) ->
      assert (xs = [0;threshold]);
      (match run_hegel_test ~failure_blobs:[blob] property with
       | exception Pair (ys, _) -> assert (xs = ys)
       | () -> failwith "lost minimum")
    | () -> failwith "expected pair failure"
  done

let () =
  let run group_elements =
    let settings = Settings.create ~seed:0 ~test_cases:1 () in
    let history = ref [] in
    let property tc =
      let xs = draw tc (lists (integers ~min_value:0 ~max_value:1 ())
        ?group_elements ~max_size:3 ()) in
      history := xs :: !history;
      if List.mem 1 xs then raise (Pair (xs, failure_blob tc))
    in
    match run_hegel_test ~settings property with
    | exception Pair ([1], blob) ->
      assert (List.length !history = 15);
      List.nth (List.rev !history) 9, blob
    | () -> failwith "missing F06 failure"
  in
  let raw, a = run None and grouped, b = run (Some true) in
  assert (raw = [0] && grouped = [1] && a = b)

let () =
  for seed = 0 to 31 do
    let threshold = 1 + seed mod 9 in
    let settings = Settings.create ~seed ~test_cases:64 () in
    let property tc =
      let xs = draw tc (lists (integers ~min_value:0 ~max_value:9 ()) ~max_size:6 ()) in
      if List.fold_left (+) 0 xs >= threshold then raise (Pair (xs, failure_blob tc))
    in
    match run_hegel_test ~settings property with
    | exception Pair (xs, blob) ->
      assert (xs = [threshold]);
      (match run_hegel_test ~failure_blobs:[blob] property with
       | exception Pair (ys, same) -> assert (xs = ys && blob = same)
       | () -> failwith "lost variable-list minimum")
    | () -> failwith "expected list failure"
  done

let () =
  List.iter (fun (seed, test_cases, hi, max_size, threshold, minimum) ->
    let settings = Settings.with_seed64 ~test_cases (Int64.of_string ("0u" ^ seed)) in
    let property tc =
      let xs = draw tc (lists (integers ~min_value:0 ~max_value:hi ())
        ~group_elements:true ~max_size ()) in
      if List.fold_left (+) 0 xs >= threshold then raise (Pair (xs, failure_blob tc))
    in
    match run_hegel_test ~settings property with
    | exception Pair (xs, blob) ->
      assert (xs = minimum);
      (match run_hegel_test ~failure_blobs:[blob] property with
       | exception Pair (ys, same) -> assert (xs = ys && blob = same)
       | () -> failwith "lost coordinated minimum")
    | () -> failwith "expected coordinated failure")
    ["4840416558516898675",1,7,2,8,[1;7];
     "16876471439365264537",1,127,2,128,[1;127];
     "0",64,3,4,10,[1;3;3;3]]

let () =
  let settings = Settings.with_seed64 ~test_cases:1 728035019723207003L in
  let history = ref [] in
  let property tc =
    let xs = draw tc (lists (integers ~min_value:0 ~max_value:5 ())
      ~group_elements:true ~min_size:2 ~max_size:4 ()) in
    assert (List.length xs >= 2);
    history := xs :: !history;
    if List.fold_left (+) 0 xs >= 5 then raise (Pair (xs, failure_blob tc))
  in
  match run_hegel_test ~settings property with
  | exception Pair ([0;5], _) -> assert (List.mem [1;0] !history)
  | () -> failwith "missed minimum-length failure"

(* F87. The generation range is wider than a machine word. *)
let () =
  let settings = Settings.with_seed64 ~test_cases:3 (Int64.of_string "0u10077959795979912286") in
  let lo = Z.neg (Z.shift_left Z.one 127) in
  let hi = Z.pred (Z.neg (Z.shift_left Z.one 126)) in
  let values = ref [] in
  run_hegel_test ~settings (fun tc ->
    values := draw tc (wide_integers ~lo ~hi) :: !values);
  assert (List.rev_map Z.to_string !values = [
    "-85070591730234615865843651857942052865";
    "-96082847625226747254560893484490817536";
    "-163125943942895219097636324559741255680"])

let () =
  let marker = Z.of_string "91020243411355680035258945" in
  let x = Z.(marker + shift_left marker 32400 + shift_left one 32680) in
  let blob = "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW" in
  let exception Found of string in
  let property tc =
    assert (Z.equal (draw tc (wide_integers ~lo:x ~hi:x)) x);
    raise (Found (failure_blob tc))
  in
  List.iter (fun failure_blobs ->
    match run_hegel_test ~failure_blobs property with
    | exception Found encoded -> assert (encoded=blob)
    | () -> failwith "missing wide failure") [[];[blob]]

let () =
  let x = Z.add (Z.shift_left Z.one 511) (Z.of_int 2) in
  let blob = "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==" in
  let exception Found of string in
  let property tc =
    assert (Z.equal (draw tc (wide_integers ~lo:x ~hi:x)) x);
    raise (Found (failure_blob tc))
  in
  List.iter (fun failure_blobs ->
    match run_hegel_test ~failure_blobs property with
    | exception Found encoded -> assert (encoded=blob)
    | () -> failwith "missing wide failure") [[];[blob]]

(* A one-bit range outside i128 has no random low bytes once the
   magnitude is chosen. Exercise both signs and the zero-bit offset. *)
let () =
  List.iter (fun sign ->
    let lo = Z.mul (Z.of_int sign) (Z.shift_left Z.one 296) in
    let hi = Z.succ lo in
    let seen = ref [] in
    run_hegel_test ~settings:(Settings.create ~seed:15 ~test_cases:64 ()) (fun tc ->
      let x = draw tc (wide_integers ~lo ~hi) in
      assert (Z.equal x lo || Z.equal x hi);
      seen := x :: !seen);
    assert (List.mem lo !seen && List.mem hi !seen)) [-1;1]

let () =
  let last = ref (0,0,0) in
  let body tc =
    let bit = integers ~min_value:0 ~max_value:1 () in
    let a = draw tc bit in
    let b = draw tc bit in
    let c = draw tc (integers ~min_value:(min a b) ~max_value:(max a b) ()) in
    assert (min a b <= c && c <= max a b);
    last := (a,b,c)
  in
  let settings = Settings.with_seed64 ~test_cases:11 (Int64.of_string "0u15755400384264957320") in
  run_hegel_test ~settings body;
  assert (!last = (1,1,1));
  (* The explicit tape [0,0,1] must not be repaired during replay. *)
  match run_hegel_test ~failure_blobs:["AXicY2YAAi5GBnSKEQACDwAm"]
          (fun tc -> body tc; failwith "accepted stale value") with
  | exception Did_not_reproduce -> ()
  | () -> failwith "accepted stale tape"

(* Reduced from the mixed product campaign. Mutation starts on callback 11. *)
let () =
  let last = ref (true,true) in
  let settings = Settings.with_seed64 ~test_cases:11 3326683751046308196L in
  run_hegel_test ~settings (fun tc ->
    let a = draw tc (booleans ()) in
    let b = draw tc (booleans ()) in
    last := (a,b));
  assert (!last = (false,false))

(* F158. A singleton still consumes an index, with one sample label and
   one primitive span. Extra labels change the mutation schedule. *)
let () =
  let rows = ref [] in
  let pair = composite (fun tc -> span tc "pair" (fun () ->
    let flag = draw tc (booleans ()) in
    let value = draw_silent tc (sampled_from ["v0"]) in
    flag, value)) in
  let settings = Settings.with_seed64 ~test_cases:31 7681369315912972329L in
  run_hegel_test ~settings (fun tc ->
    rows := draw tc (lists pair ~max_size:3 ()) :: !rows);
  assert (List.nth (List.rev !rows) 14 = [true,"v0"; true,"v0"; false,"v0"])

(* Required integer attempts exhaust the initial all-zero example.
   Save a successful draw with duplicate attempts and replay it twice. *)
let () =
  let gen = lists (integers ~min_value:0 ~max_value:3 ())
    ~min_size:2 ~max_size:5 ~unique:true () in
  let starts = ref 0 and completed = ref 0 and saved = ref None in
  let settings = Settings.create ~test_cases:64 ~seed:17 () in
  run_hegel_test ~settings (fun tc ->
    incr starts;
    let xs = draw tc gen in
    let n = List.length xs in
    assert (2 <= n && n <= 4 && n = List.length (List.sort_uniq compare xs));
    incr completed;
    if List.length (choices tc) > 2*n+1 then saved := Some (failure_blob tc,xs));
  assert (!completed = 64 && !starts > !completed);
  let blob,expected = Option.get !saved in
  let property fail tc =
    let xs = draw tc gen in
    if fail then raise (Pair (xs, failure_blob tc))
  in
  (match run_hegel_test ~failure_blobs:[blob] (property true) with
   | exception Pair (xs,same) -> assert (xs = expected && same = blob)
   | () -> failwith "lost unique attempt");
  match run_hegel_test ~failure_blobs:[blob] (property false) with
  | exception Did_not_reproduce -> ()
  | () -> failwith "changed predicate failed"

let () =
  let picks = ref 0 in
  run_hegel_test ~settings:(Settings.create ~test_cases:32 ~seed:4 ()) (fun tc ->
    let xs = select_map tc ~size:3 ~min_size:3 ~max_size:3
        (fun i -> i, draw tc (booleans ())) in
    assert (List.sort compare (List.map fst xs) = [0;1;2]);
    assert (List.length (choices tc) = 6);
    incr picks);
  assert (!picks = 32);
  List.iter (fun suppress_filter ->
    let count = ref 0 in
    let settings = Settings.with_seed64 ~suppress_filter 7L in
    let body tc =
      ignore (filtered tc (fun n -> n > 0) (fun () ->
        incr count; draw tc (integers ~min_value:0 ~max_value:0 ())))
    in
    match run_hegel_test ~settings body with
    | exception Filter_too_much -> assert (not suppress_filter && !count = 3*50)
    | exception Unsatisfiable -> assert (suppress_filter && !count = 3*459)
    | () -> failwith "expected exhausted filter") [false;true]

(* F159 and F160. A required list still gets confirmations, and distinct
   deletions can exhaust the callback on the same partial tape. *)
let () =
  List.iter (fun (seed,hi,threshold,count) ->
    let settings = Settings.create ~seed ~test_cases:1 () in
    let calls = ref 0 and confirmations = ref 0 and interruptions = ref 0 in
    let gen = lists (integers ~min_value:0 ~max_value:hi ())
      ~group_elements:true ~min_size:3 ~max_size:4 () in
    let property tc =
      incr calls;
      if phase tc = Unreported then incr confirmations;
      match draw tc gen with
      | exception Did_not_reproduce ->
        if !calls >= 37 && !calls <= 39 then (
          incr interruptions;
          assert (phase tc = Shrink && not (eligible tc));
          match choices tc with
          | [Continuation (_,true,true); Integer (_,_,a);
             Continuation (_,true,true); Integer (_,_,b); Continuation (_,true,true)] ->
            assert (Z.equal a Z.zero && Z.equal b (Z.of_int 2))
          | _ -> failwith "wrong exhausted list prefix");
        raise Did_not_reproduce
      | xs ->
        if List.fold_left (+) 0 xs >= threshold then raise (Pair (xs, failure_blob tc))
    in
    match run_hegel_test ~settings property with
    | exception Pair (xs, blob) ->
      assert (!calls = count && !confirmations = 5);
      assert (!interruptions = (if count >= 39 then 3 else 0));
      assert (xs = [0;0;threshold]);
      (match run_hegel_test ~failure_blobs:[blob] property with
       | exception Pair (ys, same) -> assert (xs = ys && blob = same)
       | () -> failwith "lost required list replay")
    | () -> failwith "expected required list failure")
    [1451875,2,1,58; 1451875,2,2,63; 1451880,1,1,27]

(* A draw after the list is outside the single-list reducer's scope. *)
let () =
  let settings = Settings.create ~seed:1451880 ~test_cases:1 () in
  let calls = ref 0 in
  let gen = integers ~min_value:0 ~max_value:1 () in
  let property tc =
    incr calls;
    let xs = draw tc (lists gen ~min_size:3 ~max_size:4 ()) in
    ignore (draw tc gen);
    raise (Pair (xs, failure_blob tc))
  in
  match run_hegel_test ~settings property with
  | exception Pair _ -> assert (!calls = 1)
  | () -> failwith "lost mixed-shape exception"

(* The first value probes on the shorter tape precede duplicate lowering. *)
let () =
  let settings = Settings.create ~seed:1451900 ~test_cases:3 () in
  let gen = lists (integers ~min_value:0 ~max_value:3 ())
    ~group_elements:true ~min_size:3 ~max_size:5 () in
  let calls = ref 0 in
  let property tc =
    incr calls;
    let xs = draw tc gen in
    if !calls = 132 then assert (xs = [3;0;3]);
    if !calls = 137 then assert (xs = [1;1;1]);
    if List.fold_left (+) 0 xs >= 9 then raise (Pair (xs, failure_blob tc))
  in
  match run_hegel_test ~settings property with
  | exception Pair (xs, _) -> assert (!calls = 198 && xs = [3;3;3])
  | () -> failwith "expected failure after a list deletion"

(* F166. A completed leaf is discarded before the pair that reaches the property. *)
let () =
  let leaf = integers ~min_value:(-3) ~max_value:3 () in
  let gen = binary_tree ~max_depth:2 ~max_leaves:11 ~leaf ~branch:(+) in
  let blob = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo=" in
  let property tc =
    let sum = draw tc gen in
    assert (List.length (choices tc) = 11);
    assert (List.nth (choices tc) 4 = Continuation (0.5,true,false));
    raise (Witness (sum,true))
  in
  match run_hegel_test ~failure_blobs:[blob] property with
  | exception Witness (3,true) -> ()
  | () -> failwith "lost the completed retry"

(* F167. The root span owns all abandoned attempts and the target.
   With a span per attempt the final value still matches. *)
let () =
  let settings = Settings.with_seed64 ~test_cases:12 (Int64.of_string "0u15998078693349660343") in
  let leaf = integers ~min_value:0 ~max_value:0 () in
  let gen = binary_tree ~max_depth:2 ~max_leaves:1 ~leaf ~branch:(+) in
  let calls = ref 0 in
  run_hegel_test ~settings (fun tc ->
    incr calls;
    let value = draw tc gen in
    assert (value = 0);
    if !calls=12 then (
      assert (List.hd (choices tc) = Boolean (1. /. 3.,true));
      assert (List.mem (Boolean (0.2,false)) (choices tc))));
  assert (!calls=12)

(* F168. Splitting the root span by attempt returns a pair on callback 12. *)
let () =
  let settings = Settings.with_seed64 ~test_cases:12 3812040369152456223L in
  let leaf = integers ~min_value:1 ~max_value:1 () in
  let gen = binary_tree ~max_depth:1 ~max_leaves:127 ~leaf ~branch:(+) in
  let calls = ref 0 in
  run_hegel_test ~settings (fun tc ->
    let x = draw tc gen in
    incr calls;
    if !calls=12 then (
      assert (x=1);
      assert (List.hd (choices tc) = Boolean (0.75,false))));
  assert (!calls=12)

(* The filtered minimum is discovered by executing the public callback.
   Sizing changes the maximum for each surviving element. *)
let () =
  let settings = Settings.create ~seed:55 ~test_cases:32 () in
  let property minimum tc =
    let xs = draw tc (counted ~maximum:6 ~sized:true ()) in
    let n = List.length xs in
    assume tc (n mod 3 = 0);
    if n>=minimum then raise (Pair (xs,failure_blob tc))
  in
  match run_hegel_test ~settings (property 1) with
  | exception Pair ([0;0;0],blob) ->
    let replay check =
      run_hegel_test ~failure_blobs:[blob] (fun tc ->
        match check tc with
        | () -> ()
        | exception Pair (xs,same) ->
          let nodes = choices tc in
          assert (List.length nodes = 4);
          assert (List.for_all (function
            | Integer (lo,hi,v) -> Z.equal lo Z.zero && Z.equal hi (Z.of_int 2) && Z.equal v Z.zero
            | _ -> false) (List.tl nodes));
          raise (Pair (xs,same)))
    in
    (match replay (property 1) with
     | exception Pair ([0;0;0],same) -> assert (same=blob)
     | () -> failwith "counted failure did not reproduce");
    (match replay (property 4) with
     | exception Did_not_reproduce -> ()
     | () -> failwith "accepted a passing property")
  | () -> failwith "expected a nonempty multiple of three"

(* F175. All repeated groups must shrink before the empty sequence wins. *)
let () =
  let settings = Settings.create ~seed:16 ~test_cases:1 () in
  let calls = ref 0 and accepted = ref [] in
  let property tc =
    incr calls;
    let xs = draw tc (counted ~maximum:11 ()) in
    if eligible tc then accepted := xs :: !accepted;
    raise (Pair (xs,failure_blob tc))
  in
  match run_hegel_test ~settings property with
  | exception Pair ([],_) ->
    assert (!calls=74);
    assert (List.rev !accepted = [
      [0;3;3;1;1;3;4;6;0;8;7];
      [0;0;0;1;1;0;4;6;0;8;7];
      [0;0;0;0;0;0;4;6;0;8;7];
      []])
  | () -> failwith "expected a counted failure"

let () =
  let settings = Settings.create ~seed:1731 ~test_cases:250 () in
  run_hegel_test ~settings (fun tc ->
    let xs = draw tc (counted ~maximum:65 ~sized:true ()) in
    let n = List.length xs in
    assert (List.length (choices tc) = n+1);
    assert (n<=65 && List.for_all (fun x -> x>=0 && x*n<=65) xs))

(* A raw address field is a choice, but not a separately drawn generator
   span. At callback eleven a spurious span would allow a copied field. *)
let () =
  let eleventh seed gen =
    let settings = Settings.with_seed64 ~test_cases:11 (Int64.of_string ("0u" ^ seed)) in
    let last = ref None in
    run_hegel_test ~settings (fun tc -> last := Some (draw tc gen));
    Option.get !last
  in
  let v4 = eleventh "6260705749513799520" (ip_addresses ~version:`V4 ()) in
  let v6 = eleventh "17661420568836998005" (ip_addresses ~version:`V6 ()) in
  assert (v4 = Ipaddr.of_string_exn "192.0.0.0");
  assert (v6 = Ipaddr.of_string_exn "::1c65:0:0:0:3ff");
  assert (eleventh "10615391314450644874" (uuids ~version:1 ()) =
          "00000000-001a-16ea-8000-00000aa39d5c");
  assert (eleventh "1737456412597681957" (uuids ~allow_nil:true ()) =
          "1c6787a4-520a-5d00-0000-000000000005")

let () =
  let settings = Settings.create ~seed:493 ~test_cases:128 () in
  let network = Ipaddr.V4.Prefix.of_string_exn "255.255.255.254/31" in
  let seen = ref [] in
  run_hegel_test ~settings (fun tc ->
    let address = draw tc (ipv4_network network) in
    assert (List.length (choices tc) = 1);
    seen := Ipaddr.to_string address :: !seen);
  assert (List.sort_uniq compare !seen = ["255.255.255.254";"255.255.255.255"]);
  let host = Ipaddr.V4.Prefix.of_string_exn "192.0.2.1/32" in
  run_hegel_test ~settings (fun tc ->
    assert (Ipaddr.to_string (draw tc (ipv4_network host)) = "192.0.2.1"))

let () =
  let settings = Settings.create ~seed:8251 ~test_cases:128 () in
  let nil = "00000000-0000-0000-0000-000000000000" in
  let saw_nil = ref false in
  run_hegel_test ~settings (fun tc ->
    if draw tc (uuids ~allow_nil:true ()) = nil then (
      saw_nil := true;
      assert (choices tc = [Boolean (0.1,true)])));
  assert !saw_nil;
  run_hegel_test ~settings (fun tc -> assert (draw tc (uuids ()) <> nil));
  for version=1 to 5 do
    run_hegel_test ~settings (fun tc ->
      let uuid = draw tc (uuids ~version ()) in
      assert (String.length uuid = 36);
      assert (uuid.[14] = Char.chr (48+version));
      assert (String.contains "89ab" uuid.[19]))
  done;
  List.iter (fun (version,allow_nil) ->
    match uuids ~version ~allow_nil () with
    | exception Usage_error _ -> ()
    | _ -> failwith "invalid UUID options accepted")
    [0,false;6,false;4,true]

let () =
  let exception Address of Ipaddr.t * string * string in
  let saved = ref None in
  let sample tc =
    let ip = draw tc (ip_addresses ~version:`V6 ()) in
    let uuid = draw tc (uuids ~version:4 ()) in
    ip,uuid,failure_blob tc
  in
  run_hegel_test ~settings:(Settings.create ~test_cases:1 ~seed:43 ())
    (fun tc -> saved := Some (sample tc));
  let ip,uuid,blob = Option.get !saved in
  let property version tc =
    let address,value,tape = sample tc in
    if value.[14] = version then raise (Address (address,value,tape))
  in
  (match run_hegel_test ~failure_blobs:[blob] (property '4') with
   | exception Address (a,v,b) -> assert (a = ip && v = uuid && b = blob)
   | () -> failwith "lost address replay");
  match run_hegel_test ~failure_blobs:[blob] (property '5') with
  | exception Did_not_reproduce -> ()
  | () -> failwith "changed UUID predicate failed"

(* Mutable byte results are detached from the recorded choice. Character
   bounds count scalar values regardless of the number of UTF-8 bytes. *)
let () =
  let settings = Settings.create ~test_cases:128 ~seed:1452057 () in
  let data = binary ~min_size:255 ~max_size:257 () in
  let marks = text ~alphabet:"\u{301}\u{301}" ~min_size:3 ~max_size:5 () in
  let domain = characters ~min_codepoint:0xd7fe ~max_codepoint:0xe001
      ~include_characters:"Z" ~exclude_characters:"\u{e000}" () in
  let events = ref 0 in
  run_hegel_test ~settings (fun tc ->
    incr events;
    let b = draw tc data in
    let seen = Bytes.to_string b in
    assert (255 <= String.length seen && String.length seen <= 257);
    Bytes.set b 0 (if seen.[0]='a' then 'b' else 'a');
    let s = draw tc marks in
    assert (List.mem s ["\u{301}\u{301}\u{301}"; "\u{301}\u{301}\u{301}\u{301}";
                        "\u{301}\u{301}\u{301}\u{301}\u{301}"]);
    let u = Uchar.to_int (draw tc domain) in
    assert (List.mem u [90;0xd7fe;0xd7ff;0xe001]);
    assert (draw tc (text ~alphabet:"" ()) = "");
    match choices tc with
    | [Bytes (255,257,raw);Text (3,5,[(0x301,0x301)],value);
       Text (1,1,[(90,90);(0xd7fe,0xd7ff);(0xe001,0xe001)],_)] ->
      assert (seen=raw && value=s)
    | _ -> failwith "unexpected sized choices");
  assert (!events=128);
  match text ~alphabet:"" ~min_size:1 () with
  | exception Usage_error _ -> ()
  | _ -> failwith "nonempty text from empty alphabet"

let () =
  run_hegel_test ~settings:(Settings.create ~test_cases:4 ~seed:205 ()) (fun tc ->
    let n = Bytes.length (draw tc (binary ~min_size:101 ())) in
    assert (101<=n && n<=201);
    let n = String.length (draw tc (text ~alphabet:"A" ~min_size:101 ())) in
    assert (101<=n && n<=201))

let () =
  let exception Sized of bytes * string * string in
  let settings = Settings.create ~seed:1452057 ~test_cases:1 () in
  let sample tc =
    let data = draw tc (binary ~min_size:4 ~max_size:4 ()) in
    let text = draw tc (text ~alphabet:"\u{1f642}\u{301}" ~min_size:8 ~max_size:8 ()) in
    data,text,failure_blob tc
  in
  let saved = ref None in
  run_hegel_test ~settings (fun tc -> saved := Some (sample tc));
  let bytes,value,blob = Option.get !saved in
  let reproduce f = run_hegel_test ~failure_blobs:[blob] f in
  (match reproduce (fun tc ->
    let b,v,t = sample tc in
    if b=bytes && v=value then raise (Sized (b,v,t))) with
   | exception Sized (b,v,t) -> assert (b=bytes && v=value && t=blob)
   | () -> failwith "lost byte/text failure");
  let invalid f = match reproduce f with
    | exception Did_not_reproduce -> ()
    | () -> failwith "replayed an invalid tape"
  in
  invalid (fun tc -> ignore (sample tc));
  invalid (fun tc -> ignore (draw tc (binary ~max_size:3 ())); failwith "accepted length");
  invalid (fun tc ->
    ignore (draw tc (binary ()));
    ignore (draw tc (text ~alphabet:"Z" ()));
    failwith "accepted alphabet")

(** Test: floats raises when allow_nan=true with min_value set. *)
let test_floats_nan_with_min () =
  Test_helpers.expect_usage_error
    (floats ~allow_nan:true ~min_value:0.0 ())
    "Cannot have allow_nan=true with min_value or max_value"
;;

(** Test: floats raises when allow_nan=true with max_value set. *)
let test_floats_nan_with_max () =
  Test_helpers.expect_usage_error
    (floats ~allow_nan:true ~max_value:1.0 ())
    "Cannot have allow_nan=true with min_value or max_value"
;;

(** Test: floats raises when min_value > max_value. *)
let test_floats_min_greater_than_max () =
  Test_helpers.expect_usage_error
    (floats ~min_value:10.0 ~max_value:5.0 ())
    "must be <= max_value"
;;

(** Test: floats raises when allow_infinity=true with both bounds set. *)
let test_floats_infinity_with_both_bounds () =
  Test_helpers.expect_usage_error
    (floats ~allow_infinity:true ~min_value:0.0 ~max_value:1.0 ())
    "Cannot have allow_infinity=true with both min_value and max_value"
;;
(** Test: default floats() E2E — NaN and infinity are allowed by default. *)
let test_floats_default_e2e () =
  let saw_nan = ref false in
  let saw_infinite = ref false in
  Hegel.run_hegel_test
    ~settings:(Hegel.Settings.create ~test_cases:1000 ~seed:0 ())
    (fun tc ->
       let v = Hegel.draw tc (floats ()) in
       if Float.is_nan v then saw_nan := true;
       if Float.abs v = Float.infinity then saw_infinite := true);
  assert !saw_nan;
  assert !saw_infinite

let () =
  test_floats_nan_with_min ();
  test_floats_nan_with_max ();
  test_floats_min_greater_than_max ();
  test_floats_infinity_with_both_bounds ();
  test_floats_default_e2e ();
  List.iter (fun width ->
    let positive = floats ~width ~min_value:(-0.) ~exclude_min:true () in
    let negative = floats ~width ~max_value:0. ~exclude_max:true () in
    run_hegel_test ~settings:(Settings.create ~seed:1469123 ~test_cases:16 ()) (fun tc ->
      assert (draw tc positive > 0.);
      assert (draw tc negative < 0.))) [32;64];
  run_hegel_test ~settings:(Settings.create ~seed:1452084 ~test_cases:256 ()) (fun tc ->
    List.iter (fun width ->
      let x = draw tc (floats ~min_value:(-1.) ~max_value:1. ~exclude_min:true
                        ~exclude_max:true ~width ()) in
      assert (-1.<x && x<1.);
      if width=32 then assert (x=Int32.float_of_bits (Int32.bits_of_float x))
    ) [32;64])

let () =
  (* An overflowing binary32 draw projects to a finite value of the opposite
     sign. Bounds must be checked against the original choice on replay. *)
  let exception Projected of float in
  let blob = "AAEAAAACNQXqTEdiT84=" in
  let reproduce f = run_hegel_test ~failure_blobs:[blob] f in
  (match reproduce (fun tc ->
     let x = draw tc (floats ~width:32 ()) in
     assert (failure_blob tc=blob);
     (match choices tc with
      | [Float (_,_,_,_,_,raw)] -> assert (Int64.bits_of_float raw=0xce4f62474cea0535L)
      | _ -> failwith "missing raw choice");
     raise (Projected x)) with
   | exception Projected x -> assert (Int64.bits_of_float x=0x47ed891d20000000L)
   | () -> failwith "lost float failure");
  let invalid f = match reproduce f with
    | exception Did_not_reproduce -> ()
    | () -> failwith "accepted stale float tape" in
  invalid (fun tc -> ignore (draw tc (floats ~width:32 ())));
  invalid (fun tc ->
    ignore (draw tc (floats ~width:32 ~min_value:0. ()));
    failwith "accepted excluded float")

let () =
  (* An idle child still reserves a position and consumes four random words.
     Reordering independent draws must preserve both tapes and all results. *)
  let settings = Settings.create ~seed:1452102 ~test_cases:64 () in
  let leaked = ref None in
  let gen = integers ~min_value:0 ~max_value:99 () in
  let read tc reversed =
    let left = clone tc in
    let right = clone tc in
    ignore (clone left);
    let x,y = if reversed then (
        let y = draw right gen in
        draw left gen,y)
      else (
        let x = draw left gen in
        x,draw right gen) in
    let flag = draw left (booleans ()) in
    leaked := Some left;
    assert (spans left = ["integer",1,2; "int",1,2; "boolean",2,3; "bool",2,3]);
    (x,y,flag) in
  let exception Found in
  run_hegel_test ~settings (fun tc ->
    let original = read tc false in
    let blob = failure_blob tc in
    match run_hegel_test ~failure_blobs:[blob] (fun replay ->
        assert (read replay true = original);
        assert (failure_blob replay = blob);
        raise Found) with
    | exception Found -> ()
    | () -> failwith "lost rescheduled clone");
  match draw (Option.get !leaked) gen with
  | exception Invalid_argument _ -> ()
  | _ -> failwith "escaped child"

let () =
  let settings = Settings.create ~seed:14 ~test_cases:32 () in
  let exception Sum of int * int * string in
  let exercise siblings expected calls improvements interruptions =
    let attempts = ref 0 and accepted = ref 0 and short = ref 0 in
    let gen = integers ~min_value:0 ~max_value:99 () in
    let body threshold tc =
      incr attempts;
      try
        let first = clone tc in
        let second = clone (if siblings then tc else first) in
        let x = draw second gen in
        let y = draw (if siblings then first else second) gen in
        if x+y >= threshold then (
          if eligible tc then incr accepted;
          raise (Sum (x,y,failure_blob tc)))
      with Did_not_reproduce -> incr short; raise Did_not_reproduce in
    let x,y,blob = match run_hegel_test ~settings (body 80) with
      | exception Sum (x,y,blob) -> x,y,blob
      | () -> failwith "missed clone failure" in
    assert ((x,y,blob)=expected);
    assert ((!attempts,!accepted,!short)=(calls,improvements,interruptions));
    let replay f = run_hegel_test ~failure_blobs:[blob] f in
    (match replay (body 80) with
     | exception Sum (a,b,again) -> assert ((a,b,again)=expected)
     | () -> failwith "lost sum failure");
    let reject f = match replay f with
      | exception Did_not_reproduce -> ()
      | () -> failwith "accepted changed property" in
    reject (body 81);
    reject (fun tc -> ignore (draw tc gen); failwith "clone as integer");
    reject (fun tc -> ignore (draw (clone tc) (booleans ())); failwith "child as flag") in
  exercise false (0,80,"AXicY2RgYGBlBBFMQIKBC8SEUgEAAmkAdQ==") 147 2 108;
  exercise true (31,49,"AXicY2JgYGBlBBIMXCDSEIktDwAEzAB1") 131 7 71

let () =
  (* A failure that silently stops reading a child is not stable, even
     though the parent consumes its whole tape in both invocations. *)
  let exception Changed in
  let settings = Settings.create ~seed:7 ~test_cases:1 () in
  match run_hegel_test ~settings (fun tc ->
    let child = clone tc in
    if phase tc = Generate then ignore (draw child (booleans ()));
    raise Changed) with
  | exception Unstable_failure -> ()
  | () -> failwith "missed unstable child"

(* One zero, then one text word. All four bytes are required, even
   when replay consumes just the zero. *)
let () =
  let exception Prefix of string in
  let replay blob consume =
    run_hegel_test ~failure_blobs:[blob] (fun tc ->
      assert (draw tc (integers ~min_value:0 ~max_value:0 ()) = 0);
      if consume then ignore (draw tc (text ~min_size:1 ~max_size:1 ()));
      raise (Prefix (failure_blob tc)))
  in
  let invalid blob consume =
    match replay blob consume with
    | exception Did_not_reproduce -> ()
    | _ -> failwith "invalid text replay"
  in
  List.iter (fun blob ->
    (match replay blob false with
     | exception Prefix short -> assert (short = "AAEAAAAACgEAAAAA")
     | _ -> failwith "lost scalar prefix");
    invalid blob true)
    ["AAIAAAAAAAAEAQAAAADYAAA="; "AAIAAAAAAAAEAQAAAAAAEQA="; "AAIAAAAAAAAEAQAAAP////8="];
  invalid "AAIAAAAAAAAEAQAAAP///w==" false

(* A 300-byte V1 body. The 258-byte match takes no extra length bits. *)
let () =
  let blob = "AXic7cABEQAAAMHAOVH07yiCAl6AI24rL0sAKQ==" in
  let exception Block of string in
  match run_hegel_test ~failure_blobs:[blob] (fun tc ->
    let data = draw tc (binary ~min_size:291 ~max_size:291 ()) in
    assert (data = Bytes.make 291 '\000');
    raise (Block (failure_blob tc))) with
  | exception Block saved -> assert (saved = blob)
  | () -> failwith "lost long byte match"

(* F258 reduced to 31 signed choices. *)
let () =
  let blob = "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=" in
  let expected = [-63; -1811; 6103; 428; 28664; -128; -2603; -2218; 32766; 417; -6769; 2983; -8; 12456; 27038; -2876; -371; 6469; 2019; -407; -29; -20379; -24741; 335; -981; -32768; 20419; -571; 17403; 8989; -3263] in
  let exception Saved of string in
  match run_hegel_test ~failure_blobs:[blob] (fun tc ->
    let g = integers ~min_value:(-32768) ~max_value:32767 () in
    List.iter (fun x -> assert (draw tc g = x)) expected;
    raise (Saved (failure_blob tc))) with
  | exception Saved saved -> assert (saved = blob)
  | () -> failwith "lost signed list"

let () =
  let exception Tripped of int list in
  let history = ref [] in
  let meter sized =
    let settings = Settings.with_seed64 ~test_cases:1 275L in
    run_hegel_test ~settings ~shrink_counted:false (fun tc ->
      let readings = draw tc (counted ~maximum:10 ~sized ()) in
      history := phase tc :: !history;
      if List.fold_left (+) 0 readings >= 13 then raise (Tripped readings)) in
  (match meter false with
   | exception Tripped [7;3;3] -> ()
   | () -> failwith "missed unshrunk total");
  assert (List.rev !history = [Generate;Unreported;Unreported;Unreported;Unreported;Final]);
  meter true

let () =
  let exception Tripped of int list in
  let settings = Settings.with_seed64 ~test_cases:1 275L in
  match run_hegel_test ~settings (fun tc ->
    let readings = draw tc (counted ~maximum:10 ()) in
    let total = List.fold_left (+) 0 readings in
    assume tc (total mod 13 = 0);
    if total <= 13 then raise (Tripped readings)) with
  | exception Tripped [] -> ()
  | () -> failwith "missed empty total"

let () =
  let exception Tripped of int list in
  List.iter (fun seed ->
    let settings = Settings.with_seed64 ~test_cases:1 seed in
    match run_hegel_test ~settings (fun tc ->
      let readings = draw tc (counted ~maximum:10 ()) in
      if List.fold_left (+) 0 readings > 0 then raise (Tripped readings)) with
    | exception Tripped [1] -> ()
    | () -> failwith "missed positive total") [38L;275L]

(* Only the two readings contribute to the total. *)
let () =
  let exception Saved of string in
  match run_hegel_test ~failure_blobs:["AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="] (fun tc ->
    let readings = draw tc (counted ~maximum:8 ~sized:true ()) in
    let total = List.fold_left (+) 0 readings in
    assume tc (total mod 7 = 0);
    if total = 7 then raise (Saved (failure_blob tc))) with
  | exception Saved saved -> assert (saved = "AXicY2YAAi5GIMEEoZghFAsAAkgALg==")
  | () -> failwith "lost counted sum"

(* Replay consumes two entries even though generation caps maxima at 65. *)
let () =
  let exception Observed of int list in
  let replay maximum =
    run_hegel_test ~failure_blobs:["AXicY2YAAi5GIMEEoRghlCIAAlUASQ=="] (fun tc ->
      raise (Observed (draw tc (counted ~maximum ~sized:true ())))) in
  (match replay 66 with
   | exception Observed [1;33] -> ()
   | () -> failwith "lost counted recording");
  match replay 65 with
  | exception Did_not_reproduce -> ()
  | () -> failwith "accepted an excluded last choice"

(* The two repeated values sit 5,579 and 8,171 bytes apart.
   The second body fills exactly 8,192 bytes. *)
let () =
  let exception Saved of string in
  let check n blob =
    match run_hegel_test ~failure_blobs:[blob] (fun tc ->
      let readings = draw tc (counted ~maximum:65600 ~sized:false ()) in
      assert (List.length readings = n);
      List.iteri (fun i x ->
        let expected = if i=0 || i=n-1 then 65600 else if i<=14 then 1 else 128 in
        assert (x = expected)) readings;
      raise (Saved (failure_blob tc))) with
    | exception Saved saved -> assert (saved = blob)
    | () -> failwith "lost counted recording" in
  check 700 "AXic7dihFcAgFAPAQN2fqqN1sHa3wnssgMCdycXF5+tJasbbU9fwTku1Uc4yJ5+QJEmSJEmSJHddV+4PBiB47Q==";
  check 1024 "AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4"
