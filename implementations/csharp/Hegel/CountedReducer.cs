using I = System.Numerics.BigInteger;
namespace Hegel;

public sealed partial class TestCase
{
    internal (int Maximum, bool Sized)? Counted;

    /// <summary>Draw an integer count and one integer per element. Shrinking
    /// supports one sequence with a count predicate, or a sum predicate
    /// minimized by an empty sequence or one positive reading.</summary>
    public IReadOnlyList<I> DrawCounted(int maximum, bool sized = false)
    {
        Check();
        if (Nodes.Count != 0 || maximum < 0)
            throw new HegelException("Expected an initial count with nonnegative maximum");
        if (!replay && maximum > 65)
            throw new HegelException("Generation supports a count maximum through 65");
        Counted = (maximum, sized);
        int count = (int)Draw(Generators.BigIntegers().Min(0).Max(maximum));
        // A maximum describes the domain. Only the actual count needs storage.
        if (replay && count > prefix.Length - Nodes.Count)
            throw new DidNotReproduceException("Missing counted elements");
        int bound = sized ? maximum / Math.Max(count, 1) : maximum;
        var generator = Generators.BigIntegers().Min(0).Max(bound);
        I[] values = new I[count];
        for (int i = 0; i < count; i++) values[i] = Draw(generator);
        return values;
    }
}

