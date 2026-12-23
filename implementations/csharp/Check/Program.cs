using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using Hegel;
using I = System.Numerics.BigInteger;
using J = System.Text.Json.Nodes.JsonNode;

internal sealed class IntegerCodec : JsonConverter<I>
{
    public override I Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions opts) =>
        throw new NotSupportedException();
    public override void Write(Utf8JsonWriter writer, I x, JsonSerializerOptions opts)
    {
        if (I.Abs(x) < I.One << 63) writer.WriteNumberValue((long)x);
        else
        {
            writer.WriteStartArray();
            writer.WriteStringValue("integer");
            writer.WriteStringValue(x.ToString());
            writer.WriteEndArray();
        }
    }
}

// Keep probability 0.0 and 1.0 distinct from JSON integers on the wire.
internal sealed class DoubleCodec : JsonConverter<double>
{
    public override double Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions opts) => reader.GetDouble();
    public override void Write(Utf8JsonWriter writer, double x, JsonSerializerOptions opts)
    {
        ulong bits = BitConverter.DoubleToUInt64Bits(x);
        if (!double.IsFinite(x) || bits == 1UL << 63)
        {
            writer.WriteStartArray();
            writer.WriteStringValue("float");
            JsonSerializer.Serialize(writer, (I)bits, opts);
            writer.WriteEndArray();
            return;
        }
        string value = x.ToString("R", System.Globalization.CultureInfo.InvariantCulture);
        writer.WriteRawValue(value.IndexOfAny(['.', 'E', 'e']) < 0 ? value + ".0" : value);
    }
}

internal sealed class ByteCodec : JsonConverter<byte[]>
{
    public override byte[] Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions opts) => throw new NotSupportedException();
    public override void Write(Utf8JsonWriter writer, byte[] value, JsonSerializerOptions opts)
    {
        writer.WriteStartArray();
        writer.WriteStringValue("bytes");
        writer.WriteBase64StringValue(value);
        writer.WriteEndArray();
    }
}

internal sealed class Counterexample : Exception;
internal static class Program
{
    static readonly JsonSerializerOptions Options = new() { MaxDepth = 512, Converters = { new IntegerCodec(), new DoubleCodec(), new ByteCodec() } };
    static I Number(J? n) => n is JsonArray a && (string?)a[0] == "integer" ? I.Parse((string)a[1]!) : I.Parse(n!.ToString());
    static Generator<object> Box<T>(Generator<T> gen) => new(gen.Label, tc => gen.Generate(tc)!);

