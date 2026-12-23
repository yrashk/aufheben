# Read reference runs produced by the Python oracle. No fixtures in check().
using Aufheben, JSON
count = 0
packets = 0
for line in eachline()
    request = JSON.parse(line)
    p, expected = request["program"], request["run"]
    if p["kind"] == "counted-sum"
        packet = chain(integers(0, p["hi"])) do n
            tuples(ntuple(_ -> integers(0, p["hi"]), n)...)
        end
        observed = Tuple[]
        quiet = xs -> (push!(observed, xs); all(iszero, xs))
        for replay in (nothing, expected["result"]["blob"])
            try
                check(quiet, packet; seed=request["seed"], cases=1, shrink=true, reproduce=replay)
                error("expected a noisy packet")
            catch err
                err isa PropertyFailure || rethrow()
                @assert err.blob == expected["result"]["blob"]
                @assert err.value == (1,)
            end
        end
        @assert first(observed) == Tuple(first(expected["trace"])["draws"][2:end])
        @assert (0,) in observed
        try
            check(xs -> sum(xs; init=0) < 2, packet; reproduce=expected["result"]["blob"])
            error("changed predicate should pass")
        catch err
            err isa ArgumentError && err.msg == "failure did not reproduce" || rethrow()
        end
        global packets += 1
        continue
    end
    inputs = Int[]
    property(x) = (push!(inputs, x); x < p["fail_at"])
    g = integers(p["lo"], p["hi"])
    try
        check(property, g; seed=request["seed"], cases=request["budget"], shrink=true)
        error("expected a counterexample")
    catch err
        err isa PropertyFailure || rethrow()
        @assert inputs == [only(event["draws"]) for event in expected["trace"]]
        @assert err.blob == expected["result"]["blob"]
        @assert err.value == only(expected["result"]["draws"])
    end
    global count += 1
end
@assert count > 0
println(count, " scalar callback traces matched")
println(packets, " packet witnesses and replays matched")
