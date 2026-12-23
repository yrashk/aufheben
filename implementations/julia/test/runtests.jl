using Aufheben, JSON, Test
const A = Aufheben

function exact(a,b)
    if a isa AbstractDict
        return b isa AbstractDict && keys(a) == keys(b) && all(exact(a[k],b[k]) for k in keys(a))
    elseif a isa AbstractVector
        return b isa AbstractVector && length(a) == length(b) && all(exact(a[i],b[i]) for i in eachindex(a))
    end
    a === b
end

@testset "Seven-bit DEFLATE header" begin
    # A 31-item reduction of seed 713414 still needs a shorter code.
    values = [-63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769,
              2983, -8, 12456, 27038, -2876, -371, 6469, 2019, -407,
              -29, -20379, -24741, 335, -981, -32768, 20419, -571,
              17403, 8989, -3263]
    saved = "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH" *
            "/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf" *
            "4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="
    @test A.blob(values) == saved
    @test A.choices(saved) == values
end

@testset "Portable programs" begin
    matched = calls = blobs = 0
    for (dir,_,files) in walkdir(joinpath(@__DIR__,"../../../fixtures"))
        for file in files
            endswith(file,".json") || continue
            corpus = A.decode(JSON.parse(read(joinpath(dir,file),String)))
            @test corpus["schema"] in (2,"oracle-values-1")
            @test !isempty(corpus["runs"])
            for run in corpus["runs"]
                p = run["program"]
                budget = get(run,"budget",corpus["settings"]["test_cases"])
                out = A.runprogram(p,run["seed"],budget)
                for k in ("trace","result")
                    @test exact(out[k],run[k])
                end
                matched += 1
                calls += length(out["trace"])
                if run["result"]["status"] == "fail"
                    encoded = run["result"]["blob"]
                    @test exact(A.replay(p,encoded),last(run["trace"]))
                    @test A.blob(A.choices(encoded)) == encoded
                    blobs += 1
                end
            end
        end
    end
    @test matched > 0 && blobs > 0
    @info "Verified" matched calls blobs
end

@testset "Native properties" begin
    check(integers(),cases=1024) do n
        A.decode(A.encode(n)) === n && only(A.choices(A.blob([n]))) === n
    end
    check(x->0 <= x <= 10000, map(x->x*x,integers(-100,100)))
    @test sample(booleans(1)) && !sample(booleans(0))
    @test_throws PropertyFailure check(!iszero,integers())
    @test !exact([false],[0])
    p = A.Object("kind"=>"integer","lo"=>0,"hi"=>10,"fail_at"=>5)
    for xs in ([false],[11])
        @test_throws ArgumentError A.replay(p,A.blob(xs))
    end
end

@testset "Unused text preserves non-scalar words" begin
    firstdraw = A.Object("kind"=>"boolean")
    both = A.Object("kind"=>"tuple","parts"=>[firstdraw,
        A.Object("kind"=>"text","minimum"=>1,"maximum"=>1,"alphabet"=>"a")])
    prefix = hex2bytes("000200000001010401000000")
    for cp in ["00d80000","00001100","ffffffff"]
        encoded = A.base64encode(vcat(prefix,hex2bytes(cp)))
        tape = A.choices(encoded)
        @test A.choices(A.blob(tape))[2].data == tape[2].data
        @test A.replay(firstdraw,encoded)["draws"] == [true]
        @test_throws ArgumentError A.replay(both,encoded)
    end
    @test_throws ArgumentError A.choices(A.base64encode(vcat(prefix,zeros(UInt8,3))))
end

@testset "Strings and bytes" begin
    check(x->isvalid(x) && 3 <= length(x) <= 12, text(3,12))
    check(x->length(x) == 5, binary(5,5))
    @test_throws ArgumentError text(-1,2)
end

@testset "Floating-point widths" begin
    for width in (32,64)
        check(floats(-1,1,width=width)) do x
            -1 <= x <= 1 && (width == 64 || Float64(Float32(x)) == x)
        end
    end
    @test_throws ArgumentError floats(1,-1)
