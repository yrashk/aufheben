package hegel_tests

import "core:testing"
import h "../hegel"

@(test)
nested_thresholds :: proc(t: ^testing.T) {
    h.test(t,proc(tc: ^h.Test_Case) {
        threshold := h.draw(tc,h.integers(int,1,64))
        prop :: proc(tc: ^h.Test_Case, boundary: ^int) {
            if h.draw(tc,h.integers(int,0,128),"x") >= boundary^ {h.fail(tc,"threshold")}
        }
        r := h.run_with_data(&threshold,prop,quiet())
        defer h.destroy_run_result(&r)
        h.expect(tc,r.status==.Failed)
        replay := h.run_with_data(&threshold,prop,{reproduce=r.failures[0].blob})
        defer h.destroy_run_result(&replay)
        h.expect(tc,replay.status==.Failed)
        h.expect(tc,replay.failures[0].blob==r.failures[0].blob)
        above := threshold+1
        fixed := h.run_with_data(&above,prop,{reproduce=r.failures[0].blob})
        defer h.destroy_run_result(&fixed)
        h.expect(tc,fixed.status==.Passed)
    },quiet(32))
}

@(test)
large_tail :: proc(t: ^testing.T) {
    x: u64
    r := h.run_with_data(&x,proc(tc: ^h.Test_Case,x: ^u64) {
        x^ = h.draw(tc,h.integers(u64,1<<63,(1<<63)+(1<<48)))
    },{test_cases=1,seed=2997623593404310832})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,x,u64(9223642459002996736))
}

@(test)
no_valid_inputs :: proc(t: ^testing.T) {
    calls := 0
    r := h.run_with_data(&calls,proc(tc: ^h.Test_Case,n: ^int) {
        n^ += 1
        x := h.draw(tc,h.integers(int,1,1))
        h.assume(tc,x%2==0)
    },{test_cases=10,seed=1,suppress_health_checks=h.Health_Checks{.Filter_Too_Much}})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,calls,459)
    testing.expect_value(t,r.error,"Unsatisfiable")
}

@(test)
wrong_tape_type :: proc(t: ^testing.T) {
    r := h.run(proc(tc: ^h.Test_Case) {
        h.draw(tc,h.booleans())
        h.fail(tc,"boolean")
    },quiet())
    defer h.destroy_run_result(&r)
    other := h.run(proc(tc: ^h.Test_Case) {
        h.draw(tc,h.integers(int))
    },{reproduce=r.failures[0].blob})
    defer h.destroy_run_result(&other)
    testing.expect_value(t,other.status,h.Run_Status.Error)
}

History :: struct {
    values: [128]i128,
    accepted: [128]bool,
    count: int,
}

record :: proc(data: rawptr,phase: string,nodes: []h.Node,kind: h.Outcome_Kind,accepted: bool) {
    history := (^History)(data)
    history.values[history.count] = nodes[0].value.x
    history.accepted[history.count] = accepted
    history.count += 1
}

@(test)
scalar_probes :: proc(t: ^testing.T) {
    hist: History
    s := h.Settings{seed=1,test_cases=1,observe=record,observer_data=&hist}
    zero := h.run(proc(tc: ^h.Test_Case) {
        if h.draw(tc,h.integers(int,0,2))<=1 {h.fail(tc,"zero")}
    },s)
    defer h.destroy_run_result(&zero)
    testing.expect_value(t,hist.count,9)
    testing.expect_value(t,hist.values[6],i128(0))
    testing.expect(t,!hist.accepted[6])
    testing.expect_value(t,hist.values[7],i128(2))
    hist = {}
    s.seed = 52
    reflected := h.run(proc(tc: ^h.Test_Case) {
        x := h.draw(tc,h.integers(int,-170,-1))
        h.assume(tc,x%5==0)
        if x<=-26 {h.fail(tc,"reflected")}
    },s)
    defer h.destroy_run_result(&reflected)
    for x,i in ([3]i128{-35,-34,-3}) {testing.expect_value(t,hist.values[i+41],x)}
    testing.expect_value(t,hist.values[hist.count-1],i128(-30))
}

