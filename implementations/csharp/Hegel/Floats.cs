using System.Numerics;
using static System.BitConverter;
namespace Hegel;

public static partial class Generators
{
    public static DoubleGenerator Doubles() => new(new(false));
    public static FloatGenerator Floats() => new(new(true));
}

internal record FloatOptions(bool Narrow, double? Min = null, double? Max = null,
    bool? Nan = null, bool? Infinity = null, bool? Subnormal = null, bool OpenMin = false, bool OpenMax = false);

public sealed class FloatGenerator : PrintableGenerator<float>
{
    readonly FloatOptions options;
    internal FloatGenerator(FloatOptions opts) : base("float", Create(opts)) => options = opts;
    static Func<TestCase, float> Create(FloatOptions opts)
    {
        var spec = new FloatSpec(opts);
        return tc => (float)tc.Floating(spec);
    }
    public FloatGenerator Min(float min) => new(options with { Min = min, OpenMin = false });
    public FloatGenerator MinExclusive(float min) => new(options with { Min = min, OpenMin = true });
    public FloatGenerator Max(float max) => new(options with { Max = max, OpenMax = false });
    public FloatGenerator MaxExclusive(float max) => new(options with { Max = max, OpenMax = true });
    public FloatGenerator AllowNan(bool allow) => new(options with { Nan = allow });
    public FloatGenerator AllowInfinity(bool allow) => new(options with { Infinity = allow });
    public FloatGenerator AllowSubnormal(bool allow) => new(options with { Subnormal = allow });
}

public sealed class DoubleGenerator : PrintableGenerator<double>
{
    readonly FloatOptions options;
    internal DoubleGenerator(FloatOptions opts) : base("float", Create(opts)) => options = opts;
    static Func<TestCase, double> Create(FloatOptions opts)
    {
        var spec = new FloatSpec(opts);
        return tc => (double)tc.Floating(spec);
    }
    public DoubleGenerator Min(double min) => new(options with { Min = min, OpenMin = false });
    public DoubleGenerator MinExclusive(double min) => new(options with { Min = min, OpenMin = true });
    public DoubleGenerator Max(double max) => new(options with { Max = max, OpenMax = false });
    public DoubleGenerator MaxExclusive(double max) => new(options with { Max = max, OpenMax = true });
    public DoubleGenerator AllowNan(bool allow) => new(options with { Nan = allow });
    public DoubleGenerator AllowInfinity(bool allow) => new(options with { Infinity = allow });
    public DoubleGenerator AllowSubnormal(bool allow) => new(options with { Subnormal = allow });
}

// Distribution categories follow libhegel 0.53.8 (LICENSE.hegel).
internal sealed class FloatSpec
{
    const ulong Mask = (1UL << 52) - 1;
    readonly bool narrow, nan, infinity;
    readonly int e, m;
    readonly double normal, tiny, largest, lo, hi, snm, simplest;
    internal readonly object Constraints;
    // The binary64 endpoint pool places +0 immediately after -0.
    double Neighbor(double x) => !narrow && x == 0 && double.IsNegative(x) ? 0 : Next(x);
    double Next(double x) => narrow ? MathF.BitIncrement((float)x) : Math.BitIncrement(x);
    ulong Bits(double x) => narrow ? SingleToUInt32Bits((float)x) : DoubleToUInt64Bits(x);
    double Real(ulong b) => narrow ? UInt32BitsToSingle((uint)b) : UInt64BitsToDouble(b);