end

@testset "Unsigned windows" begin
    check(integers(UInt64(1)<<63,typemax(UInt64))) do x
        (UInt64(1)<<63) <= x <= typemax(UInt64) && A.decode(A.encode(x)) == x
    end
    @test sample(integers(typemax(UInt64),typemax(UInt64))) == typemax(UInt64)
end

@testset "Unsigned dependent mutation" begin
    a = Int128(1) << 63
    p = A.Object("kind"=>"dependent","lo"=>a,"hi"=>a+1)
    for budget in (1,11)
        trace = A.runprogram(p,8783901038519388651,budget)["trace"]
        @test exact(trace[end]["draws"],[budget == 1 ? a+1 : a, a+1, a+1])
    end
end

@testset "compressed pair" begin
    tape = Any[true,2,true,2,false]
    encoded = "AXicY2VgYGBkZOBiBNJMCAYDAAH9ACU="
    @test A.blob(tape) == encoded
    @test A.choices(encoded) == tape
end

@testset "Scalar filters" begin
    check(==("\0"), characters(max_codepoint=0))
    check(x->x in ("a","😀"), characters(min_codepoint=97,max_codepoint=98,
          include_characters="😀",exclude_characters="b"))
    @test_throws ArgumentError characters(include_characters="a",exclude_characters="a")
    @test_throws ArgumentError characters(codec="ascii",include_characters="😀")
end

@testset "Mixed failure replay" begin
    function failure(g; kwargs...)
        try
            check(_->false,g; kwargs...)
        catch e
            e isa PropertyFailure || rethrow()
            return e
        end
        error("missing failure")
    end
    # libhegel 0.53.8, properties/reports/mixed-replay.json
    for (n,tape) in [(1,"AAMAAAACAAAAAAAA8D8DAQAAAAAEAQAAAEL2AQA="),
                     (32,"AXicxcoxDQAwCADBb6mQOiHBvxgmZgIGGLnktxfg0lzlM3s1WZzVEvEfKJw=")]
        g = tuples(floats(0.5,1.5,width=32),binary(n,n),text(n,n))
        err = failure(g,reproduce=tape)
        @test err.value == (1.0,zeros(UInt8,n),repeat("🙂",n))
        @test A.choices(err.blob) == A.choices(tape)
        @test_throws ArgumentError check(_->true,g,reproduce=tape)
        @test_throws ArgumentError failure(tuples(g,booleans()),reproduce=tape)
        @test failure(floats(),reproduce=tape).value == 1.0
        @test_throws ArgumentError failure(tuples(floats(),binary(n+1,n+1),text()),reproduce=tape)
    end
    for bits in (0x8000000000000000,0xfff8123456789abc,0x7ff0000000000000)
        tape = A.blob(Any[A.tagged(A.frombits(bits))])
        @test A.bits(failure(floats(),reproduce=tape).value) == bits
    end
    for k in (63,64,127,128,129,511,1024)
        edge = big(1)<<k
        check(x->-edge<=x<=edge,integers(-edge,edge),seed=k,cases=100)
        g = tuples(integers(-edge,edge),booleans(),floats(),binary(),text())
        original = failure(g,cases=1,seed=k)
        reproduced = failure(g,reproduce=original.blob)
        @test isequal(original.value,reproduced.value)
        @test original.blob == reproduced.blob
    end
end

@testset "Pair sorting does not promote deletion" begin
    p = A.Object("kind"=>"list","lo"=>0,"hi"=>9,"minimum"=>2,"maximum"=>2,"fail_at"=>7)
    trace = A.runprogram(p,8802065995614469676,3)["trace"]
    @test length(trace) == 37
    @test trace[34]["draws"] == [[0,1]]
    @test all(e -> e["verdict"] == "interrupted", trace[35:36])
    @test trace[end]["draws"] == [[0,7]]
end

