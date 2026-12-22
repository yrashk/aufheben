using I = System.Numerics.BigInteger;
namespace Hegel;

public class Generator<T>
{
    internal readonly string Label;
    readonly Func<TestCase, T> draw;
    internal Generator(string label, Func<TestCase, T> draw) => (Label, this.draw) = (label, draw);
    internal T Generate(TestCase tc) => tc.Span(Label, () => draw(tc));
    public PrintableGenerator<U> Map<U>(Func<T, U> f) => new("map", tc => f(Generate(tc)));
    public PrintableGenerator<U> FlatMap<U>(Func<T, Generator<U>> f) =>
        new("flatmap", tc => f(Generate(tc)).Generate(tc));
    public PrintableGenerator<T> Filter(Func<T, bool> predicate) => new("filter", tc =>
    {
        for (int i = 0; i < 3; i++)
        {
            var x = tc.Span("attempt", () => Generate(tc));
            if (predicate(x)) return x;
        }
        throw new Interrupted();
    });
    public PrintableGenerator<T> Where(Func<T, bool> predicate) => Filter(predicate);
    public PrintableGenerator<U> Select<U>(Func<T, U> f) => Map(f);
    public PrintableGenerator<V> SelectMany<U, V>(Func<T, Generator<U>> next, Func<T, U, V> project) =>
        FlatMap(x => next(x).Map(y => project(x, y)));
}

public class PrintableGenerator<T> : Generator<T>
{
    internal PrintableGenerator(string label, Func<TestCase, T> draw) : base(label, draw) { }
}

public sealed class IntegerGenerator : PrintableGenerator<int>
{
    readonly int low, high;
    internal IntegerGenerator(int low, int high) : base("integer", tc => (int)tc.Integer(low, high))
    {
        if (low > high) throw new ArgumentOutOfRangeException(nameof(low), $"Integers: Min ({low}) > Max ({high})");
        (this.low, this.high) = (low, high);
    }
    public IntegerGenerator Min(int min) => new(min, high);
    public IntegerGenerator Max(int max) => new(low, max);
}

public sealed class LongGenerator : PrintableGenerator<long>
{
    readonly long low, high;
    internal LongGenerator(long low, long high) : base("integer", tc => (long)tc.Integer(low, high))
    {
        if (low > high) throw new ArgumentOutOfRangeException(nameof(low), $"Longs: Min ({low}) > Max ({high})");
        (this.low, this.high) = (low, high);
    }
    public LongGenerator Min(long min) => new(min, high);
    public LongGenerator Max(long max) => new(low, max);
}

public sealed class BigIntegerGenerator : PrintableGenerator<I>
{
    static readonly I Limit = I.One << 127;
    readonly I? low, high;
    internal BigIntegerGenerator(I? low, I? high) : base("integer", tc => tc.Integer(
        low ?? I.Min(-Limit, (high ?? 0) - Limit + 1), high ?? I.Max(Limit - 1, (low ?? 0) + Limit - 1)))
    {
        if (low > high) throw new ArgumentOutOfRangeException(nameof(low), $"BigIntegers: Min ({low}) > Max ({high})");
        (this.low, this.high) = (low, high);
    }
    public BigIntegerGenerator Min(I min) => new(min, high);
    public BigIntegerGenerator Max(I max) => new(low, max);
}

public sealed class ListGenerator<T>(Generator<T> element, int min, int max, Func<T, object?>? key)
    : PrintableGenerator<List<T>>((key == null ? "list:" : "unique:") + element.Label, tc =>
    {
        if (min < 0 || max < min) throw new HegelException("Invalid list bounds");
        if (tc.Nodes.Count == 0 && min <= 2 && (min < max || min == 2) && key == null && element.Label == "integer")
            (tc.ListMinimum, tc.ListLimit) = (min, max);
        List<T> xs = [];
        HashSet<object?> seen = [];
        int rejected = 0;
        while (true)
        {
            bool stop = rejected > Math.Max(3, 2 * xs.Count);
            if (stop && xs.Count < min) throw new Interrupted();
            if (!tc.More(min, max, xs.Count, stop)) return xs;
            T x = element.Generate(tc);
            if (key != null && !seen.Add(key(x))) rejected++;
            else xs.Add(x);
        }
    })
{
    public ListGenerator<T> MinSize(int minSize) => new(element, minSize, max, key);
    public ListGenerator<T> MaxSize(int maxSize) => new(element, min, maxSize, key);
    public ListGenerator<T> Unique() => UniqueBy(x => x);
    public ListGenerator<T> UniqueBy(Func<T, object?> f) => new(element, min, max, f);
}

public static partial class Generators
{
    public static UuidGenerator Uuids() => new(null);
    public static IpAddressGenerator IpAddresses() => new(null);
    public static IntegerGenerator Integers() => new(int.MinValue, int.MaxValue);
    public static LongGenerator Longs() => new(long.MinValue, long.MaxValue);
    public static BigIntegerGenerator BigIntegers() => new(null, null);
    public static PrintableGenerator<bool> Booleans() => WeightedBooleans(0.5);
    public static PrintableGenerator<bool> WeightedBooleans(double p)
    {
        if (!(p >= 0 && p <= 1)) throw new ArgumentOutOfRangeException(nameof(p), "WeightedBooleans: p must be between 0 and 1");
        return new("boolean", tc => tc.Span("bool", () => tc.Boolean(p, p == 0 ? false : p == 1 ? true : null)));
    }
    public static PrintableGenerator<T> Just<T>(T value) => new("constant", _ => value);
    public static PrintableGenerator<T> SampledFrom<T>(IEnumerable<T> values)
    {
        T[] pool = values.ToArray();
        return new("sample", tc => pool[(int)tc.Integer(0, pool.Length - 1)]);
    }
    public static PrintableGenerator<T> OneOf<T>(params Generator<T>[] options) =>
        new("branch:" + string.Join(",", options.Select(g => g.Label)),
            tc => options[(int)tc.Integer(0, options.Length - 1)].Generate(tc));
    public static ListGenerator<T> Lists<T>(Generator<T> element) => new(element, 0, 100, null);
    public static PrintableGenerator<(T, U)> Tuples<T, U>(Generator<T> a, Generator<U> b) =>
        new($"tuple:{a.Label},{b.Label}", tc => (a.Generate(tc), b.Generate(tc)));
}