    internal FloatSpec(FloatOptions opts)
    {
        narrow = opts.Narrow;
        (e, m) = narrow ? (127, 23) : (1023, 52);
        normal = Math.ScaleB(1, 1 - e);
        tiny = Math.ScaleB(normal, -m);
        largest = narrow ? float.MaxValue : double.MaxValue;
        bool both = opts.Min != null && opts.Max != null, any = opts.Min != null || opts.Max != null;
        nan = opts.Nan ?? !any;
        infinity = opts.Infinity ?? !both;
        lo = opts.Min ?? double.NegativeInfinity;
        hi = opts.Max ?? double.PositiveInfinity;
        if ((nan && any) || (infinity && both) || Real(Bits(lo)) != lo || Real(Bits(hi)) != hi)
            throw new ArgumentException("Incompatible float bounds");
        if (opts.OpenMin) lo = Next(lo);
        if (opts.OpenMax) hi = -Next(-hi);
        bool admits = lo < normal && hi > -normal;
        if (!admits && opts.Subnormal == true) throw new ArgumentException("Bounds exclude subnormals");
        snm = (opts.Subnormal ?? admits) ? tiny : normal;
        static double SimplestPositive(double a, double b)
        {
            if (Math.Ceiling(a) <= b) return Math.Ceiling(a);
            ulong l = DoubleToUInt64Bits(a), h = DoubleToUInt64Bits(b);
            while ((h & Mask) != 0 && (h & (h - 1)) >= l) h &= h - 1;
            return UInt64BitsToDouble(h);
        }
        simplest = lo > 0 ? SimplestPositive(Math.Max(lo, snm), hi) :
            hi < 0 ? -SimplestPositive(Math.Max(-hi, snm), -lo) : hi == 0 ? hi : 0d;
        if (!Valid(simplest) || (lo == 0 && hi == 0 && Bits(lo) < Bits(hi)) ||
            (opts.OpenMin && opts.Min == double.PositiveInfinity) || (opts.OpenMax && opts.Max == double.NegativeInfinity))
            throw new ArgumentOutOfRangeException(nameof(opts));
        Constraints = new { min_value = lo, max_value = hi, allow_nan = nan, allow_infinity = infinity, smallest_nonzero_magnitude = snm };
    }

    internal bool Valid(double x)
    {
        if (double.IsNaN(x)) return nan;
        if ((!infinity && double.IsInfinity(x)) || x < lo || x > hi) return false;
        if (x == 0) return double.IsNegative(x) ? DoubleToUInt64Bits(lo) != 0 : !double.IsNegative(hi);
        return Math.Abs(x) >= snm;
    }

    internal double Project(double x)
    {
        if (!narrow || !double.IsFinite(x)) return x;
        float rounded = (float)x;
        if (float.IsFinite(rounded)) return rounded;
        double a = Math.Max(lo, -largest), b = Math.Min(hi, largest);
        return (float)(a + (b - a) * ((double)(DoubleToUInt64Bits(x) & Mask) / Mask));
    }

    static bool Flip(Stream64 r) => r.Word() >> 63 != 0;
    double? Pick(Stream64 r, params double[] xs)
    {
        var pool = xs.Where(Valid).DistinctBy(DoubleToUInt64Bits).ToArray();
        return pool.Length == 0 ? null : pool[r.Index(pool.Length)];
    }

    double? Signed(Stream64 r, Func<double, double, double?> draw)
    {
        bool neg = Flip(r);
        for (int i = 0; i < 2; i++, neg = !neg)
        {
            double a = Math.Max(snm, neg ? -hi : lo), b = Math.Min(double.MaxValue, neg ? -lo : hi);
            if (a <= b && draw(a, b) is double x) return neg ? -x : x;
        }
        return null;
    }

    double? Band(Stream64 r, double first, double last) => Signed(r, (a, b) =>
    {
        ulong l = DoubleToUInt64Bits(Math.Max(first, a)), h = DoubleToUInt64Bits(Math.Min(last, b));
        if (l > h) return null;
        ulong start = r.Between(l >> 52, h >> 52) << 52;
        return UInt64BitsToDouble(r.Between(Math.Max(l, start), Math.Min(h, start + Mask)));
    });

    double? Integral(Stream64 r, bool half) => Signed(r, (a, b) =>
    {
        double shift = half ? 0.5 : 0;
        double low = Math.Max(half ? 0 : 1, Math.Ceiling(a - shift));
        double high = Math.Min(half ? (1UL << m) - 1 : 1UL << (m + 1), Math.Floor(b - shift));
        if (low > high) return null;
        ulong l = (ulong)low, h = (ulong)high;
        int bits = 64 - BitOperations.LeadingZeroCount(l);
        ulong start = 1UL << (bits + r.Index(65 - BitOperations.LeadingZeroCount(h) - bits));
        return r.Between(Math.Max(l, start >> 1), Math.Min(h, start - 1)) + shift;
    });