@testset "Fixed pair shrink and replay" begin
    p = A.Object("kind"=>"list","lo"=>0,"hi"=>9,"minimum"=>2,"maximum"=>2,"fail_at"=>12)
    for seed in 1:16
        run = A.runprogram(p,seed,128)
        tape = run["result"]["blob"]
        @test A.choices(tape) == [3,9]
        @test A.replay(p,tape) == last(run["trace"])
        if seed == 1
            for probe in run["trace"][11:12]
                @test probe["verdict"] == "interrupted"
                @test length(probe["choice_nodes"]) == 1 && isempty(probe["draws"])
            end
        end
    end
end

@testset "Counted mutations and filtering" begin
    p = A.Object("kind"=>"counted","lo"=>0,"hi"=>2)
    trace = A.runprogram(p,4,11)["trace"]
    @test trace[end-1]["draws"] == [1,2]
    @test trace[end]["draws"] == [2,2,1]
    @test_throws ArgumentError A.replay(p,A.blob(Any[2,2]))
    p["hi"],p["sized"] = 30,true
    trace = A.runprogram(p,64,11)["trace"]
    @test trace[end]["draws"][1:3] == [28,1,0]
    p["multiple_of"] = 3
    check(integers(1,32),seed=48,cases=32) do hi
        p["hi"] = hi
        all(A.runprogram(p,hi,12)["trace"]) do e
            n = first(e["draws"])
            length(e["draws"]) == n+1 &&
                all(x -> 0 <= x <= hi ÷ max(1,n),e["draws"][2:end]) &&
                e["verdict"] == (n % 3 == 0 ? "pass" : "reject")
        end
    end
end

@testset "Empty counted minima" begin
    for hi in (16,17)
        p = A.Object("kind"=>"counted","lo"=>0,"hi"=>hi,"fail_at"=>0)
        out = A.runprogram(p,0,1)
        @test out["result"]["draws"] == [0]
        @test A.replay(p,out["result"]["blob"]) == last(out["trace"])
        probes = filter(e -> e["phase"] == "shrink" && e["draws"][1] == hi, out["trace"])
        @test length(probes) == 2
        @test probes[1]["draws"] != probes[2]["draws"]
        @test all(e -> length(e["choice_nodes"]) == 17 &&
                  e["verdict"] == (hi == 16 ? "fail" : "interrupted"), probes)
    end
end

@testset "Count-dependent element bounds" begin
    for sized in (true,false)
        p = A.Object("kind"=>"counted","lo"=>0,"hi"=>2,"fail_at"=>1,"sized"=>sized)
        out = A.runprogram(p,510982787,32)
        @test out["result"]["draws"] == [1,0]
        @test A.replay(p,out["result"]["blob"]) == last(out["trace"])
        @test length(out["trace"]) == (sized ? 73 : 13)
        @test count(e -> e["verdict"] == "interrupted",out["trace"]) == (sized ? 60 : 0)
    end
end

@testset "Passing count continuations" begin
    p = A.Object("kind"=>"counted","lo"=>0,"hi"=>4,"fail_at"=>2)
    out = A.runprogram(p,0,32)
    @test out["result"]["draws"] == [2,0,0]
    @test A.replay(p,out["result"]["blob"]) == last(out["trace"])
    @test length(out["trace"]) == 29
    @test [e["draws"] for e in out["trace"][9:13]] == [[1,1],[1,1],[1,3],[1,3],[2,1,0]]
end

