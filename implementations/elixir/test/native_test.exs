defmodule Hegel.NativeTest do
  use ExUnit.Case, async: true
  import Bitwise
  alias Hegel.{Generators, TestCase, Tape, Failure, EngineError}
  @opts [seed: 459_291_287_244, test_cases: 128, print_blob: false]

  test "seed 713414 reduced to 31 choices still needs seven-bit code length limits" do
    values = [
      -63,
      -1811,
      6103,
      428,
      28664,
      -128,
      -2603,
      -2218,
      32766,
      417,
      -6769,
      2983,
      -8,
      12456,
      27038,
      -2876,
      -371,
      6469,
      2019,
      -407,
      -29,
      -20379,
      -24741,
      335,
      -981,
      -32768,
      20419,
      -571,
      17403,
      8989,
      -3263
    ]

    assert Tape.encode(values) ==
             "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="
  end

  test "empty spans at different positions alter the pair mutation schedule" do
    empty = Generators.list(Generators.boolean(), min_size: 0, max_size: 0)
    pair = Generators.tuple([Generators.boolean(), Generators.boolean()])
    tuple = Generators.tuple([empty, pair, empty])

    assert :ok =
             Hegel.test!(fn tc -> send(self(), {:row, TestCase.draw!(tc, tuple)}) end,
               seed: 635_340_061_526_619_149,
               test_cases: 11
             )

    rows =
      for _ <- 1..11 do
        assert_received {:row, x}
        x
      end

    assert List.last(rows) == {[], {false, false}, []}
  end

  test "singleton samples do not duplicate their primitive spans" do
    pair = Generators.tuple([Generators.boolean(), Generators.sampled_from(["v0"])])
    g = Generators.list(pair, min_size: 0, max_size: 3)

    Hegel.test!(fn tc -> send(self(), {:row, TestCase.draw!(tc, g)}) end,
      seed: 7_681_369_315_912_972_329,
      test_cases: 15
    )

    rows =
      for _ <- 1..15 do
        assert_received {:row, x}
        x
      end

    assert List.last(rows) == [{true, "v0"}, {true, "v0"}, {false, "v0"}]
  end

  test "duplicate attempts interrupt generation without returning partial data" do
    g = Hegel.Collections.unique(Generators.integer(min_value: 0, max_value: 3), 2, 5)

    body = fn tc ->
      xs = TestCase.draw!(tc, g)
      assert length(xs) in 2..4
      assert xs == Enum.uniq(xs)
    end

    assert :ok = Hegel.test!(body, seed: 17, test_cases: 80, observe: &send(self(), {:event, &1}))
    assert_received {:event, %{verdict: "interrupted", draws: [], choice_nodes: nodes}}
    assert length(nodes) == 10
    assert Enum.all?(Enum.take_every(nodes, 2), &(&1.value and &1.was_forced))
  end

  test "duplicate pressure forces the final marker and stale tapes cannot override it" do
    g = Hegel.Collections.unique(Generators.integer(min_value: 0, max_value: 2), 1, 2)
    prefix = List.duplicate([true, 1], 5) |> List.flatten()
    tape = Tape.encode(prefix ++ [false])
    body = fn tc -> if TestCase.draw!(tc, g) == [1], do: raise("single") end

    assert %Failure{blob: ^tape} =
             assert_raise(Failure, fn -> Hegel.replay_blob!(body, tape, print_blob: false) end)

    assert :ok = Hegel.replay_blob!(fn tc -> assert [1] == TestCase.draw!(tc, g) end, tape)

    for stale <- [prefix, prefix ++ [true, 2, false], prefix ++ [42]] do
      assert %Failure{blob: ^tape} =
               assert_raise(Failure, fn ->
                 Hegel.replay_blob!(body, Tape.encode(stale), print_blob: false)
               end)
    end
  end

  test "filter stops at first match or interrupts after three misses" do
    g =
      Hegel.Collections.filter(Generators.integer(min_value: 0, max_value: 6), &(rem(&1, 2) == 1))

    body = fn tc -> assert 3 == TestCase.draw!(tc, g) end
    assert :ok = Hegel.replay_blob!(body, Tape.encode([0, 2, 3]))

    assert_raise EngineError, "incompatible failure blob", fn ->
      Hegel.replay_blob!(body, Tape.encode([0, 2, 4, 3]))
    end
  end

  test "position draws retain equal values and exhaust the key population" do
    ordered = Hegel.Collections.select([:a, :b, :a], 2, 2, ordered: true)

    assert :ok =
             Hegel.replay_blob!(
               fn tc -> assert [:a, :a] == TestCase.draw!(tc, ordered) end,
               Tape.encode([2, 0])
             )

    assert :ok =
             Hegel.replay_blob!(
               fn tc -> assert [:b, :a] == TestCase.draw!(tc, ordered) end,
               Tape.encode([2, 1])
             )

    assert_raise EngineError, "incompatible failure blob", fn ->
      Hegel.replay_blob!(fn tc -> TestCase.draw!(tc, ordered) end, Tape.encode([2, 2]))
    end

    dict = Hegel.Collections.select(["A", "a"], 1, 2, values: Generators.boolean())

    assert :ok =
             Hegel.replay_blob!(
               fn tc -> assert %{"a" => false, "A" => true} == TestCase.draw!(tc, dict) end,
               Tape.encode([true, 1, false, true, 0, true])
             )
  end

  test "tuple mutation selects repeated boolean spans after ten valid cases" do
    pair = Generators.tuple([Generators.boolean(), Generators.boolean()])
    observe = fn e -> send(self(), {:pair, e.draws}) end

    assert :ok =
             Hegel.test!(fn tc -> TestCase.draw!(tc, pair) end,
               seed: 3_326_683_751_069_852_454,
               test_cases: 11,
               observe: observe
             )

    rows =
      for _ <- 1..11 do
        assert_received {:pair, values}
        values
      end

    assert List.last(rows) == [{true, false}]
  end

  test "tuple parsing preserves sampled and mapped positions" do
    pair =
      Generators.tuple([
        Generators.sampled_from([:a, :b]),
        Hegel.Generator.map(Generators.integer(min_value: 1, max_value: 3), &(&1 * 3)),
        Generators.constant(:done)
      ])

    assert :ok =
             Hegel.test!(
               fn tc ->
                 {key, n, :done} = TestCase.draw!(tc, pair)
                 assert key in [:a, :b] and n in [3, 6, 9]
               end,
               @opts
             )
  end

  test "dependent bounds change during generation but replay stays strict" do
    body = fn tc ->
      bit = Generators.integer(min_value: 0, max_value: 1)
      a = TestCase.draw!(tc, bit)
      b = TestCase.draw!(tc, bit)
      c = TestCase.draw!(tc, Generators.integer(min_value: min(a, b), max_value: max(a, b)))
      assert c in min(a, b)..max(a, b)
    end

    observe = fn e -> send(self(), {:draws, e.draws}) end

    assert :ok =
             Hegel.test!(body, seed: 15_755_400_384_264_957_320, test_cases: 11, observe: observe)

    rows =
      for _ <- 1..11 do
        assert_receive {:draws, xs}
        xs
      end

    assert Enum.drop(rows, 9) == [[1, 0, 0], [1, 1, 1]]

    assert_raise EngineError, "incompatible failure blob", fn ->
      Hegel.replay_blob!(body, Tape.encode([0, 0, 1]))
    end
  end

  test "two runs 4,896 or 7,296 bytes apart in an 8 KiB body" do
    motif = Enum.to_list(150..161)

    for {gap, saved} <- [
          {600,
           "AXic7djJDYMAEAPAJeKVqlNFLu5OAeESEOIxfnjkFty0VfV8bFXt4Tv7E7/xF/+xi30c4hinOMclvkiSJEmSJMkb6x8jSZIkeYVN7TmTFXtpLLw="},
          {900,
           "AXic7dm5EYMAEAPAw0Pkql2FP/5OgUEhIRmrQDuqQU1bVc/HVtUevrM/8Rt/8R+72MchjnGKc1ziiyRJkiRJkiRJkuRt9D+S5za150pWZPUsvA=="}
        ] do
      xs =
        [1024] ++
          motif ++
          List.duplicate(128, gap) ++
          motif ++
          List.duplicate(128, 988 - gap) ++ List.duplicate(0, 12)

      assert Tape.encode(xs) == saved
      assert Tape.decode(saved) == xs
    end
  end

  test "sum the two prices and discard the spare reading" do
    saved = Tape.encode([2, 3, 4, 8])

    body = fn tc ->
      total = Enum.sum(TestCase.draw_counted!(tc, 8, sized: true))
      if total >= 7, do: raise("over budget")
    end

    failure = assert_raise Failure, fn -> Hegel.replay_blob!(body, saved, print_blob: false) end
    assert Tape.decode(failure.blob) == [2, 3, 4]
    fixed = fn tc -> assert Enum.sum(TestCase.draw_counted!(tc, 8, sized: true)) < 8 end
    assert :ok = Hegel.replay_blob!(fixed, saved)
  end

  test "short compressed replay bodies" do
    assert Tape.encode([(1 <<< 511) + 2]) == "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw=="

    assert Base.encode64(Hegel.ShortDeflate.pack(<<0::2400>>)) ==
             "eJztwIEAAAAAgKD9qVcY4GCVASwAAQ=="

    distant = <<"!ABCDEFGHIJK", 0::2216, "ABCDEFGHIJK">>

    assert Base.encode64(Hegel.ShortDeflate.pack(distant)) ==
             "eJzt0EcRADAIALBaqRT28u+HL3dYIBLyAYlFzSPrnW38NK2BBiY="

    far = <<"!ABCDEFGHIJK", 0::8008, "ABCDEFGHIJK">>
    assert :zlib.uncompress(Hegel.ShortDeflate.pack(far)) == far
    assert Tape.encode([1 <<< 8104]) == "AXic7cCxEQAACMJAODv3n9Va9iBvxd4IQBs/DjIBBg=="

    for n <-
          Enum.to_list(0..128) ++
            [147, 148, 193, 257, 258, 259, 300, 301, 512, 1024, 1025, 4096, 4097],
        period <- [1, 3, 7, 19, 37, 71] do
      data = for i <- 1..n//1, into: <<>>, do: <<rem(i, period) * 131 + 254>>
      assert :zlib.uncompress(Hegel.ShortDeflate.pack(data)) == data
    end
  end

  test "F262 keeps canonical bytes just above 1,024 bytes" do
    prefix = :binary.decode_unsigned(<<0, 1, 0, 1, 0, 1, 0, 1, 0, 1>>, :little)
    number = prefix + (prefix <<< 8032) + (1 <<< 8112)
    assert Tape.encode([number]) == "AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER"
  end

  test "the writer can refer back 4,050 bytes in a 4,096-byte body" do
    prefix = :binary.decode_unsigned("ABCDEFGHIJK", :little)
    number = prefix + (prefix <<< 32_400) + (1 <<< 32_680)
    saved = "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
    assert Tape.encode([number]) == saved
    assert Tape.decode(saved) == [number]
  end

  test "self-hosted intervals, deterministic subruns and lossless integer tapes" do
    Hegel.test!(
      fn tc ->
        a = TestCase.draw!(tc, Generators.integer())
        b = TestCase.draw!(tc, Generators.integer())
        {lo, hi} = {min(a, b), max(a, b)}
        x = TestCase.draw!(tc, Generators.integer(min_value: lo, max_value: hi))
        assert x in lo..hi
        flag = TestCase.draw!(tc, Generators.boolean())
        assert Tape.decode(Tape.encode([flag, a, b, x, x <<< 200])) == [flag, a, b, x, x <<< 200]

        assert :ok =
                 Hegel.test!(
                   fn other ->
                     assert other.ref != tc.ref

                     assert TestCase.draw!(other, Generators.integer(min_value: a, max_value: a)) ==
                              a
                   end,
                   seed: abs(b),
                   test_cases: 1
                 )

        assert TestCase.draw!(tc, Generators.boolean(1))
        refute TestCase.draw!(tc, Generators.boolean(0))
      end,
      @opts
    )
  end

  test "reject odd inputs, shrink, and replay with Elixir's final confirmation" do
    for seed <- 1..16 do
      body = fn tc ->
        x = TestCase.draw!(tc, Generators.integer(min_value: 0, max_value: 255))
        TestCase.assume(tc, rem(x, 2) == 0)
        TestCase.note(tc, "attempt #{x}")
        if x >= 17, do: raise("threshold")
      end

      f = assert_raise Failure, fn -> Hegel.test!(body, Keyword.put(@opts, :seed, seed)) end
      assert Tape.decode(f.blob) == [18]
      assert f.message =~ "attempt 18"
      observe = fn e -> send(self(), {e.phase, e.draws}) end

      replayed =
        assert_raise Failure, fn ->
          Hegel.replay_blob!(body, f.blob, observe: observe, print_blob: false)
        end

      assert replayed.blob == f.blob
      assert_received {"unreported", [18]}
      assert_received {"final", [18]}
      refute_received _
    end
  end

  test "filter cutoffs and negative replay controls" do
    for {suppress, n, code} <- [{[], 50, :filter}, {[:filter_too_much], 459, :unsatisfiable}] do
      error =
        assert_raise EngineError, fn ->
          Hegel.test!(
            fn tc ->
              TestCase.draw!(tc, Generators.boolean())
              TestCase.assume(tc, false)
            end,
            seed: 1,
            suppress_health_checks: suppress,
            observe: fn _ -> send(self(), :call) end
          )
        end

      assert error.code == code
      for _ <- 1..n, do: assert_received(:call)
      refute_received :call
    end

    body = fn tc -> TestCase.draw!(tc, Generators.integer(min_value: 0, max_value: 9)) end
    assert :ok = Hegel.replay_blob!(body, Tape.encode([1]))

    for blob <- [Tape.encode([]), Tape.encode([false]), Tape.encode([10]), "AAAA", "not_base64"] do
      assert_raise EngineError, fn -> Hegel.replay_blob!(body, blob) end
    end

    assert_raise ArgumentError, fn -> Generators.boolean(1.1) end
    assert_raise ArgumentError, fn -> Generators.integer(min_value: 3, max_value: 2) end
  end

  test "closed cases cannot consume randomness" do
    Hegel.test!(fn tc -> send(self(), tc) end, test_cases: 1)
    assert_received tc
    assert_raise ArgumentError, fn -> TestCase.draw!(tc, Generators.boolean()) end
    assert Process.get(tc.ref) == nil
    assert Process.get({Hegel.Stream, tc.ref}) == nil
  end

  test "bounded lists record forced limits and replay the original choices" do
    g = Generators.list(Generators.integer(min_value: -1, max_value: 1), min_size: 1, max_size: 3)

    observe = fn %{draws: [xs], choice_nodes: nodes} ->
      assert length(xs) in 1..3
      assert length(nodes) == 2 * length(xs) + 1
      assert %{value: true, was_forced: true} = hd(nodes)
      assert xs == for(%{type: "integer", value: x} <- nodes, do: x)
      assert List.last(nodes).was_forced == (length(xs) == 3)
      refute List.last(nodes).value
    end

    Hegel.test!(fn tc -> TestCase.draw!(tc, g) end, Keyword.put(@opts, :observe, observe))
    body = fn tc -> TestCase.draw!(tc, g) end
    assert :ok = Hegel.replay_blob!(body, Tape.encode([true, 1, false]))

    for tape <- [[false], [true, 0, 1], [true, 0], [false, 2, false], [true, false, false]] do
      assert_raise EngineError, "incompatible failure blob", fn ->
        Hegel.replay_blob!(body, Tape.encode(tape))
      end
    end
  end

  test "forced list flags consume stale slots, including the optional final tape slot" do
    g = Generators.list(Generators.integer(min_value: 0, max_value: 1), min_size: 1, max_size: 2)
    body = fn tc -> if Enum.sum(TestCase.draw!(tc, g)) >= 1, do: raise("sum") end
    short = Tape.encode([true, 1, false])
    full = Tape.encode([true, 1, true, 0, false])

    for slot <- [false, true, 7, 1.0, {:bytes, "x"}, {:string, "x"}, {:clone, [3]}] do
      for {tape, expected} <- [
            {[slot, 1, false], short},
            {[slot, 1, true, 0], full},
            {[slot, 1, true, 0, slot], full}
          ] do
        assert %Failure{blob: ^expected} =
                 assert_raise(Failure, ~r/sum/, fn ->
                   Hegel.replay_blob!(body, Tape.encode(tape), print_blob: false)
                 end)
      end
    end
  end

  test "a fixed empty list consumes no choices and ends generation" do
    g = Generators.list(Generators.boolean(), min_size: 0, max_size: 0)
    observe = fn e -> send(self(), {:empty, e}) end
    Hegel.test!(fn tc -> TestCase.draw!(tc, g) end, Keyword.put(@opts, :observe, observe))
    assert_received {:empty, %{draws: [[]], choice_nodes: []}}
    refute_received {:empty, _}
  end

  test "fixed pairs move the sum to the last slot and replay the minimum" do
    for high <- [1, 3, 9, 31, 127, 256] do
      g =
        Generators.list(Generators.integer(min_value: 0, max_value: high),
          min_size: 2,
          max_size: 2
        )

      threshold = high + div(high, 2)

      body = fn tc ->
        xs = TestCase.draw!(tc, g)
        if Enum.sum(xs) >= threshold, do: raise("sum")
      end

      f =
        assert_raise Failure, fn ->
          Hegel.test!(body, seed: 1, test_cases: 256, print_blob: false)
        end

      assert Tape.decode(f.blob) == [threshold - high, high]

      replayed =
        assert_raise Failure, fn ->
          Hegel.replay_blob!(body, f.blob, print_blob: false)
        end

      assert replayed.blob == f.blob
    end
  end

  test "separate repeat cuts can interrupt at the same prefix" do
    g = Generators.list(Generators.integer(min_value: 0, max_value: 2), min_size: 3, max_size: 4)

    for {threshold, count} <- [{1, 58}, {2, 63}] do
      property = fn tc ->
        if Enum.sum(TestCase.draw!(tc, g)) >= threshold, do: raise("sum")
      end

      assert_raise Failure, fn ->
        Hegel.test!(property,
          seed: 1_451_875,
          test_cases: 1,
          observe: fn e -> send(self(), {:attempt, e}) end,
          print_blob: false
        )
      end

      trace =
        for _ <- 1..count do
          assert_received {:attempt, event}
          event
        end

      refute_received {:attempt, _}

      for event <- Enum.slice(trace, 36, 3) do
        assert %{phase: "shrink", verdict: "interrupted", accepted: false, draws: []} = event
        assert Enum.map(event.choice_nodes, & &1.value) == [true, 0, true, 2, true]
      end

      assert List.last(trace).draws == [[0, 0, threshold]]
    end
  end

  test "a deletion promotes individual probes ahead of joint lowering" do
    g = Generators.list(Generators.integer(min_value: 0, max_value: 3), min_size: 3, max_size: 5)
    body = fn tc -> if Enum.sum(TestCase.draw!(tc, g)) >= 9, do: raise("sum") end
    observe = fn event -> send(self(), {:probe, event}) end

    assert_raise Failure, fn ->
      Hegel.test!(body, seed: 1_451_900, test_cases: 3, observe: observe, print_blob: false)
    end

    trace =
      for _ <- 1..198 do
        assert_received {:probe, event}
        event
      end

    refute_received {:probe, _}
    assert Enum.at(trace, 130).accepted

    assert Enum.map(Enum.slice(trace, 131, 6), &hd(&1.draws)) ==
             [[3, 0, 3], [3, 1, 3], [3, 3, 0], [3, 3, 1], [3, 3, 2], [1, 1, 1]]
  end

  test "deleting at the minimum retries the same interrupted prefix" do
    for {seed, limit} <- [{728_034_928_049_165_770, 3}, {12_128_749_747_372_366_513, 10}] do
      bit = Generators.integer(min_value: 0, max_value: 1)
      g = Generators.list(bit, min_size: 2, max_size: limit)

      property = fn tc ->
        if Enum.sum(TestCase.draw!(tc, g)) >= 1, do: raise("sum")
      end

      observe = fn e -> send(self(), {:attempt, e}) end

      failure =
        assert_raise Failure, fn ->
          Hegel.test!(property, seed: seed, test_cases: 1, observe: observe, print_blob: false)
        end

      trace =
        for _ <- 1..27 do
          assert_received {:attempt, event}
          event
        end

      refute_received {:attempt, _}

      for index <- [8, 9] do
        assert %{
                 phase: "shrink",
                 verdict: "interrupted",
                 accepted: false,
                 draws: [],
                 choice_nodes: nodes
               } =
                 Enum.at(trace, index)

        assert Enum.map(nodes, & &1.value) == [true, 1, true]
      end

      assert List.last(trace).draws == [[0, 1]]
      assert failure.blob == "AXicY2VgYGBkZOBiZEBiAGkAAeIAIg=="
    end
  end

  test "coordinated reductions minimize sums with up to four required elements" do
    for {low, high, target, expected} <- [
          {0, 6, 7, [7]},
          {1, 4, 7, [7]},
          {2, 4, 7, [0, 7]},
          {0, 4, 11, [1, 5, 5]},
          {0, 4, 16, [1, 5, 5, 5]}
        ] do
      bound = if target == 7, do: 9, else: 5

      gen =
        Generators.list(Generators.integer(min_value: 0, max_value: bound),
          min_size: low,
          max_size: high
        )

      body = fn tc -> if Enum.sum(TestCase.draw!(tc, gen)) >= target, do: raise("sum") end

      f =
        assert_raise Failure, fn ->
          Hegel.test!(body, seed: 7, test_cases: 256, print_blob: false)
        end

      assert Tape.decode(f.blob) == Enum.flat_map(expected, &[true, &1]) ++ [false]

      repeated =
        assert_raise Failure, fn -> Hegel.replay_blob!(body, f.blob, print_blob: false) end

      assert repeated.blob == f.blob
      fixed = fn tc -> if Enum.sum(TestCase.draw!(tc, gen)) > target, do: raise("unexpected") end
      assert :ok = Hegel.replay_blob!(fixed, f.blob)
    end
  end

  defp tree_size({left, right}, depth) do
    assert depth > 0
    tree_size(left, depth - 1) + tree_size(right, depth - 1)
  end

  defp tree_size(x, _) do
    assert x in -2..2
    1
  end

  test "binary trees respect the depth and leaf limits on generated and copied spans" do
    leaf = Generators.integer(min_value: -2, max_value: 2)
    assert_raise ArgumentError, fn -> Generators.tree(leaf, max_depth: -1) end
    assert_raise ArgumentError, fn -> Generators.tree(leaf, max_leaves: 0) end

    for {depth, leaves} <- [{0, 65}, {3, 7}, {6, 9}, {12, 2}] do
      g = Generators.tree(leaf, max_depth: depth, max_leaves: leaves)

      body = fn tc ->
        n = tree_size(TestCase.draw!(tc, g), depth)
        assert n >= 1 and n <= leaves
      end

      assert :ok = Hegel.test!(body, seed: 73, test_cases: 64, print_blob: false)
    end
  end

  test "binary tree overflow and repricing retain their consumed choices" do
    leaf = Generators.integer(min_value: 1, max_value: 1)
    observe = fn event -> send(self(), {:tree, event}) end

    for {seed, leaves} <- [{4, 1}, {120, 9}] do
      g = Generators.tree(leaf, max_depth: 6, max_leaves: leaves)
      body = fn tc -> assert TestCase.draw!(tc, g) == 1 end
      Hegel.test!(body, seed: seed, test_cases: 1, observe: observe)
      assert_received {:tree, %{choice_nodes: nodes}}

      if leaves == 1 do
        assert Enum.map(nodes, & &1.value) == [true, false, 1, false, false, 1, false]
        assert Enum.at(nodes, 4).constraints.p == 0.2
      else
        assert Enum.map(nodes, & &1.value) == [
                 true,
                 8,
                 false,
                 1,
                 true,
                 false,
                 1,
                 true,
                 false,
                 1,
                 false
               ]

        assert List.last(nodes).was_forced
        assert List.last(nodes).constraints.p == 0.5
      end
    end
  end

  test "tree failure blobs normalize forced branches and require ordinary retry markers" do
    leaf = Generators.integer(min_value: -2, max_value: 2)
    g = Generators.tree(leaf, max_depth: 3, max_leaves: 5)

    body = fn tc ->
      if TestCase.draw!(tc, g) == {{{2, -2}, 1}, {0, -2}}, do: raise("tree")
    end

    failure =
      assert_raise Failure, fn ->
        Hegel.test!(body, seed: 0, test_cases: 1, print_blob: false)
      end

    values = Tape.decode(failure.blob)

    assert values == [
             true,
             5,
             true,
             true,
             true,
             false,
             2,
             false,
             -2,
             false,
             1,
             true,
             false,
             0,
             false,
             -2,
             false
           ]

    replay =
      assert_raise Failure, fn -> Hegel.replay_blob!(body, failure.blob, print_blob: false) end

    assert replay.blob == failure.blob
    assert :ok = Hegel.replay_blob!(fn tc -> TestCase.draw!(tc, g) end, failure.blob)

    assert_raise EngineError, fn ->
      Hegel.replay_blob!(body, Tape.encode(Enum.drop(values, -1)))
    end

    for slot <- [true, 1] do
      tape = Tape.encode(List.replace_at(values, 5, slot))

      normalized =
        assert_raise Failure, fn -> Hegel.replay_blob!(body, tape, print_blob: false) end

      assert normalized.blob == failure.blob
    end
  end

  test "after two completed retries the tree always records a forced stop" do
    g =
      Generators.tree(Generators.integer(min_value: 1, max_value: 3), max_depth: 0, max_leaves: 1)

    body = fn tc -> if TestCase.draw!(tc, g) == 3, do: raise("third leaf") end
    prefix = [false, 1, true, false, 2, true, false, 3]

    for suffix <- [[], [true], [2], [false]] do
      failure =
        assert_raise Failure, fn ->
          Hegel.replay_blob!(body, Tape.encode(prefix ++ suffix), print_blob: false)
        end

      assert Tape.decode(failure.blob) == prefix ++ [false]
    end
  end

  test "internal IPv4 fields do not seed a mutation at callback eleven" do
    body = fn tc -> send(self(), {:address, TestCase.draw!(tc, Generators.ipv4())}) end
    assert :ok = Hegel.test!(body, seed: 6_260_705_749_513_799_524, test_cases: 11)

    rows =
      for _ <- 1..11 do
        assert_received {:address, x}
        x
      end

    assert List.last(rows) == {7, 236, 38, 127}
  end

  test "native addresses preserve subnet membership and UUID version bits" do
    addr = Generators.ipv4({192, 0, 2, 254}, 31)
    g = Generators.uuid(version: 4)

    Hegel.test!(
      fn tc ->
        assert {192, 0, 2, n} = TestCase.draw!(tc, addr)
        assert n in 254..255
        assert tuple_size(TestCase.draw!(tc, Generators.ip())) in [4, 8]
        assert <<_::48, 4::4, _::12, 2::2, _::62>> = TestCase.draw!(tc, g)
      end,
      @opts
    )

    assert_raise ArgumentError, fn -> Generators.ipv4({192, 0, 2, 1}, 24) end
    assert_raise ArgumentError, fn -> Generators.uuid(version: 5, allow_nil: true) end
  end

  test "IPv6 and UUID replay uses the entire host field and only one nil flag" do
    blob = Tape.encode([1, 18, (1 <<< 121) - 1, true, 0, 0])

    body = fn tc ->
      ip = TestCase.draw!(tc, Generators.ipv6())
      nil_bytes = TestCase.draw!(tc, Generators.uuid(allow_nil: true))
      unrestricted = TestCase.draw!(tc, Generators.uuid())
      {ip, nil_bytes, unrestricted}
    end

    expected = {{0xFDFF, 65535, 65535, 65535, 65535, 65535, 65535, 65535}, <<0::128>>, <<1::128>>}
    assert :ok = Hegel.replay_blob!(fn tc -> assert body.(tc) == expected end, blob)

    failure =
      assert_raise Failure, fn ->
        Hegel.replay_blob!(fn tc -> if body.(tc) == expected, do: raise("found") end, blob,
          print_blob: false
        )
      end

    assert failure.blob == blob
  end
