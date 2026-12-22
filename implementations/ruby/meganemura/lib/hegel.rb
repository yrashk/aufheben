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

  def self.test(test_cases: nil, seed: nil, derandomize: nil, verbosity: nil, database: nil,
                phases: nil, suppress_health_check: nil, report_multiple_failures: false,
                stop_on_first_failure: nil, print_blob: nil, output: $stderr,
                reproduce_failure: nil, shrink_branches: false, &block)
    unless database.nil? && !report_multiple_failures && stop_on_first_failure != false &&
           (phases.nil? || phases == [:generate, :shrink]) &&
           (Array(suppress_health_check) - [:filter_too_much]).empty?
      raise ArgumentError, "unsupported run settings"
    end
    engine = Engine.new(seed: seed || (derandomize ? 0 : nil), test_cases: test_cases || 100,
                        shrink_branches:, suppress: Array(suppress_health_check).include?(:filter_too_much), &block)
    result = reproduce_failure ? engine.replay(reproduce_failure) : engine.run
    case result[:status]
    when "fail"
      if verbosity != :quiet
        output.puts("Drawn values: #{result[:draws].inspect}")
        output.puts("Reproduction blob: #{engine.blob}") unless print_blob == false
      end
      raise engine.final.error
    when "health_check" then raise Error, "FailedHealthCheck: FilterTooMuch"
    when "unsatisfiable" then raise Error, "Unsatisfiable"
    end
    nil
  end
end