@testset "Count filter precedes threshold" begin
    p = A.Object("kind"=>"counted","lo"=>0,"hi"=>2,"fail_at"=>1,"multiple_of"=>2)
    out = A.runprogram(p,0,1)
    @test length(out["trace"]) == 17
    @test out["result"]["draws"] == [2,0,0]
    @test A.replay(p,out["result"]["blob"]) == last(out["trace"])
    @test A.runprogram(merge(p,A.Object("fail_through"=>1)),0,1)["result"]["status"] == "pass"
    three = merge(p,A.Object("hi"=>3,"multiple_of"=>3,"fail_at"=>2))
    out = A.runprogram(three,0,1)
    @test length(out["trace"]) == 31
    @test out["result"]["draws"] == [3,0,0,0]
    @test A.replay(three,out["result"]["blob"]) == last(out["trace"])
    for (hi,calls,fours) in ((8,309,0),(9,386,60))
        wide = A.Object("kind"=>"counted","lo"=>0,"hi"=>hi,"fail_at"=>3,"sized"=>true)
        out = A.runprogram(wide,0,32)
        @test length(out["trace"]) == calls
        @test out["result"]["draws"] == [3,0,0,0]
        @test A.replay(wide,out["result"]["blob"]) == last(out["trace"])
        @test count(e -> e["verdict"] == "interrupted" && first(e["draws"]) == 4,out["trace"]) == fours
    end
    for (minimum,calls) in ((4,120),(5,127),(6,134))
        p = A.Object("kind"=>"counted","lo"=>0,"hi"=>9,"fail_at"=>minimum)
        out = A.runprogram(p,0,32)
        @test length(out["trace"]) == calls
        @test out["result"]["draws"] == [minimum;zeros(Int,minimum)]
        @test A.replay(p,out["result"]["blob"]) == last(out["trace"])
    end
    for (minimum,calls) in ((7,146),(8,149),(9,167),(10,182))
        p = A.Object("kind"=>"counted","lo"=>0,"hi"=>10,"fail_at"=>minimum)
        out = A.runprogram(p,1,32)
        @test length(out["trace"]) == calls
        @test out["result"]["draws"] == [minimum;zeros(Int,minimum)]
        @test A.replay(p,out["result"]["blob"]) == last(out["trace"])
    end
    @test_throws ArgumentError A.runprogram(merge(three,A.Object("hi"=>11,"multiple_of"=>11)),16,1)
end

@testset "Short replay block boundary" begin
    for (n,expected) in [(5,"AXicY2MAAi5GIMEKoRjwUQAH/wBO"),
                         (6,"AXicjcWxCQAADAJB00Rw/4EVXMAv/oiky75gwArCAFs=")]
        tape = vcat(n,zeros(Int,n))
        @test A.blob(tape) == expected
        @test A.choices(expected) == tape
    end
    # A different compression stream can replay the same seven choices.
    @test A.choices("AXicY2cAAi5GIMEGoRiIoAAKwgBb") == vcat(6,zeros(Int,6))
end

@testset "Cloned streams" begin
    # A strict tape checks child shape and constraints recursively.
    g = cloned(cloned(tuples(integers(1,10),booleans())))
    check(integers(0,2^30);seed=73,cases=128) do seed
        failure = try
            check(_->false,g;seed,cases=1)
        catch err
            err isa PropertyFailure || rethrow()
            err
        end
        failure.value == sample(g;seed) || return false
        again = first(A.replayfailure(_->false,g,failure.blob,seed))
        again.value == failure.value && again.blob == failure.blob
    end
    wrong = A.blob([A.CloneRecord(Any[false])])
    @test_throws ArgumentError check(_->false,cloned(integers()),reproduce=wrong)
    @test_throws ArgumentError check(_->false,cloned(booleans()),reproduce=A.blob(Any[1]))
    @test_throws ArgumentError check(_->false,cloned(integers(0,1)),
                                     reproduce=A.blob([A.CloneRecord(Any[2])]))
    p = A.Object("kind"=>"streams","lo"=>0,"hi"=>10,"fail_at"=>4,"shrink"=>true,
                 "steps"=>[["clone",0],["int",1],["int",1]])
    run = A.runprogram(p,1,1)
    trace = run["trace"]
    @test length(trace)==70
    @test trace[11]["draws"]==[6] && trace[11]["verdict"]=="interrupted"
    @test [s[2:end] for s in only(trace[11]["choice_nodes"])["constraints"]["spans"]] ==
          [[0,1,false],[0,1,false],[1,1,false],[1,1,false]]
    @test [e["draws"] for e in trace if get(e,"accepted",false)] == [[0,6],[0,4]]
    @test A.replay(p,run["result"]["blob"]) == last(trace)
    p["hi"] = 100
    p["steps"] = [["clone",0],["clone",0],["int",1],["int",2]]
    left = A.runprogram(p,1,1)
    reverse!(p["steps"],3,4)
    right = A.runprogram(p,1,1)
    @test left["result"]["blob"] == right["result"]["blob"]
    @test left["result"]["draws"] == [0,4]
    @test right["result"]["draws"] == [4,0]
    @test right["trace"][10]["draws"] == [14]
