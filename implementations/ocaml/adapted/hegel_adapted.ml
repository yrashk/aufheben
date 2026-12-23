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
