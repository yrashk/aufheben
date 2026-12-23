package hegel

import "core:fmt"
import "core:math/big"
import "core:strings"

// Child IDs start at one and follow creation order. A step can revisit
// any earlier stream. Draws are returned in callback order.
Branch_Op :: enum {Clone, Integer, Boolean}
Branch_Step :: struct {
    op: Branch_Op,
    source: int,
    bounds: Big_Bounds,
}
Branch_Plan :: struct {
    steps: []Branch_Step,
    draws: [dynamic]Branch_Step,
    groups: [dynamic][]int,
    streams: int,
}
Branch_Trial :: struct {
    phase: string,
    draws: []Value,
    verdict: Outcome_Kind,
    accepted: bool,
    depth: int, // Retained child records on an interrupted path.
}
Branch_Report :: struct {
    trace: [dynamic]Branch_Trial,
    blob: string,
}
Branch_Property :: #type proc(xs: []Value,data: rawptr) -> bool

branch_plan :: proc(steps: []Branch_Step) -> (p: Branch_Plan,ok: bool) {
    depths := make([]int,len(steps)+1)
    p.steps=steps
    p.streams=1
    groups: [2][dynamic]int
    first := -1
    for step in steps {
        i := step.source
        if i<0 || i>=p.streams {return}
        if step.op==.Clone {
            if depths[i]>=100 {return}
            depths[p.streams]=depths[i]+1
            p.streams+=1
            continue
        }
        if step.op==.Integer {
            b := step.bounds
            if b.lo=="" || b.hi=="" || big_cmp(big_number(b.lo),big_number(b.hi))>0 {return}
        }
        if i==0 {
            group := step.op==.Boolean ? 1 : 0
            if first<0 {first=group}
            append(&groups[group],len(p.draws))
        }
        append(&p.draws,step)
    }
    // Direct draws have both generator and primitive spans. Descendant
    // spans are confined to their own record.
    if first>=0 {
        for i in ([2]int{first,1-first}) {
            if len(groups[i])>1 {append(&p.groups,groups[i][:],groups[i][:])}
        }
    }
    return p,true
}

clone_stream :: proc(parent: ^Stream) -> (s: Stream) {
    s.weights,s.float_weights=parent.weights,parent.float_weights
    for &v in s.root {v=word(&parent.root)}
    return
}

branch_sample :: proc(p: ^Branch_Plan,stream: Stream,minimal: bool) -> []Value {
    streams:=make([]Stream,p.streams)
    streams[0]=stream
    next:=1
    xs:=make([dynamic]Value,0,len(p.draws))
    for step in p.steps {
        s:=&streams[step.source]
        switch step.op {
        case .Clone:
            streams[next]=clone_stream(s)
            next+=1
        case .Boolean:
            yes:=!minimal && word(&s.root)>>63==0
            append(&xs,Value{flag=true,x=yes ? 1 : 0})
        case .Integer:
            b:=step.bounds
            lo,hi:=big_number(b.lo),big_number(b.hi)
            x:=big_center(lo,hi)
            if !minimal {
                a,lerr:=big.get_i128(lo)
                z,herr:=big.get_i128(hi)
                if lerr==nil && herr==nil && fmt.tprintf("%d",a)==b.lo && fmt.tprintf("%d",z)==b.hi {
                    append(&xs,Value{wide=fmt.tprintf("%d",integer_sample(s,a,z,false))})
                    continue
                }
                x=sample_big(s,lo,hi)
            }
            append(&xs,Value{wide=big_text(x)})
        }
    }
    return xs[:]
}

branch_key :: proc(xs: []Value) -> string {
    b:=strings.builder_make()
    for v in xs {
        strings.write_string(&b,v.flag ? (v.x==0 ? "f" : "t") : v.wide)
        strings.write_byte(&b,',')
    }
    return strings.to_string(b)
}

branch_copy :: proc(p: ^Branch_Plan,r: ^Root,source: []Value) -> []Value {
    group:=p.groups[pick_index(r,len(p.groups))]
    i,j:=pick_index(r,len(group)),pick_index(r,len(group)-1)
    if j>=i {j+=1}
    a,b:=group[i],group[j]
    if p.draws[a].bounds!=p.draws[b].bounds {return nil}
    xs:=make([]Value,len(source))
    copy(xs,source)
    if (word(r)>>63==1)==(a<b) {xs[b]=source[a]} else {xs[a]=source[b]}
    return xs
}

