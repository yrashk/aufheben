package main

import "core:math"
import "core:fmt"
import "core:strconv"
import j "core:encoding/json"
import h "../hegel"

domain :: proc(p:j.Object) -> (h.Float_Domain,bool) {
    bound :: proc(p:j.Object,key:string,default_value:f64) -> f64 {
        if key not_in p {return default_value}
        if x,ok:=p[key].(f64); ok {return x}
        if x,ok:=p[key].(i64); ok {return f64(x)}
        if a,ok:=p[key].(j.Array); ok && len(a)==2 && (a[0].(string) or_else "")=="float" {
            return transmute(f64)u64(num(a[1]))
        }
        return math.nan_f64()
    }
    return h.float_domain(int(num(p["width"])),bound(p,"lo",math.inf_f64(-1)),bound(p,"hi",math.inf_f64(1)))
}

wire_float :: proc(x:f64) -> string {
    bits:=transmute(u64)x
    if math.is_nan(x) || math.is_inf(x) || bits==1<<63 {
        return fmt.tprintf(`["float",%s]`,wire(i128(bits)))
    }
    buf:=make([]byte,48,context.temp_allocator)
    text:=strconv.write_float(buf,x,'e',17,64)
    return x<0 ? text : text[1:]
}
