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

(* ip_addresses, adapted from the three upstream tests at d5c3c738.
   Replace Alcotest and the Core printer with the local checks. *)
let test_ip_addresses_e2e () =
  run_hegel_test ~settings:(Settings.create ~seed:33 ~test_cases:20 ()) (fun tc ->
    (match draw tc (ip_addresses ~version:`V4 ()) with
     | Ipaddr.V4 _ -> ()
     | Ipaddr.V6 _ -> failwith "expected an IPv4 address");
    match draw tc (ip_addresses ~version:`V6 ()) with
    | Ipaddr.V6 _ -> ()
    | Ipaddr.V4 _ -> failwith "expected an IPv6 address")

let test_ip_both_e2e () =
  let saw_v4 = ref false and saw_v6 = ref false in
  run_hegel_test ~settings:(Settings.create ~test_cases:50 ~seed:0 ()) (fun tc ->
    match draw tc (ip_addresses ()) with
    | Ipaddr.V4 _ -> saw_v4 := true
    | Ipaddr.V6 _ -> saw_v6 := true);
  assert (!saw_v4 && !saw_v6)

let test_ip_addresses_printer () =
  let check version address =
    let value = Ipaddr.of_string_exn address in
    assert (render (ip_addresses ~version ()) Sexp_only value = Sexplib0.Sexp.Atom address)
  in
  check `V4 "127.0.0.1";
  check `V6 "::1"

let () =
  test_ip_addresses_e2e ();
  test_ip_both_e2e ();
  test_ip_addresses_printer ()