internal sealed class CountedReducer(int[] initial, int maximum, bool sized, Stream64 stream,
    Func<object[], bool, bool, bool> evaluate)
{
    readonly HashSet<string> seen = [Key(initial)];
    static string Key(int[] xs) => string.Join(",", xs);
    static object[] Tape(int[] xs) => xs.Select(x => (object)(I)x).ToArray();
    static int[] Zeros(int n) => [n, .. new int[n]];
    static int[] Prefix(int[] xs, int n) => [n, .. xs[1..(n + 1)]];
    static int[] With(int[] xs, int i, int x)
    {
        int[] copy = [.. xs];
        copy[i] = x;
        return copy;
    }

    int Limit(int k) => sized ? maximum / Math.Max(k, 1) : maximum;

    // Continued proposals draw at most the allotted suffix and start a new
    // case stream even if the prefix already covers the entire sequence.
    bool Probe(int[] xs, int extra = 0, bool eligible = false)
    {
        if (extra > 0)
        {
            var child = stream.Spawn().Parameters();
            int start = xs.Length;
            Array.Resize(ref xs, Math.Min(start + extra, xs[0] + 1));
            for (int i = start; i < xs.Length; i++)
                xs[i] = (int)child.Integer(0, Limit(xs[0]));
        }
        seen.Add(Key(xs));
        return evaluate(Tape(xs), eligible, xs.Length <= xs[0]);
    }

    void Attempt(int[] xs, bool eligible = false)
    {
        if (!seen.Contains(Key(xs))) Probe(xs, 0, eligible);
    }

    static IEnumerable<int> Repeated(int[] xs) =>
        xs.GroupBy(x => x).Where(g => g.Key != 0 && g.Count() > 1).Select(g => g.Key);

    void Empty(int n)
    {
        if (n > 10)
        {
            for (int i = 1; i <= n; i++)
                if (initial[i] is > 0 and <= 10) Attempt(With(initial, i, 0));
            int[] best = [.. initial];
            foreach (int x in Repeated(initial))
            {
                if (x == n) break;
                for (int i = 1; i <= n; i++) if (best[i] == x) best[i] = 0;
                Attempt(best, true);
            }
            Attempt([0], true);
        }
        for (int round = 0; round < (n > 10 ? 2 : 1); round++)
        {
            if (maximum > 0) Probe([1], 16);
            if (maximum > 1) Probe([maximum], 16);
            for (int pass = 0; pass < 6; pass++)
                for (int k = 2; k < Math.Min(maximum, 6); k++)
                    if (k != n) Probe([k]);
        }
    }

    void Many(int[] best, int m)
    {
        int bound = Limit(m);
        bool changed;
        do
        {
            changed = false;
            foreach (int x in Repeated(best))
            {
                if (x == m)
                    foreach (int k in new[] { m / 2, m - 2, m - 1 })
                        Attempt(best.Take(k + 1).Select(v => v == m ? k : v).ToArray());
                if (best.Skip(1).Count(v => v == x) < 2) continue;
                for (int i = 1; i <= m; i++) if (best[i] == x) best[i] = 0;
                Attempt(best, true);
                changed = true;
            }
        } while (changed);
        for (int i = 1; i <= m; i++)
        {
            best[i] = 0;
            Attempt(best, true);
        }

        // Completed tapes predict an overrun at a matching shorter prefix.
        for (int i = Math.Max(1, m - 8); i < m; i++)
        {
            var xs = Zeros(m - 1)[..(i + 1)];
            string prefix = Key(xs) + ",";
            if (!seen.Any(s => s.StartsWith(prefix, StringComparison.Ordinal))) Attempt(xs);
        }
        int masked = m - (1 << System.Numerics.BitOperations.Log2((uint)m));
        foreach (int k in new[] { 1, masked, m / 2, m / 3, m / 5, m / 7, m / 10, m - 2, m - 1 })
            if (k > 0) Attempt(Zeros(k));

        // Delete a suffix, then try moving the count difference to a later choice.
        for (int i = 0; i < Math.Min(8, m); i++)
            for (int k = m / 2; k < m; k = Math.Max(k + 1, (k + m) / 2))
            {
                if (i == 0) Attempt(Zeros(k));
                else if (i <= k && m - k <= bound) Attempt(With(Zeros(k), i, m - k));
            }
        for (int i = 1; i < Math.Min(m, 4); i++)
            foreach (int x in new[] { 2, 4, 3, 7, 8, bound })
                if (x <= bound) Attempt(With(Zeros(m - 1), i, x));
    }

    void Sweep(int m, bool changed, int[] basis)
    {
        int start = m == 1 ? basis[1] + 1 : 1;
        int bound = Limit(m);
        for (int round = 0; round < (changed ? 2 : 1); round++)
        {
            if (m < maximum) Probe(With(basis, 0, m + 1), 16);
            if (m + 1 < maximum) Probe(With(basis, 0, maximum), 16);
            for (int i = 1; i <= m; i++)
                foreach (int x in new[] { Math.Min(start, bound), bound })
                {
                    var xs = With(basis, i, x);
                    if (!seen.Contains(Key(xs))) Probe(xs, 16);
                }
            for (int pass = 0; pass < 6; pass++)
            {
                for (int d = 1; d <= 5; d++)
                {
                    int k = m + d;
                    if (k <= maximum)
                    {
                        if (d != 1 && k != maximum && (k != initial[0] || changed)) Probe(With(basis, 0, k));
                        if (Limit(k) != bound)
                            for (int j = 0; j < 5; j++) Probe([k], m);
                    }
                    if (m >= 3 && d < m) Attempt(Zeros(m - d));
                }
                for (int i = 1; i <= m; i++)
                    for (int x = start; x <= Math.Min(start + 4, bound); x++) Attempt(With(basis, i, x));
            }
        }
    }

    public object[] Run()
    {
        int n = initial[0];
        if (n == 0 || n > 10 || Probe([0]))
        {
            Empty(n);
            return Tape([0]);
        }
        if (maximum > 10) throw new HegelException("Positive count minimum requires maximum <= 10");
        int m;
        for (m = 1; m < n; m++)
        {
            if (Probe(Prefix(initial, m), eligible: true)) break;
            for (int i = 0; i < 3; i++) Probe([m], 16);
        }
        var best = Prefix(initial, m);
        var basis = Zeros(m);
        if (m == 1 && best[1] > 0)
        {
            if (!Probe(basis))
            {
                int x = best[1];
                if (x > 1 && x != n)
                    for (int i = 0; i < 2; i++) Probe([x]);
                basis = [1, 1];
                if (x > 1) Attempt(basis, true);
            }
        }
        else for (int i = 1; i <= m; i++) Attempt(With(best, i, 0));
        if (m == 2)
        {
            if (best[1] == 2) Attempt([1, 1]);
            if (best[1] != 0 && best[2] != 0) Attempt(Zeros(2), true);
            foreach (int x in new[] { 0, 1, 2, 4, 3, 7, 8, Limit(2) })
                if (x <= Limit(2)) Attempt([1, x]);
        }
        else if (m >= 3) Many(best, m);
        Sweep(m, !best.SequenceEqual(basis), basis);
        return Tape(basis);
    }
}
