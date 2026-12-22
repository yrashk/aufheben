using I = System.Numerics.BigInteger;
namespace Hegel;

// Scalar passes follow the order in libhegel's native shrinker.
internal static class Scalar
{
    internal static void Search(Func<I, bool> attempt)
    {
        I k = 1;
        while (attempt(k)) k = k < 5 ? k + 1 : k * 2;
        if (k <= 5) return;
        I a = k / 2, b = k;
        while (b - a > 1)
        {
            I mid = (a + b) / 2;
            if (attempt(mid)) a = mid; else b = mid;
        }
    }

    static IEnumerable<I> Factors(I n)
    {
        for (int d = 2; d <= 1000 && d * d <= n; d++)
        {
            if (n % d != 0) continue;
            yield return d;
            while (n % d == 0) n /= d;
        }
        if (n > 1) yield return n;
    }

    internal static void Minimize(Func<I> current, Func<I, bool> attempt, Func<I, bool> prefix)
    {
        attempt(0); attempt(1);
        I start = current();
        int size = (int)start.GetBitLength();
        Search(k => k < size && attempt(start % (I.One << (size - (int)k))));
        I value = current();
        if (value > 255)
        {
            attempt(value >> ((int)value.GetBitLength() - 8));
            attempt(value & 255);
        }
        while (current() > 0)
        {
            I before = current();
            Search(k => attempt(before >> (int)k));
            foreach (int d in new[] { 3, 5, 7, 10 }) if (current() >= d) attempt(current() / d);
            foreach (I d in Factors(current())) if (d > 7) attempt(current() / d);
            foreach (int radix in new[] { 10, 2 })
            {
                I n = current();
                for (I power = radix; power < n && n % power == 0; power *= radix)
                    if (n % (power * radix) != 0) { attempt(power); break; }
            }
            foreach (int step in new[] { 2, 1 })
            {
                I basis = current();
                Search(k => basis >= k * step && attempt(basis - k * step));
            }
            if (before == current()) break;
        }
        I distance = current();
        int bits = (int)distance.GetBitLength();
        for (int keep = 2, step = 1; bits > 8 && keep < bits; keep += step)
        {
            if (prefix(distance >> (bits - keep))) break;
            if (keep >= 8 && (keep & (keep - 1)) == 0) step = keep / 2;
        }
    }

    static I Rank(I x) => 2 * I.Abs(x) - (x > 0 ? 1 : 0);
    static I Unrank(I x) => x.IsEven ? -(x / 2) : (x + 1) / 2;

    public static I Reduce(I initial, Bounds bounds, Func<I, bool, bool> evaluate)
    {
        bool reflected = bounds.max_value < 0;
        I origin = I.Clamp(0, bounds.min_value, bounds.max_value);
        I Restore(I x) => reflected ? origin - x : origin + x;
        initial = reflected ? origin - initial : initial - origin;
        I best = initial, lo = reflected ? 0 : bounds.min_value - origin;
        I hi = reflected ? origin - bounds.min_value : bounds.max_value - origin;
        HashSet<I> seen = [initial];
        bool Replace(I x, bool probe = false)
        {
            if (x == best) return true;
            bool better = Rank(x) < Rank(best);
            if (x < lo || x > hi || (!better && !probe) || !seen.Add(x)) return false;
            if (!evaluate(Restore(x), better)) return false;
            best = x;
            return true;
        }
        bool Lower(I x) => Replace(x) || (x > 0 && Replace(-x));
        void Neighbor(int delta, bool probe)
        {
            I paired = I.Min(-lo, hi), distance = I.Abs(best);
            I j = (distance <= paired ? Rank(best) : distance + paired) + delta;
            if (j < 0 || j > hi-lo) return;
            I x = j <= 2*paired ? Unrank(j) : hi > -lo ? j-paired : paired-j;
            if (probe) Replace(x, true);
            else if (x >= lo && x <= hi && seen.Add(x)) evaluate(Restore(x), false);
        }
        while (true)
        {
            I original = best;
            Replace(0);
            if (best < 0) Replace(-best);
            while (true)
            {
                I old = best;
                Minimize(() => I.Abs(best), Lower, x => Replace(best < 0 ? -x : x));
                if (best == old) break;
            }
            I previous;
            do
            {
                previous = best;
                I a = 0, b = reflected ? 0 : best;
                while (b - a > 1)
                {
                    I mid = (a + b) / 2;
                    if (Replace(mid)) b = mid; else a = mid;
                }
            } while (best != previous);
            Neighbor(1, true);
            Replace(hi > -lo ? hi : lo, true);
            for (int d = 1; d <= 5; d++) { Neighbor(d, false); Neighbor(-d, false); }
            if (original == best) return Restore(best);
        }
    }
}
