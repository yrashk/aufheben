using I = System.Numerics.BigInteger;
namespace Hegel;

// The nonnegative list reducer operates on element values except for cuts,
// which act on the interleaved continuation flags and integer choices.
internal sealed class ListReducer(I[] initial, int minimum, int limit, I high, Stream64 stream,
    Func<object[], bool, bool, bool> evaluate)
{
    enum Mode { Reduce, Inspect, Probe, Continuation }
    int improvements;
    I[] best = initial, checkpoint = initial;
    readonly List<object[]> partials = [];
    readonly HashSet<int> changed = [];
    readonly Dictionary<string, (I[] Values, bool Fails)> seen = new() { [Key(initial)] = (initial, true) };
    static string Key(I[] xs) => string.Join(",", xs);
    bool Pair => minimum == limit;
    object[] Tape(I[] xs)
    {
        if (Pair) return xs.Cast<object>().ToArray();
        var tape = new object[2 * xs.Length + 1];
        for (int i = 0; i < xs.Length; i++) { tape[2 * i] = true; tape[2 * i + 1] = xs[i]; }
        tape[^1] = false;
        return tape;
    }

    bool Attempt(I[] xs, Mode mode = Mode.Reduce)
    {
        if (improvements >= 500 || xs.Length < minimum) return false;
        bool better = xs.Length < best.Length || xs.Length == best.Length && xs.AsSpan().SequenceCompareTo(best) < 0;
        if (!better && mode == Mode.Reduce) return false;
        bool eligible = better && mode != Mode.Inspect;
        var key = Key(xs);
        if (!seen.TryGetValue(key, out var entry) || mode == Mode.Continuation)
        {
            if (mode == Mode.Probe) stream.Spawn();
            seen[key] = entry = (xs, evaluate(Tape(xs), eligible, false));
        }
        if (!eligible || !entry.Fails) return false;
        improvements++;
        best = xs;
        if (xs.Length != checkpoint.Length) changed.Clear();
        else for (int i = 0; i < xs.Length; i++) if (xs[i] != checkpoint[i]) changed.Add(i);
        return true;
    }

    bool Replace(int i, I x, Mode mode = Mode.Reduce)
    {
        if (best[i] == x) return true;
        if (x < 0 || x > high) return false;
        I[] xs = [.. best];
        xs[i] = x;
        return Attempt(xs, mode);
    }

    void Offset()
    {
        var active = changed.Where(i => best[i] > 0).ToArray();
        if (active.Length < 2) return;
        var basis = best;
        I offset = active.Min(i => basis[i]);
        Scalar.Search(k => k <= offset && Attempt(basis.Select((x, i) => active.Contains(i) ? x - k : x).ToArray()));
        changed.Clear();
        checkpoint = best;
    }

    void Repeat(Action pass)
    {
        I[] old;
        do { old = best; pass(); } while (old != best);
    }

    void Binary() => Repeat(() =>
    {
        for (int i = 0; i < best.Length; i++)
        {
            Scalar.Minimize(() => best[i], x =>
            {
                if (!Replace(i, x)) return false;
                Offset();
                return true;
            }, x => Replace(i, x));
        }
    });

    void Group(int[] places)
    {
        bool Try(I x) => x >= 0 && Attempt(best.Select((v, i) => places.Contains(i) ? x : v).ToArray());
        Try(0);
        I basis = best[places[0]];
        Scalar.Search(k => Try(basis >> (int)k));
        foreach (int step in new[] { 2, 1 }) Scalar.Search(k => Try(best[places[0]] - step * k));
    }

    void DeleteSpans()
    {
        Repeat(() =>
        {
            int previous = -1;
            for (int k = 0; k < 2 * best.Length; k++)
            {
                int i = k / 2;
                I[] shorter = [.. best[..i], .. best[(i + 1)..]];
                if (shorter.Length >= minimum) Attempt(shorter);
                else if (previous != i)
                {
                    previous = i;
                    Raw(Tape(shorter));
                }
            }
        });
    }

    void Duplicates()
    {
        if (best.Length < 2) return;
        Attempt([]);
        Repeat(() =>
        {
            var snapshot = best;
            foreach (var group in Enumerable.Range(0, snapshot.Length).GroupBy(i => snapshot[i]))
            {
                var places = group.ToArray();
                if (group.Key.IsZero || places.Length < 2) continue;
                Group(places);
                if (places.Length is < 3 or > 8) continue;
                foreach (int skip in places)
                {
                    if (places.Any(i => best[i] != group.Key)) break;
                    Group(places.Where(i => i != skip).ToArray());
                }
            }
        });
    }

    static I Numeric(object x) => x is bool b ? b ? I.One : I.Zero : (I)x;
    void Raw(object[] tape)
    {
        List<I> xs = [];
        for (int i = 0; i < tape.Length; i++)
        {
            I v = Numeric(tape[i]);
            if (i % 2 != 0) xs.Add(v);
            else if (xs.Count >= minimum && v.IsZero) { Attempt(xs.ToArray()); return; }
        }
        object[] prefix = Tape(xs.ToArray())[..^1];
        if (tape.Length % 2 != 0) prefix = [.. prefix, true];
        if (seen.Values.Any(item => Tape(item.Values).Take(prefix.Length).SequenceEqual(prefix))) return;
        if (partials.Any(path => path.Length > prefix.Length && path.Take(prefix.Length).SequenceEqual(prefix))) return;
        if (!partials.Any(path => path.SequenceEqual(prefix))) partials.Add(prefix);
        evaluate(prefix, false, true);
    }

    // Compare each typed window with its previous occurrence. Only cuts
    // between equally forced windows are eligible. Different cuts can
    // exhaust the same prefix, so de-duplicate positions, not callbacks.
    void RepeatCuts(object[] tape)
    {
        bool Forced(int i) => i % 2 == 0 && (i / 2 < minimum || i / 2 == limit);
        HashSet<(int Start, int End)> cuts = [];
        for (int width = 4; width > 0; width--)
        {
            Dictionary<(object, object?, object?, object?), int> last = [];
            for (int i = 0; i + width <= tape.Length; i++)
            {
                var key = (tape[i], width >= 2 ? tape[i+1] : null,
                    width >= 3 ? tape[i+2] : null, width >= 4 ? tape[i+3] : null);
                if (last.TryGetValue(key, out int j) && i-j >= 2 &&
                    Enumerable.Range(0, width).All(k => Forced(i+k) == Forced(j+k)))
                    cuts.Add((j, i));
                last[key] = i;
            }
        }
        foreach (var (start, end) in cuts.OrderDescending())
        {
            var current = Tape(best);
            if (end <= current.Length) Raw([.. current[..start], .. current[end..]]);
        }
    }

    void Chunks()
    {
        var tape = Tape(best);
        int n = tape.Length;
        for (int k = 5; k > 0; k--)
            for (int i = 0; i + k <= n; i++) Raw([.. tape[..i], .. tape[(i + k)..]]);
        for (int k = Math.Min(8, n - 1); k > 0; k--)
            for (int i = n - k - 1; i >= 0; i--)
            {
                object[] shorter = [.. tape[..i], .. tape[(i + k)..]];
                Raw(shorter);
                if (i == 0 || Numeric(tape[i - 1]).IsZero) continue;
                shorter[i - 1] = tape[i - 1] is bool ? false : Numeric(tape[i - 1]) - 1;
                Raw(shorter);
            }
        RepeatCuts(tape);
        tape = Tape(best);
        for (int k = tape.Length; k > 0; k /= 2)
            for (int i = 0; i + k <= tape.Length;)
            {
                if (Numeric(tape[i]).IsZero) { i++; continue; }
                object[] zeroed = [.. tape];
                for (int j = i; j < i + k; j++) zeroed[j] = j % 2 == 0 ? false : I.Zero;
                bool forced = i+k == tape.Length && best.Length == limit;
                for (int j = 0; j < minimum; j++) forced |= i <= 2*j && 2*j < i+k;
                if (!forced) Raw(zeroed);
                i += k;
            }
    }

    void Coordinated()
    {
        int n = best.Length;
        bool Two(int i, I x, int j, I y)
        {
            var xs = best.ToArray();
            xs[i] = x;
            xs[j] = y;
            return Attempt(xs);
        }

        Repeat(() =>
        {
            for (int gap = 1; gap < Math.Min(n, 8); gap++)
            for (int i = n-gap-1; i >= 0; i--)
            {
                int j = i+gap;
                I total = best[i]+best[j], left = 0, right = best[i];
                if (total <= high && Two(i, 0, j, total)) continue;
                while (right-left > 1)
                {
                    I mid = (left+right)/2;
                    if (total-mid <= high && Two(i, mid, j, total-mid)) right = mid;
                    else left = mid;
                }
            }
        });
        for (int i = 0; i < n; i++)
        for (int j = i+1; j < Math.Min(n, i+4); j++)
        {
            I x = best[i], y = best[j];
            Scalar.Search(k => k <= x && k <= y && Two(i, x-k, j, y-k));
        }
        if (n < limit && Attempt(best[..^1])) return;

        // Odd gaps reach continuation bits, even gaps reach integers.
        for (int gap = Pair ? 2 : 1; gap <= (Pair ? 2 : 3); gap++)
        for (int i = 0; i < n; i++)
        {
            if (gap == 1 && Attempt(best[..i])) return;
            if (best[i].IsZero) continue;
            foreach (I v in new[] { I.Zero, best[i]-1 }.Distinct())
            {
                if (gap == 2)
                {
                    if (i+1 >= n) continue;
                    I b = best[i+1];
                    if (Pair) Two(i,v,i+1,b);
                    if (new[] {1,2,4}.Any(k => b+k <= high && Two(i,v,i+1,b+k))) continue;
                    for (int k = 1; k <= 128 && k <= high; k *= 2)
                    {
                        Two(i,v,i+1,k-1);
                        Two(i,v,i+1,k);
                    }
                    Two(i,v,i+1,high);
                }
                else
                {
                    var xs = best.ToArray();
                    xs[i] = v;
                    if (gap == 1) Attempt(xs);
                    int length = i+(gap+1)/2;
                    if (length < n && Attempt(xs[..length])) return;
                    if (length == n && n < limit)
                        for (int k = 0; k < 3; k++) Raw([.. Tape(xs)[..^1], true]);
                }
            }
        }
    }

    void Redistribute()
    {
        if (best.Length >= 2 && best.Aggregate(I.Zero, (x,y) => x+y) > high)
        {
            Coordinated();
            return;
        }
        Repeat(() =>
        {
            for (int gap = 1; gap < Math.Min(8, best.Length); gap++)
                for (int i = best.Length-gap-1; i >= 0; i--)
                {
                    I[] xs = [.. best];
                    xs[i+gap] += xs[i];
                    xs[i] = I.Zero;
                    Attempt(xs);
                }
        });
        if (best.Length > 1 && best.Length < limit) Attempt(best[..^1]);
        for (int i = 1; i < best.Length; i++) Attempt(best[..i]);
        foreach (I target in new[] { I.Zero, best[^1] - 1 }.Distinct())
        {
            if (target < 0) continue;
            I[] lowered = [.. best[..^1], target];
            Attempt(lowered);
            if (best.Length < limit) for (int k = 0; k < 3; k++) Raw([.. Tape(lowered)[..^1], true]);
        }
    }

    void Probe()
    {
        for (int i = 0; i < best.Length; i++)
        {
            Replace(i, best[i] + 1, Mode.Probe);
            Replace(i, high, Mode.Probe);
        }
        if (best.Length > 0 && best.Length < limit)
        {
            var r = stream.Spawn().Parameters();
            List<I> xs = [.. best];
            double p = 1 - 1 / (2 + Math.Min(5, (limit-minimum) / 2.0));
            ulong cutoff = (ulong)Math.Clamp((int)(256 * (1 - p)), 1, 255);
            while (true)
            {
                xs.Add(r.Integer(0, high));
                if (xs.Count == limit || (r.Word() & 255) < cutoff)
                {
                    Attempt(xs.ToArray(), Mode.Continuation);
                    break;
                }
                if (xs.Count == best.Length + 8)
                {
                    var prefix = Tape(xs.ToArray());
                    prefix[^1] = true;
                    evaluate(prefix, false, true);
                    break;
                }
            }
        }
        for (int i = 0; i < best.Length; i++)
            for (int d = 1; d <= 5; d++)
            {
                Replace(i, best[i] + d, Mode.Inspect);
                Replace(i, best[i] - d, Mode.Inspect);
            }
    }

    public object[] Run()
    {
        for (int i = 0; i < best.Length; i++) if (best[i] <= 10) Replace(i, 0, Mode.Inspect);
        if (Pair) Attempt([0,0]);
        bool early = false, afterDelete = false, groupsFirst = false;
        Repeat(() =>
        {
            var start = best;
            if (early) Binary();
            if (Pair) Duplicates();
            else if (groupsFirst)
            {
                Duplicates();
                DeleteSpans();
                if (best.Length < start.Length) groupsFirst = false;
            }
            else
            {
                DeleteSpans();
                var beforeGroups = best;
                Duplicates();
                groupsFirst = start.Length == best.Length && beforeGroups != best;
            }
            if (afterDelete) Binary();
            if (minimum > 0) Attempt(new I[minimum]);
            void Zero() { for (int i = 0; i < best.Length; i++) Replace(i, 0); }
            if (Pair) Zero(); else Repeat(Zero);
            if (Pair)
            {
                if (Attempt(best.Order().ToArray())) { Replace(0,0); Replace(1,0); }
                I tail = best[1];
                if (improvements < 500 && !seen.Values.Any(entry => entry.Values[0] == tail))
                    for (int i = 0; i < 2; i++) evaluate([tail], false, true);
            }
            else if (best.Length > 1) { Attempt(best.Order().ToArray()); Chunks(); }
            var before = best;
            if (!early && !afterDelete) Binary();
            afterDelete = minimum > 1 && best.Length == minimum && start.Length > minimum && before != best;
            early = start.Length == best.Length && best.Length > 1 && before != best;
            Repeat(() =>
            {
                for (int i = 0; i < best.Length; i++)
                {
                    I a = 0, b = best[i];
                    while (b - a > 1)
                    {
                        I mid = (a + b) / 2;
                        if (Replace(i, mid)) b = mid; else a = mid;
                    }
                }
            });
            Offset();
            if (Pair) Coordinated();
            else if (best.Length > 0) Redistribute();
            Probe();
        });
        return Tape(best);
    }
}