end

@testset "Shrink across the signed 128-bit boundary" begin
    edge = big(1)<<127
    for negative in (false,true)
        target = negative ? -edge-1 : edge
        p = A.Object("kind"=>"integer","lo"=>(negative ? -edge-258 : edge-3),
                     "hi"=>(negative ? -edge+2 : edge+257),
                     "fail_at"=>(negative ? -edge-258 : edge))
        negative && (p["fail_through"]=target)
        run = A.runprogram(p,1,64)
        @test run["result"]["draws"] == [target]
        blob = run["result"]["blob"]
        @test A.replay(p,blob) == last(run["trace"])
        p["fail_at"] = target+1
        @test A.replay(p,blob)["verdict"] == "pass"
    end
end

@testset "Repeated deletions of required elements" begin
    for threshold in 1:2
        p = A.Object("kind"=>"list","lo"=>0,"hi"=>2,"minimum"=>3,
                     "maximum"=>4,"fail_at"=>threshold)
        run = A.runprogram(p,1451875,1)
        @test run["result"]["draws"] == [[0,0,threshold]]
        @test exact(A.replay(p,run["result"]["blob"]),last(run["trace"]))
        for probe in run["trace"][37:39]
            @test probe["verdict"] == "interrupted"
            @test probe["accepted"] === false && isempty(probe["draws"])
            @test exact(Any[n["value"] for n in probe["choice_nodes"]],
                        Any[true,0,true,2,true])
        end
    end
end

@testset "Stable pass priorities after a deletion" begin
    p = A.Object("kind"=>"list","lo"=>0,"hi"=>3,"minimum"=>3,"maximum"=>5,"fail_at"=>9)
    run = A.runprogram(p,1451900,3)
    trace = run["trace"]
    @test length(trace) == 198
    @test trace[131]["accepted"] && trace[131]["draws"] == [[3,3,3]]
    @test [only(e["draws"]) for e in trace[132:137]] ==
          [[3,0,3],[3,1,3],[3,3,0],[3,3,1],[3,3,2],[1,1,1]]
    tape = run["result"]["blob"]
    @test exact(A.replay(p,tape),last(trace))
    p["fail_at"] = 10
    @test A.replay(p,tape)["verdict"] == "pass"
end

include("../worker.jl")

@testset "Worker exposes a passing list callback and only its consumed choices" begin
    p = A.Object("kind"=>"list","lo"=>0,"hi"=>3,"minimum"=>2,"maximum"=>2,"fail_at"=>5)
    original = A.blob(Any[2,3])
    longer = A.blob(Any[2,3,1])
    failure = replay_response(p,original)
    @test failure["event"]["verdict"] == "fail"
    p["fail_at"] = 6
    passing = replay_response(p,longer)
    @test exact(passing["event"],merge(failure["event"], A.Object("verdict"=>"pass")))
    @test passing["blob"] == original
    @test_throws ArgumentError replay_response(p,A.blob(Any[2,4]))
    @test_throws ArgumentError replay_response(p,A.blob(Any[2]))
    @test_throws ArgumentError replay_response(merge(p,A.Object("even_only"=>true)),original)
    @test_throws ArgumentError replay_response(delete!(p,"fail_at"),original)
    scalar = A.Object("kind"=>"integer","lo"=>0,"hi"=>3,"fail_at"=>3)
    result = replay_response(scalar,A.blob(Any[2,1]))
    @test result["event"]["verdict"] == "pass"
    @test result["blob"] == A.blob(Any[2])
    @test_throws ArgumentError replay_response(scalar,A.blob(Any[4]))
end