@(test)
mapped_pair :: proc(t: ^testing.T) {
    Pair :: struct {a,b: int}
    pair: Pair
    r := h.run_with_data(&pair,proc(tc: ^h.Test_Case,p: ^Pair) {
        gen := h.integers(int,-9,9)
        p.a = h.draw(tc,h.mapped(gen,proc(x: int) -> int {return 4*x+2}))
        p.b = h.draw(tc,h.mapped(gen,proc(x: int) -> int {return 3*x+7}))
    },{seed=6672676797920625857,test_cases=11})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Passed)
    testing.expect_value(t,pair.a,-22)
    testing.expect_value(t,pair.b,-11)
}

@(test)
extending_a_mutation :: proc(t: ^testing.T) {
    last: [3]int
    r := h.run_with_data(&last,proc(tc: ^h.Test_Case,xs: ^[3]int) {
        gen := h.integers(int,0,2)
        xs^ = {}
        xs[0] = h.draw(tc,gen)
        for i in 0..<xs[0] {xs[i+1]=h.draw(tc,gen)}
    },{seed=4,test_cases=11})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Passed)
    testing.expect_value(t,last,[3]int{2,2,1})
}

@(test)
counted_minima :: proc(t: ^testing.T) {
    Example :: struct {minimum,last: int}
    prop :: proc(tc: ^h.Test_Case,p: ^Example) {
        xs := h.counted_integers(tc,10,true)
        p.last=xs[0]
        if p.last>=p.minimum {h.fail(tc,"count")}
    }
    for n in 0..=10 {
        d := Example{minimum=n}
        r := h.run_with_data(&d,prop,{seed=1,test_cases=128})
        defer h.destroy_run_result(&r)
        testing.expect_value(t,r.status,h.Run_Status.Failed)
        testing.expect_value(t,d.last,n)
        if len(r.failures)!=1 {continue}
        blob := r.failures[0].blob
        if n==6 {testing.expect_value(t,blob,"AXicjcWxCQAADAJB00Rw/4EVXMAv/oiky75gwArCAFs=")}
        replay := h.run_with_data(&d,prop,{reproduce=blob})
        defer h.destroy_run_result(&replay)
        testing.expect_value(t,replay.status,h.Run_Status.Failed)
        d.minimum=11
        fixed := h.run_with_data(&d,prop,{reproduce=blob})
        defer h.destroy_run_result(&fixed)
        testing.expect(t,fixed.status!=.Failed)
    }
}

@(test)
dependent_bounds :: proc(t: ^testing.T) {
    last: [3]int
    prop :: proc(tc: ^h.Test_Case,xs: ^[3]int) {
        bit := h.integers(int,0,1)
        a := h.draw(tc,bit)
        b := h.draw(tc,bit)
        c := h.draw(tc,h.integers(int,min(a,b),max(a,b)))
        h.expect(tc,min(a,b)<=c && c<=max(a,b))
        xs^ = {a,b,c}
    }
    r := h.run_with_data(&last,prop,{seed=15755400384264957320,test_cases=11})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Passed)
    testing.expect_value(t,last,[3]int{1,1,1})
    stale := h.run_with_data(&last,prop,{reproduce="AXicY2YAAi5GBnSKEQACDwAm"}) // 0,0,1
    defer h.destroy_run_result(&stale)
    testing.expect_value(t,stale.status,h.Run_Status.Error)
}

@(test)
filter_retry_mutation :: proc(t: ^testing.T) {
    Trace :: struct {calls: int, exhausted, fresh: bool}
    observer :: proc(data: rawptr, phase: string, nodes: []h.Node, verdict: h.Outcome_Kind, accepted: bool) {
        tr := (^Trace)(data)
        if tr.calls==43 {
            tr.exhausted = verdict==.Overrun && len(nodes)==3 && nodes[0].value.x==0 &&
                nodes[1].value.x==4 && nodes[2].value.x == -4
        } else if tr.calls==44 {
            tr.fresh = verdict==.Passed && len(nodes)==1 && nodes[0].value.x==3
        }
        tr.calls+=1
    }
    trace: Trace
    r := h.run(proc(tc: ^h.Test_Case) {
        odd :: proc(x: int) -> bool {return x%2!=0}
        x := h.draw(tc,h.filtered(h.integers(int,-5,5),odd))
        h.expect(tc,odd(x))
    },{seed=8316709377438139648,test_cases=64,observe=observer,observer_data=&trace})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Passed)
    testing.expect(t,trace.exhausted && trace.fresh)
}

