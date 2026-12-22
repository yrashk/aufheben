# frozen_string_literal: true
# Adapted from meganemura/hegel-ruby cdf4dccd (MIT, see LICENSE.txt).
require_relative "../generators"

module Hegel
  module Syntax
    module Methods
      include Builders

      # A boolean, true with probability +p+.
      def booleans(p: 0.5)
        Generators::BooleanGenerator.new(p: p)
      end

      # An integer in [min_value, max_value], defaulting to the full
      # 64-bit range when either bound is omitted.
      def integers(min_value: nil, max_value: nil)
        Generators::IntegerGenerator.new(min_value: min_value, max_value: max_value)
      end

      # An Array of values from +elements+, with [min_size, max_size]
      # entries. With unique: true, no two entries are equal.
      def arrays(elements, min_size: 0, max_size: nil, unique: false)
        Generators::ArrayGenerator.new(elements, min_size: min_size, max_size: max_size, unique: unique)
      end

      # Always +value+, drawing nothing.
      def just(value)
        Generators::JustGenerator.new(value)
      end

      # One element of +collection+, picked at random.
      def sampled_from(collection)
        Generators::SampledFromGenerator.new(collection)
      end

      # A value drawn from one of +generators+, picked at random.
      def one_of(*generators)
        Generators::OneOfGenerator.new(generators)
      end

      # An Array holding one value drawn from each of +generators+, in
      # order (Ruby has no tuple type; see docs/adr/0004).
      def tuples(*generators)
        Generators::TupleGenerator.new(generators)
      end
    end
  end
  Generators.extend(Syntax::Methods)
end
