# frozen_string_literal: true
require "minitest/autorun"
require_relative "../portable"

class NativeTest < Minitest::Test
  def test_counted_distance_8171
    xs = [1024, 65600] + [1]*14 + [128]*1008 + [65600]
    assert_equal "AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4", Hegel::Blob.encode(xs)
  end

  def test_code_length_limit
    # A 31-item reduction of seed 713414 needs a seven-bit header rebalance.
    prices = [-63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417,
              -6769, 2983, -8, 12456, 27038, -2876, -371, 6469,
              2019, -407, -29, -20379, -24741, 335, -981, -32768,
              20419, -571, 17403, 8989, -3263]
    saved = "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g" \
            "+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5Y" \
            "btESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="
    assert_equal saved, Hegel::Blob.encode(prices)
    assert_equal prices, Hegel::Blob.decode(saved)
  end

  def test_branch_order_and_lifetime
    child = nil
    engine = Hegel::Engine.new(test_cases: 128, seed: 8852) do |tc|
      a, b = tc.branch, tc.branch
      child = a.branch
      gen = Portable.integers(min_value: -200, max_value: 200)
      x = b.draw(gen)
      y = child.draw(Portable.booleans)
      z = a.draw(gen)
      assert_equal [x,y,z], tc.drawn_values
      left, right = Hegel::Blob.decode(Hegel::Blob.encode(tc.values))
      assert_equal [x], right.children
      assert_equal [y], left.children.first.children
      assert_equal z, left.children.last
    end
    assert_equal "pass", engine.run[:status]
    assert_raises(Hegel::ClosedTestCase) { child.branch }
    assert_raises(Hegel::ClosedTestCase) { child.draw(Portable.booleans) }
  end

  def test_branch_replay_uses_the_new_callback
    gen = Portable.integers(min_value: 10, max_value: 100)
    engine = Hegel::Engine.new(test_cases: 1, seed: 100) do |tc|
      raise Portable::Failure if tc.branch.draw(gen) >= 10
    end
    result = engine.run
    assert_equal "fail", result[:status]
    assert_equal result, engine.replay(result[:blob])
    passing = Hegel::Engine.new(test_cases: 1, seed: 0) { |tc| tc.branch.draw(gen) }
    assert_raises(Hegel::ReproductionMismatch) { passing.replay(result[:blob]) }
    assert_raises(Hegel::ReproductionMismatch) { engine.replay(Hegel::Blob.encode([false])) }
    assert_raises(Hegel::ReproductionMismatch) { engine.replay(Hegel::Blob.encode([13])) }
  end

  def test_stream_replay_projects_each_consumed_prefix
    record = Hegel::Blob::CloneRecord
    original = [record.new([9, true, record.new([-1, 0])]), record.new([1, 2])]
    program = {kind: "streams", lo: -10, hi: 10, shrink: true, fail_at: 10,
               steps: [["clone", 0], ["clone", 0], ["int", 2], ["int", 1],
                       ["boolean", 1], ["clone", 1], ["int", 3]]}
    req = {op: "replay", program:, blob: Hegel::Blob.encode(original)}
    replay = Portable.run(req)
    assert_equal [1, 9, true, -1], replay[:event][:draws]
    assert_equal "fail", replay[:event][:verdict]
    expected = [record.new([9, true, record.new([-1])]), record.new([1])]
    assert_equal expected, Hegel::Blob.decode(replay[:blob])

    changed = Portable.run(req.merge(program: program.merge(fail_at: 11)))
    assert_equal replay[:event].merge(verdict: "pass"), changed[:event]
    assert_equal replay[:blob], changed[:blob]
    overrun = program.merge(steps: program[:steps] + [["int", 3], ["int", 3]])
    assert_raises(Hegel::ReproductionMismatch) { Portable.run(req.merge(program: overrun)) }
  end

  def test_short_blocks
    # A 1,024-byte body repeats ASCII A..K after 1,000 bytes.
    prefix = 91_020_243_411_355_680_035_258_945
    x = prefix + (prefix << 8000) + (1 << 8104)
    assert_equal "AXic7dM5EQAwCATAY9LFVf7Pv5XU0GKBufWwApN/Akptfcy1z30gopjcc1ED/gcK", Hegel::Blob.encode([x])
    # A 4,096-byte body repeats ASCII A..K after 4,050 bytes.
    prefix = 91_020_243_411_355_680_035_258_945
    x = prefix + (prefix << 32400) + (1 << 32680)
    assert_equal "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW", Hegel::Blob.encode([x])
    assert_equal "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==", Hegel::Blob.encode([2**511+2])
    assert_equal "eJztwIEAAAAAgKD9qVcY4GCVASwAAQ==", [Hegel::ShortDeflate.encode("\0".b * 300)].pack("m0")
    distant = "!ABCDEFGHIJK".b + "\0" * 277 + "ABCDEFGHIJK"
    assert_equal "eJzt0EcRADAIALBaqRT28u+HL3dYIBLyAYlFzSPrnW38NK2BBiY=", [Hegel::ShortDeflate.encode(distant)].pack("m0")
    ((0..128).to_a + [147, 148, 193, 257, 258, 259, 300]).each do |n|
      [1,3,7,19,37,71].each do |period|
        raw = Array.new(n) { |i| i%period*131+254 }.pack("C*")
        assert_equal raw, Zlib::Inflate.inflate(Hegel::ShortDeflate.encode(raw))
      end
    end
  end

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

  def test_address_fields_and_mutation_boundaries
    engine = Hegel::Engine.new(test_cases: 80, seed: 75643) do |tc|
      version = tc.draw(Portable.integers(min_value: 1, max_value: 5))
      uuid = tc.draw(Portable.compile(kind: "uuid", version:, allow_nil: false))
      assert_equal version.to_s, uuid[12]
      assert_match(/\A[89ab]\z/, uuid[16])
      subnet = tc.draw(Portable.compile(kind: "ipv4", base: 0xc0000200, prefix: 24))
      assert_match(/\A192\.0\.2\.\d+\z/, subnet)
      assert subnet.split(".").last.to_i.between?(0, 255)
    end
    assert_equal "pass", engine.run[:status]
    samples = [
      [{kind: "ipv4"}, 13781898751603754969, "192.0.0.82"],
      [{kind: "ipv6", mixed: false}, 6735869497217401838, "0000000000024e89000000000000110e"],
      [{kind: "uuid", version: 1, allow_nil: false}, 18136584316540600323, "00000000000116a78000000000000164"]
    ]
    samples.each do |program, seed, expected|
      actual = Portable.run({program:, seed:, budget: 11})
      assert_equal [expected], actual[:trace][10][:draws]
    end
  end

  def test_address_replay_requires_every_component
    samples = [
      [{kind: "ipv4"}, [0, 50, 95, 246, 57], "50.95.246.57"],
      [{kind: "ipv4", base: 0xc0000200, prefix: 24}, [0xc00002ff], "192.0.2.255"],
      [{kind: "ipv6", mixed: true}, [1, 0, (1 << 64) - 1, 0], "ffffffffffffffff0000000000000000"],
      [{kind: "uuid", version: 0, allow_nil: true}, [true], "0" * 32],
      [{kind: "uuid", version: 4, allow_nil: false}, [0, 0], "00000000000040008000000000000000"]
    ]
    samples.each do |program, tape, expected|
      request = {op: "replay", program:, blob: Hegel::Blob.encode(tape)}
      reply = Portable.run(request)
      assert_equal [expected], reply[:event][:draws]
      assert_equal "fail", reply[:event][:verdict]
      assert_equal tape, Hegel::Blob.decode(reply[:blob])
      assert_raises(Hegel::ReproductionMismatch) do
        Portable.run(request.merge(blob: Hegel::Blob.encode(tape[0...-1])))
      end
    end
  end

  def test_binary_and_unicode_replay
    tape = [[0,255].pack("C*"), "Ω🙂"]
    blob = Hegel::Blob.encode(tape)
    engine = Hegel::Engine.new(seed: 1, test_cases: 1) do |tc|
      tc.draw(Portable.binary(min_size: 2, max_size: 2))
      tc.draw(Portable.text(alphabet: "Ω🙂", min_size: 2, max_size: 2))
      raise Portable::Failure
    end
    assert_equal tape, engine.replay(blob)[:draws]
    compressed = "\x01".b + Zlib.deflate(blob.unpack1("m0").byteslice(1..))
    assert_equal tape, engine.replay([compressed].pack("m0"))[:draws]
    assert_equal tape, engine.replay([compressed + "x"].pack("m0"))[:draws]
    assert_raises(Hegel::Error) { Hegel::Blob.decode([compressed.chop].pack("m0")) }
    assert_raises(Hegel::ReproductionMismatch) { engine.replay(Hegel::Blob.encode(tape.reverse)) }
  end

  def test_unused_non_scalar_text
    build = lambda do |consume|
      Hegel::Engine.new(seed: 1, test_cases: 1) do |tc|
        tc.draw(Portable.booleans)
        tc.draw(Portable.text(min_size: 1, max_size: 1)) if consume
        raise Portable::Failure
      end
    end
    prefix = [0, 2, 1, 1, 4, 1].pack("CVCCCV")
    [0xd800, 0x110000, 0xffffffff].each do |cp|
      blob = [prefix + [cp].pack("V")].pack("m0")
      tape = Hegel::Blob.decode(blob)
      assert_equal tape, Hegel::Blob.decode(Hegel::Blob.encode(tape))
      assert_equal [true], build.call(false).replay(blob)[:draws]
      assert_raises(Hegel::ReproductionMismatch) { build.call(true).replay(blob) }
    end
    assert_raises(Hegel::Error) { Hegel::Blob.decode([prefix + "abc"].pack("m0")) }
  end

  def test_mixed_rust_tapes
    corpus = JSON.parse(File.read(File.expand_path("../../../properties/reports/mixed-replay.json", __dir__)))
    corpus.fetch("runs").each do |example|
      n = example.fetch("length")
      engine = Hegel::Engine.new(seed: 42, test_cases: 1) do |tc|
        tc.draw(Portable.tuples(
          Portable.floats(min_value: 0.5, max_value: 1.5, width: 32),
          Portable.binary(min_size: n, max_size: n),
          Portable.text(alphabet: "🙂", min_size: n, max_size: n)
        ))
        raise Portable::Failure
      end
      x, bytes, text = engine.replay(example.fetch("blob"))[:draws].first
      assert_equal example.fetch("draws"), [["f64", [x].pack("G").unpack1("H*")], Portable.encode(bytes), text]
    end
  end

  def test_binary32_overflow_midpoint
    spec = Hegel::FloatDistribution.new(width: 32)
    tie = [0x47effffff0000000].pack("Q>").unpack1("G")
    largest = [0x7f7fffff].pack("N").unpack1("g")
    [-1, 1].each do |sign|
      x = sign * tie.prev_float
      assert_equal sign * largest, spec.project(x)
      assert_equal sign * Float::INFINITY, spec.real(spec.bits(sign * tie, true), true)
      # Overflow uses the raw fraction to remap inside the finite interval.
      assert_equal spec.project(tie), spec.project(sign * tie)
      engine = Hegel::Engine.new(seed: 1, test_cases: 1) do |tc|
        tc.draw(Portable.floats(width: 32))
        raise Portable::Failure
      end
      event = engine.replay(Hegel::Blob.encode([x]))
      assert_equal [sign * largest], event[:draws]
      assert_equal x, engine.final.tc.values.first
    end
  end

  def test_float_payloads_and_projection
    [0x8000000000000000, 0x7ff0000000000001, 0xfff8000000000042].each do |bits|
      x = [bits].pack("Q>").unpack1("G")
      blob = Hegel::Blob.encode([x])
      assert_equal bits, Hegel::Blob.decode(blob).pack("G").unpack1("Q>")
      engine = Hegel::Engine.new(seed: 1, test_cases: 1) do |tc|
        tc.draw(Portable.floats(width: 32))
        raise Portable::Failure
      end
      assert_equal bits, engine.replay(blob)[:draws].pack("G").unpack1("Q>")
    end
    engine = Hegel::Engine.new(seed: 613, test_cases: 100) do |tc|
      x = tc.draw(Portable.floats(width: 32, min_value: -1.0, max_value: 1.0))
      assert x.between?(-1.0, 1.0)
      assert_equal x, [x].pack("g").unpack1("g")
    end
    assert_equal "pass", engine.run[:status]
  end

  def test_reduced_tail_witness
    p = {kind: "integer", lo: -2**57, hi: 2**57-1}
    actual = Portable.run({program: p, seed: 3516196492608082322, budget: 31})
    assert_equal [-13971594670261638], actual[:trace][19][:draws]
  end

  def test_sort_does_not_promote_pair_deletion
    p = {kind: "list", lo: 0, hi: 9, minimum: 2, maximum: 2, fail_at: 7}
    trace = Portable.run({program: p, seed: 8802065995614469676, budget: 3})[:trace]
    assert_equal 37, trace.size
    assert_equal [[0,1]], trace[33][:draws]
    assert_equal %w[interrupted interrupted fail], trace.last(3).map { |e| e[:verdict] }
    assert_equal [[0,7]], trace.last[:draws]
  end

  def test_fixed_pair_shrink_and_replay
    p = {kind: "list", lo: 0, hi: 9, minimum: 2, maximum: 2, fail_at: 12}
    (1..16).each do |seed|
      run = Portable.run({program: p, seed: seed, budget: 128})
      tape = run[:result][:blob]
      assert_equal [3,9], Hegel::Blob.decode(tape)
      replay = Portable.run({op: "replay", program: p, blob: tape})
      assert_equal run[:trace].last, replay[:event]
      next unless seed == 1
      run[:trace][10..11].each do |e|
        assert_equal "interrupted", e[:verdict]
        assert_equal 1, e[:choice_nodes].length
        assert_empty e[:draws]
      end
    end
  end

  def test_worker_tree_replay_canonicalizes_only_forced_slots
    program = {kind: "tree", depth: 0, leaves: 1, lo: 1, hi: 3}
    req = {op: "replay", program: program}
    # At depth zero all branch choices are forced. After two completed
    # retries the last stop is forced, even if no tape entry remains.
    records = [2, 1, true, true, 2, true, false, 3]
    [records, records + [true], records + [1]].each do |xs|
      result = Portable.run(req.merge(blob: Hegel::Blob.encode(xs)))
      assert_equal [3], result[:event][:draws]
      assert result[:event][:choice_nodes].last[:was_forced]
      assert_equal [false, 1, true, false, 2, true, false, 3, false], Hegel::Blob.decode(result[:blob])
    end
    assert_raises(Hegel::ReproductionMismatch) do
      Portable.run(req.merge(blob: Hegel::Blob.encode(records.first(5))))
    end
  end

  def test_worker_tree_replay_keeps_abandoned_attempts
    program = {kind: "tree", depth: 10, leaves: 1, lo: 0, hi: 3}
    # The first attempt draws 3 and exhausts the budget at the right child.
    tape = [true, false, 3, false, false, 0, false]
    request = {op: "replay", program: program, blob: Hegel::Blob.encode(tape + [true])}
    replay = Portable.run(request)
    event = Portable.run({program: program, seed: 3, budget: 16})[:trace].fetch(5)
    assert_equal [0], event[:draws]
    assert_equal event.merge(phase: "final", verdict: "fail"), replay[:event]
    assert_equal tape, Hegel::Blob.decode(replay[:blob])
    # An ordinary retry marker is required even after a complete value.
    assert_raises(Hegel::ReproductionMismatch) do
      Portable.run(request.merge(blob: Hegel::Blob.encode(tape[0...-1])))
    end
  end

  def test_worker_list_replay_exposes_a_passing_callback_and_consumed_choices
    p = {kind: "list", lo: 0, hi: 3, minimum: 1, maximum: 3, fail_at: 2}
    tape = [true, 2, false]
    req = {op: "replay", program: p, blob: Hegel::Blob.encode(tape + [1])}
    failure = Portable.run(req)
    passing = p.merge(fail_at: 3)
    replay = Portable.run(req.merge(program: passing))
    assert_equal failure[:event].merge(verdict: "pass"), replay[:event]
    assert_equal [[2]], replay[:event][:draws]
    assert_equal tape, Hegel::Blob.decode(replay[:blob])
    assert_raises(Hegel::ReproductionMismatch) { Portable.run({program: passing}, blob: req[:blob]) }
    [p.except(:fail_at), passing.merge(multiple_of: 3)].each do |program|
      assert_raises(Hegel::ReproductionMismatch) { Portable.run(req.merge(program: program)) }
    end
    [[true], [true, 4, false]].each do |invalid|
      assert_raises(Hegel::ReproductionMismatch) do
        Portable.run(req.merge(program: passing, blob: Hegel::Blob.encode(invalid)))
      end
    end
    scalar = {kind: "integer", lo: 0, hi: 3, fail_at: 3}
    result = Portable.run(req.merge(program: scalar, blob: Hegel::Blob.encode([2, 1])))
    assert_equal "pass", result[:event][:verdict]
    assert_equal [2], Hegel::Blob.decode(result[:blob])
    assert_raises(Hegel::ReproductionMismatch) do
      Portable.run(req.merge(program: scalar, blob: Hegel::Blob.encode([4])))
    end
  end

  def test_duplicate_groups_reform_after_reduction
    p = {kind: "list", lo: 0, hi: 9, minimum: 0, maximum: 3, fail_at: 9}
    events = Portable.run({program: p, seed: 18121792426341327168, budget: 1})[:trace]
    assert_equal [[3, 4, 4]], events.first[:draws]
    assert events[14][:accepted]
    assert_equal [[3, 3, 3]], events[14][:draws]
    assert_equal [0, 1, 2].map { |n| [[n] * 3] }, events[16..18].map { |e| e[:draws] }
  end

  def test_required_list_confirmations_and_repeated_interruptions
    [1, 2].each do |threshold|
      p = {kind: "list", lo: 0, hi: 2, minimum: 3, maximum: 4, fail_at: threshold}
      run = Portable.run({program: p, seed: 1451875, budget: 1})
      trace = run[:trace]
      assert_equal Array.new(5, "unreported"), trace[1,5].map { |e| e[:phase] }
      assert trace[1,5].all? { |e| e[:choice_nodes].nil? }
      trace[36,3].each do |e|
        assert_equal "interrupted", e[:verdict]
        assert_equal false, e[:accepted]
        assert_empty e[:draws]
        assert_equal [true,0,true,2,true], e[:choice_nodes].map { |node| node[:value] }
      end
      assert_equal [[0,0,threshold]], trace.last[:draws]
      replay = Portable.run({op: "replay", program: p, blob: run[:result][:blob]})
      assert_equal trace.last, replay[:event]
    end
  end

  def test_list_pass_order_after_deletion
    p = {kind: "list", lo: 0, hi: 3, minimum: 3, maximum: 5, fail_at: 9}
    run = Portable.run({program: p, seed: 1451900, budget: 3})
    trace = run[:trace]
    assert_equal 198, trace.length
    assert trace[130][:accepted]
    assert_equal [[3,0,3], [3,1,3], [3,3,0], [3,3,1], [3,3,2], [1,1,1]],
                 trace[131,6].map { |event| event[:draws].first }
    replay = Portable.run({op: "replay", program: p, blob: run[:result][:blob]})
    assert_equal trace.last, replay[:event]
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
