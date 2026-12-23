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

    internal static I Rank(I x) => 2 * I.Abs(x) - (x > 0 ? 1 : 0);
    internal static I Unrank(I x) => x.IsEven ? -(x / 2) : (x + 1) / 2;

    public static I Reduce(I initial, Bounds bounds, Func<I, bool, bool> evaluate, int depth = 0, Action<int>? cut = null, bool startAtLeaf = false)
    {
        bool reflected = bounds.max_value < 0;
        I origin = I.Clamp(0, bounds.min_value, bounds.max_value);
        I Restore(I x) => reflected ? origin - x : origin + x;
        initial = reflected ? origin - initial : initial - origin;
        I best = initial, lo = reflected ? 0 : bounds.min_value - origin;
        I hi = reflected ? origin - bounds.min_value : bounds.max_value - origin;
        Dictionary<I,bool> seen = new() { [initial] = true };
        bool Replace(I x, bool probe = false)
        {
            if (x == best) return true;
            bool better = Rank(x) < Rank(best);
            if (x < lo || x > hi || (!better && !probe)) return false;
            if (!seen.TryGetValue(x, out bool fails)) seen[x] = fails = evaluate(Restore(x), better);
            if (!better || !fails) return false;
            best = x;
            return true;
        }
        bool Lower(I x) => Replace(x) || (x > 0 && Replace(-x));
        void Neighbor(int delta, I anchor)
        {
            I paired = I.Min(-lo, hi), distance = I.Abs(anchor);
            I j = (distance <= paired ? Rank(anchor) : distance + paired) + delta;
            if (j < 0 || j > hi-lo) return;
            I x = j <= 2*paired ? Unrank(j) : hi > -lo ? j-paired : paired-j;
            Replace(x, true);
        }
        void Bisect()
        {
            I a = 0, b = reflected ? 0 : best;
            while (b - a > 1)
            {
                I mid = (a + b) / 2;
                if (Replace(mid)) b = mid; else a = mid;
            }
        }
        void Mutate()
        {
            I anchor = best;
            for (int d = 1; d <= 5; d++) { Neighbor(d, anchor); Neighbor(-d, anchor); }
        }
        // Bind deletion and individual minimization bisect independently.
        List<Action> passes = [
            () => Replace(0),
            () => { if (best < 0) Replace(-best); },
            () => Minimize(() => I.Abs(best), Lower, x => Replace(best < 0 ? -x : x)),
            Bisect, () => {
                I before = best;
                Bisect();
                I x = best - best.Sign;
                if (best == before && !seen.ContainsKey(x)) seen[x] = evaluate(Restore(x), false);
            },
            () => { Neighbor(1, best); Replace(hi > -lo ? hi : lo, true); },
            Mutate
        ];
        if (depth > 0) passes.Insert(1, () => { for (int i=0; i<9; i++) cut!(depth); });
        if (depth == 0 || startAtLeaf) Leaf();
        else Descend(depth, () => best, Leaf, cut!);
        return Restore(best);

        void Leaf()
        {
            var order = passes;
            while (true)
            {
                List<Action> improved = [], idle = [];
                foreach (var pass in order)
                {
                    I before = best, previous;
                    do
                    {
                        previous = best;
                        pass();
                    } while (pass != Mutate && previous != best);
                    (best == before ? idle : improved).Add(pass);
                }
                if (improved.Count == 0) return;
                improved.AddRange(idle);
                order = improved;
            }
        }
    }

    // Parent passes try structural edits before descent, then prioritize
    // the productive descent pass before repeating all interrupted cuts.
    internal static void Descend<T>(int depth, Func<T> current, Action leaf, Action<int> cut)
    {
        void Structural(int level)
        {
            if (level > 0) for (int i=0; i<9; i++) cut(level);
            cut(level+1);
        }
        void Visit(int level)
        {
            if (level == depth) { leaf(); return; }
            Structural(level);
            var start = current();
            T previous;
            do { previous = current(); Visit(level+1); } while (!Equals(previous,current()));
            if (Equals(start,current())) return;
            Visit(level+1);
            Structural(level);
        }
        Visit(0);
    }
}
