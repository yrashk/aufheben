(* Adapted from hegeldev/hegel d5c3c738, frontends/ocaml, MIT. See ../../LICENSE. *)
open Sexplib0.Sexp_conv
open Generators_core

(** [integers ?min_value ?max_value ()] creates a generator for integers within
    the given bounds. When a bound is omitted it defaults to the corresponding
    OCaml native [int] limit. *)
let integers ?(min_value = Int.min_int) ?(max_value = Int.max_int) ()
  : _
  =
  let core =
    (leaf_core) ~name:"integers" ~draw:(fun tc ->
      Internal.generate_integer tc ~min_value ~max_value)
  in
  let render (type r) (output : r output) n : r =
    let sexp = sexp_of_int n in
    match output with
    | Sexp_only -> sexp
    | Observed -> sexp, `Int n
  in
  Printable { core; render }
;;

(** [booleans ?p ()] creates a generator for boolean values, [true] with
    probability [p] (default [0.5]). *)
let booleans ?(p = 0.5) () : _ =
  let core =
    (leaf_core) ~name:"booleans" ~draw:(fun tc ->
      Internal.generate_boolean tc p None)
  in
  let render (type r) (output : r output) b : r =
    let sexp = sexp_of_bool b in
    match output with
    | Sexp_only -> sexp
    | Observed -> sexp, `Bool b
  in
  Printable { core; render }
;;
let just (type a) (value : a)
  : (a, unprintable) generator
  =
  (leaf_silent) ~name:"just" ~draw:(fun tc -> Hegel.draw tc (Hegel.Generators.just value))

let wide_integers ~lo ~hi =
  let draw tc = Hegel.draw tc (Hegel.Generators.wide_integers ~lo ~hi) in
  printable (leaf_core ~name:"integers" ~draw) (fun x -> Sexp.Atom (Z.to_string x))
