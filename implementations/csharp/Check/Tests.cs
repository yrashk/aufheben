using Hegel;
using System.Numerics;

// Property examples adapted from Hegel.Tests/PrimitiveGeneratorTests.cs and
// CombinatorTests.cs at d5c3c738. See ../LICENSE.hegel.
internal static class Tests
{
    static void Require(bool ok)
    {
        if (!ok) throw new Exception("Assertion failed");
    }

    static void Throws<T>(Action body) where T : Exception
    {
        try { body(); }
        catch (T) { return; }
        throw new Exception($"Expected {typeof(T)}");
    }

    static void All<T>(Generator<T> g, Func<T, bool> property, int count = 100)
    {
        int calls = 0;
        var report = Property.Test(tc =>
        {
            Require(property(tc.Draw(g)));
            calls++;
        }, new Settings { Seed = 712, TestCases = count });
        Require(report.Passed && calls == count);
    }

    static void Counted()
    {
        int calls = 0;
        var empty = Property.Run(tc =>
        {
            calls++;
            tc.DrawCounted(11);
            throw new InvalidOperationException();
        }, new Settings { Seed = 16, TestCases = 1 });
        Require(calls == 74 && empty.Failures.Single().Draws.Values.Single() is BigInteger n && n.IsZero);

        void Body(TestCase tc)
        {
            var xs = tc.DrawCounted(6, sized: true);
            tc.Assume(xs.Count % 3 == 0);
            if (xs.Count > 0) throw new InvalidOperationException();
        }
        var reduced = Property.Run(Body, new Settings { Seed = 55, TestCases = 32 }).Failures.Single();
        Require(reduced.Draws.Values.Cast<BigInteger>().SequenceEqual(new BigInteger[] { 3, 0, 0, 0 }));
        var replay = new Settings { ReproduceFailure = [reduced.ReproduceBlob] };
        Require(Property.Run(Body, replay).Failures.Single().Draws.SequenceEqual(reduced.Draws));
        Throws<DidNotReproduceException>(() => Property.Run(tc => tc.DrawCounted(6, true), replay));

        var pair = new Settings { ReproduceFailure = ["AXicY2YAAi5GIMEEoRghlCIAAlUASQ=="] };
        foreach (int high in new[] { 66, int.MaxValue })
        {
            var result = Property.Run(tc => {
                var values = tc.DrawCounted(high, sized: true);
                if (values.SequenceEqual(new BigInteger[] { 1, 33 })) throw new InvalidOperationException();
            }, pair);
            Require(result.Failures.Single().Exception is InvalidOperationException);
        }
        var meter = System.Text.Json.Nodes.JsonNode.Parse("""
            {"seed":275,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
            """)!;
        var trip = Program.Run(meter, 1);
        Require(trip["trace"]!.AsArray().Count == 6 && trip["result"]!["draws"]!.ToJsonString() == "[3,7,3,3]");
        meter["program"]!["sized"] = true;
        Require((string?)Program.Run(meter, 1)["result"]!["status"] == "pass");
        meter["program"]!["sized"] = false;
        meter["program"]!["shrink"] = true;
        meter["program"]!["fail_at"] = 0;
        meter["program"]!["multiple_of"] = 13;
        Require(Program.Run(meter, 1)["result"]!["draws"]!.ToJsonString() == "[0]");
        meter["seed"] = 38;
        meter["program"]!["fail_at"] = 1;
        meter["program"]!["multiple_of"] = 1;
        Require(Program.Run(meter, 1)["result"]!["draws"]!.ToJsonString() == "[1,1]");
        meter["seed"] = 275;
        Require(Program.Run(meter, 1)["result"]!["draws"]!.ToJsonString() == "[1,1]");
        var total = System.Text.Json.Nodes.JsonNode.Parse("""
            {"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,
             "fail_at":34,"fail_through":34,"multiple_of":17}}
            """)!;
        var replayed = Program.Run(total, 1, "AXicY2YAAi5GIMEEoRghlCIAAlUASQ==")["event"]!;
        Require((string?)replayed["verdict"] == "fail" && replayed["draws"]!.ToJsonString() == "[2,1,33]");
        Throws<DidNotReproduceException>(() => Property.Run(tc => tc.DrawCounted(65, true), pair));
        var missing = new Settings { ReproduceFailure = ["AAEAAAAACgQAAAD///9/"] };
        Throws<DidNotReproduceException>(() => Property.Run(tc => tc.DrawCounted(int.MaxValue), missing));
        Throws<HegelException>(() => Property.Run(tc => tc.DrawCounted(66)));
    }

