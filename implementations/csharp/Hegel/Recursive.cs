using I = System.Numerics.BigInteger;
namespace Hegel;

public static partial class Generators
{
    public static RecursiveGenerator<T> Recursive<T>(Generator<T> @base, Func<Generator<T>, Generator<T>> extend)
    {
        ArgumentNullException.ThrowIfNull(@base);
        ArgumentNullException.ThrowIfNull(extend);
        return new(@base, extend, RecursiveGenerator<T>.DefaultMaxDepth, RecursiveGenerator<T>.DefaultMaxLeaves);
    }
}

public sealed class RecursiveGenerator<T> : PrintableGenerator<T>
{
    public const int DefaultMaxDepth = 32, DefaultMaxLeaves = 100;
    readonly Generator<T> leaf;
    readonly Func<Generator<T>, Generator<T>> branch;
    readonly int depth, leaves;

    internal RecursiveGenerator(Generator<T> leaf, Func<Generator<T>, Generator<T>> branch, int depth, int leaves)
        : base("recursive", tc => new Recursion<T>(tc, leaf, branch, depth, leaves).Draw())
    {
        if (depth < 0) throw new ArgumentOutOfRangeException(nameof(depth), "Recursive: MaxDepth must be >= 0");
        if (leaves < 1) throw new ArgumentOutOfRangeException(nameof(leaves), "Recursive: MaxLeaves must be >= 1");
        (this.leaf, this.branch, this.depth, this.leaves) = (leaf, branch, depth, leaves);
    }

    public RecursiveGenerator<T> MaxDepth(int maxDepth) => new(leaf, branch, maxDepth, leaves);
    public RecursiveGenerator<T> MaxLeaves(int maxLeaves) => new(leaf, branch, depth, maxLeaves);
}

public sealed partial class TestCase
{
    internal int TargetSize(int limit) => Span("int", () =>
    {
        I n;
        if (Nodes.Count < prefix.Length && prefix[Nodes.Count] is I x && x >= 2 && x <= limit) n = x;
        else if (strict) throw new DidNotReproduceException("Invalid leaf target");
        else if (Nodes.Count < prefix.Length) n = Math.Min(limit, 3);
        else n = rng?.Between(2, (ulong)limit) ?? 2;
        Nodes.Add(new("integer", n, false, new Bounds(2, limit)));
        return (int)n;
    });

    // Forced decisions occupy one slot but take their value from the tree.
    internal bool ForcedTreeStop(double p)
    {
        Nodes.Add(new("boolean", false, true, new { p }));
        return false;
    }

    internal bool Retry(bool suggested, bool forced) => Span("bool", () =>
    {
        if (forced) return ForcedTreeStop(0.5);
        if (strict && (Nodes.Count >= prefix.Length || prefix[Nodes.Count] is not bool))
            throw new DidNotReproduceException("Invalid recursion retry");
        bool value = Nodes.Count < prefix.Length ? prefix[Nodes.Count] is not false : rng != null && suggested;
        Nodes.Add(new("boolean", value, forced, new { p = 0.5 }));
        return value;
    });
}

// Keep observed arity across retries of this draw only.
internal sealed class Recursion<T>(TestCase tc, Generator<T> leaf, Func<Generator<T>, Generator<T>> branch,
    int depth, int limit)
{
    sealed class Overflow : Exception;
    const double Grow = 0.95;
    int children, branches, leaves, budget, attempt;
    bool active;
    double Arity => (0.5 + children) / (0.25 + branches);
    double Price(int n) => Math.Min(Grow, (n-1) / (n * Math.Max(1, Arity + attempt) - 1));

    (int Level, double Middle, double Reachable) Profile(double tail)
    {
        if (depth == 0) return (0, tail, 1);
        double Next(double n) => 1 - Grow + Grow * Arity * n;
        double low = (1-tail)/(1-tail*Arity), high = Next(low);
        int level = 0;
        while (high < budget && level < Math.Min(4096,depth))
        {
            double next = Next(high);
            if (next - high < 1e-9) break;
            low = high;
            high = next;
            level++;
        }
        if (high <= budget) return (level, Grow, high);
        if (low >= budget) return (level, tail, low);
        return (level, tail + (Grow-tail)*((budget-low)/(high-low)), budget);
    }

    double Probability(int level)
    {
        if (level >= depth) return 0;
        double tail = Price(2);
        if (budget == 1) return tail;
        var profile = Profile(tail);
        return level < profile.Level ? Grow : level == profile.Level ? profile.Middle : tail;
    }

    bool Coin(double p) => tc.Span("bool", () => p == 0 ? tc.ForcedTreeStop(p) : tc.Boolean(p));

    T Subtree(int level)
    {
        if (!Coin(Probability(level)))
        {
            if (++leaves > limit) throw new Overflow();
            return leaf.Generate(tc);
        }
        int count = 0;
        var child = new Generator<T>("recursive", owner =>
        {
            if (!active || owner != tc) throw new HegelException("Subtree used outside its draw");
            count++;
            return Subtree(level+1);
        });
        T value = branch(child).Generate(tc);
        children += count;
        branches++;
        return value;
    }

    internal T Draw()
    {
        int target = limit >= 2 && Coin(0.75) ? tc.TargetSize(limit) : 1;
        int retries = 0;
        active = true;
        try
        {
            for (attempt = 0; attempt < 9; attempt++)
            {
                leaves = 0;
                budget = Math.Max(1, target >> attempt);
                double initial = Price(Math.Max(2,budget));
                T result;
                try { result = Subtree(0); }
                catch (Overflow) { continue; }
                if (leaves > limit) continue;
                bool retry = budget == 1 ? Price(2) - initial > 0.05 :
                    2L*leaves < budget && budget <= 2*Profile(0).Reachable;
                if (!tc.Retry(retry, retries >= 2)) return result;
                retries++;
            }
            throw new Interrupted();
        }
        finally { active = false; }
    }
}