end

defmodule Hegel.CountedTest do
  use ExUnit.Case, async: true
  alias Hegel.{TestCase, EngineError, Failure, Tape}

  test "keep one price when zero would pass" do
    body = fn tc -> assert Enum.sum(TestCase.draw_counted!(tc, 10)) < 1 end
    for seed <- [38, 275] do
      failure = assert_raise Failure, fn ->
        Hegel.test!(body, seed: seed, test_cases: 1, shrink: true, print_blob: false)
      end
      assert Tape.decode(failure.blob) == [1, 1]
    end
  end

  test "shrink to an empty basket" do
    body = fn tc -> assert Enum.sum(TestCase.draw_counted!(tc, 10)) < 0 end
    failure = assert_raise Failure, fn ->
      Hegel.test!(body, seed: 275, test_cases: 1, shrink: true, print_blob: false)
    end
    assert Tape.decode(failure.blob) == [0]
  end

  test "keep the first basket whose prices sum to 13" do
    check = fn shared ->
      body = fn tc -> assert Enum.sum(TestCase.draw_counted!(tc, 10, sized: shared)) < 13 end
      Hegel.test!(body, seed: 275, test_cases: 1, shrink: false, print_blob: false)
    end

    failure = assert_raise Failure, fn -> check.(false) end
    assert Tape.decode(failure.blob) == [3, 7, 3, 3]
    assert :ok == check.(true)
  end

  test "count and integer draws have distinct bounds and visible positions" do
    for maximum <- [0, 1, 6, 32], sized <- [false, true] do
      prop = fn tc ->
        xs = TestCase.draw_counted!(tc, maximum, sized: sized)
        send(self(), {:drawn, xs})
      end

      observe = fn event ->
        assert_received {:drawn, xs}
        n = length(xs)
        assert n in 0..maximum
        assert event.draws == [n | xs]
        bound = if sized, do: div(maximum, max(n, 1)), else: maximum
        assert Enum.all?(xs, &(&1 in 0..bound))

        assert Enum.map(event.choice_nodes, & &1.constraints.max_value) ==
                 [maximum | List.duplicate(bound, n)]
      end

      assert :ok == Hegel.test!(prop, seed: 7, test_cases: 32, observe: observe)
    end
  end

  test "shortening a failed count reruns the callback and consumes only the requested prefix" do
    prop = fn tc ->
      xs = TestCase.draw_counted!(tc, 2)
      if xs != [], do: raise("nonempty")
    end

    opts = [
      seed: 511_024_801,
      test_cases: 32,
      print_blob: false,
      observe: fn e -> send(self(), {:event, e}) end
    ]

    failure = assert_raise Failure, fn -> Hegel.test!(prop, opts) end
    assert Tape.decode(failure.blob) == [1, 0]

    events =
      for _ <- 1..14 do
        assert_received {:event, event}
        event
      end

    refute_received {:event, _}
    assert Enum.count(events, &(&1[:accepted] == true)) == 1
    assert Enum.find(events, &(&1.verdict == "fail")).draws == [2, 0, 2]
    assert List.last(events).draws == [1, 0]

    for blob <- [failure.blob, Tape.encode([1, 0, 2])] do
      replay =
        assert_raise Failure, fn ->
          Hegel.replay_blob!(prop, blob, print_blob: false)
        end

      assert replay.blob == failure.blob
    end
  end

  test "shrinking a sized count retains only a genuinely failing length" do
    for minimum <- 1..10 do
      property = fn tc ->
        xs = TestCase.draw_counted!(tc, 10, sized: true)
        TestCase.assume(tc, rem(length(xs), minimum) == 0)
        if length(xs) > 0, do: raise("multiple")
      end

      failure =
        assert_raise Failure, fn ->
          Hegel.test!(property, seed: 7, test_cases: 256, print_blob: false)
        end

      assert Tape.decode(failure.blob) == [minimum | List.duplicate(0, minimum)]

      assert :ok ==
               Hegel.replay_blob!(
                 fn tc ->
                   xs = TestCase.draw_counted!(tc, 10, sized: true)
                   if length(xs) > minimum, do: raise("too long")
                 end,
                 failure.blob
               )
    end
  end

  test "a generated continuation runs out after sixteen new choices" do
    prop = fn tc ->
      xs = TestCase.draw_counted!(tc, 17, sized: true)
      if xs == [], do: raise("empty")
    end

    observe = fn e -> if e.verdict == "interrupted", do: send(self(), {:stop, e}) end

    failure =
      assert_raise Failure, fn ->
        Hegel.test!(prop, seed: 17, test_cases: 2, print_blob: false, observe: observe)
      end

    assert Tape.decode(failure.blob) == [0]
    assert_received {:stop, %{draws: [17 | xs], accepted: false, choice_nodes: nodes}}
    assert length(xs) == 16
    assert length(nodes) == 17
    assert Enum.all?(xs, &(&1 in 0..1))
  end

  test "replay checks length, element types and narrowed bounds" do
    prop = fn tc -> TestCase.draw_counted!(tc, 6, sized: true) end
    assert :ok == Hegel.replay_blob!(prop, Tape.encode([1, 6, 0]))

    for tape <- [[], [false], [7], [1], [1, true], [2, 6, 0], [2, 0, -1]] do
      assert_raise EngineError, fn -> Hegel.replay_blob!(prop, Tape.encode(tape)) end
    end
  end