    static void ChildStreams()
    {
        static void Threshold(TestCase tc, int limit)
        {
            var child = tc.Clone().Clone();
            if (child.Draw(Generators.BigIntegers().Min(0).Max(100)) >= limit)
                throw new InvalidOperationException();
        }
        for (ulong seed = 0; seed < 8; seed++)
        {
            var failure = Property.Run(tc => Threshold(tc, 17),
                new Settings { Seed = seed, TestCases = 80 }).Failures.Single();
            Require((BigInteger)failure.Draws.Values.Single()! == 17);
            var replay = new Settings { ReproduceFailure = [failure.ReproduceBlob] };
            Require(Property.Run(tc => Threshold(tc, 17), replay).Failures.Count == 1);
            Throws<DidNotReproduceException>(() => Property.Run(tc => Threshold(tc, 18), replay));
            Throws<DidNotReproduceException>(() => Property.Run(tc => tc.Clone().Draw(Generators.Booleans()), replay));
        }
        // F262. A 4,096-byte body repeats A..K after 4,050 bytes.
        var prefix = BigInteger.Parse("91020243411355680035258945");
        var far = prefix + (prefix << 32400) + (BigInteger.One << 32680);
        var encoded = Blob.Encode([far]);
        Require(encoded == "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW");
        Require((BigInteger)Blob.Decode(encoded).Single() == far);
        // The repeated 65,600 uses distances 5,579 and 8,171 (slots 24 and 25).
        foreach (var (count, saved) in new[] {
            (700, "AXic7dihFcAgFAPAQN2fqqN1sHa3wnssgMCdycXF5+tJasbbU9fwTku1Uc4yJ5+QJEmSJEmSJHddV+4PBiB47Q=="),
            (1024, "AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4"),
        })
        {
            var readings = Enumerable.Range(0, count + 1).Select(i =>
                (object)new BigInteger(i == 0 ? count : i == 1 || i == count ? 65600 : i <= 15 ? 1 : 128)
            ).ToArray();
            Require(Blob.Decode(saved).SequenceEqual(readings));
            Require(Blob.Encode(readings) == saved);
        }
        // F258. The reduced list forces eight-bit codes in a seven-bit header.
        int[] signed = [
            -63, -1811, 6103, 428, 28664, -128, -2603, -2218,
            32766, 417, -6769, 2983, -8, 12456, 27038, -2876,
            -371, 6469, 2019, -407, -29, -20379, -24741, 335,
            -981, -32768, 20419, -571, 17403, 8989, -3263
        ];
        Require(Blob.Encode(signed.Select(v => (object)new BigInteger(v)).ToArray()) ==
            "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=");
        var x = BigInteger.One << 480;
        Require(Blob.Encode([new Blob.CloneRecord([x,x+1])]) ==
            "AXicpcwxDQBACMDA9pNf8IR/W5DgAG7oWIH/OkRy4yxkzwI8IgCa");
    }

