package main

import "base:runtime"
import "core:bufio"
import j "core:encoding/json"
import "core:fmt"
import "core:io"
import "core:math"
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

integer_text :: proc(v: j.Value) -> string {
    if n,ok := v.(i64); ok {return fmt.tprintf("%d",n)}
    a,ok := v.(j.Array)
    if !ok || len(a)!=2 || (a[0].(string) or_else "")!="integer" {return ""}
    s := a[1].(string) or_else ""
    if len(s)==0 || len(s)>4096 {return ""}
    digits := s
    if s[0]=='-' {digits=s[1:]}
    if len(digits)==0 {return ""}
    for d in digits {if d<'0' || d>'9' {return ""}}
    return s
}

wire_decimal :: proc(s: string) -> string {
    if x,ok := strconv.parse_i64(s); ok && x!=min(i64) && fmt.tprintf("%d",x)==s {return fmt.tprintf("%d",x)}
    return fmt.tprintf(`["integer","%s"]`,s)
}

Data :: struct {
    p: j.Object,
    replay: bool,
    allocator: runtime.Allocator,
    events: strings.Builder,
    last,draws,pass_blob: string,
    unsupported_total: bool,
}

draw_scalar :: proc(tc: ^h.Test_Case,p: j.Object) -> (string,i128) {
    kind := p["kind"].(string)
    if kind=="float" {
        d,_:=domain(p)
        x:=h.floating(tc,d)
        return fmt.tprintf(`["f64","%016x"]`,transmute(u64)x),0
    }
    if kind=="boolean" || kind=="weighted" {
        q := f64(0.5)
        if kind=="weighted" {q = p["p"].(f64) or_else f64(num(p["p"]))}
        b := h.draw(tc,h.booleans(q))
        return b ? "true" : "false",0
    }
    lo,lh,a := number(p["lo"])
    hi,hh,b := number(p["hi"])
    if !a || !b || lh || hh {
        gen := h.big_integers(h.big_number(integer_text(p["lo"])),h.big_number(integer_text(p["hi"])))
        return wire_decimal(h.big_text(h.draw(tc,gen))),0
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
    if p["kind"].(string)=="dependent" && wide_program(p) {
        gen := h.big_integers(h.big_number(integer_text(p["lo"])), h.big_number(integer_text(p["hi"])))
        a := h.draw(tc,gen)
        b := h.draw(tc,gen)
        lo,hi := a,b
        if h.big_cmp(a,b)>0 {lo,hi = b,a}
        c := h.draw(tc,h.big_integers(lo,hi))
        d.draws = fmt.aprintf("[%s,%s,%s]",wire_decimal(h.big_text(a)),wire_decimal(h.big_text(b)),
                              wire_decimal(h.big_text(c)),allocator=d.allocator)
        return
    }
    if p["kind"].(string)=="integer" && wide_program(p) {
        lo,hi := h.big_number(integer_text(p["lo"])),h.big_number(integer_text(p["hi"]))
        value := h.draw(tc,h.big_integers(lo,hi))
        text := h.big_text(value)
        d.draws = fmt.aprintf("[%s]",wire_decimal(text),allocator=d.allocator)
        divisor := num(p["multiple_of"])
        if p["even_only"].(bool) or_else false {h.assume(tc,(text[len(text)-1]-'0')%2==0)}
        if divisor>0 {
            remainder: i128
            for digit in text {
                if digit!='-' {remainder=(remainder*10+i128(digit-'0'))%divisor}
            }
            h.assume(tc,remainder==0)
        }
        fails := d.replay
        if "fail_at" in p {
            fails = h.big_cmp(value,h.big_number(integer_text(p["fail_at"])))>=0 &&
                    ("fail_through" not_in p || h.big_cmp(value,h.big_number(integer_text(p["fail_through"])))<=0)
        }
        if fails {h.fail(tc,"counterexample")}
        return
    }
    if p["kind"].(string)=="counted" || p["kind"].(string)=="counted-sum" {
        xs := h.counted_integers(tc,int(num(p["hi"])),p["sized"].(bool) or_else false)
        if p["kind"].(string)=="counted-sum" {
            for reading in xs[1:] { x += i128(reading) }
        } else {
            x = i128(xs[0])
        }
        d.draws = fmt.aprintf("%v",xs,allocator=d.allocator)
    } else if p["kind"].(string)=="dependent" {
        gen := h.integers(i128,num(p["lo"]),num(p["hi"]))
        a := h.draw(tc,gen)
        b := h.draw(tc,gen)
        c := h.draw(tc,h.integers(i128,min(a,b),max(a,b)))
        d.draws = fmt.aprintf("[%s,%s,%s]",wire(a),wire(b),wire(c),allocator=d.allocator)
    } else if p["kind"].(string)=="list" {
        gen := h.integers(i128,num(p["lo"]),num(p["hi"]))
        xs := h.draw(tc,h.lists(gen,int(num(p["minimum"])),int(num(p["maximum"]))))
        if "fail_at" in p {
            for v in xs {
                if v>0 && x>max(i128)-v || v<0 && x<min(i128)-v {h.fail(tc,"sum overflow")}
                x+=v
            }
        }
        d.draws = fmt.aprintf("[%s]",integer_array(xs),allocator=d.allocator)
    } else if p["kind"].(string)=="filter" {
        keep :: proc(n: i128) -> bool {return n%(cast(^i128)context.user_ptr)^!=0}
        divisor := num(p["divisor"])
        context.user_ptr = &divisor
        x = h.draw(tc,h.filtered(h.integers(i128,num(p["lo"]),num(p["hi"])),keep))
        d.draws = fmt.aprintf("[%s]",wire(x),allocator=d.allocator)
    } else {
        item: string
        switch p["kind"].(string) {
        case "integer","affine","boolean","weighted": item,x = draw_scalar(tc,p)
        case: item=draw_value(tc,p)
        }
        d.draws = fmt.aprintf("[%s]",item,allocator=d.allocator)
    }
    if p["even_only"].(bool) or_else false {h.assume(tc,x%2==0)}
    if k:=num(p["multiple_of"]); k!=0 {h.assume(tc,x%k==0)}
    fails := d.replay
    if "fail_at" in p {
        fails = x>=num(p["fail_at"]) && ("fail_through" not_in p || x<=num(p["fail_through"]))
    }
    if fails {h.fail(tc,"counterexample")}
}

observe :: proc(data: rawptr, phase: string, nodes: []h.Node, verdict: h.Outcome_Kind, accepted: bool) {
    d := (^Data)(data)
    context.allocator = d.allocator
    if phase=="generate" && verdict==.Failed && d.p["kind"].(string)=="counted-sum" &&
       d.p["shrink"].(bool) && num(d.p["fail_at"])==1 {
        d.unsupported_total = len(nodes)<2 || nodes[1].value.x!=1 ||
            num(d.p["multiple_of"])>1 || (d.p["even_only"].(bool) or_else false)
    }
    if d.replay && verdict==.Passed {
        values := make([]h.Value,len(nodes))
        for node,i in nodes {values[i]=node.value}
        d.pass_blob=h.encode(values)
    }
    b := &d.events
    if len(b.buf)>0 {strings.write_byte(b,',')}
    start := len(b.buf)
    status := "interrupted"
    #partial switch verdict {
    case .Passed: status="pass"
    case .Rejected: status="reject"
    case .Failed: status="fail"
    }
    if verdict==.Overrun && (d.p["kind"].(string)=="counted" || d.p["kind"].(string)=="counted-sum") {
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
            if v.floating {
                d:=node.domain
                fmt.sbprintf(b,`{{"type":"float","value":%s,"was_forced":false,"constraints":{{"min_value":%s,"max_value":%s,"allow_nan":%v,"allow_infinity":%v,"smallest_nonzero_magnitude":%s}}}}`,
                    wire_float(transmute(f64)u64(v.x)),wire_float(d.lo),wire_float(d.hi),h.allow_nan(d),
                    math.is_inf(d.lo) || math.is_inf(d.hi),wire_float(d.minimum))
            } else if v.flag {
                buf: [64]byte
                text := strconv.write_float(buf[:],node.p,'e',17,64)
                fmt.sbprintf(b,`{{"type":"boolean","value":%v,"was_forced":%v,"constraints":{{"p":%s}}}}`,
                             v.x==1,node.forced || node.p==0 || node.p==1,text[1:])
            } else {
                val := wire(v.x,v.high)
                lo,hi := wire(node.lo,node.unsigned && node.lo<0),wire(node.hi,node.unsigned && node.hi<0)
                if v.wide!="" {
                    val,lo,hi = wire_decimal(v.wide),wire_decimal(node.bounds.lo),wire_decimal(node.bounds.hi)
                }
                fmt.sbprintf(b,`{{"type":"integer","value":%s,"was_forced":false,"constraints":{{"min_value":%s,"max_value":%s,"shrink_towards":0,"weights":null}}}}`,
                             val,lo,hi)
            }
        }
        strings.write_byte(b,']')
    }
    if phase=="shrink" {fmt.sbprintf(b,`,"accepted":%v`,accepted)}
    strings.write_byte(b,'}')
    d.last = strings.to_string(b^)[start:]
}

