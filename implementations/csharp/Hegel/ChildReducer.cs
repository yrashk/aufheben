using I = System.Numerics.BigInteger;
using static Hegel.Scalar;
namespace Hegel;

// A child tape is ordered by creation, even if the body visits the second
// child first. Invoke the body on every cut to recover its actual prefix.
internal static class ChildReducer
{
    internal static object[] Wrap(int depth, params object[] values)
    {
        while (depth-- > 0) values = [new Blob.CloneRecord(values)];
        return values;
    }

    internal static bool IsPair(TestCase leaf) =>
        leaf.Depth > 0 && leaf.Nodes is [{ constraints: Bounds a }, { constraints: Bounds b }] &&
        (a == b || (a.min_value.IsZero && b.min_value.IsZero));

    internal static bool IsSiblings(TestCase root) =>
        root.Nodes is [{ value: List<Node> a }, { value: List<Node> b }] &&
        a is [{ constraints: Bounds }] && b is [{ constraints: Bounds }];

    internal static object[] Siblings(TestCase root, Func<object[],bool,bool,bool> evaluate)
    {
        var leaves = root.Nodes.Select(n => ((List<Node>)n.value).Single()).ToArray();
        var bounds = leaves.Select(n => (Bounds)n.constraints).ToArray();
        I[] best = leaves.Select(n => (I)n.value).ToArray();
        (I,I) Key() => (best[0], best[1]);
        var initial = Key();
        Dictionary<(I,I),bool> seen = new() { [initial] = true };

        static object[] Tape(params I?[] pair) => pair.Select<I?,object>(v =>
            new Blob.CloneRecord(v is I n ? [n] : [])).ToArray();
        void Cut(params I?[] xs) => evaluate(Tape(xs), false, true);
        void Structural(bool first)
        {
            I x = best[0], y = best[1], donor = y;
            var a = bounds[0];
            var b = bounds[1];
            // Resolve a displaced donor against its destination before
            // consulting the prefix cache on the first structural pass.
            if (first && (y < a.min_value || y > a.max_value))
            {
                donor = I.Clamp(0, a.min_value, a.max_value);
                if (a.min_value < a.max_value && y != I.Clamp(0, b.min_value, b.max_value))
                    donor += donor < a.max_value ? 1 : -1;
            }
            if (!seen.Keys.Any(k => k.Item1 == donor)) { Cut(y); Cut(y); }
            if (x == y) Cut(null, null);
            Cut(null, null);
            Cut(null, y);
            Cut(x, null);
        }

        void Descend()
        {
            for (int i = 0; i < 2; i++)
            {
                bool Try(I n, bool eligible)
                {
                    var key = i == 0 ? (n, best[1]) : (best[0], n);
                    if (!seen.TryGetValue(key, out bool fails))
                        seen[key] = fails = evaluate(Tape(key.Item1, key.Item2), eligible, false);
                    return fails;
                }
                void Delete(int level)
                {
                    if (i == 0) Cut(null, best[1]); else Cut(best[0], null);
                }
                best[i] = Scalar.Reduce(best[i], bounds[i], Try, 1, Delete, startAtLeaf: true);
            }
        }
        Structural(true);
        (I,I) before;
        do { before = Key(); Descend(); } while (Key() != before);
        if (Key() != initial) { Descend(); Structural(false); }
        return Tape(best[0], best[1]);
    }

    enum Mode { Reduce, Probe, Continue }

    internal static object[] Pair(TestCase leaf, Func<object[],bool,bool,bool> evaluate)
    {
        // Work in signed distances so an arbitrary precision offset does
        // not affect the sequence of proposals. Reflect negative intervals.
        int depth = leaf.Depth;
        var a = (Bounds)leaf.Nodes[0].constraints;
        var b = (Bounds)leaf.Nodes[1].constraints;
        bool reflected = a.max_value < 0;
        I origin = I.Clamp(0, a.min_value, a.max_value);
        I Distance(I x) => reflected ? origin-x : x-origin;
        I Restore(I x) => reflected ? origin-x : origin+x;
        I lo = reflected ? 0 : Distance(a.min_value);
        I[] high = reflected ? [Distance(a.min_value), Distance(b.min_value)] :
            [Distance(a.max_value), Distance(b.max_value)];
        I[] best = leaf.Nodes.Select(n => Distance((I)n.value)).ToArray();
        I[] checkpoint = best;
        int changed = 0, improvements = 0;
        Dictionary<(I,I),bool> seen = new() { [(best[0], best[1])] = true };
        object[] Tape(I x, I y) => Wrap(depth, Restore(x), Restore(y));

        bool Attempt(I x, I y, Mode mode = Mode.Reduce)
        {
            if (improvements >= 500 || x < lo || y < lo || x > high[0] || y > high[1]) return false;
            bool lower = Rank(x) < Rank(best[0]) || x == best[0] && Rank(y) < Rank(best[1]);
            if (!lower && mode == Mode.Reduce) return false;
            if (!seen.TryGetValue((x,y), out bool fails) || mode == Mode.Continue)
                seen[(x,y)] = fails = evaluate(Tape(x,y), lower, false);
            if (!lower || !fails) return false;
            best = [x,y];
            improvements++;
            for (int i=0; i<2; i++) if (best[i] != checkpoint[i]) changed |= 1 << i;
            return true;
        }
        bool Replace(int i, I x, Mode mode = Mode.Reduce) => best[i] == x ||
            (i == 0 ? Attempt(x,best[1],mode) : Attempt(best[0],x,mode));
        I paired = I.Min(-lo,high[0]);
        I Position(I x) => I.Abs(x) <= paired ? Rank(x) : I.Abs(x) + paired;
        I At(I j) => j <= 2*paired ? Unrank(j) :
            lo.IsZero || high[0] > -lo ? j-paired : paired-j;
        static int Direction(I x) => x.Sign < 0 ? -1 : 1;

