using Aufheben

packet = chain(integers(0, 2)) do n
    # When the reducer changes n, build exactly that many new draws.
    tuples(ntuple(_ -> integers(0, 2), n)...)
end
quiet(xs) = all(iszero, xs)

function diagnose()
    try
        check(quiet, packet; seed=7, cases=1, shrink=true)
    catch failure
        failure isa PropertyFailure || rethrow()
        println("Smallest found ", failure.value)
        return
    end
    println("Passed")
end

println("First packet ", sample(packet; seed=7))
diagnose()
