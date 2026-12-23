package main

import j "core:encoding/json"
import "core:fmt"
import "core:slice"
import "core:strings"
import h "../hegel"

// Structural labels identify compatible generators independent of bounds.
shape :: proc(p: j.Object) -> h.Label {
    kind := p["kind"].(string)
    if kind == "weighted" { kind = "boolean" }
    label := u64(0xcbf29ce484222325)
    for c in transmute([]byte)kind {label = (label ~ u64(c))*0x100000001b3}
    if kind=="tuple" || kind=="branch" {
        for part in p["parts"].(j.Array) {label=h.combine_labels(label,shape(part.(j.Object)))}
    } else if kind=="sequence" {label=h.combine_labels(label,shape(p["element"].(j.Object)))}
    return label
}

json_text :: proc(v: j.Value) -> string {
    bytes,err := j.marshal(v)
    assert(err==nil)
    return string(bytes)
}

integer_array :: proc(xs: []i128) -> string {
    items := make([]string,len(xs))
    for x,i in xs {items[i]=wire(x)}
    return fmt.tprintf("[%s]",strings.join(items,","))
}

draw_population :: proc(tc: ^h.Test_Case,p: j.Object) -> string {
    kind := p["kind"].(string)
    values := p["values"].(j.Array)
    n := len(values)
    lo,hi := int(num(p["minimum"])),min(n,int(num(p["maximum"])))
    if kind=="permutation" {lo,hi=n,n}
    coll := h.new_collection(tc,kind,lo,hi)
    pool := make([dynamic]int,n)
    for &x,i in pool {x=i}
    chosen: [dynamic]int
    items: [dynamic]string
    for len(pool)>0 && h.collection_more(tc,coll) {
        i := int(h.integer_choice(tc,0,i128(len(pool)-1)))
        index := pool[i]
        ordered_remove(&pool,i)
        if kind=="dict" {
            value := h.draw(tc,h.booleans())
            append(&items,fmt.tprintf("%s:%v",json_text(values[index]),value))
        } else {append(&chosen,index)}
    }
    if kind=="dict" {return fmt.tprintf("{{%s}}",strings.join(items[:],","))}
    if kind=="subsequence" {slice.sort(chosen[:])}
    for index in chosen {append(&items,json_text(values[index]))}
    return fmt.tprintf("[%s]",strings.join(items[:],","))
}

draw_value :: proc(tc: ^h.Test_Case,p: j.Object) -> string {
    kind := p["kind"].(string)
    switch kind {
    case "ipv4","ipv6":
        if kind=="ipv6" && (!(p["mixed"].(bool) or_else false) || h.address_version(tc)==6) {
            return fmt.tprintf(`"%032x"`,h.draw(tc,h.ipv6()))
        }
        gen := h.ipv4()
        if "base" in p {gen=h.ipv4_in(u32(num(p["base"])),uint(num(p["prefix"])))}
        x := h.draw(tc,gen)
        return fmt.tprintf(`"%d.%d.%d.%d"`,x>>24,x>>16 & 255,x>>8 & 255,x & 255)
    case "uuid":
        gen := h.uuids(u8(num(p["version"])),p["allow_nil"].(bool) or_else false)
        return fmt.tprintf(`"%032x"`,h.draw(tc,gen))
    case "tree":
        // Convert leaves inside their existing generator spans. A separate
        // mapped generator would change the mutation groups.
        leaf :: proc(tc: ^h.Test_Case,data: rawptr) -> string {
            spec := (^j.Object)(data)
            return wire(h.integer_choice(tc,num(spec^["lo"]),num(spec^["hi"])))
        }
        pair :: proc(a,b: string) -> string {return fmt.tprintf("[%s,%s]",a,b)}
        spec := p
        gen := h.Generator(string){leaf,&spec,h.label_of("hegel_odin.integers")}
        return h.draw(tc,h.binary_tree(gen,pair,int(num(p["depth"])),int(num(p["leaves"]))))
    case "constant": return json_text(h.draw(tc,h.just(p["value"])))
    case "sample": return json_text(h.draw(tc,h.sampled_from(p["values"].(j.Array)[:])))
    case "tuple","branch","sequence":
        h.start_span(tc,shape(p))
        defer h.stop_span(tc)
        items: [dynamic]string
        if kind=="sequence" {
            coll := h.new_collection(tc,kind,int(num(p["minimum"])),int(num(p["maximum"])))
            for h.collection_more(tc,coll) {append(&items,draw_value(tc,p["element"].(j.Object)))}
        } else {
            parts := p["parts"].(j.Array)
            if kind=="branch" {
                i := h.integer_choice(tc,0,i128(len(parts)-1))
                return draw_value(tc,parts[int(i)].(j.Object))
            }
            for part in parts {append(&items,draw_value(tc,part.(j.Object)))}
        }
        return fmt.tprintf("[%s]",strings.join(items[:],","))
    case "permutation","subsequence","dict":
        return draw_population(tc,p)
    case "unique","set":
        gen := h.integers(i128,num(p["lo"]),num(p["hi"]))
        lo,hi := int(num(p["minimum"])),int(num(p["maximum"]))
        if kind=="unique" {return integer_array(h.draw(tc,h.unique_lists(gen,lo,hi)))}
        keys := h.draw(tc,h.sets(gen,lo,hi))
        xs := make([dynamic]i128,0,len(keys))
        for k in keys {append(&xs,k)}
        slice.sort(xs[:])
        return fmt.tprintf(`["set",%s]`,integer_array(xs[:]))
    case "flatmap":
        n := h.draw(tc,h.integers(int,int(num(p["lo"])),int(num(p["hi"]))))
        flags := h.draw(tc,h.lists(h.booleans(),n,n))
        return fmt.tprintf("[%d,%v]",n,flags)
    case:
        item,_ := draw_scalar(tc,p)
        return item
    }
}
