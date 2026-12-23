package hegel_tests

import "core:testing"
import "core:math"
import h "../hegel"

@(test)
float_domains :: proc(t:^testing.T) {
    h.test(t,proc(tc:^h.Test_Case) {
        x:=h.draw(tc,h.floats(f32,-1,1))
        y:=h.draw(tc,h.floats(f64,0,1))
        h.expect(tc,-1<=x && x<=1)
        h.expect(tc,0<=y && y<=1)
    },quiet(128))
    negative_zero:=transmute(f64)u64(1<<63)
    _,ok:=h.float_domain(64,0,negative_zero)
    testing.expect(t,!ok)
    _,ok=h.float_domain(32,0.1,1)
    testing.expect(t,!ok)
    _,ok=h.float_domain(64,math.nan_f64(),1)
    testing.expect(t,!ok)
}

@(test)
float_width_replay :: proc(t:^testing.T) {
    property :: proc(tc:^h.Test_Case,expected:^u64) {
        x:=h.draw(tc,h.floats(f32))
        if transmute(u64)f64(x)==expected^ {h.fail(tc,"projected")}
    }
    expected:=u64(0x47ed891d20000000)
    first:=h.run_with_data(&expected,property,{seed=9,test_cases=1})
    defer h.destroy_run_result(&first)
    testing.expect(t,first.status==.Failed)
    if first.status!=.Failed {return}
    blob:=first.failures[0].blob
    testing.expect(t,blob=="AAEAAAACNQXqTEdiT84=")
    again:=h.run_with_data(&expected,property,{reproduce=blob})
    defer h.destroy_run_result(&again)
    testing.expect(t,again.status==.Failed && again.failures[0].blob==blob)
    expected+=1
    fixed:=h.run_with_data(&expected,property,{reproduce=blob})
    defer h.destroy_run_result(&fixed)
    testing.expect(t,fixed.status==.Passed)
    // Projection is positive but the original choice is negative.
    changed:=h.run(proc(tc:^h.Test_Case) {
        _=h.draw(tc,h.floats(f32,0))
    },{reproduce=blob})
    defer h.destroy_run_result(&changed)
    testing.expect(t,changed.status==.Error)
}

@(test)
float_payloads :: proc(t:^testing.T) {
    h.test(t,proc(tc:^h.Test_Case) {
        mantissa:=h.draw(tc,h.integers(u64,1,(1<<52)-1))
        for raw in ([4]u64{0,1<<63,0x7ff0000000000000 | mantissa,0xfff8000000000000 | mantissa}) {
            blob:=h.encode([]h.Value{{x=i128(raw),floating=true}})
            x:u64
            result:=h.run_with_data(&x,proc(tc:^h.Test_Case,out:^u64) {
                out^=transmute(u64)h.draw(tc,h.floats(f64))
            },{reproduce=blob})
            defer h.destroy_run_result(&result)
            h.expect(tc,result.status==.Passed && x==raw)
        }
    },quiet(32))
}
