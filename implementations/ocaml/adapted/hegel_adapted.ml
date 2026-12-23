module Engine = Hegel
module Hegel = struct
  include Engine
  include Generators_core
  module Generators = struct
    include Generators_core
    include Generators_primitives
    include Generators_combinators
    include Generators_collections
    let composite draw = printable (leaf_core ~name:"composite" ~draw)
        (fun _ -> Sexp.Atom "<composite>")
    let ipv4_network prefix =
      let gen = Engine.Generators.ipv4_network prefix in
      printable (leaf_core ~name:"ipv4_network" ~draw:(fun tc -> Engine.draw tc gen))
        (fun ip -> Sexp.Atom (Ipaddr.to_string ip))
    let floats ?min_value ?max_value ?width ?exclude_min ?exclude_max ?allow_nan ?allow_infinity () =
      let gen = Engine.Generators.floats ?min_value ?max_value ?width ?exclude_min ?exclude_max
          ?allow_nan ?allow_infinity () in
      printable (leaf_core ~name:"floats" ~draw:(fun tc -> Engine.draw tc gen))
        (fun x -> Sexp.Atom (string_of_float x))

    let binary ?min_size ?max_size () =
      let gen = Engine.Generators.binary ?min_size ?max_size () in
      printable (leaf_core ~name:"binary" ~draw:(fun tc -> Engine.draw tc gen))
        (fun bytes -> Sexp.Atom (Bytes.to_string bytes))
    let text ?alphabet ?min_size ?max_size () =
      let gen = Engine.Generators.text ?alphabet ?min_size ?max_size () in
      printable (leaf_core ~name:"text" ~draw:(fun tc -> Engine.draw tc gen))
        (fun s -> Sexp.Atom s)
    let characters ?codec ?min_codepoint ?max_codepoint ?include_characters ?exclude_characters () =
      let gen = Engine.Generators.characters ?codec ?min_codepoint ?max_codepoint
          ?include_characters ?exclude_characters () in
      printable (leaf_core ~name:"characters" ~draw:(fun tc -> Engine.draw tc gen))
        (fun u -> Sexp.Atom (Printf.sprintf "U+%04X" (Uchar.to_int u)))
    let uuids ?version ?allow_nil () =
      let gen = Engine.Generators.uuids ?version ?allow_nil () in
      printable (leaf_core ~name:"uuid" ~draw:(fun tc -> Engine.draw tc gen))
        (fun uuid -> Sexp.Atom uuid)
    let counted ?sized ~maximum () =
      let gen = Engine.Generators.counted ?sized ~maximum () in
      let draw tc = Engine.draw tc gen in
      printable (leaf_core ~name:"counted" ~draw)
        (fun xs -> Sexp.List (List.map (fun x -> Sexp.Atom (string_of_int x)) xs))
    let binary_tree ~max_depth ~max_leaves ~leaf ~branch =
      let leaf = Engine.Generators.composite (do_draw (core_of leaf)) in
      let tree = Engine.Generators.binary_tree ~max_depth ~max_leaves ~leaf ~branch in
      composite (fun tc -> Engine.draw tc tree)
    let dependent_integer = Engine.Generators.dependent_integer
    let index = Engine.Generators.index
    let filtered = Engine.Generators.filtered
    let select_map = Engine.Generators.select_map
  end
  let draw_silent tc gen =
    Engine.draw tc (Engine.Generators.composite (do_draw (core_of gen)))
  let draw ?label ?loc tc (gen : (_,printable) generator) =
    Engine.draw ?label ?loc tc (Engine.Generators.composite (do_draw (core_of gen)))
end
