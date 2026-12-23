using System.Runtime.ExceptionServices;
using I = System.Numerics.BigInteger;
namespace Hegel;

public enum RunStatus { Passed, Failed, Error }
[Flags] public enum HealthCheck { None = 0, FilterTooMuch = 1 }
public sealed record Settings
{
    readonly long count = 100;
    public long TestCases { get => count; init => count = value > 0 ? value : throw new ArgumentOutOfRangeException(nameof(TestCases)); }
    public bool Shrink { get; init; } = true;
    public ulong? Seed { get; init; }
    public HealthCheck SuppressHealthCheck { get; init; }
    public IReadOnlyList<string> ReproduceFailure { get; init; } = [];
}
public sealed record Failure(Exception Exception, string ReproduceBlob, IReadOnlyDictionary<string, object?> Draws);
public sealed record RunReport(RunStatus Status, IReadOnlyList<Failure> Failures, string? Error = null)
{
    public bool Passed => Status == RunStatus.Passed;
    public bool HealthCheckFailed => Error == "filter_too_much";
    public void ThrowIfFailed()
    {
        if (Error != null) throw new HegelException(Error);
        if (Failures.Count != 0) ExceptionDispatchInfo.Capture(Failures[0].Exception).Throw();
    }
}

public static class Property
{
    public static RunReport Run(Action<TestCase> body, Settings? settings = null) =>
        new Engine(body, settings ?? new()).Run();

    public static RunReport Test(Action<TestCase> body, Settings? settings = null)
    {
        var report = Run(body, settings);
        report.ThrowIfFailed();
        return report;
    }
}

internal record Outcome(TestCase Case, string Verdict, Exception? Error);
internal sealed class Engine(Action<TestCase> body, Settings settings, Action<Outcome, string, bool?>? observe = null)
{
    readonly Stream64 stream = Stream64.Seed(settings.Seed ?? BitConverter.ToUInt64(System.Security.Cryptography.RandomNumberGenerator.GetBytes(8)));
    Outcome Invoke(Stream64? rng, object[]? tape, bool partial = false, bool replay = false)
    {
        var tc = new TestCase(rng, tape, replay: replay);
        try { body(tc); return new(tc, "pass", null); }
        catch (Rejected) { return new(tc, "reject", null); }
        catch (Interrupted) { return new(tc, "interrupted", null); }
        catch (DidNotReproduceException) when (partial) { return new(tc, "interrupted", null); }
        catch (HegelException) { throw; }
        catch (Exception ex) { return new(tc, "fail", ex); }
        finally
        {
            tc.Closed = true;
            if (!replay && rng == null && tape != null && tc.Nodes.Count != tape.Length)
                throw new DidNotReproduceException("Unused choices");
        }
    }

    RunReport Replay(string blob)
    {
        var result = Invoke(null, Blob.Decode(blob), replay: true);
        observe?.Invoke(result, "final", null);
        if (result.Error == null) throw new DidNotReproduceException("Failure did not reproduce");
        return new(RunStatus.Failed, [new Failure(result.Error, blob, result.Case.Draws)]);
    }