    static void ChildPairs()
    {
        foreach (var (siblings, nested, cap, calls, interrupted, accepted, x, y) in new[] {
            (false, false, 100, 82, 46, 4, 0, 17),
            (true, false, 100, 129, 82, 9, 17, 0),
            (false, true, 9, 167, 108, 4, 8, 9)
        })
        {
            void Body(TestCase tc, int target)
            {
                var first = tc.Clone();
                if (nested) first = first.Clone();
                var second = siblings ? tc.Clone() : first;
                // Reverse sibling draw order to distinguish the child slots.
                var a = second.Draw(Generators.BigIntegers().Min(0).Max(100));
                var b = first.Draw(Generators.BigIntegers().Min(0).Max(cap));
                if (a+b >= target) throw new InvalidOperationException();
            }
            var settings = new Settings { Seed = 42, TestCases = 32 };
            List<(Outcome Result, bool? Accepted)> trace = [];
            var report = new Engine(tc => Body(tc,17), settings, (o,_,ok) => trace.Add((o,ok))).Run();
            Require(trace.Count == calls && trace.Count(t => t.Result.Verdict == "interrupted") == interrupted);
            Require(trace.Count(t => t.Accepted == true) == accepted);
            var failure = report.Failures.Single();
            Require(failure.Draws.Values.Cast<BigInteger>().SequenceEqual(new BigInteger[] {x,y}));
            var replay = new Settings { ReproduceFailure = [failure.ReproduceBlob] };
            Require(Property.Run(tc => Body(tc,17), replay).Failures.Count == 1);
            Throws<DidNotReproduceException>(() => Property.Run(tc => Body(tc,18), replay));
        }
        // F214: even an all-zero minimum must probe the other legal neighbor.
        List<(Outcome Result, bool? Accepted)> history = [];
        new Engine(tc => {
            var child = tc.Clone();
            child.Draw(Generators.BigIntegers().Min(0).Max(0));
            child.Draw(Generators.BigIntegers().Min(0).Max(1));
            throw new InvalidOperationException();
        }, new Settings { Seed = 0, TestCases = 1 }, (o,_,ok) => history.Add((o,ok))).Run();
        Require(history.Count == 20 && history[18].Accepted == false);
        Require(history[18].Result.Case.Draws.Values.Cast<BigInteger>().SequenceEqual(new BigInteger[] {0,1}));
    }

