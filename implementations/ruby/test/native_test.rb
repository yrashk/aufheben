# frozen_string_literal: true
require "minitest/autorun"
require_relative "../portable"

class NativeTest < Minitest::Test
  def test_arbitrary_integer_bounds_and_replay
    engine = Hegel::Engine.new(test_cases: 160, seed: 4923) do |tc|
      n = tc.draw(Portable.integers(min_value: 0, max_value: 256))
      lo = 2**n - 3
      x = tc.draw(Portable.integers(min_value: lo, max_value: lo + 257))
      assert x.between?(lo, lo + 257)
      assert_equal tc.values, Hegel::Blob.decode(Hegel::Blob.encode(tc.values))
      assert_equal tc.values, Portable.decode(Portable.encode(tc.values))
    end
    assert_equal "pass", engine.run[:status]
  end

  def test_reduced_tail_witness
    p = {kind: "integer", lo: -2**57, hi: 2**57-1}
    actual = Portable.run({program: p, seed: 3516196492608082322, budget: 31})
    assert_equal [-13971594670261638], actual[:trace][19][:draws]
  end

  def test_prefix_order_after_redistribution
    p = {kind: "list", lo: 0, hi: 7, minimum: 0, maximum: 3, fail_at: 6}
    actual = Portable.run({program: p, seed: 18012348902572729743, budget: 1})
    assert_equal [[[0, 0, 6]], [[0]], [[0, 0]]], actual[:trace][56..58].map { |e| e[:draws] }
  end

  def test_reduced_nested_witness
    bit = {kind: "boolean"}
    seq = {kind: "sequence", element: bit, minimum: 0, maximum: 0}
    p = {kind: "tuple", parts: [seq, {kind: "tuple", parts: [bit,bit]}, seq.merge(maximum: 1)]}
    actual = Portable.run({program: p, seed: 17534206203900587933, budget: 12})
    assert_equal [[[], [false,false], [false]]], actual[:trace].last[:draws]
  end

  def test_reproduction_of_real_failure
    p = {kind: "integer", lo: -100, hi: 100, fail_at: 10}
    req = {program: p, seed: 2, budget: 1}
    blob = "AAEAAAAACgEAAAAK"
    assert_equal blob, Portable.run(req)[:result][:blob]
    assert_equal [10], Portable.run(req, blob:)[:trace].first[:draws]
    assert_raises(Hegel::ReproductionMismatch) { Portable.run(req.merge(program: p.merge(fail_at: 11)), blob:) }
    assert_raises(Hegel::Error) { Hegel::Blob.decode(blob[0...-4]) }
    assert_raises(ArgumentError) { Portable.decode(["integer", "123"]) }
    assert_raises(Hegel::ReproductionMismatch) { Portable.run(req, blob: Hegel::Blob.encode([true])) }
  end
end
