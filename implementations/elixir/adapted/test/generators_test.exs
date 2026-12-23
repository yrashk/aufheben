# Selected from mvkvc/hegel-elixir 82706da4, MIT. See LICENSE.
defmodule Hegel.GeneratorsTest do
  use ExUnit.Case, async: false

  alias Hegel.{Generators, TestCase}
  import Bitwise

  test "integer bounds are respected" do
    Hegel.test!(
      fn tc ->
        n = TestCase.draw!(tc, Generators.integer(min_value: -5, max_value: 5))
        assert n >= -5 and n <= 5
      end,
      database: false,
      test_cases: 20
    )
  end

  test "big integers beyond int64" do
    big = 1 <<< 100

    Hegel.test!(
      fn tc ->
        n = TestCase.draw!(tc, Generators.integer(min_value: big, max_value: big + 1000))
        assert n >= big and n <= big + 1000
      end,
      database: false,
      test_cases: 10
    )
  end

  test "constant always draws the same value" do
    Hegel.test!(
      fn tc ->
        assert TestCase.draw!(tc, Generators.constant(42)) == 42
        assert TestCase.draw!(tc, Generators.constant(42)) == 42
      end,
      database: false,
      test_cases: 5
    )
  end

  test "sampled_from draws only listed members" do
    Hegel.test!(
      fn tc ->
        assert TestCase.draw!(tc, Generators.sampled_from([:x])) == :x
      end,
      database: false,
      test_cases: 5
    )
  end

  test "one_of/2 arity draws from either generator" do
    Hegel.test!(
      fn tc ->
        v =
          TestCase.draw!(tc, Generators.one_of(Generators.constant(:a), Generators.constant(:b)))

        assert v in [:a, :b]
      end,
      database: false,
      test_cases: 10
    )
  end

  test "one_of falls back for composite members" do
    Hegel.test!(
      fn tc ->
        v =
          TestCase.draw!(
            tc,
            Generators.one_of([
              Generators.composite(fn _tc2 -> :composite_member end),
              Generators.constant(:basic_member)
            ])
          )

        assert v in [:composite_member, :basic_member]
      end,
      database: false,
      test_cases: 10
    )
  end

  test "composite runs the given function" do
    Hegel.test!(
      fn tc ->
        assert TestCase.draw!(tc, Generators.composite(fn _tc2 -> :hello end)) == :hello
      end,
      database: false,
      test_cases: 5
    )
  end

  test "flat_map chooses the next generator from the drawn value" do
    Hegel.test!(
      fn tc ->
        xs =
          TestCase.draw!(
            tc,
            Generators.integer(min_value: 1, max_value: 3)
            |> Hegel.Generator.flat_map(fn n ->
              Generators.list(Generators.boolean(), min_size: n, max_size: n)
            end)
          )

        assert is_list(xs) and length(xs) in 1..3
      end,
      database: false,
      test_cases: 10
    )
  end

  test "Generator.map over a basic generator preserves the schema" do
    mapped = Generators.integer(min_value: 0, max_value: 10) |> Hegel.Generator.map(&(&1 * 2))
    assert Hegel.Generator.basic(mapped) != nil

    Hegel.test!(
      fn tc ->
        assert TestCase.draw!(tc, mapped) in Enum.map(0..10, &(&1 * 2))
      end,
      database: false,
      test_cases: 10
    )
  end

  test "Generator.map over a composite generator uses the span path" do
    mapped = Generators.composite(fn _tc2 -> 21 end) |> Hegel.Generator.map(&(&1 * 2))
    assert Hegel.Generator.basic(mapped) == nil

    Hegel.test!(
      fn tc ->
        assert TestCase.draw!(tc, mapped) == 42
      end,
      database: false,
      test_cases: 5
    )
  end

  test "integer rejects min_value above max_value" do
    error = assert_raise ArgumentError, fn -> Generators.integer(min_value: 5, max_value: 4) end
    assert error.message =~ "got: 5 > 4"
  end

  test "list rejects min_size above max_size" do
    assert_raise ArgumentError, fn ->
      Generators.list(Generators.integer(), min_size: 3, max_size: 2)
    end
  end

  test "float/1 draws finite floats (the BEAM has no NaN or infinities)" do
    Hegel.test!(
      fn tc ->
        bounded =
          TestCase.draw!(
            tc,
            Generators.float(
              min_value: 0.0,
              max_value: 1.0,
              exclude_min: true,
              exclude_max: true
            )
          )

        assert is_float(bounded) and bounded > 0.0 and bounded < 1.0

        one_sided = TestCase.draw!(tc, Generators.float(min_value: 0.0))
        assert is_float(one_sided) and one_sided >= 0.0

        unbounded = TestCase.draw!(tc, Generators.float())
        assert is_float(unbounded)
      end,
      database: false,
      test_cases: 20
    )
  end

end
