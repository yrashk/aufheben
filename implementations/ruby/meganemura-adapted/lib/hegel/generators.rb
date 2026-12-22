# frozen_string_literal: true
# Adapted from meganemura/hegel-ruby cdf4dccd (MIT, see LICENSE.txt).
module Hegel
  module Generators
    # Hegel::Syntax::Methods#booleans. A boolean, true with probability +p+.
    class BooleanGenerator < Generator
      def label = :boolean

      def initialize(p:)
        @p = p
      end

      def do_draw(tc)
        raise Hegel::Error, "booleans: p must be between 0.0 and 1.0, got #{@p}" unless (0.0..1.0).cover?(@p)

        tc.generate_boolean(@p)
      end
    end

    # Hegel::Syntax::Methods#integers. An integer in [min_value, max_value],
    # defaulting to the full 64-bit range when either bound is omitted.
    class IntegerGenerator < Generator
      def label = :integer

      # Preserve the frontend's width dispatch. Both paths use Ruby integers.
      INT64_MIN = -(2**63)
      INT64_MAX = (2**63) - 1

      def initialize(min_value:, max_value:)
        @min_value = min_value
        @max_value = max_value
      end

      def do_draw(tc)
        min_value = @min_value || INT64_MIN
        max_value = @max_value || INT64_MAX
        raise Hegel::Error, "integers: max_value < min_value" if max_value < min_value

        if min_value.between?(INT64_MIN, INT64_MAX) && max_value.between?(INT64_MIN, INT64_MAX)
          tc.generate_integer(min_value, max_value)
        else
          tc.generate_integer_big(min_value, max_value)
        end
      end
    end

    class JustGenerator < Generator
      def label = :constant

      def initialize(value)
        @value = value
      end

      def do_draw(_tc)
        @value
      end
    end

    # TestCase#generate manages the outer span. Keep element draws nested.
    class SampledFromGenerator < Generator
      def initialize(collection)
        @collection = collection
      end

      def label = :sample

      def do_draw(tc)
        elements = @collection.to_a
        raise Hegel::Error, "sampled_from: collection must not be empty" if elements.empty?
        elements[tc.generate_integer(0, elements.size - 1)]
      end
    end

    class ArrayGenerator < Generator
      extend Builders

      def initialize(elements, min_size:, max_size:, unique: false)
        @elements = elements
        @min_size = min_size
        @max_size = max_size
        @unique = unique
        @controller = self.class.arrays(@elements, min_size: @min_size, max_size: @max_size, unique: @unique)
        @label = @controller.label
      end

      attr_reader :label

      def do_draw(tc)
        # Use the engine's collection controller inside the existing array span.
        @controller.do_draw(tc)
      end
    end

    class OneOfGenerator < Generator
      def initialize(generators)
        @generators = generators
        @label = [:branch, @generators.map(&:label)]
      end

      attr_reader :label

      def do_draw(tc)
        raise Hegel::Error, "one_of: at least one generator is required" if @generators.empty?

        index = tc.generate_integer(0, @generators.size - 1)
        tc.generate(@generators[index])
      end
    end

    class TupleGenerator < Generator
      def initialize(generators)
        @generators = generators
        @label = [:tuple, @generators.map(&:label)]
      end

      attr_reader :label

      def do_draw(tc)
        @generators.map { |generator| tc.generate(generator) }
      end
    end
  end
end
