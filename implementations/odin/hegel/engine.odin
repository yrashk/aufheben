package hegel

import "base:runtime"
import "core:fmt"
import "core:math/rand"
import "core:mem/virtual"
import "core:strings"

Node :: struct {
    value: Value,
    lo,hi: i128,
    unsigned: bool,
    p: f64,
}
Observer :: #type proc(data: rawptr, phase: string, nodes: []Node, verdict: Outcome_Kind, accepted: bool)
engine_version :: proc() -> string {return "aufheben-odin-0.1"}

next_value :: proc(tc: ^Test_Case) -> Value {
    s := tc._case
    if len(s.nodes)>=len(s.tape) {abort(tc,.Overrun)}
    v := s.tape[len(s.nodes)]
    if len(v.clone_record)>0 {abort(tc,.Overrun)}
    return v
}

integer_choice :: proc(tc: ^Test_Case,lo,hi: i128,unsigned := false) -> i128 {
    s := tc._case
    x := unsigned ? lo : clamp(i128(0),lo,hi)
    if s.replay && (s.stream==nil || len(s.nodes)<len(s.tape)) {
        v := next_value(tc)
        x = v.x
        valid := unsigned ? u128(lo)<=u128(x) && u128(x)<=u128(hi) : lo<=x && x<=hi
        if v.flag || v.high != (unsigned && x<0) {abort(tc,.Overrun)}
        if !valid {
            if s.stream==nil {abort(tc,.Overrun)}
            // A copied endpoint may force a previously free choice.
            if lo==hi {x=lo}
            else if lo==0 && hi>=1 {x=1}
            else {abort(tc,.Overrun)}
        }
    } else if s.stream!=nil {
        x = integer_sample(s.stream,lo,hi,unsigned)
    }
    append(&s.nodes,Node{value={x=x,high=unsigned && x<0},lo=lo,hi=hi,unsigned=unsigned})
    return x
}

boolean_choice :: proc(tc: ^Test_Case,p: f64) -> bool {
    s := tc._case
    x := p==1
    if s.replay && (s.stream==nil || len(s.nodes)<len(s.tape)) {
        v := next_value(tc)
        if !v.flag || (p==0 || p==1) && (v.x==1)!=x {abort(tc,.Overrun)}
        x = v.x==1
    } else if p>0 && p<1 && s.stream!=nil {
        x = word(&s.stream.root)<u64(p*18446744073709551616.0)
    }
    append(&s.nodes,Node{value={x=x ? 1 : 0,flag=true},p=p})
    return x
}

Engine :: struct {
    rs: ^Run_State,
    opts: Settings,
    result: ^Run_Result,
    origin: runtime.Source_Code_Location,
}

run_error :: proc(e: ^Engine,msg: string) {
    if e.result.status==.Error {return}
    e.result.status = .Error
    e.result.error = strings.clone(msg,e.rs.allocator)
}

Trial :: struct {
    counted: Maybe(Counted),
    empty: bool,
    kind: Outcome_Kind,
    nodes: []Node,
}
execute :: proc(e: ^Engine,phase: string,stream: ^Stream=nil,tape: []Value=nil,eligible:=false) -> (trial: Trial) {
    if e.result.status==.Error {return Trial{kind=.Error}}
    rs := e.rs
    state := Case_State{capturing=phase=="final",stream=stream,tape=tape,replay=phase!="generate" || len(tape)>0}
    tc := Test_Case{user_data=rs.user_data,_case=&state}
    outcome: Outcome
    {
        context.allocator = virtual.arena_allocator(&rs.arena)
        context.temp_allocator = context.allocator
        context.logger = {property_logger_proc,nil,.Debug,nil}
        context.assertion_failure_proc = property_assertion_failure
        outcome = invoke(&tc,run_property,rs)
    }
    defer virtual.arena_free_all(&rs.arena)
    trial.kind = outcome.kind
    trial.counted = state.counted
    trial.empty = len(state.nodes)==0
    if phase=="generate" && (outcome.kind==.Failed || len(state.nodes)>1) {
        trial.nodes = make([]Node,len(state.nodes))
        copy(trial.nodes,state.nodes[:])
        if outcome.kind==.Failed {e.origin = outcome.location}
    }
    if e.opts.observe!=nil {
        e.opts.observe(e.opts.observer_data,phase,state.nodes[:],outcome.kind,
                       eligible && outcome.kind==.Failed && outcome.location==e.origin)
    }
    if outcome.kind==.Error {
        run_error(e,outcome.message)
    } else if phase=="final" && outcome.kind==.Failed {
        a := rs.allocator
        values := make([]Value,len(state.nodes))
        for n,i in state.nodes {values[i] = n.value}
        loc := outcome.location
        e.result.status = .Failed
        e.result.failures = make([]Failure,1,a)
        e.result.failures[0] = Failure{
            message=strings.clone(outcome.message,a), location=loc,
            output=strings.clone(strings.to_string(state.output),a),
            origin=fmt.aprintf("%s:%d:%d",loc.file_path,loc.line,loc.column,allocator=a),
            blob=encode(values,a),
        }
    }
    if phase!="generate" && e.opts.reproduce=="" && outcome.kind==.Failed && outcome.location!=e.origin {
        trial.kind = .Overrun
    }
    return
}