@(test)
list_replay_prefix :: proc(t: ^testing.T) {
    values := []h.Value{{flag=true,x=1},{x=3},{flag=true},{x=4}}
    blob := h.encode(values)
    defer delete(blob)
    prop :: proc(tc: ^h.Test_Case, min_size: ^int) {
        xs := h.draw(tc,h.lists(h.integers(int,0,9),min_size^,3))
        if len(xs)==1 && xs[0]==3 {h.fail(tc,"witness")}
    }
    size := 1
    result := h.run_with_data(&size,prop,{reproduce=blob})
    defer h.destroy_run_result(&result)
    testing.expect_value(t,result.status,h.Run_Status.Failed)
    short := h.encode(values[:3])
    defer delete(short)
    if len(result.failures)==1 {testing.expect_value(t,result.failures[0].blob,short)}
    size=2
    stale := h.run_with_data(&size,prop,{reproduce=blob})
    defer h.destroy_run_result(&stale)
    testing.expect_value(t,stale.status,h.Run_Status.Error)
}

@(test)
fixed_pair_limits :: proc(t: ^testing.T) {
    Audit :: struct {attempts,accepted: int, late: bool, final: [2]i128}
    observe :: proc(data: rawptr, phase: string, nodes: []h.Node, verdict: h.Outcome_Kind, accepted: bool) {
        audit := (^Audit)(data)
        if phase=="shrink" {
            if audit.accepted>=500 {audit.late=true}
            audit.attempts+=1
            if accepted {audit.accepted+=1}
        } else if phase=="final" && len(nodes)==2 {
            audit.final={nodes[0].value.x,nodes[1].value.x}
        }
    }
    audit: Audit
    result := h.run(proc(tc: ^h.Test_Case) {
        xs := h.draw(tc,h.lists(h.integers(i128,0,1<<60),2,2))
        if xs[0]+xs[1]>1<<60 {h.fail(tc,"sum")}
    },{seed=17511437125488159440,test_cases=31,observe=observe,observer_data=&audit})
    defer h.destroy_run_result(&result)
    testing.expect_value(t,result.status,h.Run_Status.Failed)
    testing.expect_value(t,audit.attempts,1092)
    testing.expect_value(t,audit.accepted,500)
    testing.expect_value(t,audit.final,[2]i128{33554432,1152921504573292545})
    testing.expect(t,!audit.late)
}

@(test)
pair_thresholds_and_replay :: proc(t: ^testing.T) {
    h.test(t,proc(tc: ^h.Test_Case) {
        Input :: struct {limit: int, last: [2]int}
        check :: proc(inner: ^h.Test_Case, input: ^Input) {
            xs := h.draw(inner,h.lists(h.integers(int,0,9),2,2))
            input.last={xs[0],xs[1]}
            if xs[0]+xs[1]>=input.limit {h.fail(inner,"sum")}
        }
        limit := h.draw(tc,h.integers(int,1,14))
        input := Input{limit=limit}
        r := h.run_with_data(&input,check,{seed=5,test_cases=256})
        defer h.destroy_run_result(&r)
        h.expect(tc,r.status==.Failed && len(r.failures)==1)
        h.expect(tc,input.last==[2]int{max(0,limit-9),min(9,limit)})
        settings := h.Settings{reproduce=r.failures[0].blob}
        replay := h.run_with_data(&input,check,settings)
        defer h.destroy_run_result(&replay)
        h.expect(tc,replay.status==.Failed && replay.failures[0].blob==r.failures[0].blob)
        input.limit+=1
        changed := h.run_with_data(&input,check,settings)
        defer h.destroy_run_result(&changed)
        h.expect(tc,changed.status==.Passed)
    },quiet(32))
}

