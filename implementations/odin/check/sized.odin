package main

import "core:encoding/base64"
import j "core:encoding/json"
import "core:fmt"
import "core:strings"
import h "../hegel"

sized_run :: proc(p:j.Object,seed:u64,budget:int,replay:=false,blob:="")->string {
    o:=h.Sized_Options{minimum=int(p["minimum"].(i64) or_else -1),maximum=int(p["maximum"].(i64) or_else -1)}
    switch p["kind"].(string) {
    case "binary": o.kind=.Binary
    case "text":
        o.kind=.Text
        if alphabet,ok:=p["alphabet"].(string); ok {o.kind=.Alphabet; o.alphabet=alphabet}
    case "characters":
        o.kind=.Characters
        o.minimum,o.maximum=1,1
        o.low=int(p["min_codepoint"].(i64) or_else -1)
        o.high=int(p["max_codepoint"].(i64) or_else -1)
        switch p["codec"].(string) or_else "" {
        case "ascii": o.limit=127
        case "latin-1","iso-8859-1": o.limit=255
        case "utf-8": o.limit=0x10ffff
        case: return `{"error":"invalid codec"}`
        }
        o.include=p["include_characters"].(string) or_else ""
        o.exclude=p["exclude_characters"].(string) or_else ""
    }
    g,ok:=h.sized_generator(seed,budget,o)
    if !ok || budget>100000 {return `{"error":"invalid sized draw"}`}
    events:=strings.builder_make()
    constraints:=fmt.tprintf(`"min_size":%d,"max_size":%d`,o.minimum,o.maximum)
    if !g.binary {
        ranges,err:=j.marshal(g.ranges[:])
        assert(err==nil)
        constraints=fmt.tprintf(`%s,"intervals":%s`,constraints,string(ranges))
    }
    for i:=0; i<budget; i+=1 {
        value,consumed:string
        if replay {
            value,consumed,ok=h.replay_sized(&g,blob)
            if !ok {return `{"error":"invalid sized replay"}`}
        } else {
            value,ok=h.next_sized(&g)
            if !ok {break}
        }
        if i>0 {strings.write_byte(&events,',')}
        encoded:string
        if g.binary {encoded=fmt.tprintf(`["bytes","%s"]`,base64.encode(transmute([]byte)value))}
        else {encoded=json_text(value)}
        node:string
        if g.binary || len(g.ranges)>0 {
            node=fmt.tprintf(`{{"type":"%s","value":%s,"was_forced":false,"constraints":{{%s}}}}`,g.binary?"bytes":"string",encoded,constraints)
        }
        if replay {
            return fmt.tprintf(`{{"event":{{"phase":"final","verdict":"fail","draws":[%s],"choice_nodes":[%s]}},"blob":"%s"}}`,encoded,node,consumed)
        }
        fmt.sbprintf(&events,`{{"phase":"generate","verdict":"pass","draws":[%s],"choice_nodes":[%s]}}`,encoded,node)
    }
    return fmt.tprintf(`{{"trace":[%s],"result":{{"status":"pass"}}}}`,strings.to_string(events))
}
