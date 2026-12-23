package main

import j "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:math/big"
import h "../hegel"

Branch_Window :: struct {low,high: ^big.Int}

branch_failed :: proc(xs: []h.Value, raw: rawptr) -> bool {
    w:=(^Branch_Window)(raw)
    if w.low==nil {return false}
    sum:=h.branch_sum(xs)
    return h.big_cmp(sum,w.low)>=0 && (w.high==nil || h.big_cmp(sum,w.high)<=0)
}

branch_value :: proc(x:h.Value) -> string {
    if x.flag {return x.x!=0 ? "true" : "false"}
    return wire_decimal(x.wide)
}

branch_nodes :: proc(p: ^h.Branch_Plan,e: h.Branch_Trial) -> string {
    if e.phase=="unreported" {return "null"}
    values,spans:=make([][dynamic]string,p.streams),make([][dynamic]string,p.streams)
    owners,slots:=make([]int,p.streams),make([]int,p.streams)
    next,draw:=1,0
    for step in p.steps {
        i:=step.source
        start:=len(values[i])
        if step.op==.Clone {
            if e.verdict==.Overrun && next>e.depth {break}
            owners[next],slots[next]=i,start
            append(&values[i],"")
            next+=1
            continue
        }
        if i>0 {
            a,b:="12151622342271564127","4292566895643532246"
            if step.op==.Boolean {a,b="11831254163728645249","14264759746430117512"}
            end:=draw<len(e.draws) ? start+1 : start
            append(&spans[i],fmt.tprintf(`["%s",%d,%d,false],["%s",%d,%d,false]`,a,start,end,b,start,end))
        }
        if draw>=len(e.draws) {break}
        value:=branch_value(e.draws[draw])
        draw+=1
        if step.op==.Boolean {
            append(&values[i],fmt.tprintf(`{{"type":"boolean","value":%s,"was_forced":false,"constraints":{{"p":0.5}}}}`,value))
        } else {
            lo,hi:=wire_decimal(step.bounds.lo),wire_decimal(step.bounds.hi)
            append(&values[i],fmt.tprintf(`{{"type":"integer","value":%s,"was_forced":false,"constraints":{{"min_value":%s,"max_value":%s,"shrink_towards":0,"weights":null}}}}`,value,lo,hi))
        }
    }
    for i:=next-1;i>0;i-=1 {
        values[owners[i]][slots[i]]=fmt.tprintf(`{{"type":"clone","value":[%s],"was_forced":false,"constraints":{{"spans":[%s]}}}}`,strings.join(values[i][:],","),strings.join(spans[i][:],","))
    }
    return fmt.tprintf("[%s]",strings.join(values[0][:],","))
}

branch_run :: proc(req,p:j.Object,replay:bool,budget:int) -> string {
    BAD :: `{"error":"unsupported stream plan or invalid tape"}`
    steps:[dynamic]h.Branch_Step
    program,found:=p["steps"].(j.Array)
    if !found {return BAD}
    for item in program {
        a,valid:=item.(j.Array)
        if !valid || (len(a)!=2 && len(a)!=4) {return BAD}
        step:=h.Branch_Step{source=int(a[1].(i64) or_else -1)}
        switch a[0].(string) or_else "" {
        case "clone": step.op=.Clone
        case "boolean": step.op=.Boolean
        case "int":
            step.op=.Integer
            if len(a)==4 {step.bounds={integer_text(a[2]),integer_text(a[3])}}
            else {step.bounds={integer_text(p["lo"]),integer_text(p["hi"])}}
        case: return BAD
        }
        append(&steps,step)
    }
    plan,ok:=h.branch_plan(steps[:])
    if !ok {return BAD}
    window:Branch_Window
    for key in ([]string{"fail_at","fail_through"}) {
        if key in p {
            text:=integer_text(p[key])
            if text=="" {return BAD}
            if key=="fail_at" {window.low=h.big_number(text)} else {window.high=h.big_number(text)}
        }
    }
    blob:=""
    if replay {
        blob=req["blob"].(string) or_else ""
        if blob=="" || window.low==nil {return BAD}
    }
    run,valid:=h.branch_check(&plan,u64(num(req["seed"])),int(req["budget"].(i64) or_else i64(budget)),
        p["shrink"].(bool) or_else false,branch_failed,&window,blob)
    if !valid {return BAD}
    b:=strings.builder_make()
    strings.write_string(&b,replay ? `{"event":` : `{"trace":[`)
    draws:=""
    for e,i in run.trace {
        if i>0 {strings.write_byte(&b,',')}
        fields:=make([]string,len(e.draws))
        for x,j in e.draws {fields[j]=branch_value(x)}
        draws=fmt.tprintf("[%s]",strings.join(fields,","))
        verdict:=e.verdict==.Overrun ? "interrupted" : e.verdict==.Failed ? "fail" : "pass"
        fmt.sbprintf(&b,`{{"phase":"%s","verdict":"%s","draws":%s,"choice_nodes":%s`,e.phase,verdict,draws,branch_nodes(&plan,e))
        if e.phase=="shrink" {fmt.sbprintf(&b,`,"accepted":%v`,e.accepted)}
        strings.write_byte(&b,'}')
    }
    if replay {fmt.sbprintf(&b,`,"blob":"%s"}}`,run.blob)}
    else if run.blob!="" {fmt.sbprintf(&b,`],"result":{{"status":"fail","draws":%s,"blob":"%s"}}}}`,draws,run.blob)}
    else {strings.write_string(&b,`],"result":{"status":"pass"}}`)}
    return strings.to_string(b)
}
