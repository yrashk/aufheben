using Aufheben

# A packet starts with the number of readings that follow.
packet = chain(integers(0, 10)) do n
    tuples(ntuple(_ -> integers(0, 10), n)...)
end

for shrink in (false, true)
    try
        # Keep the seed fixed so both searches start with the same packet.
        check(isempty, packet; seed=275, cases=1, shrink)
        error("expected a nonempty packet")
    catch failure
        failure isa PropertyFailure || rethrow()
        println(failure.value, "  ", failure.blob)
    end
end
