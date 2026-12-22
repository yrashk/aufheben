module Engine = Hegel
module Hegel = struct
  include Engine
  include Generators_core
  module Generators = struct
    include Generators_core
    include Generators_primitives
    include Generators_combinators
    include Generators_collections
  end
  let draw_silent tc gen =
    Engine.draw tc (Engine.Generators.composite (do_draw (core_of gen)))
  let draw ?label ?loc tc (gen : (_,printable) generator) =
    Engine.draw ?label ?loc tc (Engine.Generators.composite (do_draw (core_of gen)))
end