// Register the clone at its creation position, then freeze child records
// from the leaves upward after all interleaved operations have finished.
branch_blob :: proc(p: ^Branch_Plan,xs: []Value) -> string {
    streams:=make([][dynamic]Value,p.streams)
    owners,slots:=make([]int,p.streams),make([]int,p.streams)
    next,draw:=1,0
    for step in p.steps {
        i:=step.source
        if step.op==.Clone {
            owners[next],slots[next]=i,len(streams[i])
            append(&streams[i],Value{})
            next+=1
        } else {
            append(&streams[i],xs[draw])
            draw+=1
        }
    }
    for i:=p.streams-1; i>0; i-=1 {
        raw: [dynamic]byte
        write_records(&raw,streams[i][:])
        streams[owners[i]][slots[i]].clone_record=string(raw[:])
    }
    return encode(streams[0][:])
}

branch_replay :: proc(p: ^Branch_Plan,blob: string) -> ([]Value,bool) {
    parent,ok:=decode(blob)
    if !ok {return nil,false}
    tapes:=make([][]Value,p.streams)
    tapes[0]=parent
    next:=1
    xs:=make([dynamic]Value,0,len(p.draws))
    for step in p.steps {
        i:=step.source
        if len(tapes[i])==0 {return nil,false}
        v:=tapes[i][0]
        tapes[i]=tapes[i][1:]
        switch step.op {
        case .Clone:
            if v.clone_record=="" {return nil,false}
            children,_,valid:=records(transmute([]byte)v.clone_record,1)
            if !valid {return nil,false}
            tapes[next]=children
            next+=1
        case .Boolean:
            if !v.flag {return nil,false}
            append(&xs,v)
        case .Integer:
            if v.flag || v.floating || v.clone_record!="" || v.sized_record!="" {return nil,false}
            text:=value_text(v)
            n:=big_number(text)
            if big_cmp(n,big_number(step.bounds.lo))<0 || big_cmp(n,big_number(step.bounds.hi))>0 {return nil,false}
            append(&xs,Value{wide=text})
        }
    }
    return xs[:],true
}

branch_sum :: proc(xs: []Value) -> ^big.Int {
    sum:=big_number("0")
    for v in xs {sum=plus(sum,big_number(value_text(v)))}
    return sum
}

branch_check :: proc(p: ^Branch_Plan,seed: u64,budget: int,shrink: bool,
                     property: Branch_Property,data: rawptr=nil,blob:="") -> (r: Branch_Report,ok: bool) {
    if budget<1 || budget>10000 {return}
    if blob!="" {
        xs,valid:=branch_replay(p,blob)
        if !valid {return}
        verdict:=property(xs,data) ? Outcome_Kind.Failed : Outcome_Kind.Passed
        append(&r.trace,Branch_Trial{phase="final",draws=xs,verdict=verdict})
        r.blob=branch_blob(p,xs)
        return r,true
    }
    root:=seeded(seed)
    source: []Value
    seen: map[string]bool
    left:=0
    for i in 0..<budget {
        xs: []Value
        for left>0 {
            left-=1
            proposal:=branch_copy(p,&root,source)
            if proposal!=nil && branch_key(proposal) not_in seen {xs=proposal;break}
        }
        minimal:=i==0 && budget>1
        stream: Stream
        if !minimal {stream=child(&root)}
        fresh:=xs==nil
        if fresh {xs=branch_sample(p,stream,minimal)}
        failed:=property(xs,data)
        append(&r.trace,Branch_Trial{phase="generate",draws=xs,verdict=failed ? .Failed : .Passed})
        if failed {
            for _ in 0..<(shrink ? 5 : 4) {
                if !property(xs,data) {return}
                append(&r.trace,Branch_Trial{phase="unreported",draws=xs,verdict=.Failed})
            }
            if shrink {
                best,valid:=branch_reduce(p,xs,property,data,&r)
                if !valid {return}
                xs=best
            }
            r.blob=branch_blob(p,xs)
            final,valid:=branch_replay(p,r.blob)
            if !valid || !property(final,data) {return}
            append(&r.trace,Branch_Trial{phase="final",draws=final,verdict=.Failed})
            return r,true
        }
        seen[branch_key(xs)]=true
        if i>=9 && fresh && len(p.groups)>0 {source=xs;left=5}
        if len(p.steps)==0 {break}
    }
    return r,true
}