finish :: proc(e: ^Engine,trial: Trial,root: ^Root) {
    nodes := trial.nodes
    xs := make([]Value,len(nodes))
    for node,i in nodes {xs[i] = node.value}
    for _ in 0..<5 {
        if execute(e,"unreported",tape=xs).kind!=.Failed {
            run_error(e,"Flaky")
            return
        }
    }
    if .Shrink in (e.opts.phases.? or_else ALL_PHASES) {
        if spec,ok := trial.counted.?; ok && len(xs)>0 && xs[0].x==i128(len(xs)-1) {
            xs = reduce_counted(e,root,spec,xs)
        } else if len(nodes)==1 && !nodes[0].value.flag {
            xs[0] = reduce_integer(e,nodes[0])
        }
    }
    if execute(e,"final",tape=xs).kind!=.Failed {run_error(e,"Flaky")}
}

run_state :: proc(rs: ^Run_State,settings: Settings,allocator: runtime.Allocator,loc: runtime.Source_Code_Location) -> (result: Run_Result) {
    result.allocator = allocator
    result.print_blob = settings.print_blob.? or_else true
    rs.allocator = allocator
    e := Engine{rs=rs,opts=settings,result=&result}
    budget := settings.test_cases.? or_else 100
    if budget<1 || (settings.reproduce=="" && .Generate not_in (settings.phases.? or_else ALL_PHASES)) || (settings.database.? or_else "")!="" || (settings.report_multiple_failures.? or_else false) ||
       (settings.show_statistics.? or_else false) || settings.profile!="" || (settings.backend.? or_else .Default)!=.Default {
        run_error(&e,"Invalid or unsupported settings")
        return
    }
    scratch: virtual.Arena
    if virtual.arena_init_growing(&scratch)!=nil {run_error(&e,"Run allocation failed"); return}
    defer virtual.arena_destroy(&scratch)
    context.allocator = virtual.arena_allocator(&scratch)
    context.temp_allocator = context.allocator
    if virtual.arena_init_growing(&rs.arena)!=nil {run_error(&e,"Case allocation failed"); return}
    defer virtual.arena_destroy(&rs.arena)
    if settings.reproduce!="" {
        tape,ok := decode(settings.reproduce)
        if !ok || execute(&e,"final",tape=tape).kind==.Overrun {run_error(&e,"Invalid reproduction blob")}
        return
    }
    seed := settings.seed.? or_else ((settings.derandomize.? or_else false) ? u64(0) : rand.uint64())
    root := seeded(seed)
    valid, invalid := 0,0
    suppressed := .Filter_Too_Much in (settings.suppress_health_checks.? or_else Health_Checks{})
    copies: Copies
    for valid<budget {
        prefix := proposal(&copies,&root)
        random: Stream
        stream: ^Stream
        if valid+invalid!=0 || budget==1 {
            random = child(&root)
            stream = &random
        }
        trial := execute(&e,"generate",stream,prefix)
        if len(trial.nodes)>1 {
            append(&copies.seen,trial.nodes)
            if trial.kind==.Passed && valid>=9 && prefix==nil {
                homogeneous := true
                for node in trial.nodes {
                    if node.value.flag!=trial.nodes[0].value.flag {homogeneous=false; break}
                }
                if homogeneous {
                    copies.source=trial.nodes
                    copies.remaining=5
                }
            }
        }
        #partial switch trial.kind {
        case .Passed: if trial.empty {return}; valid += 1
        case .Failed: finish(&e,trial,&root); return
        case .Overrun: run_error(&e,"Generation overrun"); return
        case .Rejected:
            invalid += 1
            if !suppressed && valid<10 && invalid>=50 {run_error(&e,"FilterTooMuch"); return}
            if invalid>458+100*valid {
                if valid==0 {run_error(&e,"Unsatisfiable")}
                return
            }
        case: return
        }
    }
    return
}

// One homogeneous primitive group. Each proposal consumes randomness
// before the child stream is seeded, even when the tape is cached.
Copies :: struct {
    seen: [dynamic][]Node,
    source: []Node,
    remaining: int,
}

proposal :: proc(c: ^Copies,r: ^Root) -> []Value {
    for c.remaining>0 {
        c.remaining-=1
        word(r)
        n := len(c.source)
        i := pick_index(r,n)
        j := pick_index(r,n-1)
        if j>=i {j+=1}
        if j<i {i,j=j,i}
        a,b := c.source[i],c.source[j]
        if a.lo!=b.lo || a.hi!=b.hi || a.p!=b.p || a.unsigned!=b.unsigned {continue}
        xs := make([]Value,n)
        for node,k in c.source {xs[k]=node.value}
        v := word(r)>>63==1 ? xs[i] : xs[j]
        xs[i],xs[j]=v,v
        cached := false
        for prior in c.seen {
            if len(prior)!=n {continue}
            matches := true
            for x,k in xs {
                if prior[k].value!=x {matches=false; break}
            }
            if matches {cached=true; break}
        }
        if !cached {return xs}
    }
    return nil
}
