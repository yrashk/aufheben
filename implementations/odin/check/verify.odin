#+feature dynamic-literals
package main

import j "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"

same :: proc(a,b: j.Value) -> bool {
    if any(a).id!=any(b).id {return false}
    switch x in a {
    case j.Object:
        y := b.(j.Object)
        if len(x)!=len(y) {return false}
        for key,v in x {if key not_in y || !same(v,y[key]) {return false}}
    case j.Array:
        y := b.(j.Array)
        if len(x)!=len(y) {return false}
        for v,i in x {if !same(v,y[i]) {return false}}
    case j.Null:
    case i64: return x==b.(i64)
    case f64: return x==b.(f64)
    case bool: return x==b.(bool)
    case string: return x==b.(string)
    }
    return true
}

verify :: proc(paths: []string) {
    runs,calls,replays,skipped := 0,0,0,0
    for path in paths {
        arena: virtual.Arena
        assert(virtual.arena_init_growing(&arena)==nil)
        defer virtual.arena_destroy(&arena)
        context.allocator = virtual.arena_allocator(&arena)
        context.temp_allocator = context.allocator
        bytes,err := os.read_entire_file(path,context.allocator)
        assert(err==nil)
        v,parse := j.parse(bytes,.JSON,true)
        assert(parse==nil)
        doc := v.(j.Object)
        settings := doc["settings"].(j.Object) or_else j.Object{}
        budget := int(settings["test_cases"].(i64) or_else 32)
        for entry,i in doc["runs"].(j.Array) {
            row := entry.(j.Object)
            p := row["program"].(j.Object)
            if !supported(p) || p["kind"].(string)=="tuple" {skipped+=1; continue}
            expected := row["trace"].(j.Array)
            result := row["result"].(j.Object)
            actual := run(row,budget)
            output,problem := j.parse(actual,.JSON,true)
            obj := output.(j.Object) or_else j.Object{}
            if problem!=nil || !same(row["trace"],obj["trace"]) || !same(row["result"],obj["result"]) {
                trace := obj["trace"].(j.Array) or_else j.Array{}
                fmt.eprintln(path,i,problem,len(expected),len(trace),actual[:min(len(actual),280)])
                for e,n in expected {
                    if n>=len(trace) {break}
                    if !same(e,trace[n]) {fmt.eprintln(n,e,trace[n]); break}
                }
                os.exit(1)
            }
            runs+=1
            calls+=len(expected)
            if "blob" in result {
                req := j.Object{"op"="replay","program"=p,"blob"=result["blob"]}
                replay,problem := j.parse(run(req),.JSON,true)
                r := replay.(j.Object)
                if problem!=nil || !same(r["event"],expected[len(expected)-1]) || !same(r["blob"],result["blob"]) {
                    fmt.eprintln(path,i,"replay",r)
                    os.exit(1)
                }
                replays+=1
            }
        }
    }
    assert(runs>0)
    fmt.println(runs,"runs",calls,"callbacks",replays,"replays",skipped,"unsupported")
}