    static Generator<object> Compile(J p)
    {
        string kind = (string)p["kind"]!;
        int min = (int?)p["minimum"] ?? 0, max = (int?)p["maximum"] ?? 0;
        BigIntegerGenerator Ints() => new(Number(p["lo"]), Number(p["hi"]));
        switch (kind)
        {
            case "float":
                var spec = new FloatSpec(new FloatOptions((int)p["width"]! == 32, (double?)p["lo"], (double?)p["hi"],
                    OpenMin: (bool?)p["lo_open"] ?? false, OpenMax: (bool?)p["hi_open"] ?? false));
                return new("float", tc =>
                {
                    double x = tc.Floating(spec);
                    return new[] { "f64", BitConverter.DoubleToUInt64Bits(x).ToString("x16") };
                });
            case "binary": return Box(Generators.Binary().MinSize(min).MaxSize(max));
            case "characters":
                return Box(Generators.Characters().Codec((string)p["codec"]!)
                    .Codepoints((int)p["min_codepoint"]!, (int)p["max_codepoint"]!)
                    .IncludeCharacters((string)p["include_characters"]!)
                    .ExcludeCharacters((string)p["exclude_characters"]!));
            case "text":
                if ((string?)p["alphabet"] == "" && min == 0) return Box(Generators.Just(""));
                var text = Generators.Text().MinSize(min).MaxSize(max);
                return Box(p["alphabet"] == null ? text : text.Alphabet((string)p["alphabet"]!));
            case "tree":
                return Generators.Recursive(Box(Ints()), child => new Generator<object>("tuple:recursive,recursive",
                    tc => new object[] { child.Generate(tc), child.Generate(tc) }))
                    .MaxDepth((int)p["depth"]!).MaxLeaves((int)p["leaves"]!);
            case "ipv4":
                return p["base"] == null ? Box(Generators.IpAddresses().V4()) :
                    new("ipv4",tc => Addresses.IPv4(tc, Number(p["base"]), (int)p["prefix"]!));
            case "ipv6":
                return new("ipv6",tc => (bool)p["mixed"]! && tc.RawInteger(0,1).IsZero
                    ? Addresses.IPv4(tc) : Convert.ToHexString(Addresses.IPv6(tc)).ToLowerInvariant());
            case "uuid":
                int version = (int)p["version"]!;
                var uuid = version == 0 ? Generators.Uuids() : Generators.Uuids().Version(version);
                return new("optional-uuid",tc => ((bool)p["allow_nil"]! && tc.Boolean(0.1) ?
                    Guid.Empty : uuid.Generate(tc)).ToString("N"));
            case "boolean":
            case "weighted":
                return Box(Generators.WeightedBooleans((double?)p["p"] ?? 0.5));
            case "integer": case "dependent": return Box(Ints());
            case "affine": return Box(Ints().Map(x => Number(p["scale"]) * x + Number(p["offset"])));
            case "filter": return Box(Ints().Filter(x => x % Number(p["divisor"]) != 0));
            case "sample": return Box(Generators.SampledFrom(p["values"]!.AsArray()));
            case "constant": return Box(Generators.Just(p["value"]));
            case "branch":
            case "tuple":
                var parts = p["parts"]!.AsArray().Select(x => Compile(x!)).ToArray();
                if (kind == "branch") return Generators.OneOf(parts);
                return new("tuple:" + string.Join(",", parts.Select(g => g.Label)), tc => parts.Select(g => g.Generate(tc)).ToArray());
            case "flatmap":
                return Ints().FlatMap<object>(n => new Generator<object>("flags", tc =>
                    new object[] { n, Enumerable.Range(0, (int)n).Select(_ => Generators.Booleans().Generate(tc)).ToArray() }));
            case "sequence":
            case "list":
            case "set":
            case "unique":
                var inner = p["element"] is J child ? Compile(child) : Box(Ints());
                var list = Generators.Lists(inner).MinSize(min).MaxSize(max);
                if (kind is "unique" or "set") list = list.Unique();
                return kind == "set" ? Box(list.Map(xs => new object[] { "set", xs.Cast<I>().Order().ToArray() })) : Box(list);
            case "dict":
            case "permutation":
            case "subsequence":
                return new(kind, tc =>
                {
                    var values = p["values"]!.AsArray();
                    var remaining = Enumerable.Range(0, values.Count).ToList();
                    List<int> selected = [];
                    Dictionary<string, bool> dict = [];
                    while (remaining.Count > 0 && (kind == "permutation" || tc.More(min, max, selected.Count)))
                    {
                        int j = (int)tc.Integer(0, remaining.Count - 1);
                        int k = remaining[j];
                        remaining.RemoveAt(j);
                        selected.Add(k);
                        if (kind == "dict") dict.Add((string)values[k]!, Generators.Booleans().Generate(tc));
                    }
                    if (kind == "dict") return dict;
                    if (kind == "subsequence") selected.Sort();
                    return selected.Select(k => values[k]).ToArray();
                });
            default: throw new NotSupportedException(kind);
        }
    }