end

defmodule Hegel.SizedTest do
  use ExUnit.Case, async: true
  alias Hegel.{Generators, TestCase}

  test "byte and scalar counts, surrogate gap, and empty alphabets" do
    g = Generators.text(min_size: 5, max_size: 13, alphabet: "a🙂\0🙂")

    char =
      Generators.characters(
        min_codepoint: 0xD7FF,
        max_codepoint: 0xE000,
        include_characters: "!",
        exclude_characters: <<0xE000::utf8>>
      )

    bytes = Generators.binary(min_size: 255, max_size: 257)

    assert :ok =
             Hegel.test!(
               fn tc ->
                 assert byte_size(TestCase.draw!(tc, bytes)) in 255..257
                 s = String.to_charlist(TestCase.draw!(tc, g))
                 assert length(s) in 5..13
                 assert Enum.all?(s, &(&1 in [?a, 0, 0x1F642]))
                 assert TestCase.draw!(tc, char) in ["!", <<0xD7FF::utf8>>]
                 assert TestCase.draw!(tc, Generators.text(alphabet: "")) == ""
               end,
               seed: 1_452_052,
               test_cases: 128
             )

    assert_raise ArgumentError, fn -> Generators.text(alphabet: "", min_size: 1) end

    assert_raise ArgumentError, fn ->
      Generators.characters(codec: "ascii", include_characters: "🙂")
    end

    assert_raise ArgumentError, fn -> Generators.binary(min_size: 3, max_size: 2) end
  end

  test "replay keeps byte choices distinct from Unicode and checks the alphabet" do
    bytes = Generators.binary(min_size: 2, max_size: 2)
    text = Generators.text(min_size: 3, max_size: 3, alphabet: "a🙂\0")

    prop = fn tc ->
      if TestCase.draw!(tc, bytes) == <<0, 255>> and TestCase.draw!(tc, text) == "a🙂\0",
        do: raise("found")
    end

    blob = Hegel.Tape.encode([{:bytes, <<0, 255>>}, {:string, "a🙂\0"}])

    failure =
      assert_raise Hegel.Failure, ~r/found/, fn ->
        Hegel.replay_blob!(prop, blob, print_blob: false)
      end

    assert failure.blob == blob

    changed = fn tc ->
      assert TestCase.draw!(tc, bytes) == <<0, 255>>
      assert TestCase.draw!(tc, text) == "a🙂\0"
    end

    assert :ok = Hegel.replay_blob!(changed, blob)

    for bad <- [
          [],
          [string: "ab"],
          [bytes: <<0, 255>>],
          [bytes: <<0, 255>>, bytes: "aaa"],
          [bytes: <<0, 255>>, string: "aab"]
        ] do
      assert_raise Hegel.EngineError, fn -> Hegel.replay_blob!(prop, Hegel.Tape.encode(bad)) end
    end
  end

  test "unused text requires complete u32 fields but only consumed text requires scalars" do
    prefix = <<0, 2::little-32, 1, 1, 4, 1::little-32>>
    first = fn tc -> assert TestCase.draw!(tc, Generators.boolean()) end

    more = fn tc ->
      first.(tc)
      TestCase.draw!(tc, Generators.text(min_size: 1, max_size: 1))
    end

    for cp <- [0xD800, 0x110000, 0xFFFFFFFF] do
      blob = Base.encode64(<<prefix::binary, cp::little-32>>)
      values = Hegel.Tape.decode(blob)
      assert Hegel.Tape.decode(Hegel.Tape.encode(values)) == values
      assert :ok = Hegel.replay_blob!(first, blob)
      assert_raise Hegel.EngineError, fn -> Hegel.replay_blob!(more, blob) end
    end

    short = Base.encode64(<<prefix::binary, 0::24>>)
    assert_raise Hegel.EngineError, fn -> Hegel.replay_blob!(first, short) end
  end
