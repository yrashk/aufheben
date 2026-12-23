using Aufheben, JSON

function replay_response(p,encoded)
    tc = Aufheben.replaycase(encoded)
    event = Aufheben.event!(tc,p,"final")
    # A changed threshold can pass. Return its actual callback, but
    # keep a missing predicate or a rejected draw as a replay error.
    passed_replay = p["kind"] in ("list", "integer", "affine", "counted","counted-sum", "streams") && haskey(p,"fail_at") && event["verdict"] == "pass"
    event["verdict"] == "fail" || passed_replay || throw(ArgumentError("did not reproduce"))
    Dict("event"=>event,"blob"=>Aufheben.finishreplay(tc))
end

(abspath(PROGRAM_FILE) == @__FILE__) && for line in eachline()
    try
        req = Aufheben.decode(JSON.parse(line))
        p = req["program"]
        op = get(req,"op","run")
        result = if op == "run"
            Aufheben.runprogram(p,req["seed"],req["budget"])
        elseif op == "replay" && p["kind"] in ("list","integer","affine","counted","counted-sum","streams")
            replay_response(p,req["blob"])
        elseif op == "replay" && p["kind"] in ("tuple","tree","ipv4","ipv6","uuid","binary","text","characters","float")
            g = Aufheben.Generator(tc->Aufheben.draw!(tc,p))
            failure,nodes = Aufheben.replayfailure(_->false,g,req["blob"],0)
            event = Dict("phase"=>"final","verdict"=>"fail","draws"=>Any[failure.value],
                         "choice_nodes"=>nodes)
            Dict("event"=>event,"blob"=>failure.blob)
        else
            throw(ArgumentError("unsupported operation"))
        end
        println(JSON.json(Aufheben.encode(result)))
    catch err
        println(JSON.json(Dict("error"=>sprint(showerror,err))))
    end
    flush(stdout)
end
