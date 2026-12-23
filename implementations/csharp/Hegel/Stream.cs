using System.Numerics;
using I = System.Numerics.BigInteger;
namespace Hegel;

// SplitMix64 and xoshiro256++ as used by libhegel 0.53.8 (LICENSE.hegel).
internal sealed class Stream64(ulong a, ulong b, ulong c, ulong d)
{
    public static Stream64 Seed(ulong seed)
    {
        ulong Mix()
        {
            ulong x = seed += 0x9e3779b97f4a7c15;
            x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9;
            x = (x ^ (x >> 27)) * 0x94d049bb133111eb;
            return x ^ (x >> 31);
        }
        return new(Mix(), Mix(), Mix(), Mix());
    }

    public ulong Word()
    {
        ulong result = a + BitOperations.RotateLeft(a + d, 23), t = b << 17;
        c ^= a; d ^= b; b ^= c; a ^= d; c ^= t;
        d = BitOperations.RotateLeft(d, 45);
        return result;
    }

    public ulong Between(ulong lo, ulong hi)
    {
        ulong count = hi - lo + 1;
        if (count == 0) return Word();
        UInt128 product = (UInt128)Word() * count;
        if ((ulong)product > unchecked(0UL - count)) product += ((UInt128)Word() * count) >> 64;
        return lo + (ulong)(product >> 64);
    }

    public Stream64 Spawn() => new(Word(), Word(), Word(), Word());
    internal Stream64 Child()
    {
        var child = Spawn();
        child.weights = weights;
        FloatWeights.CopyTo(child.FloatWeights, 0);
        return child;
    }
    public double Unit() => (Word() >> 11) / 9007199254740992.0;
    public int Index(int n)
    {
        ulong x = (Word() >> 32) * (uint)n;
        if ((uint)x > (1UL << 32) - (uint)n)
            x += ((Word() >> 32) * (uint)n) >> 32;
        return (int)(x >> 32);
    }

    double Gamma(double shape)
    {
        if (shape < 1) return Gamma(shape + 1) * Math.Pow(Unit(), 1 / shape);
        double delta = shape - 1.0 / 3, scale = 1 / Math.Sqrt(9 * delta);
        while (true)
        {
            double x = Math.Sqrt(-2 * Math.Log(1 - Unit())) * Math.Cos(2 * Math.PI * Unit());
            double t = 1 + scale * x;
            if (t <= 0) continue;
            double v = t * t * t, u = Unit();
            if (u < 1 - 0.0331 * x * x * x * x || Math.Log(u) < 0.5 * x * x + delta * (1 - v + Math.Log(v)))
                return delta * v;
        }
    }

    double[] weights = [];
    internal readonly double[] FloatWeights = new double[17];
    public Stream64 Parameters()
    {
        weights = new[] { 0.08, 0.8, 0.12, 2.2 }.Select(Gamma).ToArray();
        double sum = weights.Sum();
        for (int i = 0; i < weights.Length; i++) weights[i] /= sum;
        for (int i = 0; i < 17; i++) FloatWeights[i] = Gamma(i == 16 ? 4 : i is >= 9 and < 14 ? 0.125 : 0.25);
        sum = FloatWeights.Sum();
        for (int i = 0; i < 17; i++) FloatWeights[i] /= sum;
        return this;
    }

    static readonly I[] Special = BuildSpecial();
    static readonly I[] Diffuse = BuildDiffuse();
    static I[] BuildSpecial()
    {
        SortedSet<I> xs = [];
        for (int i = -8; i <= 8; i++) xs.Add(i);
        for (int i = 4; i <= 13; i++)
        {
            I p = I.One << i;
            xs.UnionWith([p, -p, p - 1, 1 - p]);
        }
        foreach (int i in new[] { 15, 31, 63 }) xs.UnionWith([-(I.One << i), (I.One << i) - 1]);
        return [.. xs];
    }
    static I[] BuildDiffuse()
    {
        List<I> bases = [510510, 6469693230, 304250263527210, I.Parse("32589158477190044730")];
        for (int i = 16; i <= 65; i++) bases.Add(I.One << i);
        for (int i = 5; i <= 19; i++) bases.Add(I.Pow(10, i));
        I f = 1;
        for (int i = 1; i <= 20; i++) { f *= i; if (i >= 9) bases.Add(f); }
        return bases.SelectMany(x => new[] { x - 1, x, x + 1, -x - 1, -x, 1 - x }).Distinct().Order().ToArray();
    }