end

defmodule Hegel.FloatsTest do
  use ExUnit.Case, async: true
  alias Hegel.{Generators, TestCase, Failure, Tape, EngineError}

  test "public defaults are finite and exclusive bounds skip both zero signs" do
    positive = Generators.float(min_value: -0.0, exclude_min: true)
    negative = Generators.float(max_value: 0.0, exclude_max: true)

    assert :ok ==
             Hegel.test!(
               fn tc ->
                 assert is_float(TestCase.draw!(tc, Generators.float()))
                 assert TestCase.draw!(tc, positive) > 0
                 assert TestCase.draw!(tc, negative) < 0
               end, seed: 1723, test_cases: 64)
  end

  test "float projection preserves binary64 tape bits and rejects changed domains" do
    g = Generators.float(width: 32, ieee: true)
    draw = fn tc -> TestCase.draw!(tc, g) end
    blob = "AAEAAAACNQXqTEdiT84="

    failure =
      assert_raise Failure, ~r/found/, fn ->
        Hegel.replay_blob!(
          fn tc ->
            if Hegel.Floats.bits(draw.(tc)) == 0x47ED891D20000000, do: raise("found")
          end,
          blob,
          print_blob: false
        )
      end

    assert failure.blob == blob
    assert :ok == Hegel.replay_blob!(draw, blob)
    assert_raise ArgumentError, fn -> Generators.float(min_value: +0.0, max_value: -0.0) end

    for bits <- [0x7FF0000000000123, 0xFFF8000000000123] do
      value = {:ieee, bits}
      tape = Tape.encode([value])
      assert [value] == Tape.decode(tape)
      assert :ok == Hegel.replay_blob!(fn tc -> assert value == draw.(tc) end, tape)
      bounded = Generators.float(min_value: 0.0)

      assert_raise EngineError, fn ->
        Hegel.replay_blob!(fn tc -> TestCase.draw!(tc, bounded) end, tape)
      end
    end
  end
