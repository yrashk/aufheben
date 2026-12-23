package hegel_tests

import h "../hegel"
import "core:testing"
import "core:mem/virtual"

branch_threshold :: proc(xs: []h.Value,data: rawptr) -> bool {
    return h.big_cmp(h.branch_sum(xs),h.big_number((^string)(data)^))>=0
}

@(test)
branch_minima :: proc(t:^testing.T) {
    arena:virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    context.temp_allocator=context.allocator
    // Equal domains in one stream can transfer a full sum. Distinct
    // children have a creation order, even if drawn in reverse.
    counts:=[3]int{82,129,167}
    first:=[3]string{"0","17","8"}
    second:=[3]string{"17","0","9"}
    for i in 0..<3 {
        steps:[dynamic]h.Branch_Step
        append(&steps,h.Branch_Step{op=.Clone})
        if i>0 {append(&steps,h.Branch_Step{op=.Clone,source=i-1})}
        append(&steps,h.Branch_Step{op=.Integer,source=i==0 ? 1 : 2,bounds={"0","100"}})
        append(&steps,h.Branch_Step{op=.Integer,source=i==2 ? 2 : 1,bounds={"0",i==2 ? "9" : "100"}})
        p,valid:=h.branch_plan(steps[:])
        testing.expect(t,valid)
        threshold:="17"
        r,ok:=h.branch_check(&p,42,32,true,branch_threshold,&threshold)
        testing.expect(t,ok && len(r.trace)==counts[i])
        xs,read:=h.branch_replay(&p,r.blob)
        testing.expect(t,read && len(xs)==2)
        testing.expect(t,xs[0].wide==first[i])
        testing.expect(t,xs[1].wide==second[i])
        threshold="18"
        repaired,again:=h.branch_check(&p,42,32,true,branch_threshold,&threshold,r.blob)
        testing.expect(t,again && repaired.blob==r.blob && repaired.trace[0].verdict==.Passed)
    }
}

@(test)
branch_interleaving :: proc(t:^testing.T) {
    arena:virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    context.temp_allocator=context.allocator
    steps:=[]h.Branch_Step{
        {op=.Clone},{op=.Clone},{op=.Clone,source=1},
        {op=.Integer,source=2,bounds={"18446744073709551616","18446744073709551700"}},
        {op=.Boolean,source=1},{op=.Integer,source=2,bounds={"-5","8"}},
    }
    p,ok:=h.branch_plan(steps)
    testing.expect(t,ok)
    swapped:=make([]h.Branch_Step,len(steps))
    copy(swapped,steps)
    swapped[3],swapped[4]=swapped[4],swapped[3]
    q,qok:=h.branch_plan(swapped)
    testing.expect(t,qok)
    for seed in 0..<64 {
        root:=h.seeded(u64(seed))
        xs:=h.branch_sample(&p,h.child(&root),false)
        tape:=h.branch_blob(&p,xs)
        ys,valid:=h.branch_replay(&q,tape)
        testing.expect(t,valid && ys[0]==xs[1] && ys[1]==xs[0] && ys[2]==xs[2])
        testing.expect(t,h.branch_blob(&q,ys)==tape)
    }
    invalid:=[]h.Branch_Step{{op=.Clone,source=1}}
    _,accepted:=h.branch_plan(invalid)
    testing.expect(t,!accepted)
}
