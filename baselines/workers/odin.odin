package main

import "core:bufio"
import "core:encoding/json"
import "core:fmt"
import "core:io"
import "core:os"
import "core:strings"
import h "baseline:hegel"

Program :: struct {
    kind: string,
    lo, hi, scale, offset, fail_at, fail_through, multiple_of: i64,
    minimum, maximum: int,
    even_only, suppress_filter: bool,
    p: f64,
}
Request :: struct {
    program: Program,
    seed: u64,
    budget: int,
    blob: string,
}
p: Program
can_fail, upper, pending, started: bool

affine :: proc(x: i64) -> i64 {
    return x*p.scale + p.offset
}

finish_interruption :: proc() {
    if pending {
        fmt.print(`{"draws":[],"verdict":"interrupted"}`)
        pending = false
    }
}

property :: proc(tc: ^h.Test_Case) {
    finish_interruption()
    if started { fmt.print(",") }
    pending, started = true, true
    x: i64
    ints := h.integers(i64, p.lo, p.hi)
    switch p.kind {
    case "boolean", "weighted":
        value := h.draw(tc, h.booleans(p.kind == "boolean" ? 0.5 : p.p))
        fmt.print("{"); fmt.printf(`"draws":[%v]`, value)
    case "integer":
        x = h.draw(tc, ints)
        fmt.print("{"); fmt.printf(`"draws":[%d]`, x)
    case "affine":
        x = h.draw(tc, h.mapped(ints, affine))
        fmt.print("{"); fmt.printf(`"draws":[%d]`, x)
    case "dependent":
        x = h.draw(tc, ints)
        y := h.draw(tc, ints)
        z := h.draw(tc, h.integers(i64, min(x,y), max(x,y)))
        fmt.print("{"); fmt.printf(`"draws":[%d,%d,%d]`, x, y, z)
    case "list":
        list := h.draw(tc, h.lists(ints, p.minimum, p.maximum))
        fmt.print(`{"draws":[[`)
        for v,i in list {
            if i > 0 { fmt.print(",") }
            fmt.print(v)
            x += v
        }
        fmt.print("]]")
    case: panic("unsupported")
    }
    pending = false
    if (p.even_only && x%2 != 0) || (p.multiple_of != 0 && x%p.multiple_of != 0) {
        fmt.print(`,"verdict":"reject"}`)
        h.assume(tc, false)
    } else if can_fail && x >= p.fail_at && (!upper || x <= p.fail_through) {
        fmt.print(`,"verdict":"fail"}`)
        h.fail(tc, "baseline counterexample")
    } else {
        fmt.print(`,"verdict":"pass"}`)
    }
}

main :: proc() {
    fmt.print("{"); fmt.printf("\"core\":\"%s\",\"compiler\":\"%s\"}\n", h.engine_version(), ODIN_VERSION)
    reader: bufio.Reader
    bufio.reader_init(&reader, io.to_reader(os.to_stream(os.stdin)))
    for {
        line, err := bufio.reader_read_string(&reader, '\n', context.temp_allocator)
        if err != nil { break }
        req: Request
        if parse := json.unmarshal(transmute([]byte)line, &req, allocator=context.temp_allocator); parse != nil {
            fmt.println(`{"error":"invalid request"}`)
            continue
        }
        p = req.program
        can_fail = strings.contains(line, `"fail_at"`)
        upper = strings.contains(line, `"fail_through"`)
        pending, started = false, false
        settings := h.Settings{test_cases=req.budget, seed=req.seed, database="", derandomize=false,
                               report_multiple_failures=false, print_blob=false, reproduce=req.blob,
                               verbosity=h.Verbosity.Quiet, phases=h.Phases{.Generate, .Shrink}}
        if p.suppress_filter { settings.suppress_health_checks = h.Health_Checks{.Filter_Too_Much} }
        fmt.print(`{"trace":[`)
        result := h.run(property, settings)
        finish_interruption()
        status := "pass"
        if result.status == .Failed { status = "fail" }
        if result.status == .Error {
            status = "error"
            if strings.contains(result.error, "FilterTooMuch") { status = "health_check" }
            if strings.contains(result.error, "Unsatisfiable") { status = "unsatisfiable" }
        }
        fmt.printf("],\"status\":\"%s\"}\n", status)
        h.destroy_run_result(&result)
        free_all(context.temp_allocator)
    }
}