@(test)
repeated_list_cuts :: proc(t:^testing.T) {
    Audit :: struct {calls,partials:int}
    observe :: proc(data:rawptr,phase:string,nodes:[]h.Node,verdict:h.Outcome_Kind,accepted:bool) {
        a := (^Audit)(data)
        if a.calls>=36 && a.calls<=38 && phase=="shrink" && verdict==.Overrun && !accepted && len(nodes)==5 {
            expected := [5]i128{1,0,1,2,1}
            matches := true
            for node,i in nodes {
                if node.value.flag!=(i%2==0) || node.value.x!=expected[i] {matches=false}
            }
            if matches {a.partials+=1}
        }
        a.calls+=1
    }
    Input :: struct {limit:int,last:[3]int}
    check :: proc(tc:^h.Test_Case,p:^Input) {
        xs := h.draw(tc,h.lists(h.integers(int,0,2),3,4))
        if len(xs)==3 {copy(p.last[:],xs)}
        total := 0
        for x in xs {total+=x}
        if total>=p.limit {h.fail(tc,"sum")}
    }
    for limit in 1..=2 {
        audit: Audit
        input := Input{limit=limit}
        r := h.run_with_data(&input,check,{seed=1451875,test_cases=1,observe=observe,observer_data=&audit})
        defer h.destroy_run_result(&r)
        testing.expect_value(t,r.status,h.Run_Status.Failed)
        testing.expect_value(t,audit.partials,3)
        testing.expect_value(t,audit.calls,limit==1 ? 58 : 63)
        testing.expect_value(t,input.last,[3]int{0,0,limit})
        if len(r.failures)!=1 {continue}
        settings := h.Settings{reproduce=r.failures[0].blob}
        replay := h.run_with_data(&input,check,settings)
        defer h.destroy_run_result(&replay)
        testing.expect(t,replay.status==.Failed && replay.failures[0].blob==r.failures[0].blob)
        input.limit+=1
        changed := h.run_with_data(&input,check,settings)
        defer h.destroy_run_result(&changed)
        testing.expect_value(t,changed.status,h.Run_Status.Passed)
    }
}

@(test)
repeated_list_redistribution :: proc(t:^testing.T) {
    Audit :: struct {calls,accepted:int,values:[4][5]i128}
    observe :: proc(data:rawptr,phase:string,nodes:[]h.Node,verdict:h.Outcome_Kind,accepted:bool) {
        a := (^Audit)(data)
        if a.calls>=89 && a.calls<=92 && accepted && len(nodes)==11 {
            for i in 0..<5 {a.values[a.calls-89][i]=nodes[2*i+1].value.x}
            a.accepted+=1
        }
        a.calls+=1
    }
    audit: Audit
    r := h.run(proc(tc:^h.Test_Case) {
        xs := h.draw(tc,h.lists(h.integers(int,0,2),5,7))
        total := 0
        for x in xs {total+=x}
        if total>=4 {h.fail(tc,"sum")}
    },{seed=4347296510,test_cases=9,observe=observe,observer_data=&audit})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Failed)
    testing.expect_value(t,audit.calls,164)
    testing.expect_value(t,audit.accepted,4)
    testing.expect_value(t,audit.values,[4][5]i128{{0,1,1,0,2},{0,1,0,1,2},{0,0,1,1,2},{0,0,0,2,2}})
}

@(test)
variable_list_thresholds :: proc(t:^testing.T) {
    h.test(t,proc(tc:^h.Test_Case) {
        Input :: struct {minimum,limit,total,size:int}
        check :: proc(inner:^h.Test_Case,input:^Input) {
            xs := h.draw(inner,h.lists(h.integers(int,0,9),input.minimum,5))
            input.size=len(xs)
            input.total=0
            for x in xs {input.total+=x}
            if input.total>=input.limit {h.fail(inner,"sum")}
        }
        p := Input{minimum=h.draw(tc,h.integers(int,0,4)),limit=h.draw(tc,h.integers(int,1,15))}
        r := h.run_with_data(&p,check,{seed=5,test_cases=256})
        defer h.destroy_run_result(&r)
        h.expect(tc,r.status==.Failed && len(r.failures)==1)
        h.expect(tc,p.total==p.limit && p.size==max(p.minimum,(p.limit+8)/9))
        settings := h.Settings{reproduce=r.failures[0].blob}
        replay := h.run_with_data(&p,check,settings)
        defer h.destroy_run_result(&replay)
        h.expect(tc,replay.status==.Failed && replay.failures[0].blob==r.failures[0].blob)
        p.limit+=1
        changed := h.run_with_data(&p,check,settings)
        defer h.destroy_run_result(&changed)
        h.expect(tc,changed.status==.Passed)
    },quiet(32))
}