    static double Outer(double x)
    {
        double z = Math.Log2(1 + Math.Abs(x)) / 13;
        return 0.5 + (x < 0 ? -0.5 : 0.5) * (z / Math.Sqrt(2 + z * z));
    }
    static readonly double Right = Outer(256);
    static readonly double Density = 0.35355339059327423 * Math.Pow(1 + Math.Pow(Math.Log2(257) / 13, 2) / 2, -1.5) / (13 * 257 * Math.Log(2));
    static readonly double Alpha = 1 / (512 * Density + (1 - (Right - Outer(-256))));
    static readonly double Beta = Alpha * Density * 512, Edge = Alpha * Outer(-256);
    static double Cdf(double x) => x < -256 ? Alpha * Outer(x) :
        x <= 256 ? Edge + Beta * ((x + 256) / 512) : Edge + Beta + Alpha * (Outer(x) - Right);

    // Positive tails need the same expm1 rounding as Rust. See LICENSE.expm1.
    static double Expm1(double v)
    {
        int k = (int)Math.Round(v * 1.4426950408889634);
        double hi = v - k * 0.6931471803691238, lo = k * 1.9082149292705877e-10;
        double x = hi - lo, c = hi - x - lo, h = 0.5 * x * x;
        double poly = 1 + h * (-0.03333333333333313 + h * (0.0015873015872548146 +
            h * (-7.936507578674879e-5 + h * (4.008217827329362e-6 + h * (-2.0109921818362437e-7)))));
        double t = 3 - poly * 0.5 * x, e = x * (h * ((poly - t) / (6 - x * t)) - c) - c - h, scale = Math.ScaleB(1, k);
        if (k > 56) return (x - e + 1) * scale - 1;
        if (k < 20) return (x - e + (1 - 1 / scale)) * scale;
        return (x - (e + 1 / scale) + 1) * scale;
    }
    static I Inverse(double u)
    {
        double value;
        if (u > Edge && u < Edge + Beta) value = -256 + 512 * ((u - Edge) / Beta);
        else
        {
            double p = u <= Edge ? u / Alpha : Right + (u - Edge - Beta) / Alpha;
            double y = 13 * ((2 * p - 1) / Math.Sqrt(2 * p * (1 - p)));
            value = Math.CopySign(Expm1(Math.Abs(y) * Math.Log(2)), y);
        }
        return new I(Math.Round(value, MidpointRounding.AwayFromZero));
    }

    I Large(I lo, I hi)
    {
        I center = I.Clamp(0, lo, hi), below = center - lo, above = hi - center, span = I.Max(below, above);
        double a = Cdf(-0.5), b = Cdf(Math.Min((double)span, double.MaxValue) + 0.5);
        int width = (int)Math.Min(span.GetBitLength(), Inverse(a + Unit() * (b - a)).GetBitLength());
        I magnitude = 0;
        if (width > 0)
        {
            I floor = I.One << (width - 1), room = I.Min(floor - 1, span - floor);
            int bits = (int)room.GetBitLength();
            do
            {
                magnitude = 0;
                for (int i = 0; i < bits; i += 8) magnitude |= (I)((Word() >> 32) & 255) << i;
                magnitude &= (I.One << bits) - 1;
            } while (magnitude > room);
            magnitude += floor;
        }
        return magnitude <= below && (magnitude > above || Word() >> 63 != 0) ? center - magnitude : center + magnitude;
    }

    public I Integer(I lo, I hi)
    {
        if (lo == hi) return lo;
        bool wide = lo < -(I.One << 127) || hi >= (I.One << 127);
        double u = Unit();
        I[] Pool(IEnumerable<I> xs) => xs.Where(x => x >= lo && x <= hi).ToArray();
        I Pick(I[] xs) => xs[Index(xs.Length)];
        if (!wide && hi - lo < 256)
        {
            if (u < 0.5)
            {
                I[] pool = Pool(Special.Concat(Diffuse).Append(lo).Append(hi)).Distinct().Order().ToArray();
                if (u < pool.Length * 0.01) return Pick(pool);
            }
        }
        else
        {
            if (u < weights[0]) return Pick(new[] { lo, hi, lo + 1, hi - 1 }.Distinct().ToArray());
            if (u < weights[0] + weights[1] && Pool(Special) is { Length: > 0 } special) return Pick(special);
            if (u < weights[0] + weights[1] + weights[2])
            {
                var pool = Pool(wide ? Enumerable.Range(1, (int)Math.Min(128, (hi - lo).GetBitLength()))
                    .SelectMany(i => new[] { -(I.One << i), I.One << i }).Order() : Diffuse);
                if (pool.Length > 0) return Pick(pool);
            }
            if (wide) return Large(lo, hi);
        }
        double a = Cdf((double)lo - 0.5), b = Cdf((double)hi + 0.5);
        if (b - a >= 1e-13) return I.Clamp(Inverse(a + Unit() * (b - a)), lo, hi);
        I n = hi - lo + 1, size = I.One << 128;
        I Product() => (Word() | ((I)Word() << 64)) * n;
        I product = Product();
        if (product % size > size - n) product += Product() >> 128;
        return lo + (product >> 128);
    }
}
