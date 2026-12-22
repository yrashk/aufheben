using Aufheben, JSON
for line in eachline()
    try
        req = Aufheben.decode(JSON.parse(line))
        p = req["program"]
        op = get(req,"op","run")
        result = if op == "run"
            Aufheben.runprogram(p,req["seed"],req["budget"])
        elseif op == "replay" && p["kind"] in ("list","integer","affine","counted","streams")
            tc = Aufheben.replaycase(req["blob"])
            event = Aufheben.event!(tc,p,"final")
            event["verdict"] == "fail" || throw(ArgumentError("did not reproduce"))
            Dict("event"=>event,"blob"=>Aufheben.finishreplay(tc))
        elseif op == "replay" && p["kind"] == "tuple"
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
