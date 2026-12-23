# Read reference runs produced by the Python oracle. No fixtures in check().
using Aufheben, JSON
count = 0
for line in eachline()
    request = JSON.parse(line)
    p, expected = request["program"], request["run"]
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
println(count, " callback searches matched")
