# frozen_string_literal: true
# Adapted from meganemura/hegel-ruby cdf4dccd (MIT, see LICENSE.txt).
require_relative "../../lib/meganemura_runner"
require_relative "hegel/syntax/methods"

module Hegel
  VERSION = "0.0.0.aufheben.adapted"

  class TestCase
    def draw_integer(min_value, max_value, label: nil)
      draw(Generators.integers(min_value:, max_value:), label:)
    end

    def draw_boolean(p = 0.5, label: nil)
      draw(Generators.booleans(p:), label:)
    end

    alias generate_integer integer
    alias generate_integer_big integer

    def generate_boolean(p)
      span(:bool) { boolean(p.to_f, p == 0 ? false : p == 1 ? true : nil) }
    end
  end
end