    double? Edge(Stream64 r, bool nearOne) => Signed(r, (a, b) =>
    {
        ulong l = Bits(a), h = Bits(Math.Min(b, largest));
        if (nearOne)
        {
            ulong one = Bits(1), span = 1UL << (m - 1 - r.Index(m));
            bool lower = Flip(r);
            for (int j = 0; j < 2; j++, lower = !lower)
            {
                ulong x = Math.Max(l, lower ? one - 2 * span + 1 : one);
                ulong y = Math.Min(h, lower ? one - 1 : one + span - 1);
                if (x <= y) return Real(r.Between(x, y));
            }
            return null;
        }
        ulong first = Math.Max(1UL, (l + (1UL << m) - 1) >> m), last = h >> m;
        if (first > last) return null;
        ulong v = r.Between(first, last) << m;
        return Real(Flip(r) && v > l ? v - 1 : v);
    });

    double? Fraction(Stream64 r)
    {
        bool dec = Flip(r);
        ulong q = dec ? (ulong)Math.Pow(10, 1 + r.Index(8)) : 2 * r.Between(1, 500) + 1;
        ulong n = r.Between(1, dec ? 100 * q : 300);
        if (n % (dec ? 5 : q) == 0) n++;
        double x = (Flip(r) ? -(double)n : n) / q;
        if (Valid(x)) return x;
        if (Valid(-x)) return -x;
        if (!double.IsFinite(hi - lo)) return null;
        ulong d = 2 * r.Between(1, 500) + 1;
        return lo + (hi - lo) * ((double)r.Between(1, d - 1) / d);
    }

    double? Category(Stream64 r, int i)
    {
        switch (i)
        {
            case 0: return Pick(r, lo, hi, Neighbor(lo), lo + 1, hi - 1, -Neighbor(-hi));
            case 1: return Band(r, normal, Math.BitDecrement(0.1));
            case 2: return Band(r, tiny, normal - tiny);
            case 3: return Edge(r, true);
            case 4: case 5: return Integral(r, i == 5);
            case 6: return Band(r, Math.ScaleB(1, e), largest);
            case 7:
            case 8:
                int k = i == 7 ? (1 + e) / 2 : (1 - e) / 2;
                return Band(r, Math.ScaleB(1, k - (i == 7 ? 1 : 2)), Math.BitDecrement(Math.ScaleB(1, k + 1)));
            case 9 when nan:
                ulong sign = Flip(r) ? 1UL << 63 : 0;
                return UInt64BitsToDouble(sign | 0x7ff0000000000000UL | (Flip(r) ? 1UL << 51 : r.Between(1, Mask)));
            case 10: return Pick(r, double.PositiveInfinity, double.NegativeInfinity);
            case 11: return Pick(r, largest, -largest);
            case 12: return Pick(r, Math.ScaleB(1, m + 1), Math.ScaleB(-1, m + 1));
            case 13: return Pick(r, 0d, -0d);
            case 14: return Edge(r, false);
            case 15: return Fraction(r);
            default: return null;
        }
    }

    internal double Sample(Stream64? r)
    {
        if (r == null) return simplest;
        double u = r.Unit(), total = 0;
        for (int i = 0; i < r.FloatWeights.Length; i++)
        {
            total += r.FloatWeights[i];
            if (u >= total) continue;
            if (Category(r, i) is double v && Valid(v)) return v;
            break;
        }
        if (Flip(r) && Band(r, snm, double.MaxValue) is double sample) return sample;
        double t = r.Unit();
        double x = Math.Max(lo, -double.MaxValue) * (1 - t) + Math.Min(hi, double.MaxValue) * t;
        return Valid(x) ? x : simplest;
    }
}

public sealed partial class TestCase
{
    internal double Floating(FloatSpec spec)
    {
        double x;
        if (Nodes.Count < prefix.Length && prefix[Nodes.Count] is double v && spec.Valid(v)) x = v;
        else if (strict) throw new DidNotReproduceException("Invalid float choice");
        else x = spec.Sample(rng);
        Nodes.Add(new("float", x, false, spec.Constraints));
        return spec.Project(x);
    }
}
