(* Adapted from hegeldev/hegel d5c3c738, frontends/ocaml, MIT. See ../../LICENSE. *)
open Generators_core
let validate_size_bounds ~min_size ~max_size =
  if min_size < 0
  then
    raise
      (Internal.Usage_error (Printf.sprintf "min_size=%d must be non-negative" min_size));
  match max_size with
  | Some ms when ms < 0 ->
    raise (Internal.Usage_error (Printf.sprintf "max_size=%d must be non-negative" ms))
  | _ -> ()
;;
let render_entries render values =
  let rec loop sexps arguments = function
    | [] -> Sexp.List (List.rev sexps), List.rev arguments
    | value :: rest ->
      let sexp, argument = render value in
      loop (sexp :: sexps) (argument :: arguments) rest
  in
  loop [] [] values
;;

let render_list (type r) (output : r output) (render : 'a -> r) values : r =
  match output with
  | Sexp_only -> Sexp.List (List.map render values)
  | Observed ->
    let sexp, arguments = render_entries render values in
    sexp, `List arguments
;;
let lists
  (elements : ('a, printable) generator)
  ?(min_size = 0)
  ?(max_size : int option)
  ?(unique = false)
  ?(group_elements=false)
  ()
  : ('a list, printable) generator
  =
  validate_size_bounds ~min_size ~max_size;
  let element_core = (core_of) elements in
  let render output xs = render_list output (render elements output) xs in
  if unique then raise (Internal.Usage_error "unique lists unsupported");
  let core = CompositeList
    {elements=element_core; min_size; max_size; group_elements;
     label=Labels.combine [Labels.list; label_of elements]} in
  Printable {core;render}
