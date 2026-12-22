using Aufheben, JSON
for line in eachline()
    try
        req = Aufheben.decode(JSON.parse(line))
        result = Aufheben.runprogram(req["program"],req["seed"],req["budget"])
        println(JSON.json(Aufheben.encode(result)))
    catch err
        println(JSON.json(Dict("error"=>sprint(showerror,err))))
    end
    flush(stdout)
end