@testset "Tree replay follows a recorded retry" begin
    p = A.Object("kind"=>"tree", "depth"=>2, "leaves"=>11, "lo"=>-3, "hi"=>3)
    g = A.Generator(tc->A.draw!(tc,p))
    tape = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
    failure, nodes = A.replayfailure(_->false, g, tape, 0)
    @test failure.value == [3,0]
    @test length(nodes) == 11
    @test nodes[5]["value"] === true
end

@testset "IP and UUID fields replay exactly" begin
    maxword = (Int128(1)<<64)-1
    cases = [
        (ipv4(), Any[0,50,95,246,57], "50.95.246.57"),
        (ipv4(0xc0000200,24), Any[Int(0xc00002ff)], "192.0.2.255"),
        (ipv6(mixed=true), Any[0,1,23,0], "255.255.255.255"),
        (ipv6(), Any[1,18,(Int128(1)<<121)-1], "fd" * repeat("f",30)),
        (ipv6(), Any[0,maxword,maxword], repeat("f",32)),
        (uuids(version=4), Any[maxword,maxword], "ffffffffffff4fffbfffffffffffffff"),
        (uuids(allow_nil=true), Any[true], repeat("0",32)),
        (uuids(allow_nil=true), Any[false,0,0], repeat("0",31) * "1"),
    ]
    for (g,xs,expected) in cases
        blob = A.blob(xs)
        failure,nodes = A.replayfailure(!=(expected),g,blob,0)
        @test failure.value == expected
        @test exact([n["value"] for n in nodes], xs)
        @test failure.blob == blob
        @test_throws ArgumentError check(==(expected),g,reproduce=blob)
        @test_throws ArgumentError check(_->false,g,reproduce=A.blob(xs[1:end-1]))
    end
    @test_throws ArgumentError ipv4(0xc0000201,24)
    @test_throws ArgumentError uuids(version=4,allow_nil=true)
    for (g,xs) in [(ipv4(),Any[true,1,0]), (ipv6(),Any[1,20,0]),
                   (uuids(),Any[0,maxword+1]), (uuids(allow_nil=true),Any[1])]
        @test_throws ArgumentError check(_->false,g,reproduce=A.blob(xs))
    end
    check(x->startswith(x,"192.0.2."),ipv4(0xc0000200,24),seed=1452048)
    check(x->x[13]=='4' && x[17] in "89ab",uuids(version=4),seed=1452048)
end

@testset "1,024-byte body repeating ASCII A..K after 1,000 bytes" begin
    prefix = big"91020243411355680035258945"
    x = prefix + (prefix << 8000) + (big(1) << 8104)
    encoded = "AXic7dM5EQAwCATAY9LFVf7Pv5XU0GKBufWwApN/Akptfcy1z30gopjcc1ED/gcK"
    @test A.blob([x]) == encoded
    @test A.choices(encoded) == [x]
end
@testset "4,096-byte body repeating ASCII A..K after 4,050 bytes" begin
    prefix = big"91020243411355680035258945"
    x = prefix + (prefix << 32400) + (big(1) << 32680)
    encoded = "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
    @test A.blob([x]) == encoded
    @test A.choices(encoded) == [x]
end

@testset "300-byte block with a 258-byte match" begin
    expected = "AXic7cABEQAAAMHAOVH07yiCAl6AI24rL0sAKQ=="
    tape = [["bytes", A.base64encode(zeros(UInt8,291))]]
    @test A.blob(tape) == expected
    @test A.choices(expected) == tape
end

@testset "Changed child predicate keeps its passing callback" begin
    p = JSON.parse("""{"kind":"streams","steps":[["clone",0],["int",1],["int",1,0,1]],"lo":0,"hi":0,"shrink":true,"fail_at":0}""") |> A.decode
    saved = A.runprogram(p,0,1)["result"]["blob"]
    failing = replay_response(p,saved)
    p["fail_at"] = 1
    passing = replay_response(p,saved)
    @test passing["blob"] == saved
    @test exact(passing["event"],merge(failing["event"], A.Object("verdict"=>"pass")))
    @test_throws ArgumentError replay_response(delete!(p,"fail_at"),saved)
