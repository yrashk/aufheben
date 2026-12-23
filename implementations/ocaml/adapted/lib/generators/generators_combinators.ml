(* Adapted from hegeldev/hegel d5c3c738, frontends/ocaml, MIT. See ../../LICENSE. *)
open Generators_core

(** [sampled_from options] creates a generator that samples from a non-empty
    list of values.

    Implemented as an integer index generator: picks an index in [0, n-1] and
    returns [options.(index)]. The engine's bounded-integer draw is deliberately
    non-uniform (boundary and "interesting" indices are over-weighted), so
    earlier elements — the first in particular — are drawn more often than the
    middle ones. The output type is the caller's, so the result carries no
    printer; use {!with_printer} to draw it with {!draw}.

    We use a list instead of an array because arrays are contended inside a
    portable closure, but Array.* operations need uncontended arrays. *)
let sampled_from (type a) (options : a list)
  : (a, unprintable) generator
  =
  let n = List.length options in
  if n = 0 then raise (Internal.Usage_error "sampled_from requires at least one element");
  leaf_silent ~name:"sampled_from" ~draw:(fun tc ->
    List.nth options (Hegel.draw tc (Hegel.Generators.sample_index n)))
;;

(** [one_of generators] creates a generator that picks from one of the given
    [generators], all of which must be printable. Requires at least one
    generator.

    An index is drawn inside a {!Labels.one_of} span and that branch is
    generated compositionally. Each draw records the chosen branch's printer, so
    the drawn value renders through the printer of the branch it actually came
    from; before any draw, the printer defaults to the first branch's. The
    record is per generator value: if one [one_of] generator is drawn several
    times before printing (e.g. as the element generator of [lists]), every
    value renders through the most recently drawn branch's printer. *)
let one_of (generators : ('a, printable) generator list)
  : ('a, printable) generator
  =
  match generators with
  | [] -> raise (Internal.Usage_error "one_of requires at least one generator")
  | _ :: _ ->
    let n = List.length generators in
    (* the branch the last draw came from; 0 (the first branch) before any draw *)
    let drawn = Atomic.make 0 in
    let core =
      Composite
        { label = Labels.combine (Labels.one_of :: List.map label_of generators)
        ; generate_fn =
            (fun data ->
              let idx = Hegel.Generators.index data n in
              Atomic.set drawn idx;
              do_draw (core_of (List.nth generators idx)) data)
        }
    in
    let render output value =
      render (List.nth generators (Atomic.get drawn)) output value
    in
    Printable { core; render }
;;

(* A printable sample index for composing lists over opaque worker values. *)
let sample_index n =
  sampled_from (List.init n Fun.id) |> with_printer Sexplib0.Sexp_conv.sexp_of_int

(* Adapted from ip_addresses at d5c3c738. The leaves draw typed values
   from the local OCaml engine. Keep branch selection and rendering here. *)
let ip_addresses ?version () =
  let sexp_of ip = Sexp.Atom (Ipaddr.to_string ip) in
  let branch name version =
    let gen = Hegel.Generators.ip_addresses ~version () in
    printable (leaf_core ~name ~draw:(fun tc -> Hegel.draw tc gen)) sexp_of
  in
  let v4 = branch "ipv4" `V4 and v6 = branch "ipv6" `V6 in
  match version with
  | Some `V4 -> v4
  | Some `V6 -> v6
  | None -> one_of [v4;v6]