wide_program :: proc(p: j.Object) -> bool {
    for key in ([]string{"lo","hi","fail_at","fail_through"}) {
        if key not_in p {continue}
        _,high,ok := number(p[key])
        if !ok || high {return true}
    }
    return false
}

supported :: proc(p: j.Object,replay:=false) -> bool {
    kind := p["kind"].(string) or_else ""
    if replay && "fail_at" not_in p && (kind=="list" || kind=="counted" || kind=="counted-sum" || kind=="integer" || kind=="affine") {
        return false
    }
    if kind=="list" || kind=="sequence" || kind=="unique" || kind=="set" || kind=="dict" || kind=="subsequence" {
        a,b := p["minimum"].(i64) or_else -1,p["maximum"].(i64) or_else -1
        if a<0 || b<a || b>1024 {return false}
    }
    switch p["kind"].(string) or_else "" {
    case "float": _,ok:=domain(p); return ok
    case "binary","text","characters": return true
    case "ipv4":
        if "base" not_in p {return true}
        base := p["base"].(i64) or_else -1
        prefix := p["prefix"].(i64) or_else -1
        return 0<=base && base<=i64(max(u32)) && 0<=prefix && prefix<=32 && base & ((1<<uint(32-prefix))-1)==0
    case "ipv6": return true
    case "uuid":
        version := p["version"].(i64) or_else -1
        return 0<=version && version<=5 && (version==0 || !(p["allow_nil"].(bool) or_else false))
    case "tree":
        depth := p["depth"].(i64) or_else -1
        leaves := p["leaves"].(i64) or_else 0
        lo,lh,a := number(p["lo"])
        hi,hh,b := number(p["hi"])
        return 0<=depth && depth<=1024 && leaves>0 && a && b && !lh && !hh && lo<=hi
    case "boolean","weighted": return true
    case "constant": return "value" in p
    case "sample","permutation","dict","subsequence":
        values,ok := p["values"].(j.Array)
        if !ok || (kind=="sample" && len(values)==0) || num(p["minimum"])>i128(len(values)) {return false}
        if kind=="dict" {
            keys: map[string]bool
            for v in values {
                key,is_string := v.(string)
                if !is_string || key in keys {return false}
                keys[key]=true
            }
        }
        return true
    case "sequence": return supported(p["element"].(j.Object) or_else j.Object{})
    case "integer","affine","dependent","list","set","unique","filter","flatmap":
        if kind=="list" && !replay && "fail_at" in p {
            lo,hi := num(p["minimum"]),num(p["maximum"])
            if (lo==hi && lo!=2) ||
               num(p["lo"])!=0 || num(p["hi"])>i128(max(i64)) {return false}
        }
        if kind=="filter" && num(p["divisor"])<=0 {return false}
        if kind=="flatmap" && (num(p["lo"])<0 || num(p["hi"])>1024) {return false}
        lo,lh,a := number(p["lo"])
        hi,hh,b := number(p["hi"])
        if (kind=="integer" || kind=="dependent") && wide_program(p) {
            if kind=="dependent" && (replay || len(p)!=3) {return false}
            for k in ([]string{"lo","hi","fail_at","fail_through"}) {
                if k in p && integer_text(p[k])=="" {return false}
            }
            if "multiple_of" in p {
                n,high,ok := number(p["multiple_of"])
                if !ok || high || n<1 || n>i128(max(i64)) {return false}
            }
            if "lo" not_in p || "hi" not_in p {return false}
            l,r := h.big_number(integer_text(p["lo"])),h.big_number(integer_text(p["hi"]))
            return h.big_cmp(l,r)<=0 && (replay || "fail_at" not_in p || h.can_reduce_big(l,r))
        }
        if !a || !b || lh || hh {return false}
        for k in ([]string{"scale","offset","fail_at","fail_through","multiple_of"}) {
            if k in p {
                _,high,ok := number(p[k])
                if !ok || high {return false}
            }
        }
        return lo<=hi
    case "counted","counted-sum":
        if kind=="counted-sum" && !replay && ("shrink" not_in p || "fail_at" not_in p || (p["shrink"].(bool) && num(p["fail_at"]) != 0 && (num(p["fail_at"]) != 1 || num(p["hi"])>10))) {return false}
        hi,high,ok := number(p["hi"])
        return num(p["lo"])==0 && ok && !high && hi>=0 && (hi<=1024 || replay && hi<=i128(max(int)))
    case "tuple","branch":
        parts,ok := p["parts"].(j.Array)
        if !ok || kind=="branch" && len(parts)==0 {return false}
        for part in parts {
            if !supported(part.(j.Object) or_else j.Object{}) {return false}
        }
        return true
    }
    return false
}