    public static int Run()
    {
        Counted();
        ChildStreams();
        ChildPairs();
        const string tape = "AXicY2QAAi5BBgzQwAAAA3cAnQ==";
        var request = System.Text.Json.Nodes.JsonNode.Parse("""
            {"op":"replay","program":{"kind":"integer","lo":0,"hi":["integer","170141183460469231731687303715884105728"],"fail_at":1,"fail_through":1}}
            """)!;
        var pass = Program.Run(request, 1, tape);
        Require((string?)pass["blob"] == tape && (string?)pass["event"]!["verdict"] == "pass");
        Throws<DidNotReproduceException>(() => Program.Run(request, 1, "AA=="));
        request["program"]!["multiple_of"] = 3;
        Throws<DidNotReproduceException>(() => Program.Run(request, 1, tape));

        var wide = (BigInteger.One << 511) + 2;
        Require(Blob.Encode([wide]) == "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==");
        for (int n=0; n<=128; n++)
            foreach (int period in new[]{1,3,7,19,37,71})
            {
                var data = Enumerable.Range(0,n).Select(i => (byte)(i%period*131+254)).ToArray();
                Require(((byte[])Blob.Decode(Blob.Encode([data])).Single()).SequenceEqual(data));
            }
        All(Generators.Integers().Min(-3).Max(5), v => v >= -3 && v <= 5, 200);
        All(Generators.Longs().Max(-1), v => v < 0);
        All(Generators.Longs().Max(10).Min(10), v => v == 10);
        var big = BigInteger.Pow(10, 42);
        All(Generators.BigIntegers().Min(big), v => v >= big);
        All(Generators.BigIntegers().Max(-big), v => v <= -big);
        All(Generators.BigIntegers().Max(5).Min(-5), v => v >= -5 && v <= 5);
        All(Generators.WeightedBooleans(1), v => v);
        All(Generators.WeightedBooleans(0), v => !v);
        All(Generators.Integers().Min(0).Max(3).Map(x => x * 2), v => v % 2 == 0 && v <= 6);
        Throws<ArgumentOutOfRangeException>(() => Generators.Integers().Min(2).Max(1));
        Throws<ArgumentOutOfRangeException>(() => Generators.Longs().Max(-1).Min(0));
        Throws<ArgumentOutOfRangeException>(() => Generators.BigIntegers().Max(0).Min(1));
        Throws<ArgumentOutOfRangeException>(() => Generators.WeightedBooleans(double.NaN));
        var settings = new Settings { Seed = 2, TestCases = 1 };
        void Threshold(TestCase tc)
        {
            if (tc.Draw(Generators.Integers().Min(-100).Max(100), "n") >= 10) throw new Counterexample();
        }
        var failure = Property.Run(Threshold, settings).Failures.Single();
        Require((int)failure.Draws["n"]! == 10 && failure.ReproduceBlob == "AAEAAAAACgEAAAAK");
        var replay = settings with { ReproduceFailure = [failure.ReproduceBlob] };
        Throws<Counterexample>(() => Property.Test(Threshold, replay));
        Throws<Counterexample>(() => Property.Test(_ => throw new Counterexample(), replay));
        Throws<DidNotReproduceException>(() => Property.Test(tc => tc.Draw(Generators.Integers()), replay));
        Throws<DidNotReproduceException>(() => Property.Test(tc => tc.Draw(Generators.Booleans()), replay));
        Require(Property.Run(tc => { tc.Draw(Generators.Booleans()); tc.Reject(); }, settings).HealthCheckFailed);
        var sparse = new Settings
        {
            Seed = 8129528345297630327,
            TestCases = 64,
            SuppressHealthCheck = HealthCheck.FilterTooMuch
        };
        List<int> trials = [];
        var sparseFailure = Property.Run(tc =>
        {
            int n = tc.Draw(Generators.Integers().Min(-260).Max(260));
            trials.Add(n);
            tc.Assume(n % 26 == 0);
            if (n >= 202) throw new Counterexample();
        }, sparse).Failures.Single();
        Require(sparseFailure.ReproduceBlob == "AAEAAAAACgIAAAAEAQ==");
        Require(trials.Skip(64).Take(5).SequenceEqual(new[] { 2, 8, 16, 32, 65 }));

        var list = Generators.Lists(Generators.Integers().Min(0).Max(9)).MaxSize(3);
        void Sum(TestCase tc)
        {
            var values = tc.Draw(list, "values");
            if (values.Sum() >= 9) throw new Counterexample();
        }
        var listSettings = settings with { Seed = 18121792426341327168 };
        var sum = Property.Run(Sum, listSettings).Failures.Single();
        Require(((List<int>)sum.Draws["values"]!).SequenceEqual(new[] { 9 }));
        Throws<Counterexample>(() => Property.Test(Sum, listSettings with { ReproduceFailure = [sum.ReproduceBlob] }));
        // F220. The minimum and maximum force their own continuation values.
        var marked = Generators.Lists(Generators.Integers().Min(0).Max(1)).MinSize(1).MaxSize(2);
        void MarkedSum(TestCase tc)
        {
            if (tc.Draw(marked, "xs").Sum() >= 1) throw new Counterexample();
        }
        var one = BigInteger.One;
        foreach (object[] markers in new object[][] {
            [false, one, true, one], [one, one, true, one, true]
        })
        {
            var options = settings with { ReproduceFailure = [Blob.Encode(markers)] };
            var markerFailure = Property.Run(MarkedSum, options).Failures.Single();
            Require(((List<int>)markerFailure.Draws["xs"]!).SequenceEqual(new[] { 1, 1 }));
        }
        foreach (object[] markers in new object[][] { [false, one], [false, one, one], [false, true, false] })
            Throws<DidNotReproduceException>(() => Property.Test(MarkedSum,
                settings with { ReproduceFailure = [Blob.Encode(markers)] }));
        var required = Generators.Lists(Generators.Integers().Min(0).Max(2)).MinSize(3).MaxSize(4);
        foreach (int threshold in new[] { 1, 2 })
        {
            void RequiredSum(TestCase tc)
            {
                if (tc.Draw(required, "xs").Sum() >= threshold) throw new Counterexample();
            }
            List<(Outcome Case, string Phase, bool? Accepted)> history = [];
            var options = settings with { Seed = 1451875 };
            var requiredFailure = new Engine(RequiredSum, options, (o, p, a) => history.Add((o, p, a))).Run().Failures.Single();
            Require(((List<int>)requiredFailure.Draws["xs"]!).SequenceEqual(new[] { 0, 0, threshold }));
            for (int i = 36; i <= 38; i++)
            {
                var (attempt, phase, accepted) = history[i];
                Require(phase == "shrink" && accepted == false && attempt.Verdict == "interrupted");
                Require(attempt.Case.Draws.Count == 0);
                Require(attempt.Case.Values.SequenceEqual(new object[] { true, BigInteger.Zero, true, (BigInteger)2, true }));
            }
            Throws<Counterexample>(() => Property.Test(RequiredSum, options with { ReproduceFailure = [requiredFailure.ReproduceBlob] }));
        }
        // A deletion promotes element simplification ahead of the duplicate pass.
        var triples = Generators.Lists(Generators.Integers().Min(0).Max(3)).MinSize(3).MaxSize(5);
        void Triples(TestCase tc, int threshold)
        {
            if (tc.Draw(triples, "xs").Sum() >= threshold) throw new Counterexample();
        }
        var orderSettings = settings with { Seed = 1451900, TestCases = 3 };
        List<(Outcome Attempt, bool? Accepted)> order = [];
        var orderFailure = new Engine(tc => Triples(tc, 9), orderSettings,
            (o, _, a) => order.Add((o,a))).Run().Failures.Single();
        Require(order.Count == 198 && order[130].Accepted == true);
        int[][] probes = [[3,0,3], [3,1,3], [3,3,0], [3,3,1], [3,3,2], [1,1,1]];
        for (int i = 0; i < probes.Length; i++)
            Require(((List<int>)order[131+i].Attempt.Case.Draws["xs"]!).SequenceEqual(probes[i]));
        var replayOptions = orderSettings with { ReproduceFailure = [orderFailure.ReproduceBlob] };
        Throws<Counterexample>(() => Property.Test(tc => Triples(tc, 9), replayOptions));
        Throws<DidNotReproduceException>(() => Property.Test(tc => Triples(tc, 10), replayOptions));
        var pair = Generators.Lists(Generators.Integers().Min(0).Max(9)).MinSize(2).MaxSize(2);
        // F218. Both probe orders minimize to [0,7], but only one matches the trace.
        List<Outcome> pairOrder = [];
        var pairOptions = settings with { Seed = 8802065995614469676, TestCases = 3 };
        var sortedFailure = new Engine(tc =>
        {
            if (tc.Draw(pair, "pair").Sum() >= 7) throw new Counterexample();
        }, pairOptions, (o, _, _) => pairOrder.Add(o)).Run().Failures.Single();
        Require(((List<int>)sortedFailure.Draws["pair"]!).SequenceEqual(new[] { 0, 7 }));
        Require(pairOrder.Count == 37);
        Require(((List<int>)pairOrder[33].Case.Draws["pair"]!).SequenceEqual(new[] { 0, 1 }));
        for (int i = 34; i <= 35; i++)
        {
            Require(pairOrder[i].Verdict == "interrupted");
            Require(pairOrder[i].Case.Values.SequenceEqual(new object[] { (BigInteger)7 }));
        }
        void PairSum(TestCase tc)
        {
            if (tc.Draw(pair, "pair").Sum() >= 12) throw new Counterexample();
        }
        for (ulong seed = 1; seed <= 16; seed++)
        {
            var options = settings with { Seed = seed, TestCases = 128 };
            var pairFailure = Property.Run(PairSum, options).Failures.Single();
            Require(((List<int>)pairFailure.Draws["pair"]!).SequenceEqual(new[] { 3, 9 }));
            Require(pairFailure.ReproduceBlob == "AAIAAAAACgEAAAADAAoBAAAACQ==");
            Throws<Counterexample>(() => Property.Test(PairSum, options with { ReproduceFailure = [pairFailure.ReproduceBlob] }));
        }
        foreach (int v in Enumerable.Range(1,5))
            All(Generators.Uuids().Version(v), x => x.ToString("N")[12] == '0'+v &&
                "89ab".Contains(x.ToString("N")[16]));
        Throws<ArgumentOutOfRangeException>(() => Generators.Uuids().Version(6));
        All(Generators.IpAddresses().V4(),x => System.Net.IPAddress.Parse(x).GetAddressBytes().Length == 4);
        All(Generators.IpAddresses().V6(),x => System.Net.IPAddress.Parse(x).GetAddressBytes().Length == 16);
        Require(IpAddressGenerator.FormatV6(System.Net.IPAddress.Parse("::ffff:192.0.2.1").GetAddressBytes()) == "::ffff:c000:201");
        var trees = Generators.Recursive(Generators.Just(1), child => Generators.Tuples(child,child).Map(pair => pair.Item1 + pair.Item2));
        All(trees.MaxDepth(0), n => n == 1);
        All(trees.MaxDepth(1), n => n is 1 or 2);
        All(trees.MaxLeaves(3), n => n >= 1 && n <= 3);
        Throws<ArgumentOutOfRangeException>(() => trees.MaxDepth(-1));
        Throws<ArgumentOutOfRangeException>(() => trees.MaxLeaves(0));
        All(Generators.Text().MinSize(2).MaxSize(3), s => s.EnumerateRunes().Count() is 2 or 3);
        All(Generators.Characters().Alphabet("🙂"), s => s == "🙂");
        All(Generators.Text().Codec("ascii"), s => s.All(c => c < 128));
        All(Generators.Characters().Codepoints(0x10000, 0x10002),
            s => char.ConvertToUtf32(s, 0) is >= 0x10000 and <= 0x10002);
        All(Generators.Binary().MinSize(2).MaxSize(5), b => b.Length is >= 2 and <= 5);
        Throws<ArgumentException>(() => Generators.Text().Alphabet("abc").Codec("ascii"));
        Throws<ArgumentOutOfRangeException>(() => Generators.Binary().MinSize(2).MaxSize(1));
        void Mixed(TestCase tc)
        {
            tc.Draw(Generators.Binary().MinSize(3).MaxSize(3));
            tc.Draw(Generators.Characters().Alphabet("🙂"));
            throw new Counterexample();
        }
        var mixed = Property.Run(Mixed, settings).Failures.Single();
        var mixedReplay = settings with { ReproduceFailure = [mixed.ReproduceBlob] };
        Throws<Counterexample>(() => Property.Test(Mixed, mixedReplay));
        Throws<DidNotReproduceException>(() => Property.Test(tc => tc.Draw(Generators.Text()), mixedReplay));
        void Prefix(TestCase tc)
        {
            Require(tc.Draw(Generators.Integers()) == 0);
            throw new Counterexample();
        }
        // Legacy zero followed by U+D800, 0x110000 or 0xffffffff.
        foreach (string blob in new[] {
            "AAIAAAAAAAAEAQAAAADYAAA=", "AAIAAAAAAAAEAQAAAAAAEQA=", "AAIAAAAAAAAEAQAAAP////8="
        })
        {
            var options = settings with { ReproduceFailure = [blob] };
            Throws<Counterexample>(() => Property.Test(Prefix, options));
            Throws<DidNotReproduceException>(() => Property.Test(tc =>
            {
                tc.Draw(Generators.Integers());
                tc.Draw(Generators.Text());
                throw new Counterexample();
            }, options));
        }
        Throws<DidNotReproduceException>(() => Property.Test(Prefix,
            settings with { ReproduceFailure = ["AAIAAAAAAAAEAQAAAP///w=="] }));
        All(Generators.Doubles().MinExclusive(-1).MaxExclusive(3), x => x > -1 && x < 3);
        All(Generators.Floats().Min(1).Max(MathF.BitIncrement(1)), x => x == 1 || x == MathF.BitIncrement(1));
        All(Generators.Floats().AllowNan(false).AllowInfinity(false).AllowSubnormal(false),
            x => float.IsFinite(x) && !float.IsSubnormal(x));
        Throws<ArgumentException>(() => Generators.Doubles().Min(3).AllowNan(true));
        Throws<ArgumentOutOfRangeException>(() => Generators.Floats().Max(1).MinExclusive(1));
        // Both cases come from the pinned Rust oracle in properties/mixed_replay.py.
        foreach (var (n, blob) in new[] {
            (1, "AAMAAAACAAAAAAAA8D8DAQAAAAAEAQAAAEL2AQA="),
            (32, "AXicxcoxDQAwCADBb6mQOiHBvxgmZgIGGLnktxfg0lzlM3s1WZzVEvEfKJw=")
        })
        {
            void MixedFloat(TestCase tc)
            {
                Require(tc.Draw(Generators.Floats().Min(0.5f).Max(1.5f)) == 1f);
                Require(tc.Draw(Generators.Binary().MinSize(n).MaxSize(n)).SequenceEqual(new byte[n]));
                Require(tc.Draw(Generators.Text().Alphabet("🙂").MinSize(n).MaxSize(n)) ==
                    string.Concat(Enumerable.Repeat("🙂", n)));
                throw new Counterexample();
            }
            Throws<Counterexample>(() => Property.Test(MixedFloat, settings with { ReproduceFailure = [blob] }));
            var broken = Convert.ToBase64String(Convert.FromBase64String(blob)[..^1]);
            Throws<DidNotReproduceException>(() =>
                Property.Test(MixedFloat, settings with { ReproduceFailure = [broken] }));
        }
        TestCase? retained = null;
        Property.Test(tc => retained = tc, settings);
        Throws<HegelException>(() => retained!.Draw(Generators.Integers()));
        Console.WriteLine("Native checks passed");
        return 0;
    }
}
