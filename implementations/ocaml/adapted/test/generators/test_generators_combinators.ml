(* Adapted from hegeldev/hegel d5c3c738, frontends/ocaml, MIT. See ../../LICENSE. *)
open Hegel
open Generators

(** Test: one_of with empty list raises. *)
let test_one_of_empty () =
  match one_of [] with
  | exception Hegel.Usage_error _ -> ()
  | _ -> failwith "expected Usage_error"
;;

(** Test: sampled_from raises when given an empty list. *)
let test_sampled_from_empty () =
  match sampled_from [] with
  | exception Hegel.Usage_error _ -> ()
  | _ -> failwith "expected Usage_error"
;;

(* ==== E2E tests ==== *)

(** Test: one_of with primitive generators works e2e. *)
let test_one_of_e2e () =
  Hegel.run_hegel_test ~settings:(Hegel.Settings.create ~test_cases:50 ()) (fun tc ->
    let gen =
      one_of
        [ integers ~min_value:0 ~max_value:10 ()
        ; with_printer Sexplib0.Sexp_conv.sexp_of_int (just 99)
        ]
    in
    let v = Hegel.draw tc gen in
    assert ((v >= 0 && v <= 10) || v = 99))
;;

let () =
  test_one_of_empty ();
  test_sampled_from_empty ();
  test_one_of_e2e ()

(* Each branch must use its own printer, including after a previous draw. *)
let () =
  let branch n = with_printer (fun _ -> Sexplib0.Sexp.Atom (string_of_int n)) (just n) in
  let gen = one_of [branch 1;branch 2] in
  let seen = Array.make 3 false in
  run_hegel_test ~settings:(Settings.create ~seed:7 ~test_cases:30 ()) (fun tc ->
    let n = draw tc gen in
    seen.(n) <- true;
    assert (render gen Sexp_only n = Sexplib0.Sexp.Atom (string_of_int n));
    let mapped = map succ (just n) |> with_printer Sexplib0.Sexp_conv.sexp_of_int in
    assert (draw tc mapped = n+1);
    assert (draw_silent tc (flat_map (fun x -> just (x+n)) mapped) = 2*n+1));
  assert (seen.(1) && seen.(2))