    internal static J Run(J request, int budget, string? blob = null)
    {
        var p = request["program"]!;
        string kind = (string)p["kind"]!;
        bool standalone = blob != null && (string?)request["op"] == "replay";
        bool mixedReplay = (kind is "tuple" or "tree" or "ipv4" or "ipv6" or "uuid" or "binary" or "text" or "characters" or "float") && standalone;
        if (standalone && kind == "list" && p["fail_at"] == null)
            throw new ArgumentException("List replay requires a sum predicate");
        if (kind == "counted-sum")
        {
            var hi = Number(p["hi"]);
            bool plain = (bool?)p["shrink"] == false && hi >= 1 && hi <= 10 && budget <= 24;
            bool empty = (bool?)p["shrink"] == true && p["fail_at"] != null &&
                         Number(p["fail_at"]) == 0 && hi >= 0 && hi <= 65;
            bool unit = (bool?)p["shrink"] == true && p["fail_at"] != null && Number(p["fail_at"]) == 1 &&
                        hi >= 1 && hi <= 10 && (bool?)p["even_only"] != true &&
                        (p["multiple_of"] == null || Number(p["multiple_of"]) == 1);
            if (p["fail_at"] == null || !standalone && (budget < 1 || !(plain || empty || unit)))
                throw new ArgumentException("Unsupported total schedule");
        }
        bool counted = kind is "counted" or "counted-sum";
        if (counted && Number(p["lo"]) != 0) throw new ArgumentException("Expected lower bound zero");
        var gen = counted || kind == "streams" ? null : Compile(p);
        I Streams(TestCase tc)
        {
            List<TestCase> sources = [tc];
            I total = 0;
            foreach (var item in p["steps"]!.AsArray())
            {
                var a = item!.AsArray();
                var source = sources[(int)a[1]!];
                switch ((string)a[0]!)
                {
                    case "clone": sources.Add(source.Clone()); break;
                    case "boolean": if (source.Draw(Generators.Booleans())) total++; break;
                    case "int":
                        total += source.Draw(new BigIntegerGenerator(Number(a.Count == 4 ? a[2] : p["lo"]),
                            Number(a.Count == 4 ? a[3] : p["hi"])));
                        break;
                    default: throw new ArgumentException("Unknown child operation");
                }
            }
            return total;
        }
        I Counted(TestCase tc)
        {
            var values = tc.DrawCounted((int)Number(p["hi"]), (bool?)p["sized"] == true);
            return kind == "counted-sum" ? values.Aggregate(I.Zero, (a, b) => a + b) : values.Count;
        }
        void Body(TestCase tc)
        {
            object draw = kind == "streams" ? Streams(tc) : counted ? Counted(tc) : tc.Draw(gen!);
            if (mixedReplay) throw new Counterexample();
            if (kind == "dependent")
            {
                I a = (I)draw, b = (I)tc.Draw(gen!);
                tc.Draw(new Generator<I>("integer", t => t.Integer(I.Min(a, b), I.Max(a, b), true)));
            }
            if (kind == "list" && p["fail_at"] != null)
                draw = ((List<object>)draw).Cast<I>().Aggregate(I.Zero, (a, b) => a + b);
            if (draw is not I x) return;
            if ((bool?)p["even_only"] == true) tc.Assume(x.IsEven);
            if (p["multiple_of"] != null) tc.Assume(x % Number(p["multiple_of"]) == 0);
            if (p["fail_at"] != null && x >= Number(p["fail_at"]) &&
                (p["fail_through"] == null || x <= Number(p["fail_through"]))) throw new Counterexample();
        }
        var settings = new Settings
        {
            Seed = standalone ? 0UL : (ulong)Number(request["seed"]),
            TestCases = budget,
            Shrink = (kind != "counted-sum" && kind != "streams") || (bool?)p["shrink"] == true,
            SuppressHealthCheck = (bool?)p["suppress_filter"] == true ? HealthCheck.FilterTooMuch : HealthCheck.None,
            ReproduceFailure = blob == null ? [] : [blob]
        };
        List<Dictionary<string, object?>> trace = [];
        string? encoded = null;
        void Observe(Outcome o, string phase, bool? accepted)
        {
            if (!standalone && kind == "counted-sum" && (bool?)p["shrink"] == true &&
                Number(p["fail_at"]) == 1 && phase == "generate" && o.Verdict == "fail" &&
                (I)o.Case.Values[1] != 1) throw new ArgumentException("Unsupported first reading");
            if (o.Error is not null and not Counterexample) throw o.Error;
            Dictionary<string, object?> entry = new()
            {
                ["phase"] = phase,
                ["verdict"] = o.Verdict,
                ["draws"] = o.Verdict == "interrupted" && !counted && kind != "streams" ? Array.Empty<object>() : o.Case.Draws.Values,
                ["choice_nodes"] = phase == "unreported" ? null : o.Case.Nodes
            };
            if (accepted != null) entry["accepted"] = accepted;
            if (standalone) encoded = Blob.Encode(o.Case.Values);
            trace.Add(entry);
        }
        var engine = new Engine(Body, settings, Observe);
        if (standalone)
        {
            // The public API signals a vanished failure after observing the callback.
            // A decoder error has no completed callback and must still propagate.
            try { engine.Run(); }
            catch (DidNotReproduceException) when ((kind is "list" or "integer" or "affine" or "counted" or "counted-sum" or "streams") && p["fail_at"] != null &&
                trace.Count == 1 &&
                Equals(trace[0]["verdict"], "pass")) { }
            return JsonSerializer.SerializeToNode(new { @event = trace.Single(), blob = encoded }, Options)!;
        }
        var report = engine.Run();
        object result = report.Status switch
        {
            RunStatus.Passed => new { status = "pass" },
            RunStatus.Failed => new { status = "fail", draws = report.Failures[0].Draws.Values, blob = report.Failures[0].ReproduceBlob },
            _ when report.HealthCheckFailed => new { status = "health_check", check = report.Error },
            _ => new { status = "unsatisfiable" }
        };
        return JsonSerializer.SerializeToNode(new { trace, result }, Options)!;
    }

