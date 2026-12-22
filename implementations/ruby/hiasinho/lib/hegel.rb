# frozen_string_literal: true
require_relative "../../lib/engine"

module Hegel
  VERSION = "0.0.0.aufheben"
  ENGINE = "aufheben-ruby"
  SIGNED_64_BIT_RANGE = (-2**63...2**63)
  module Native
    # Compatibility exception for callers rescuing the original runner's errors.
    class Error < Hegel::Error; end
  end

  class TestResult
    def passed? = true
    def engine_version = ENGINE
  end
  FailureReport = Data.define(:blob, :drawn_values, :engine_version, :error, :origin)

  class IntegerGenerator < Generator
    attr_reader :min_value, :max_value
    def initialize(min_value:, max_value:)
      @min_value, @max_value = min_value, max_value
      [min_value,max_value].compact.each do |bound|
        raise ArgumentError unless bound.is_a?(Integer) && SIGNED_64_BIT_RANGE.cover?(bound)
      end
      raise ArgumentError if min_value && max_value && min_value > max_value
      super(:integer) { |tc| tc.integer(min_value || -2**63, max_value || 2**63-1) }
    end
  end

  class ArrayGenerator < Generator
    attr_reader :elements, :min_size, :max_size
    def initialize(elements, min_size:, max_size:)
      @elements, @min_size, @max_size = elements, min_size, max_size
      raise ArgumentError unless elements.is_a?(Generator)
      raise ArgumentError unless min_size.is_a?(Integer) && min_size.between?(0, Stream::MASK)
      if !max_size.nil? && !(max_size.is_a?(Integer) && max_size.between?(min_size, Stream::MASK))
        raise ArgumentError
      end
      high = max_size || Stream::MASK
      super([:list,elements.label,min_size,high]) do |tc|
        xs = []
        xs << tc.generate(elements) while tc.more(min_size,high,xs.size)
        xs
      end
    end
  end

  class Runner
    def initialize(test_cases: 100, seed: nil, on_failure: nil, shrink_branches: false)
      @shrink_branches = shrink_branches
      @budget, @seed, @on_failure = test_cases, seed, on_failure
    end

    def test(reproduce_failure: nil, &property)
      raise Error, "runner instances can only be used once" if @used
      @used = true
      unless reproduce_failure.nil? || (reproduce_failure.is_a?(String) && !reproduce_failure.empty?)
        raise ArgumentError, "reproduce_failure must be nil or a non-empty String"
      end
      engine = Engine.new(seed: @seed, test_cases: @budget, shrink_branches: @shrink_branches, &property)
      result = reproduce_failure ? engine.replay(reproduce_failure) : engine.run
      case result[:status]
      when "fail"
        error = engine.final.error
        site = error.backtrace_locations.first
        origin = "#{error.class} at #{site.path.delete_prefix(Dir.pwd + "/")}:#{site.lineno}"
        @on_failure&.call(FailureReport.new(blob: engine.blob, drawn_values: result[:draws].freeze,
                                            engine_version: ENGINE, error:, origin:))
        raise error
      when "health_check" then raise Native::Error, "property run failed: FailedHealthCheck: FilterTooMuch"
      when "unsatisfiable" then raise Native::Error, "property run failed: Unsatisfiable"
      else TestResult.new
      end
    rescue Error => e
      raise unless e.message.start_with?("reproduction run failed:")
      raise Native::Error, e.message
    end
  end

  module_function
  def integers(min_value: nil, max_value: nil)
    IntegerGenerator.new(min_value:, max_value:)
  end

  def arrays(elements, min_size: 0, max_size: nil)
    ArrayGenerator.new(elements, min_size:, max_size:)
  end

  def test(test_cases: 100, seed: nil, reproduce_failure: nil, on_failure: nil, shrink_branches: false, &property)
    Runner.new(test_cases:, seed:, on_failure:, shrink_branches:).test(reproduce_failure:, &property)
  end
end