end

defmodule Hegel.CloneTest do
  use ExUnit.Case, async: true
  alias Hegel.{TestCase, Generators, Tape, Failure, EngineError}

  test "callbacks own their descendants and replay follows stream creation order" do
    int = Generators.integer(min_value: -10, max_value: 10)
    blob = "AXicY2RgYGBlBhIMXIxAgpORkZURzvsPAAQNATA="

    body = fn tc ->
      child = TestCase.clone(tc)
      a = TestCase.draw!(child, int)
      b = TestCase.draw!(child, Generators.boolean())
      leaf = TestCase.clone(child)
      c = TestCase.draw!(leaf, int)
      send(self(), {leaf, a, b, c})
      raise "found"
    end

    failure =
      assert_raise Failure, ~r/found/, fn ->
        Hegel.test!(body, seed: 100, test_cases: 1, shrink: false, print_blob: false)
      end

    assert failure.blob == blob

    for _ <- 1..6 do
      assert_received {leaf, 9, true, -1}
      assert_raise ArgumentError, fn -> TestCase.clone(leaf) end
    end

    refute_received {_, _, _, _}
    assert_raise Failure, ~r/found/, fn -> Hegel.replay_blob!(body, blob, print_blob: false) end

    for bad <- [
          [9],
          [clone: [9]],
          [clone: [true, 9, {:clone, [-1]}]],
          [clone: [9, true, {:clone, [11]}]]
        ] do
      assert_raise EngineError, fn -> Hegel.replay_blob!(body, Tape.encode(bad)) end
    end

    # A failure may occur before all the recorded choices are consumed.
    prefix = fn tc ->
      if TestCase.draw!(TestCase.clone(tc), int) == 9, do: raise("early")
    end

    failure =
      assert_raise Failure, ~r/early/, fn ->
        Hegel.replay_blob!(prefix, blob, print_blob: false)
      end

    assert Tape.decode(failure.blob) == [clone: [9]]
  end

  test "advancing a sibling cannot consume entropy from an earlier child" do
    int = Generators.integer(min_value: -1024, max_value: 1024)

    draws = fn extra ->
      Hegel.test!(
        fn root ->
          a = TestCase.clone(root)
          b = TestCase.clone(root)
          first = TestCase.draw!(a, int)
          if extra, do: TestCase.draw!(TestCase.clone(b), int)
          send(self(), {:sample, first, TestCase.draw!(a, int)})
        end, seed: 1_452_094, test_cases: 64)

      for _ <- 1..64 do
        assert_received {:sample, x, y}
        {x, y}
      end
    end

    assert draws.(true) == draws.(false)
  end

  test "two levels preserve interrupted deletions, minimum and changed predicate" do
    int = Generators.integer(min_value: 0, max_value: 10)

    property = fn threshold ->
      fn root ->
        x = root |> TestCase.clone() |> TestCase.clone() |> TestCase.draw!(int)
        if x >= threshold, do: raise("found")
      end
    end

    failure =
      assert_raise Failure, ~r/found/, fn ->
        Hegel.test!(property.(1),
          seed: 100,
          test_cases: 10,
          print_blob: false,
          observe: fn e -> send(self(), {:event, e}) end
        )
      end

    events =
      for _ <- 1..111 do
        assert_received {:event, e}
        e
      end

    refute_received {:event, _}
    assert Enum.count(events, &(&1.verdict == "interrupted")) == 96
    assert %{draws: [1], phase: "final"} = List.last(events)
    assert failure.blob == "AXicY2RgYGBlhBEMXCCSEQABGAAa"
    assert :ok == Hegel.replay_blob!(property.(2), failure.blob)
  end
