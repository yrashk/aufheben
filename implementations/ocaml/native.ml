(* Six primitive tests from hegeldev/hegel d5c3c738, frontends/ocaml/test/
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
