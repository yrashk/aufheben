using Aufheben

tape = Aufheben.blob([2, 3, 4, 8])
rule = Dict("kind"=>"counted-sum", "lo"=>0, "hi"=>8, "sized"=>true, "fail_at"=>7)
event = Aufheben.replay(rule, tape)
println(event["draws"], " ", event["verdict"])