    // Compare integer tokens exactly and decimal/exponent tokens by IEEE bits.
    static bool Same(J? a, J? b)
    {
        if (a is JsonObject x && b is JsonObject y)
            return x.Count == y.Count && x.All(pair => y.ContainsKey(pair.Key) && Same(pair.Value, y[pair.Key]));
        if (a is JsonArray xs && b is JsonArray ys)
            return xs.Count == ys.Count && xs.Zip(ys).All(pair => Same(pair.First, pair.Second));
        if (a?.GetValueKind() == JsonValueKind.Number && b?.GetValueKind() == JsonValueKind.Number)
        {
            string s = a.ToJsonString(), t = b.ToJsonString();
            bool Floating(string n) => n.IndexOfAny(['.', 'E', 'e']) >= 0;
            if (!Floating(s) || !Floating(t)) return s == t;
            return BitConverter.DoubleToInt64Bits((double)a) == BitConverter.DoubleToInt64Bits((double)b);
        }
        return J.DeepEquals(a, b);
    }

    static int Verify(string path)
    {
        int count = 0, calls = 0, failures = 0, errors = 0;

        foreach (var file in Directory.EnumerateFiles(path, "*.json", SearchOption.AllDirectories))
        {
            var corpus = J.Parse(File.ReadAllText(file))!;
            int i = -1;
            foreach (var row in corpus["runs"]!.AsArray())
            {
                i++;
                var example = row!;
                int budget = (int)(example["budget"] ?? corpus["settings"]!["test_cases"]!);
                J actual = Run(example, budget);
                count++;
                calls += actual["trace"]!.AsArray().Count;
                if (!Same(example["trace"], actual["trace"]) || !Same(example["result"], actual["result"]))
                {
                    int j = 0;
                    var a = actual["trace"]!.AsArray();
                    var b = example["trace"]!.AsArray();
                    while (j < Math.Min(a.Count, b.Count) && Same(a[j], b[j])) j++;
                    Console.Error.WriteLine($"{file}[{i}] call {j} ({a.Count}/{b.Count})");
                    errors++;
                }
                if (example["result"]!["blob"] is J blob)
                {
                    var replay = Run(example, budget, (string)blob!);
                    if (!Same(replay["trace"]![0], example["trace"]!.AsArray()[^1]))
                        throw new Exception($"Replay mismatch {file}[{i}]");
                    failures++;
                }
            }
        }
        Console.WriteLine($"{count} runs, {calls} calls, {failures} replays, {errors} differences");
        return count == 0 || errors > 0 ? 1 : 0;
    }
    static int Main(string[] args)
    {
        if (args is ["test"]) return Tests.Run();
        if (args.Length == 2 && args[0] == "verify") return Verify(args[1]);
        while (Console.ReadLine() is string line)
        {
            try
            {
                var x = J.Parse(line)!;
                string? blob = (string?)x["op"] switch
                {
                    null or "run" => null,
                    "replay" when (string?)x["program"]?["kind"] is "tuple" or "tree" or "ipv4" or "ipv6" or "uuid" or "binary" or "text" or "characters" or "float" or "list" or "integer" or "affine" or "counted" or "counted-sum" or "streams" =>
                        (string?)x["blob"] ?? throw new ArgumentException("Missing blob"),
                    _ => throw new ArgumentException("Unsupported operation")
                };
                Console.WriteLine(Run(x, (int?)x["budget"] ?? 32, blob).ToJsonString());
            }
            catch (Exception e) { Console.WriteLine(JsonSerializer.Serialize(new { error = e.Message })); }
        }
        return 0;
    }
}