@(test)
list_pass_order_after_deletion :: proc(t:^testing.T) {
    Audit :: struct {calls:int,deleted:bool,probes:[6][3]i128}
    observe :: proc(data:rawptr,phase:string,nodes:[]h.Node,verdict:h.Outcome_Kind,accepted:bool) {
        a := (^Audit)(data)
        if a.calls==130 {a.deleted=accepted && len(nodes)==7}
        if a.calls>=131 && a.calls<=136 && len(nodes)==7 {
            for i in 0..<3 {a.probes[a.calls-131][i]=nodes[2*i+1].value.x}
        }
        a.calls+=1
    }
    audit: Audit
    r := h.run(proc(tc:^h.Test_Case) {
        xs := h.draw(tc,h.lists(h.integers(int,0,3),3,5))
        total := 0
        for x in xs {total+=x}
        if total>=9 {h.fail(tc,"sum")}
    },{seed=1451900,test_cases=3,observe=observe,observer_data=&audit})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Failed)
    testing.expect_value(t,audit.calls,198)
    testing.expect(t,audit.deleted)
    testing.expect_value(t,audit.probes,[6][3]i128{{3,0,3},{3,1,3},{3,3,0},{3,3,1},{3,3,2},{1,1,1}})
}

@(test)
binary_tree_limits :: proc(t: ^testing.T) {
    h.test(t,proc(tc: ^h.Test_Case) {
        Stats :: struct {leaves,depth: int}
        combine :: proc(a,b: Stats) -> Stats {
            return {a.leaves+b.leaves,1+max(a.depth,b.depth)}
        }
        tree := h.binary_tree(h.just(Stats{1,0}),combine,5,7)
        result := h.draw(tc,tree)
        h.expect(tc,1<=result.leaves && result.leaves<=7 && result.depth<=5)
    },{test_cases=256,seed=1451982})
}

@(test)
binary_tree_span_mutation :: proc(t: ^testing.T) {
    // F168. Omitting the target from the root span gives two leaves on call 12.
    counts := make([dynamic]int,0,12)
    defer delete(counts)
    property :: proc(tc: ^h.Test_Case, rows: ^[dynamic]int) {
        add :: proc(a,b: int) -> int {return a+b}
        count := h.draw(tc,h.binary_tree(h.integers(int,1,1),add,1,127))
        append(rows,count)
    }
    r := h.run_with_data(&counts,property,{seed=3812040369152456223,test_cases=12})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Passed)
    testing.expect(t,len(counts)==12 && counts[11]==1)
}

@(test)
binary_tree_retry_replay :: proc(t: ^testing.T) {
    // F166. The first leaf is -2. Only the second attempt [3,0] survives.
    property :: proc(tc: ^h.Test_Case, target: ^int) {
        add :: proc(a,b: int) -> int {return a+b}
        value := h.draw(tc,h.binary_tree(h.integers(int,-3,3),add,2,11))
        if value==target^ {h.fail(tc,"tree")}
    }
    tape :: "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
    target := 3
    r := h.run_with_data(&target,property,{reproduce=tape})
    defer h.destroy_run_result(&r)
    testing.expect(t,r.status==.Failed && r.failures[0].blob==tape)
    target = -2
    changed := h.run_with_data(&target,property,{reproduce=tape})
    defer h.destroy_run_result(&changed)
    testing.expect_value(t,changed.status,h.Run_Status.Passed)
}

