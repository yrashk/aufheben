# Direct and primitive span identifiers in the pinned observation protocol.
const CHILD_LABELS = Dict(
    "integer"=>("12151622342271564127","4292566895643532246"),
    "boolean"=>("11831254163728645249","14264759746430117512"))

function recordprimitive!(tc,kind)
    start = length(tc.nodes)
    missing = tc.strict && start >= length(tc.prefix)
    if tc.depth > 0
        for label in CHILD_LABELS[kind]
            push!(tc.spans,Any[label,start,start+Int(!missing),false])
        end
    end
    missing && throw(Interrupted())
end

function clone!(tc::Case)
    tc.depth < 100 || throw(Interrupted())
    i = length(tc.nodes)+1
    record = get(tc.prefix,i,nothing)
    if record === nothing
        tc.strict && throw(Interrupted())
        prefix = Any[]
    else
        record isa CloneRecord || throw(Interrupted())
        prefix = record.children
    end
    # Unlike the per-callback stream, a clone inherits distribution parameters.
    r = tc.rng
    rng = r === nothing ? nothing : Stream(ntuple(_->word!(r),4),r.ints,r.floats)
    child = Case(rng,prefix;depth=tc.depth+1,strict=tc.strict)
    push!(tc.nodes,Object("type"=>"clone","value"=>child.nodes,"was_forced"=>false,
                          "constraints"=>Object("spans"=>child.spans)))
    child
end

function validprefix(used,source)
    length(used) <= length(source) || return false
    for (x,y) in zip(used,source)
        if x isa CloneRecord
            y isa CloneRecord && validprefix(x.children,y.children) || return false
        elseif typeof(x) != typeof(y) || !isequal(x,y)
            return false
        end
    end
    true
end

function streamdraws!(tc,p,draws)
    streams = Case[tc]
    for step in p["steps"]
        op,index = step[1:2]
        stream = streams[index+1]
        if op == "clone"
            push!(streams,clone!(stream))
        elseif op == "int"
            lo,hi = length(step)==4 ? step[3:4] : (p["lo"],p["hi"])
            push!(draws,integerdraw!(stream,lo,hi))
        elseif op == "boolean"
            push!(draws,draw!(stream,Object("kind"=>"boolean")))
        else
            throw(ArgumentError("unsupported stream draw"))
        end
    end
end

function finishstreams!(p,trace,r)
    initial = last(trace)["choice_nodes"]
    values = nodevalues(initial)
    shrinking = get(p,"shrink",false)
    for _ in 1:(shrinking ? 5 : 4)
        e = event!(Case(nothing,values;strict=true),p,"unreported")
        e["choice_nodes"] = nothing
        push!(trace,e)
    end
    shrinking && (values = reduceclones!(p,trace,r,initial))
    e = event!(Case(nothing,values;strict=true),p,"final")
    e["verdict"] == "fail" || throw(ArgumentError("unstable child failure"))
    push!(trace,e)
    Object("status"=>"fail","draws"=>e["draws"],"blob"=>blob(values))
end
