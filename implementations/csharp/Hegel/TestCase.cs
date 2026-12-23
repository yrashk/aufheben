using I = System.Numerics.BigInteger;
namespace Hegel;

public class HegelException(string message) : Exception(message);
public sealed class DidNotReproduceException(string message) : HegelException(message);
internal sealed class Rejected : Exception;
internal sealed class Interrupted : Exception;
internal record Node(string type, object value, bool was_forced, object constraints);
internal record Bounds(I min_value, I max_value, int shrink_towards = 0, object? weights = null);

public sealed partial class TestCase
{
    readonly Stream64? rng;
    readonly object[] prefix;
    readonly bool strict, replay;
    readonly Dictionary<string, List<(int Start, int End)>> spans = [];
    internal readonly List<Node> Nodes = [];
    internal readonly Dictionary<string, object?> Draws = [];
    readonly Dictionary<int,TestCase> children = [];
    readonly List<object[]> childSpans = [];
    readonly TestCase? parent;
    internal int Depth => parent is null ? 0 : 1 + parent.Depth;
    internal TestCase? OnlyChild => Nodes.Count == 1 ? children.GetValueOrDefault(0) : null;
    internal object[] Values => Nodes.Select((node, i) => children.TryGetValue(i, out var child)
        ? new Blob.CloneRecord(child.Values) : node.value).ToArray();

    // A child owns its cursor, yet its observations appear in the original
    // clone slot and its public draws are reported in callback order.
    public TestCase Clone()
    {
        Check();
        if (Depth >= 100) throw new HegelException("Clone depth exceeded");
        var record = Nodes.Count < prefix.Length ? prefix[Nodes.Count] as Blob.CloneRecord : null;
        if (strict && record == null) throw new DidNotReproduceException("Expected child stream");
        var child = new TestCase(rng?.Child(), record?.Children, this);
        children[Nodes.Count] = child;
        Nodes.Add(new("clone", child.Nodes, false, new { spans = child.childSpans }));
        return child;
    }
    internal bool Closed;
    internal int ListMinimum, ListLimit;
    internal TestCase(Stream64? rng, object[]? prefix, TestCase? parent = null, bool replay = false)
    {
        this.rng = parent == null ? rng?.Parameters() : rng;
        this.parent = parent;
        this.replay = parent?.replay ?? replay;
        if (parent != null) Draws = parent.Draws;
        strict = prefix != null && rng == null;
        this.prefix = prefix ?? [];
    }
    void Check() { parent?.Check(); if (Closed) throw new HegelException("Test case is closed"); }
    public T Draw<T>(Generator<T> generator, string? label = null)
    {
        Check();
        T x = generator.Generate(this);
        string name = label ?? $"draw_{Draws.Count + 1}";
        if (Draws.ContainsKey(name)) name += $"_{Draws.Count + 1}";
        Draws.Add(name, x);
        return x;
    }
    public void Assume(bool condition) { Check(); if (!condition) Reject(); }
    public void Reject() { Check(); throw new Rejected(); }
    internal T Span<T>(string label, Func<T> body)
    {
        if (!spans.TryGetValue(label, out var group)) spans[label] = group = [];
        int slot = group.Count, start = Nodes.Count;
        group.Add(default);
        string? tag = parent == null ? null : label switch
        {
            "integer" => "12151622342271564127", "int" => "4292566895643532246",
            "boolean" => "11831254163728645249", "bool" => "14264759746430117512",
            _ => null
        };
        int childSlot = childSpans.Count;
        if (tag != null) childSpans.Add([tag, start, start, false]);
        try { return body(); }
        finally
        {
            group[slot] = (start, Nodes.Count);
            if (tag != null) childSpans[childSlot][2] = Nodes.Count;
        }
    }

    internal I Integer(I lo, I hi, bool dependent = false) => Span("int", () => RawInteger(lo,hi,dependent));

    internal I RawInteger(I lo, I hi, bool dependent = false)
    {
        if (lo > hi) throw new HegelException("Empty integer interval");
        I center = I.Clamp(0, lo, hi), value;
        if (Nodes.Count < prefix.Length)
        {
            if (prefix[Nodes.Count] is I n && lo <= n && n <= hi) value = n;
            else if (strict) throw new DidNotReproduceException("Invalid integer");
            else value = dependent ? center : center < hi ? center + 1 : I.Max(lo, center - 1);
        }
        else if (strict) throw new DidNotReproduceException("Truncated choices");
        else value = rng?.Integer(lo, hi) ?? center;
        Nodes.Add(new("integer", value, false, new Bounds(lo, hi)));
        return value;
    }

    internal bool Boolean(double p, bool? forced = null, bool collection = false)
    {
        if (!(p >= 0 && p <= 1)) throw new HegelException("Invalid probability");
        bool value;
        // Explicit replay reconstructs forced decisions even on a truncated tape.
        // Shrink trials still require the proposed slot to be present and valid.
        if (strict && !(replay && forced.HasValue) &&
            (Nodes.Count >= prefix.Length || prefix[Nodes.Count] is not bool b || (forced != null && forced != b)))
            throw new DidNotReproduceException("Invalid Boolean");
        if (forced.HasValue) value = forced.Value;
        else if (Nodes.Count < prefix.Length) value = prefix[Nodes.Count] is not false;
        else if (rng == null) value = false;
        else if (collection) value = (rng.Word() & 255) >= (ulong)Math.Clamp((int)(256 * (1 - p)), 1, 255);
        else value = rng.Word() < (ulong)Math.ScaleB(p, 64);
        Nodes.Add(new("boolean", value, forced.HasValue, new { p }));
        return value;
    }
    internal bool More(int min, int max, int size, bool stop = false)
    {
        if (min == max) return size < min;
        double p = 1 - 1 / (2 + Math.Min(Math.Max(min, 5), (max - min) / 2.0));
        return Boolean(p, stop || size >= max ? false : size < min ? true : null, true);
    }

    internal IEnumerable<object[]> Proposals(Stream64 stream, HashSet<string> seen)
    {
        var groups = spans.Values.Select(g => g.Distinct().Order().ToArray()).Where(g => g.Length > 1).ToArray();
        if (groups.Length == 0) yield break;
        object[] xs = Values;
        for (int k = 0; k < 5; k++)
        {
            var group = groups[stream.Index(groups.Length)];
            int i = stream.Index(group.Length), j = stream.Index(group.Length - 1);
            if (j >= i) j++;
            var (a, b) = group[Math.Min(i, j)];
            var (c, d) = group[Math.Max(i, j)];
            if (a == b || c == d || !Equals(Nodes[a].constraints, Nodes[c].constraints)) continue;
            object[] result;
            if (d <= b) result = [.. xs[..c], .. xs[a..]];
            else
            {
                var src = stream.Word() >> 63 != 0 ? xs[a..b] : xs[c..d];
                result = [.. xs[..a], .. src, .. xs[b..c], .. src, .. xs[d..]];
            }
            if (!seen.Contains(Blob.Encode(result))) yield return result;
        }
    }
}