run :: proc(req: j.Object,budget:=32) -> string {
    p := req["program"].(j.Object) or_else j.Object{}
    op := req["op"].(string) or_else "run"
    replay := op=="replay"
    if (p["kind"].(string) or_else "")=="streams" && (replay || op=="run") {return branch_run(req,p,replay,budget)}
    if !supported(p,replay) || (!replay && op!="run") {
        return `{"error":"unsupported program"}`
    }
    kind := p["kind"].(string)
    if kind=="binary" || kind=="text" || kind=="characters" {
        if replay {return sized_run(p,0,1,true,req["blob"].(string) or_else "")}
        return sized_run(p,u64(num(req["seed"])),int(req["budget"].(i64) or_else i64(budget)))
    }
    d := Data{p=p,replay=replay,allocator=context.allocator,events=strings.builder_make()}
    settings := h.Settings{test_cases=int(req["budget"].(i64) or_else i64(budget)),seed=u64(num(req["seed"])),
                           database="",print_blob=false,observe=observe,observer_data=&d}
    if kind=="counted-sum" && !replay && !p["shrink"].(bool) {settings.phases=h.Phases{.Generate}}
    if p["suppress_filter"].(bool) or_else false {settings.suppress_health_checks=h.Health_Checks{.Filter_Too_Much}}
    if replay {
        settings.reproduce = req["blob"].(string) or_else ""
        if settings.reproduce=="" {return `{"error":"empty blob"}`}
    }
    r := h.run_with_data(&d,property,settings)
    defer h.destroy_run_result(&r)
    if d.unsupported_total {return `{"error":"unsupported sum prefix"}`}
    result := `{"status":"pass"}`
    if r.status==.Failed && r.failures[0].message=="counterexample" {
        blob := r.failures[0].blob
        if replay {return fmt.tprintf(`{{"event":%s,"blob":"%s"}}`,d.last,blob)}
        result = fmt.tprintf(`{{"status":"fail","draws":%s,"blob":"%s"}}`,d.draws,blob)
    } else if replay && d.pass_blob!="" && r.status!=.Error {
        return fmt.tprintf(`{{"event":%s,"blob":"%s"}}`,d.last,d.pass_blob)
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