    RunReport Reduce(Outcome failure)
    {
        var tape = failure.Case.Values;
        bool pair = failure.Case.ListMinimum == 2 && failure.Case.ListLimit == 2 &&
            tape.Length == 2 && failure.Case.Nodes.All(n => n.constraints is Bounds b && b.min_value.IsZero);
        bool list = failure.Case.ListLimit > 0 && tape.Length >= 3 && tape.Length % 2 == 1 &&
            failure.Case.Nodes.Select((n, i) => i % 2 == 0 ? n.value is bool b && b == (i < tape.Length - 1) :
                n.constraints is Bounds bounds && bounds.min_value.IsZero).All(x => x);
        var counted = failure.Case.Counted;
        if (counted.HasValue && tape.Length != 1 + (int)(I)tape[0]) counted = null;
        var leaf = failure.Case;
        while (leaf.OnlyChild != null) leaf = leaf.OnlyChild;
        bool scalar = leaf.Nodes.Count == 1 && leaf.Nodes[0].value is I;
        bool childPair = ChildReducer.IsPair(leaf);
        bool siblings = ChildReducer.IsSiblings(failure.Case);
        if (!settings.Shrink || (tape.Any(x => x is Blob.CloneRecord) && !(scalar || childPair || siblings)))
        {
            for (int i = 0; i < 4; i++)
            {
                var check = Invoke(null, tape);
                observe?.Invoke(check, "unreported", null);
                if (check.Error == null) throw new DidNotReproduceException("Unstable failure");
            }
        }
        else if (settings.Shrink && (counted.HasValue || pair || list || scalar || childPair || siblings))
        {
            for (int i = 0; i < 5; i++)
            {
                var check = Invoke(null, tape);
                observe?.Invoke(check, "unreported", null);
                if (check.Error == null) throw new DidNotReproduceException("Unstable failure");
            }

            bool Evaluate(object[] choices, bool eligible, bool partial)
            {
                var candidate = Invoke(null, choices, partial);
                bool fails = candidate.Error?.GetType() == failure.Error!.GetType();
                observe?.Invoke(candidate, "shrink", eligible && fails);
                return fails;
            }
            if (siblings) return Replay(Blob.Encode(ChildReducer.Siblings(failure.Case, Evaluate)));
            if (childPair) return Replay(Blob.Encode(ChildReducer.Pair(leaf, Evaluate)));
            var bounds = (Bounds)leaf.Nodes[list ? 1 : 0].constraints;
            if (counted is { } config)
                tape = new CountedReducer(tape.Select(x => (int)(I)x).ToArray(), config.Maximum,
                    config.Sized, stream, Evaluate).Run();
            else if (pair || list)
                tape = new ListReducer(tape.OfType<I>().ToArray(), failure.Case.ListMinimum, failure.Case.ListLimit, bounds.max_value, stream, Evaluate).Run();
            else
            {
                I initial = (I)leaf.Nodes[0].value;
                int depth = leaf.Depth;
                bool coarse = depth == 0 && bounds.min_value == 0 && initial <= 10;
                I best = Scalar.Reduce(initial, bounds, (x, eligible) =>
                    Evaluate(ChildReducer.Wrap(depth, [x]), eligible && !(coarse && x == 0), false),
                    depth, level => Evaluate(ChildReducer.Wrap(level, []), false, true));
                tape = ChildReducer.Wrap(depth, [best]);
            }
        }
        return Replay(Blob.Encode(tape));
    }

    public RunReport Run()
    {
        if (settings.ReproduceFailure.Count == 1) return Replay(settings.ReproduceFailure[0]);
        if (settings.ReproduceFailure.Count > 1) throw new NotSupportedException("Multiple replay");
        long valid = 0, invalid = 0;
        HashSet<string> seen = [];
        IEnumerator<object[]>? pending = null;
        while (valid < settings.TestCases)
        {
            var prefix = pending?.MoveNext() == true ? pending.Current : null;
            var rng = valid + invalid == 0 && settings.TestCases > 1 ? null : stream.Spawn();
            var outcome = Invoke(rng, prefix);
            var tc = outcome.Case;
            observe?.Invoke(outcome, "generate", null);
            seen.Add(Blob.Encode(tc.Values));
            if (outcome.Error != null) return Reduce(outcome);
            if (outcome.Verdict == "pass")
            {
                valid++;
                if (prefix == null && valid >= 10) pending = tc.Proposals(stream, seen).GetEnumerator();
            }
            else
            {
                invalid++;
                if (valid < 10 && invalid >= 50 && !settings.SuppressHealthCheck.HasFlag(HealthCheck.FilterTooMuch))
                    return new(RunStatus.Error, [], "filter_too_much");
                if (invalid > 458 + 100 * valid) break;
            }
            if (tc.Nodes.Count == 0) break;
        }
        return valid == 0 ? new(RunStatus.Error, [], "unsatisfiable") : new(RunStatus.Passed, []);
    }
}