@(test)
binary_tree_forced_stop :: proc(t: ^testing.T) {
    // F169. The third stop is forced. Only this terminal marker may be absent.
    property :: proc(tc: ^h.Test_Case) {
        add :: proc(a,b: int) -> int {return a+b}
        value := h.draw(tc,h.binary_tree(h.integers(int,1,3),add,0,1))
        if value==3 {h.fail(tc,"tree")}
    }
    expected :: "AXic42RgYGBkYOBiBNFAAGUyIZjMjAwABKwAOQ=="
    for tape in ([]string{
        "AAgAAAABAAAKAQAAAAEBAQEAAAoBAAAAAgEBAQAACgEAAAAD",
        "AAkAAAABAAAKAQAAAAEBAQEAAAoBAAAAAgEBAQAACgEAAAADAAoBAAAAAg==",
    }) {
        r := h.run(property,{reproduce=tape})
        defer h.destroy_run_result(&r)
        testing.expect_value(t,r.status,h.Run_Status.Failed)
        if r.status==.Failed {testing.expect_value(t,r.failures[0].blob,expected)}
    }
    short := h.run(property,{reproduce="AAIAAAABAAAKAQAAAAE="})
    defer h.destroy_run_result(&short)
    testing.expect_value(t,short.status,h.Run_Status.Error)
}

@(test)
big_integer_round_trip :: proc(t: ^testing.T) {
    // Reference failures for singleton ranges, seed 3 and budget 1.
    Example :: struct {decimal,blob: string, changed: bool}
    property :: proc(tc: ^h.Test_Case,data: ^Example) {
        x := h.big_number(data.decimal)
        draw := h.draw(tc,h.big_integers(x,x))
        if (h.big_cmp(draw,x)==0)!=data.changed {h.fail(tc,"wide")}
    }
    for &item in ([]Example{
        {decimal="170141183460469231731687303715884105728",blob="AXicY2QAAi5BBgzQwAAAA3cAnQ=="},
        {decimal="-170141183460469231731687303715884105729",blob="AXicY2QAAi5BIPEfFdT/BwCZ3hCM"},
        {decimal="115792089237316195423570985008687907853269984665640564039457584007913129639973",blob="AXicY2QAAi5FIKHKgB8wAgALXQBT"},
        {decimal="-115792089237316195423570985008687907853269984665640564039457584007913129639974",blob="AXicY2QAAi5FIHHrP37wDwAwviDm"},
        // 2^1087 needs a sign byte and a 147-byte tape.
        {decimal="1658079259093488585543641880321370579349968074867852233579735924960709341741017881738939463282172923864572541864483323178105313176664420162494573772314529873277070739673631632297712908223227628267436176822048727601659965304215082587079502689477915085543915982949243040172715332527968276743670394950828083309016741815037909270528",blob="AXiczcAxAQAADMKw7p1qXlyDDHLUmxkiUycBFQ=="},
        // A seven-byte repeating pattern at the 48- and 128-byte
        // dynamic DEFLATE boundaries, including the ten-byte record header.
        {decimal="198127740476133094201177930394473666474063771193148360595623784441883702740576311996681827",
         blob="AXicfcVBFQAABARRe3XRQgh1PHX00UcQm8Ac5kOYOpc9a1E/OGS3EVA="},
        {decimal="-616928355279869359551426989354784315643022509660337355058288599201964835577807533533447977968041060241769825568364145899671927752745089854701417893717686654710033521561679878713582853725407256248699668033882050413877809316425205792520334011140626990031293916802273182755821645827684",
         blob="AXicvcVBEQAABAVRriroo4+LMEYdfSQwfgp72MeEJLBy0+n8ZQ/OiD+u"},
    }) {
        r := h.run_with_data(&item,property,{seed=3,test_cases=1})
        defer h.destroy_run_result(&r)
        testing.expect(t,r.status==.Failed && r.failures[0].blob==item.blob)
        replay := h.run_with_data(&item,property,{reproduce=item.blob})
        defer h.destroy_run_result(&replay)
        testing.expect(t,replay.status==.Failed && replay.failures[0].blob==item.blob)
        item.changed=true
        changed := h.run_with_data(&item,property,{reproduce=item.blob})
        defer h.destroy_run_result(&changed)
        testing.expect_value(t,changed.status,h.Run_Status.Passed)
    }
}

