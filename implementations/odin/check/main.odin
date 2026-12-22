package main

import "base:runtime"
import "core:bufio"
import j "core:encoding/json"
import "core:fmt"
import "core:io"
import "core:mem/virtual"
import "core:os"
import "core:strconv"
import "core:strings"
import h "../hegel"

number :: proc(v: j.Value) -> (x: i128,high,ok: bool) {
    if n,yes := v.(i64); yes {return i128(n),false,true}
    a,found := v.(j.Array)
    if !found {return}
    if len(a)!=2 || (a[0].(string) or_else "")!="integer" {return}
    text := a[1].(string) or_else ""
    if len(text)==0 {return}
    neg := text[0]=='-'
    digits := text
    if neg {digits = text[1:]}
    if len(digits)==0 {return}
    mag: u128
    for c in transmute([]byte)digits {
        if c<'0' || c>'9' {return}
        d := u128(c-'0')
        if mag>(max(u128)-d)/10 {return}
        mag = mag*10+d
    }
    if neg && mag>1<<127 {return}
    return neg ? i128(0-mag) : i128(mag),!neg && mag>=1<<127,true
}

num :: proc(v: j.Value) -> i128 {
    n,_,_ := number(v)
    return n
}

wire :: proc(x: i128, high:=false) -> string {
    if high {return fmt.tprintf(`["integer","%d"]`,u128(x))}
    if x <= -(1<<63) || x >= 1<<63 {return fmt.tprintf(`["integer","%d"]`,x)}
    return fmt.tprintf("%d",x)
}

Data :: struct {
    p: j.Object,
    replay: bool,
    allocator: runtime.Allocator,
    events: strings.Builder,
    last,draws: string,
}

draw_scalar :: proc(tc: ^h.Test_Case,p: j.Object) -> (string,i128) {
    kind := p["kind"].(string)
    if kind=="boolean" || kind=="weighted" {
        q := f64(0.5)
        if kind=="weighted" {q = p["p"].(f64) or_else f64(num(p["p"]))}
        b := h.draw(tc,h.booleans(q))
        return b ? "true" : "false",0
    }
    lo,lh,a := number(p["lo"])
    hi,hh,b := number(p["hi"])
    if !a || !b {h.fail(tc,"unsupported bounds")}
    if hh || lh {
        x := h.draw(tc,h.integers(u128,u128(lo),u128(hi)))
        return wire(i128(x),x>=1<<127),i128(x)
    }
    gen := h.integers(i128,lo,hi)
    x: i128
    if kind=="affine" {
        transform :: proc(value: i128) -> i128 {
            params := (^j.Object)(context.user_ptr)
            return value*num(params^["scale"])+num(params^["offset"])
        }
        local := p
        context.user_ptr = &local
        x = h.draw(tc,h.mapped(gen,transform))
    } else {
        x = h.draw(tc,gen)
    }
    return wire(x),x
}

property :: proc(tc: ^h.Test_Case,d: ^Data) {
    p := d.p
    d.draws = "[]"
    x: i128
    if p["kind"].(string)=="counted" {
        xs := h.counted_integers(tc,int(num(p["hi"])),p["sized"].(bool) or_else false)
        x = i128(xs[0])
        d.draws = fmt.aprintf("%v",xs,allocator=d.allocator)
    } else if p["kind"].(string)=="dependent" {
        gen := h.integers(i128,num(p["lo"]),num(p["hi"]))
        a := h.draw(tc,gen)
        b := h.draw(tc,gen)
        c := h.draw(tc,h.integers(i128,min(a,b),max(a,b)))
        d.draws = fmt.aprintf("[%s,%s,%s]",wire(a),wire(b),wire(c),allocator=d.allocator)
    } else if p["kind"].(string)=="tuple" {
        values := strings.builder_make()
        strings.write_string(&values,"[[")
        for part,i in p["parts"].(j.Array) {
            if i>0 {strings.write_byte(&values,',')}
            item,_ := draw_scalar(tc,part.(j.Object))
            strings.write_string(&values,item)
        }
        strings.write_string(&values,"]]")
        d.draws = strings.clone(strings.to_string(values),d.allocator)
    } else {
        item,n := draw_scalar(tc,p)
        x = n
        d.draws = fmt.aprintf("[%s]",item,allocator=d.allocator)
    }
    if p["even_only"].(bool) or_else false {h.assume(tc,x%2==0)}
    if k:=num(p["multiple_of"]); k!=0 {h.assume(tc,x%k==0)}
    fails := d.replay && p["kind"].(string) == "tuple"
    if "fail_at" in p {
        fails = x>=num(p["fail_at"]) && ("fail_through" not_in p || x<=num(p["fail_through"]))
    }
    if fails {h.fail(tc,"counterexample")}
}