end

@testset "Forced and fair Boolean spans share copy positions" begin
    p = JSON.parse("""{"kind":"tuple","parts":[{"kind":"weighted","p":0.0},{"kind":"boolean"}]}""") |> A.decode
    result = A.runprogram(p,2,11)
    @test result["trace"][11]["draws"] == [[false,true]]
end

@testset "Two prices and a spare choice" begin
    tape = A.blob([2, 3, 4, 8])
    p = Dict{String,Any}("kind"=>"counted-sum", "lo"=>0, "hi"=>8, "sized"=>true, "fail_at"=>7)
    event = A.replay(p, tape)
    @test event["draws"] == [2, 3, 4]
    @test event["verdict"] == "fail"
    @test A.replay(merge(p, Dict("fail_at"=>8)), tape)["verdict"] == "pass"
    @test A.replay(merge(p, Dict("multiple_of"=>2)), tape)["verdict"] == "reject"
end

@testset "Keep the first failing packet" begin
    p = Dict{String,Any}("kind"=>"counted-sum", "lo"=>0, "hi"=>10, "shrink"=>false, "fail_at"=>13)
    run = A.runprogram(p, 275, 1)
    @test run["result"]["draws"] == [3, 7, 3, 3]
    @test [e["phase"] for e in run["trace"]] == ["generate"; fill("unreported", 4); "final"]
    p["sized"] = true
    @test A.runprogram(p, 275, 1)["result"]["status"] == "pass"
end

@testset "Callback shrinking and exact replay" begin
    function capture(f, g; kwargs...)
        try
            check(f, g; kwargs...)
        catch err
            err isa PropertyFailure || rethrow()
            return err
        end
        error("expected a counterexample")
    end
    g = integers(-100, 100)
    first = capture(<(17), g; seed=123)
    @test first.value == 100
    seen = Int[]
    small = capture(x -> (push!(seen, x); x < 17), g; seed=123, shrink=true)
    @test small.value == 17
    @test small.index == first.index
    reference = A.runprogram(A.Object("kind"=>"integer", "lo"=>-100, "hi"=>100,
                                    "fail_at"=>17), 123, 100)
    @test seen == [only(e["draws"]) for e in reference["trace"]]
    @test small.blob == reference["result"]["blob"]
    @test capture(<(17), g; reproduce=small.blob).value == 17
    @test_throws ArgumentError check(<(18), g; reproduce=small.blob)
    twice = map(x -> 2x, g)
    mapped = capture(<(33), twice; seed=123, shrink=true)
    @test mapped.value == 34
    @test mapped.blob == small.blob
    @test capture(<(33), twice; reproduce=mapped.blob).value == 34
    @test capture(==(0), g; seed=123, shrink=true).value == 1
    @test_throws ArgumentError check(_ -> false, floats(); shrink=true)
    packet = chain(integers(0, 10)) do count
        tuples(ntuple(_ -> integers(0, 10), count)...)
    end
    original = capture(isempty, packet; seed=275, cases=1)
    @test original.value == (7, 3, 3)
    reduced = capture(isempty, packet; seed=275, cases=1, shrink=true)
    @test reduced.value == (0,)
    @test A.choices(reduced.blob) == [1, 0]
    @test reduced.blob == "AAIAAAAACgEAAAABAAoBAAAAAA=="
    two = capture(xs -> length(xs) < 2, packet; seed=275, cases=1, shrink=true)
    @test A.choices(two.blob) == [2, 0, 0]
    @test capture(isempty, packet; reproduce=reduced.blob).value == (0,)
    @test_throws ArgumentError check(!isempty, packet; reproduce=reduced.blob)
    mixed = tuples(booleans(), integers(-100, -1), booleans(1))
    @test capture(_ -> false, mixed; seed=42, cases=1, shrink=true).value == (false, -1, true)
    @test capture(_ -> false, integers(); seed=42, cases=1, shrink=true).value == 0
    calls = Ref(0)
    @test_throws ArgumentError check(_ -> (calls[] += 1) > 1, g; shrink=true)
end
