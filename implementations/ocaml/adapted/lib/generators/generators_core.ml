(* Adapted from hegeldev/hegel d5c3c738, frontends/ocaml, MIT. See ../../LICENSE. *)
module Sexp = Sexplib0.Sexp
module Internal = struct
  type test_case = Hegel.test_case
  exception Usage_error = Hegel.Usage_error
  let generate_integer tc ~min_value ~max_value =
    Hegel.draw tc (Hegel.Generators.integers ~min_value ~max_value ())
  let generate_boolean tc p _ = Hegel.draw tc (Hegel.Generators.booleans ~p ())
end

module Labels = struct
  let fnv_prime = 0x100000001b3L
  let fnv_offset_basis = 0xcbf29ce484222325L
  let step h c = Int64.mul (Int64.logxor h (Int64.of_int (Char.code c))) fnv_prime
  let from_name name = String.fold_left step fnv_offset_basis name

  let combine labels =
    let b = Bytes.create 8 in
    List.fold_left
      (fun h l ->
        Bytes.set_int64_le b 0 l;
        Bytes.fold_left step h b)
      fnv_offset_basis
      labels
  ;;

  let list = from_name "hegel_ocaml.list"
  let one_of = from_name "hegel_ocaml.one_of"
  let flat_map = from_name "hegel_ocaml.flat_map"
  let mapped = from_name "hegel_ocaml.map"
end

type 'a core =
  | Leaf :
      { draw : Internal.test_case -> 'a
      ; label : int64
      }
      -> 'a core
  | Mapped :
      { source : 'b core
      ; f : 'b -> 'a
      ; label : int64
      }
      -> 'a core
  | FlatMapped :
      { source : 'b core
      ; f : 'b -> 'a core
      ; label : int64
      }
      -> 'a core
  | CompositeList :
      { elements : 'a core
      ; group_elements : bool
      ; unique : bool
      ; min_size : int
      ; max_size : int option
      ; label : int64
      }
      -> 'a list core
  | Composite :
      { label : int64
      ; generate_fn : Internal.test_case -> 'a
      }
      -> 'a core

let label_of_core : type a. a core -> int64 = function
  | Leaf x -> x.label
  | Mapped x -> x.label
  | FlatMapped x -> x.label
  | Composite x -> x.label
  | CompositeList x -> x.label

let leaf_core ~name ~draw = Leaf {draw; label = Labels.from_name ("hegel_ocaml." ^ name)}
let rec do_draw : type a. a core -> Internal.test_case -> a =
  fun core tc -> match core with
  | Leaf {draw;_} -> draw tc
  | Mapped {source; f;_} -> f (do_draw source tc)
  | FlatMapped {source; f;_} -> do_draw (f (do_draw source tc)) tc
  | Composite {generate_fn;_} -> generate_fn tc
  | CompositeList {elements;min_size;max_size;group_elements;unique;_} ->
    let gen = Hegel.Generators.composite (do_draw elements) in
    Hegel.draw tc (Hegel.Generators.lists gen ~min_size ?max_size ~group_elements ~unique ())

type printable = private [ `Printable ]

(** Phantom witness that a generator carries no printer; such a generator can
    only be drawn with {!draw_silent} (or upgraded with {!with_printer}). See
    {!printable} for why this is not a bare abstract type. *)
type unprintable = private [ `Unprintable ]

type _ output =
  | Sexp_only : Sexp.t output
  | Observed : (Sexp.t * Yojson.Safe.t) output

(** A generator: a {!core} (how to generate) plus a phantom ['p] recording
    whether a printer is present. [Printable] structurally carries the printer,
    so {!draw} can always render its value; [Unprintable] carries none.

    Generators produce typed OCaml values and can be combined using {!map},
    and {!flat_map}. The phantom is what makes {!draw} require a
    printer at compile time while {!draw_silent} accepts any generator. *)
type ('a, 'p) generator =
  | Printable :
      { core : 'a core
      ; render : 'r. 'r output -> 'a -> 'r
      }
      -> ('a, printable) generator
  | Unprintable : { core : 'a core } -> ('a, unprintable) generator

(** [core_of gen] is the generation structure of [gen], discarding printability. *)
let core_of : type a p. (a, p) generator -> a core
  = function
  | Printable { core; _ } -> core
  | Unprintable { core } -> core
;;

(** [leaf_label name] is the label of the primitive named [name]. *)
let leaf_label name = Labels.from_name ("hegel_ocaml." ^ name)
let render_sexp (type r) (sexp_of : _ -> Sexp.t) (output : r output) value : r =
  let sexp = sexp_of value in
  match output with
  | Sexp_only -> sexp
  | Observed -> sexp, `String (Sexp.to_string sexp)
;;

let printable core sexp_of =
  let render output value = render_sexp sexp_of output value in
  Printable {core;render}
let leaf_silent ~name ~draw = Unprintable {core=leaf_core ~name ~draw}

(** [label_of gen] is the span label of [gen]'s core. *)
let label_of : type a p. (a, p) generator -> int64 =
  fun gen -> label_of_core (core_of gen)
;;

(** [with_printer sexp_of gen] attaches (or replaces) [gen]'s printer, yielding
    a printable generator that {!draw} accepts. This is the explicit way to make
    a [map]/[flat_map]/[sampled_from]/[just] result printable. *)
let with_printer
  : type a p.
    (a -> Sexp.t)
    -> (a, p) generator
    -> (a, printable) generator
  =
  fun sexp_of gen -> (printable) ((core_of) gen) sexp_of
;;

let render : type a p r. (a, p) generator -> r output -> a -> r =
  fun gen output value ->
  match gen with
  | Printable { render; _ } -> render output value
  | Unprintable _ -> render_sexp (fun _ -> Sexp.Atom "<opaque>") output value
;;
let map
  : type a b p.
    (a -> b)
    -> (a, p) generator
    -> (b, unprintable) generator
  =
  fun f gen ->
  match (core_of) gen with
  | Leaf { draw; label; _ } ->
    Unprintable
      { core =
          Leaf
            { draw = (fun tc -> Hegel.draw tc (Hegel.Generators.map f (Hegel.Generators.composite draw)))
            ; label = Labels.combine [ Labels.mapped; label ]
            }
      }
  | other ->
    Unprintable
      { core =
          Mapped
            { source = other
            ; f
            ; label = Labels.combine [ Labels.mapped; label_of_core other ]
            }
      }
;;

(** [flat_map f gen] creates a dependent generator. [f] receives the generated
    value and returns a generator whose value is the final result. The result
    carries no printer; use {!with_printer} to draw it with {!draw}. *)
let flat_map
  : type a b p q.
    (a -> (b, q) generator)
    -> (a, p) generator
    -> (b, unprintable) generator
  =
  fun f gen ->
  let source = (core_of) gen in
  Unprintable
    { core =
        FlatMapped
          { source
          ; f = (fun x -> core_of (f x))
          ; label = Labels.combine [ Labels.flat_map; label_of_core source ]
          }
    }