        void Offset()
        {
            I x = best[0], y = best[1];
            if (changed != 3 || x.IsZero || y.IsZero) return;
            I limit = I.Min(I.Abs(x), I.Abs(y));
            foreach (int sign in new[] {1,-1})
            {
                if (sign < 0 && lo >= 0) break;
                Search(k => k <= limit && Attempt(sign*(x-Direction(x)*k),sign*(y-Direction(y)*k)));
            }
            changed = 0;
            checkpoint = best;
        }
        void Repeat(Action pass)
        {
            I[] previous;
            do { previous = best; pass(); } while (previous != best);
        }
        void Duplicates()
        {
            if (best[0] != best[1] || best[0].IsZero) return;
            Attempt(0,0);
            I x = best[0];
            bool Both(I v) => Attempt(v,v);
            Search(k => Both(Direction(x)*(I.Abs(x) >> (int)k)));
            foreach (int step in new[] {2,1})
                if (!best[0].IsZero) Search(k => Both(best[0] - Direction(x)*step*k));
        }
        void Trivial() { Replace(0,0); Replace(1,0); }
        void Reorder()
        {
            I x = best[0], y = best[1];
            if (Rank(y) >= Rank(x)) return;
            if (x <= high[1]) Attempt(y,x);
            else for (int i=0; i<2; i++) if (Attempt(y,I.Min(1,high[1]),Mode.Continue)) break;
        }
        void Cut(int level, params object[] xs) => evaluate(Wrap(level,xs),false,true);
        void Deletions()
        {
            I donor = Restore(best[1] > high[0] ? I.Min(1,high[0]) : best[1]);
            Cut(depth);
            Cut(depth,donor);
            Cut(depth,Restore(best[0]));
            for (int i=0; i<7; i++) Cut(depth);
            Cut(depth,donor);
        }
        void Signs()
        {
            for (int i=0; i<2; i++)
            {
                Replace(i,0);
                if (best[i] < 0) Replace(i,-best[i]);
            }
        }
        void Simplify()
        {
            for (int i=0; i<2; i++)
                Minimize(() => I.Abs(best[i]), x => {
                    if (!Replace(i,x) && !(x > 0 && Replace(i,-x))) return false;
                    Offset();
                    return true;
                }, x => Replace(i,best[i] < 0 ? -x : x));
        }
        void Bisect()
        {
            if (reflected) return;
            for (int i=0; i<2; i++)
            {
                I low = 0, upper = best[i];
                while (upper-low > 1)
                {
                    I mid = (low+upper)/2;
                    if (Replace(i,mid)) upper = mid; else low = mid;
                }
            }
        }
        void Transfer()
        {
            while (true)
            {
                I x = best[0], y = best[1];
                if (x.IsZero || Attempt(0,x+y)) return;
                I low = 0, upper = I.Abs(x);
                while (upper-low > 1)
                {
                    I mid = (low+upper)/2, v = Direction(x)*mid;
                    if (Attempt(v,x+y-v)) upper = mid; else low = mid;
                }
                if (x == best[0]) return;
            }
        }
        void Together()
        {
            I x = best[0], y = best[1];
            Search(k => k <= I.Abs(x) && Attempt(x-Direction(x)*k,y-Direction(x)*k));
        }
        void Bump()
        {
            I x = best[0], y = best[1], pos = Position(x);
            if (pos.IsZero) return;
            if (x < 0) Attempt(-x,-y);
            I limit = high[1]-lo;
            foreach (I v in new I[] {0,At(pos-1)}.Distinct())
            {
                Attempt(v,y);
                Attempt(v,0);
                if (new[] {1,2,4}.Any(k => Position(y)+k <= limit && Attempt(v,At(Position(y)+k)))) continue;
                for (int k=1; k<=128 && k<=limit; k*=2)
                {
                    Attempt(v,At(k-1));
                    Attempt(v,At(k));
                }
                Attempt(v,At(limit));
            }
        }
        void Neighbors(bool mutate)
        {
            var basis = best;
            for (int i=0; i<2; i++)
            {
                I limit = high[i]-lo, pos = Position(basis[i]);
                if (!mutate)
                {
                    if (pos < limit) Replace(i,At(pos+1),Mode.Probe);
                    Replace(i,At(limit),Mode.Probe);
                }
                else for (int k=1; k<=5; k++)
                {
                    if (pos+k <= limit) Replace(i,At(pos+k),Mode.Probe);
                    if (pos >= k) Replace(i,At(pos-k),Mode.Probe);
                }
            }
        }

        void Passes()
        {
            List<Action> order = [() => Repeat(Duplicates), () => Repeat(Trivial), Reorder, Deletions,
                () => { Attempt(0,0); Repeat(Trivial); }, Signs, () => Repeat(Simplify), () => Repeat(Bisect),
                Offset, Transfer, Together, Bump, () => Neighbors(false), () => Neighbors(true)];
            while (true)
            {
                List<Action> improved = [], idle = [];
                foreach (var pass in order)
                {
                    var before = best;
                    pass();
                    (before == best ? idle : improved).Add(pass);
                }
                if (improved.Count == 0) return;
                order = [.. improved, .. idle];
            }
        }

        Scalar.Descend(depth, () => best, Passes, level => Cut(level));
        return Tape(best[0],best[1]);
    }
}