end

defmodule Hegel.BranchShrinkTest do
  use ExUnit.Case, async: true
  alias Hegel.{TestCase, Generators, Tape, Failure}

  defp shrink(body, seed, budget) do
    failure =
      assert_raise Failure, ~r/found/, fn ->
        Hegel.test!(body,
          seed: seed,
          test_cases: budget,
          print_blob: false,
          observe: fn event -> send(self(), {:event, event}) end
        )
      end

    assert_raise Failure, ~r/found/, fn ->
      Hegel.replay_blob!(body, failure.blob, print_blob: false)
    end

    failure.blob
  end

  defp history(count, interruptions) do
    events =
      for _ <- 1..count do
        assert_received {:event, event}
        event
      end

    refute_received {:event, _}
    assert Enum.count(events, &(&1.verdict == "interrupted")) == interruptions
    List.last(events).draws
  end

  test "sibling tape order survives reversed draws and interrupted siblings" do
    int = Generators.integer(min_value: 0, max_value: 100)

    for reversed <- [false, true] do
      body = fn root ->
        a = TestCase.clone(root)
        b = TestCase.clone(root)
        [left, right] = if reversed, do: [b, a], else: [a, b]
        if TestCase.draw!(left, int) + TestCase.draw!(right, int) >= 4, do: raise("found")
      end

      blob = shrink(body, 1, 1)
      assert Tape.decode(blob) == [clone: [0], clone: [4]]
      assert history(111, 80) == if(reversed, do: [4, 0], else: [0, 4])
    end
  end

  test "a nested transfer respects the receiver's maximum and changed predicate" do
    large = Generators.integer(min_value: 0, max_value: 512)
    small = Generators.integer(min_value: 0, max_value: 10)

    prop = fn threshold ->
      fn root ->
        leaf = root |> TestCase.clone() |> TestCase.clone() |> TestCase.clone()

        if TestCase.draw!(leaf, large) + TestCase.draw!(leaf, small) >= threshold,
          do: raise("found")
      end
    end

    blob = shrink(prop.(19), 17, 64)
    assert Tape.decode(blob) == [clone: [clone: [clone: [9, 10]]]]
    assert :ok == Hegel.replay_blob!(prop.(20), blob)
  end

  test "opposite signs and arbitrary offsets preserve the exact coordinate values" do
    pivot = Integer.pow(2, 256)

    for {low, high, seed, window, expected} <- [
          {-3, 3, 68, -6..-4, [-1, -3]},
          {pivot - 1, pivot + 1, 5, (2 * pivot)..(2 * pivot + 2), [pivot - 1, pivot + 1]},
          {-pivot - 1, -pivot + 1, 0, (-2 * pivot - 2)..(-2 * pivot), [-pivot + 1, -pivot - 1]}
        ] do
      int = Generators.integer(min_value: low, max_value: high)

      prop = fn root ->
        leaf = TestCase.clone(root)
        if (TestCase.draw!(leaf, int) + TestCase.draw!(leaf, int)) in window, do: raise("found")
      end

      assert Tape.decode(shrink(prop, seed, 32)) == [clone: expected]
    end
  end
end
