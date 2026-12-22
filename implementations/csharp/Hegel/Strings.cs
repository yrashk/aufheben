using System.Text;
namespace Hegel;

public static partial class Generators
{
    public static TextGenerator Text() => new(new TextOptions());
    public static TextGenerator Characters() => Text().MinSize(1).MaxSize(1);
    public static BinaryGenerator Binary() => new(0, null);
}

internal record TextOptions(int Min = 0, int? Max = null, string? Alphabet = null,
    string? Codec = null, int? Low = null, int? High = null);

public sealed class TextGenerator : PrintableGenerator<string>
{
    readonly TextOptions options;
    internal TextGenerator(TextOptions options) : base("text", Create(options)) => this.options = options;
    static Func<TestCase,string> Create(TextOptions opts)
    {
        if (opts.Alphabet != null && (opts.Codec != null || opts.Low != null))
            throw new ArgumentException("Alphabet and character filters are mutually exclusive");
        var spec = new TextSpec(opts);
        return tc => tc.Sized<string>(spec.Constraints,spec.Valid,spec.Sample);
    }
    public TextGenerator MinSize(int minSize) => new(options with {Min = minSize});
    public TextGenerator MaxSize(int maxSize) => new(options with {Max = maxSize});
    public TextGenerator Alphabet(string chars) => new(options with {Alphabet = chars ?? throw new ArgumentNullException(nameof(chars))});
    public TextGenerator Codec(string codec) => new(options with {Codec = codec ?? throw new ArgumentNullException(nameof(codec))});
    public TextGenerator Codepoints(int min, int max)
    {
        if (min < 0 || min > max || max > 0x10ffff) throw new ArgumentOutOfRangeException(nameof(min));
        return new(options with {Low = min, High = max});
    }
}

public sealed class BinaryGenerator : PrintableGenerator<byte[]>
{
    readonly int min;
    readonly int? max;
    internal BinaryGenerator(int min, int? max) : base("binary",Create(min,max)) => (this.min,this.max) = (min,max);
    public BinaryGenerator MinSize(int minSize) => new(minSize,max);
    public BinaryGenerator MaxSize(int maxSize) => new(min,maxSize);

    static Func<TestCase,byte[]> Create(int min,int? max)
    {
        var size = new Sizes(min,max);
        var constraints = new {min_size = min, max_size = size.Max};
        List<byte[]> pool = [new byte[min]];
        if (min == 0 && size.Max > 0) pool.Add([0]);
        if (min <= 1 && size.Max >= 1) pool.Add([255]);
        byte[] Sample(Stream64? r)
        {
            if (r == null) return pool[0];
            if (r.Unit() < pool.Count*0.01) return pool[r.Index(pool.Count)];
            var bytes = new byte[size.Draw(r)];
            for (int i = 0; i < bytes.Length; i++) bytes[i] = (byte)(r.Word() >> 32);
            return bytes;
        }
        return tc => tc.Sized<byte[]>(constraints,x => size.Valid(x.Length),Sample).ToArray();
    }
}

internal sealed class Sizes
{
    readonly int min;
    public readonly int Max;
    public Sizes(int min, int? max)
    {
        this.min = min;
        Max = max ?? (min > 100 ? checked(min+100) : 100);
        if (min < 0 || Max < min) throw new ArgumentOutOfRangeException(nameof(min));
    }
    public bool Valid(int n) => min <= n && n <= Max;
    public int Draw(Stream64 r)
    {
        if (min == Max) return min;
        double p = 1 - 1/(2 + Math.Min(Math.Max(min,5),(Max-min)/2.0));
        return (int)Math.Min(Max, min + Math.Floor(Math.Log(r.Unit())/Math.Log(p)));
    }
}

// Ordered scalar intervals avoid building the full Unicode repertoire.
internal sealed class TextSpec
{
    readonly Sizes size;
    readonly List<int[]> intervals = [];
    readonly List<string> pool = [];
    readonly int[] ends;
    readonly int count, start, stop;
    public readonly object Constraints;

    public TextSpec(TextOptions opts)
    {
        size = new(opts.Min, opts.Max);
        if (opts.Alphabet != null)
        {
            foreach (int cp in opts.Alphabet.EnumerateRunes().Select(x => x.Value).Distinct().Order())
            {
                if (intervals.Count > 0 && intervals[^1][1]+1 == cp) intervals[^1][1] = cp;
                else intervals.Add([cp,cp]);
            }
        }
        else
        {
            int limit = opts.Codec switch { null or "utf-8" => 0x10ffff, "ascii" => 127, "latin-1" => 255,
                _ => throw new ArgumentException("Unsupported codec") };
            int lo = opts.Low ?? 0, hi = Math.Min(opts.High ?? limit,limit);
            if (lo <= hi && lo <= 0xd7ff) intervals.Add([lo,Math.Min(hi,0xd7ff)]);
            if (lo <= hi && hi >= 0xe000) intervals.Add([Math.Max(lo,0xe000),hi]);
        }
        Constraints = new {min_size = opts.Min, max_size = size.Max, intervals};
        int n = 0;
        ends = intervals.Select(pair => n += pair[1]-pair[0]+1).ToArray();
        count = n;
        if (count == 0 && opts.Min > 0) throw new ArgumentException("Empty alphabet");
        int Below(int cp) => intervals.Sum(pair => Math.Clamp(cp-pair[0],0,pair[1]-pair[0]+1));
        start = Below(48);
        stop = Math.Min(count,Below(90)+1);
        string zero = n == 0 ? "" : At(0);
        pool.Add(string.Concat(Enumerable.Repeat(zero,opts.Min)));
        if (opts.Min == 0 && size.Max > 0) pool.Add("");
        if (size.Valid(1)) pool.Add(zero);
        if (size.Valid(2)) pool.Add(zero+zero);
        pool.AddRange(StringConstants.Values.Where(Valid));
    }

    string At(int i)
    {
        int j = i < stop-start ? i+start : i < stop ? stop-i-1 : i;
        int k = Array.BinarySearch(ends,j+1);
        if (k < 0) k = ~k;
        return char.ConvertFromUtf32(intervals[k][1]+1+j-ends[k]);
    }

    public bool Valid(string value)
    {
        int length = 0;
        foreach (var rune in value.EnumerateRunes())
        {
            if (!intervals.Any(pair => pair[0] <= rune.Value && rune.Value <= pair[1])) return false;
            length++;
        }
        return size.Valid(length);
    }

    public string Sample(Stream64? r)
    {
        if (r == null || count == 0) return pool[0];
        if (r.Unit() < Math.Min(0.5,pool.Count*0.01)) return pool[r.Index(pool.Count)];
        var subset = new string[1+r.Index(Math.Min(count,10))];
        for (int i = 0; i < subset.Length; i++)
            subset[i] = At(count <= 256 ? r.Index(count) : r.Unit() < 0.2 ? 256+r.Index(count-256) : r.Index(256));
        int length = size.Draw(r);
        var result = new StringBuilder();
        for (int i = 0; i < length; i++) result.Append(subset[r.Index(subset.Length)]);
        return result.ToString();
    }
}

public sealed partial class TestCase
{
    internal T Sized<T>(object constraints, Func<T,bool> valid, Func<Stream64?,T> sample) where T : class
    {
        T value;
        if (Nodes.Count < prefix.Length && prefix[Nodes.Count] is T item && valid(item)) value = item;
        else if (strict) throw new DidNotReproduceException("Invalid string choice");
        else value = sample(rng);
        Nodes.Add(new(value is byte[] ? "bytes" : "string",value,false,constraints));
        return value;
    }
}
