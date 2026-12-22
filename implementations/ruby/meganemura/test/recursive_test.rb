# frozen_string_literal: true
# Adapted from meganemura test/hegel/test_recursive_engine.rb (MIT).
require "minitest/autorun"
require "hegel"

class TestRecursiveEngine < Minitest::Test
  include Hegel::Syntax::Methods
  QUIET_SETTINGS = {verbosity: :quiet}.freeze

  def assert_all_examples(generator)
    Hegel.test(seed: 724, **QUIET_SETTINGS) do |tc|
      value = tc.draw(generator)
      assert yield(value), "predicate failed for: #{value.inspect}"
    end
  end

  Leaf = Data.define(:value)
  Branch = Data.define(:children)
  BinBranch = Data.define(:left, :right)

  INT32 = {min_value: -(2**31), max_value: (2**31) - 1}.freeze

  def test_recursive_draws_against_the_real_engine
    assert_simple_property(trees) { |tree| tree.is_a?(Leaf) || tree.is_a?(Branch) }
  end

  def test_max_depth_bounds_the_height
    assert_all_examples(trees(max_depth: 3)) { |tree| height(tree) <= 3 }
  end

  def test_max_leaves_bounds_the_leaf_count
    assert_all_examples(bin_trees(max_leaves: 4)) { |tree| leaf_count(tree) <= 4 }
  end

  def test_max_leaves_bounds_the_leaf_count_with_collection_branches
    assert_all_examples(trees(max_leaves: 5)) { |tree| leaf_count(tree) <= 5 }
  end

  # Most attempts at a leafless tree reject, which assert_simple_property
  # allows for.
  def test_zero_max_leaves_draws_leafless_values
    assert_simple_property(trees(max_leaves: 0)) { |tree| leaf_count(tree) == 0 }
  end

  def test_zero_max_leaves_with_unavoidable_leaves_rejects_every_case
    error = assert_raises(Hegel::Error) do
      Hegel.test(seed: 0, **QUIET_SETTINGS) { |tc| tc.draw(bin_trees(max_leaves: 0)) }
    end
    assert_includes error.message, "FilterTooMuch"
  end

  def test_a_leaf_that_always_rejects_rejects_every_case
    generator = recursive(just(:leaf).filter { false }) do |subtrees|
      tuples(subtrees, subtrees).map { |left, right| BinBranch.new(left, right) }
    end
    error = assert_raises(Hegel::Error) do
      Hegel.test(seed: 0, **QUIET_SETTINGS) { |tc| tc.draw(generator) }
    end
    assert_includes error.message, "FilterTooMuch"
  end

  def test_recursive_composes_inside_arrays
    assert_all_examples(arrays(trees(max_depth: 2), max_size: 3)) do |forest|
      forest.all? { |tree| height(tree) <= 2 }
    end
  end

  def test_randomized_bounds_hold
    Hegel.test(seed: 301, **QUIET_SETTINGS) do |tc|
      max_depth = tc.draw(integers(min_value: 0, max_value: 5))
      max_leaves = tc.draw(integers(min_value: 1, max_value: 20))
      tree = tc.draw(bin_trees(max_depth: max_depth, max_leaves: max_leaves))
      assert_operator height(tree), :<=, max_depth
      assert_operator leaf_count(tree), :<=, max_leaves
    end
  end

  # Argument checks adapted from test/hegel/test_recursive.rb.
  def test_each_invalid_argument_raises_at_draw_time_with_its_own_message
    branch = ->(subtrees) { arrays(subtrees) }
    cases = {
      recursive(integers) => "recursive: block is required",
      recursive(5, &branch) => "recursive: leaf must be a generator, got 5",
      recursive(integers, max_depth: -1, &branch) =>
        "recursive: max_depth must be an Integer between 0 and 2**64 - 1, got -1",
      recursive(integers, max_depth: 2**64, &branch) =>
        "recursive: max_depth must be an Integer between 0 and 2**64 - 1, got 18446744073709551616",
      recursive(integers, max_depth: 1.0, &branch) =>
        "recursive: max_depth must be an Integer between 0 and 2**64 - 1, got 1.0",
      recursive(integers, max_leaves: -1, &branch) =>
        "recursive: max_leaves must be an Integer between 0 and 2**64 - 1, got -1",
      recursive(integers, max_leaves: 2**64, &branch) =>
        "recursive: max_leaves must be an Integer between 0 and 2**64 - 1, got 18446744073709551616",
      recursive(integers, max_leaves: nil, &branch) =>
        "recursive: max_leaves must be an Integer between 0 and 2**64 - 1, got nil"
    }

    cases.each do |generator, message|
      error = assert_raises(Hegel::Error) { Hegel.test(seed: 77, **QUIET_SETTINGS) { |tc| tc.draw(generator) } }
      assert_equal message, error.message
    end
  end

  def test_a_block_that_returns_something_other_than_a_generator_raises_at_draw_time
    generator = recursive(integers) { |_subtrees| 5 }

    error = assert_raises(Hegel::Error) { Hegel.test(seed: 77, **QUIET_SETTINGS) { |tc| tc.draw(generator) } }
    assert_equal "recursive: the block must return a generator, got 5", error.message
  end

  def test_child_cannot_escape_its_draw
    escaped = nil
    generator = recursive(integers) { |child| escaped = child; tuples(child, child) }
    Hegel.test(seed: 13, **QUIET_SETTINGS) do |tc|
      tc.draw(generator)
      assert_raises(Hegel::Error) { tc.draw(escaped) } if escaped
    end
    refute_nil escaped
  end

  private

  def trees(**options)
    recursive(integers(**INT32).map { |n| Leaf.new(n) }, **options) do |subtrees|
      arrays(subtrees, max_size: 3).map { |children| Branch.new(children) }
    end
  end

  def bin_trees(**options)
    recursive(just(:leaf), **options) do |subtrees|
      tuples(subtrees, subtrees).map { |left, right| BinBranch.new(left, right) }
    end
  end

  def height(tree)
    case tree
    when Branch then 1 + (tree.children.map { |child| height(child) }.max || 0)
    when BinBranch then 1 + [height(tree.left), height(tree.right)].max
    else 0
    end
  end

  def leaf_count(tree)
    case tree
    when Branch then tree.children.sum { |child| leaf_count(child) }
    when BinBranch then leaf_count(tree.left) + leaf_count(tree.right)
    else 1
    end
  end

  def assert_simple_property(generator)
    Hegel.test(seed: 45, test_cases: 15, suppress_health_check: [:filter_too_much], **QUIET_SETTINGS) do |tc|
      value = tc.draw(generator)
      assert yield(value), "predicate failed for: #{value.inspect}"
    end
  end
end