@(test)
big_integer_signed_interval :: proc(t: ^testing.T) {
    h.test(t,proc(tc: ^h.Test_Case) {
        low :: "-850705917302346158658436518579420528639"
        lo,hi := h.big_number(low),h.big_number("340282366920938463463374607431768211456")
        h.expect(tc,h.big_text(lo)==low)
        x := h.draw(tc,h.big_integers(lo,hi))
        h.expect(tc,h.big_cmp(lo,x)<=0 && h.big_cmp(x,hi)<=0)
        h.expect(tc,h.big_cmp(x,h.big_number(h.big_text(x)))==0)
    },{seed=1451990,test_cases=256})
}

@(test)
address_component_mutation :: proc(t: ^testing.T) {
    // F178. Copying octets separately changes the eleventh address.
    rows := make([dynamic]u32,0,11)
    defer delete(rows)
    property :: proc(tc: ^h.Test_Case, values: ^[dynamic]u32) {
        append(values, h.draw(tc,h.ipv4()))
    }
    r := h.run_with_data(&rows,property,{seed=6260705749513799524,test_cases=11})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Passed)
    testing.expect(t,len(rows)==11 && rows[10]==0x07ec267f)
}

@(test)
ip_uuid_failure_tape :: proc(t: ^testing.T) {
    property :: proc(tc: ^h.Test_Case, version: ^u128) {
        ip := h.draw(tc,h.ipv4_in(0xc0000200,24))
        _ = h.draw(tc,h.ipv6())
        id := h.draw(tc,h.uuids(4))
        if ip>>8==0xc00002 && id>>76 & 15==version^ && id>>62 & 3==2 {
            h.fail(tc,"network and UUID match")
        }
    }
    v := u128(4)
    r := h.run_with_data(&v,property,{seed=1452046,test_cases=1})
    defer h.destroy_run_result(&r)
    testing.expect_value(t,r.status,h.Run_Status.Failed)
    if len(r.failures)==0 {return}
    blob := r.failures[0].blob
    replay := h.run_with_data(&v,property,{reproduce=blob})
    defer h.destroy_run_result(&replay)
    testing.expect(t,replay.status==.Failed && replay.failures[0].blob==blob)
    v = 5
    fixed := h.run_with_data(&v,property,{reproduce=blob})
    defer h.destroy_run_result(&fixed)
    testing.expect_value(t,fixed.status,h.Run_Status.Passed)
}

@(test)
unused_text_after_integer :: proc(t: ^testing.T) {
    context.allocator = context.temp_allocator
    blob :: "AAIAAAAACgEAAAAABAEAAAAA2AAA"
    values,ok := h.decode(blob)
    testing.expect(t,ok)
    if !ok {return}
    testing.expect(t,len(values)==2 && len(values[1].sized_record)==9)
    testing.expect(t,h.encode(values)==blob)
    _,short := h.decode("AAIAAAAACgEAAAAABAEAAAAA2AA=")
    testing.expect(t,!short)
}

@(test)
big_dependent_interval :: proc(t: ^testing.T) {
    h.test(t,proc(tc: ^h.Test_Case) {
        gen := h.big_integers(h.big_number("340282366920938463463374607431768211456"),
                              h.big_number("340282366920938463463374607431768211712"))
        a := h.draw(tc,gen)
        b := h.draw(tc,gen)
        if h.big_cmp(a,b)>0 {a,b = b,a}
        x := h.draw(tc,h.big_integers(a,b))
        h.expect(tc,h.big_cmp(a,x)<=0 && h.big_cmp(x,b)<=0)
    },{seed=688,test_cases=31})
}

@(test)
counted_wide_replay :: proc(t: ^testing.T) {
    prop :: proc(tc: ^h.Test_Case) {
        xs := h.counted_integers(tc,2147483647,true)
        if len(xs)==3 && xs[0]==2 && xs[1]==1 && xs[2]==1073741823 {h.fail(tc,"two readings")}
    }
    for values,i in ([][]h.Value{{{x=2},{x=1},{x=1073741823}},{{x=2},{x=1},{x=1073741824}},{{x=2147483647}}}) {
        blob := h.encode(values)
        defer delete(blob)
        result := h.run(prop,{reproduce=blob})
        defer h.destroy_run_result(&result)
        testing.expect_value(t,result.status,i==0 ? h.Run_Status.Failed : h.Run_Status.Error)
    }
}
