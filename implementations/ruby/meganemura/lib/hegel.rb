# frozen_string_literal: true
require_relative "../../lib/engine"

module Hegel
  VERSION = "0.0.0.aufheben"

  module Syntax
    module Methods
      include Builders
    end
  end

  module Generators
    extend Syntax::Methods
  end

  class TestCase
    def draw_integer(min_value, max_value, label: nil)
      draw(Generators.integers(min_value:, max_value:), label:)
    end

    def draw_boolean(p = 0.5, label: nil)
      draw(Generators.booleans(p:), label:)
    end
  end
end
require_relative "../../lib/meganemura_runner"