observe :: proc(data: rawptr, phase: string, nodes: []h.Node, verdict: h.Outcome_Kind, accepted: bool) {
    d := (^Data)(data)
    context.allocator = d.allocator
    b := &d.events
    if len(b.buf)>0 {strings.write_byte(b,',')}
    start := len(b.buf)
    status := "interrupted"
    #partial switch verdict {
    case .Passed: status="pass"
    case .Rejected: status="reject"
    case .Failed: status="fail"
    }
    if verdict==.Overrun && d.p["kind"].(string)=="counted" {
        xs := make([]int,len(nodes))
        for node,i in nodes {xs[i]=int(node.value.x)}
        d.draws = fmt.aprintf("%v",xs,allocator=d.allocator)
    }
    strings.write_byte(b,'{')
    fmt.sbprintf(b,`"phase":"%s","verdict":"%s","draws":%s,"choice_nodes":`,phase,status,d.draws)
    if phase=="unreported" {
        strings.write_string(b,"null")
    } else {
        strings.write_byte(b,'[')
        for node,i in nodes {
            if i>0 {strings.write_byte(b,',')}
            v := node.value
            if v.flag {
                buf: [64]byte
                text := strconv.write_float(buf[:],node.p,'e',17,64)
                fmt.sbprintf(b,`{{"type":"boolean","value":%v,"was_forced":%v,"constraints":{{"p":%s}}}}`,
                             v.x==1,node.p==0 || node.p==1,text[1:])
            } else {
                fmt.sbprintf(b,`{{"type":"integer","value":%s,"was_forced":false,"constraints":{{"min_value":%s,"max_value":%s,"shrink_towards":0,"weights":null}}}}`,
                             wire(v.x,v.high),wire(node.lo,node.unsigned && node.lo<0),wire(node.hi,node.unsigned && node.hi<0))
            }
        }
        strings.write_byte(b,']')
    }
    if phase=="shrink" {fmt.sbprintf(b,`,"accepted":%v`,accepted)}
    strings.write_byte(b,'}')
    d.last = strings.to_string(b^)[start:]
}

supported :: proc(p: j.Object) -> bool {
    switch p["kind"].(string) or_else "" {
    case "boolean","weighted": return true
    case "integer","affine","dependent":
        lo,lh,a := number(p["lo"])
        hi,hh,b := number(p["hi"])
        if !a || !b || (lh && !hh) || (hh && !lh && lo<0) {return false}
        for k in ([]string{"scale","offset","fail_at","fail_through","multiple_of"}) {
            if k in p {
                _,high,ok := number(p[k])
                if !ok || high {return false}
            }
        }
        if hh && ("fail_at" in p || p["kind"].(string)!="integer") {return false}
        return hh ? u128(lo)<=u128(hi) : lo<=hi
    case "counted":
        hi,high,ok := number(p["hi"])
        return num(p["lo"])==0 && ok && !high && hi>=0 && hi<=1024
    case "tuple":
        for part in (p["parts"].(j.Array) or_else j.Array{}) {
            if !supported(part.(j.Object)) {return false}
        }
        return true
    }
    return false
}

run :: proc(req: j.Object,budget:=32) -> string {
    p := req["program"].(j.Object) or_else j.Object{}
    op := req["op"].(string) or_else "run"
    replay := op=="replay"
    if !supported(p) || (!replay && op!="run") {
        return `{"error":"unsupported program"}`
    }
    d := Data{p=p,replay=replay,allocator=context.allocator,events=strings.builder_make()}
    settings := h.Settings{test_cases=int(req["budget"].(i64) or_else i64(budget)),seed=u64(num(req["seed"])),
                           database="",print_blob=false,observe=observe,observer_data=&d}
    if p["suppress_filter"].(bool) or_else false {settings.suppress_health_checks=h.Health_Checks{.Filter_Too_Much}}
    if replay {
        settings.reproduce = req["blob"].(string) or_else ""
        if settings.reproduce=="" {return `{"error":"empty blob"}`}
    }
    r := h.run_with_data(&d,property,settings)
    defer h.destroy_run_result(&r)
    result := `{"status":"pass"}`
    if r.status==.Failed && r.failures[0].message=="counterexample" {
        blob := r.failures[0].blob
        if replay {return fmt.tprintf(`{{"event":%s,"blob":"%s"}}`,d.last,blob)}
        result = fmt.tprintf(`{{"status":"fail","draws":%s,"blob":"%s"}}`,d.draws,blob)
    } else if replay || r.status==.Failed {
        return `{"error":"replay mismatch"}`
    } else if r.status==.Error {
        switch r.error {
        case "FilterTooMuch": result=`{"status":"health_check","check":"filter_too_much"}`
        case "Unsatisfiable": result=`{"status":"unsatisfiable"}`
        case: return `{"error":"engine error"}`
        }
    }
    return fmt.tprintf(`{{"trace":[%s],"result":%s}}`,strings.to_string(d.events),result)
}

main :: proc() {
    arena: virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    if len(os.args)>1 {
        verify(os.args[1:])
        return
    }
    reader: bufio.Reader
    bufio.reader_init(&reader,io.to_reader(os.to_stream(os.stdin)))
    context.allocator = virtual.arena_allocator(&arena)
    context.temp_allocator = context.allocator
    for {
        virtual.arena_free_all(&arena)
        line,err := bufio.reader_read_string(&reader,'\n',context.allocator)
        if err!=nil {break}
        v,parse := j.parse(line,.JSON,true)
        if parse!=nil {fmt.println(`{"error":"invalid JSON"}`); continue}
        fmt.println(run(v.(j.Object)))
    }
}
