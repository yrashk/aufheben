package hegel

import "core:c"
import "core:strings"
import "core:encoding/base64"

foreign import zlib "system:z"
foreign zlib {
    compress :: proc "c"(dst: [^]byte, size: ^c.ulong, src: [^]byte, n: c.ulong) -> c.int ---
    uncompress :: proc "c"(dst: [^]byte, size: ^c.ulong, src: [^]byte, n: c.ulong) -> c.int ---
}

Value :: struct {
    x: i128,
    flag: bool,
    floating: bool, // x holds the unsigned raw binary64 bits.
    // Only true for the positive half of u128 beyond max(i128).
    high: bool,
    wide: string,
    sized_record: string, // Uninterpreted bytes or u32 text, including tag and length.
    clone_record: string, // Validated child tape, including its count.
}

put32 :: proc(dst: ^[dynamic]byte,n: int) {
    for i in 0..<4 {append(dst, byte(n >> uint(8*i)))}
}
get32 :: proc(src: []byte) -> (n: int) {
    for i in 0..<4 {n |= int(src[i]) << uint(8*i)}
    return
}

encode :: proc(xs: []Value, allocator := context.allocator) -> string {
    // Keep scratch buffers out of the allocator that owns the returned blob.
    context.allocator = context.temp_allocator
    raw: [dynamic]byte
    append(&raw,0)
    write_records(&raw,xs)
    if block:=dynamic_block(raw[1:]); block!=nil {
        if len(block)<len(raw) {return base64.encode(block,allocator=allocator)}
        return base64.encode(raw[:],allocator=allocator)
    }
    packed := make([]byte,len(raw))
    n := c.ulong(len(raw)-1)
    if compress(raw_data(packed[1:]),&n,raw_data(raw[1:]),n)==0 && int(n)<len(raw)-1 {
        packed[0] = 1
        return base64.encode(packed[:int(n)+1],allocator=allocator)
    }
    return base64.encode(raw[:],allocator=allocator)
}

decode_envelope :: proc(blob: string) -> ([]byte,bool) {
    LIMIT :: 16<<20
    if len(blob)>2*LIMIT {return nil,false}
    b, err := base64.decode(blob)
    if err != nil || len(b)<2 || b[0]>1 {return nil,false}
    raw := b[1:]
    if b[0]==1 {
        capacity := min(LIMIT,max(1024,len(raw)*4))
        for {
            data := make([]byte,capacity)
            size := c.ulong(capacity)
            rc := uncompress(raw_data(data),&size,raw_data(raw),c.ulong(len(raw)))
            if rc==0 {
                raw = data[:int(size)]
                break
            }
            if rc != -5 || capacity==LIMIT {return nil,false}
            capacity = min(LIMIT,capacity*2)
        }
    }
    if len(raw)<4 || len(raw)>LIMIT {return nil,false}
    return raw,true
}

decode :: proc(blob: string) -> ([]Value,bool) {
    raw,valid:=decode_envelope(blob)
    if !valid {return nil,false}
    values,_,ok := records(raw,0)
    return values,ok
}

records :: proc(input: []byte,depth: int) -> ([]Value,[]byte,bool) {
    raw := input
    if len(raw)<4 || depth>100 {return nil,nil,false}
    count := get32(raw)
    if count > min((len(raw)-4)/2,1<<20) {return nil,nil,false}
    values := make([]Value,count)
    raw = raw[4:]
    for &v in values {
        if len(raw)>0 && raw[0]==5 {
            _,rest,ok := records(raw[1:],depth+1)
            if !ok {return nil,nil,false}
            v.clone_record = string(raw[1:len(raw)-len(rest)])
            raw = rest
            continue
        }
        if len(raw)>=5 && (raw[0]==3 || raw[0]==4) {
            width := raw[0]==3 ? 1 : 4
            n := get32(raw[1:])
            if n>(len(raw)-5)/width {return nil,nil,false}
            end := 5+n*width
            v.sized_record = string(raw[:end])
            raw = raw[end:]
            continue
        }
        if len(raw)>=9 && raw[0]==2 {
            v.floating=true
            for i in 0..<8 {v.x |= i128(raw[i+1]) << uint(8*i)}
            raw=raw[9:]
            continue
        }
        if len(raw)<2 || raw[0]>1 {return nil,nil,false}
        kind,tag := raw[0],raw[1]
        raw = raw[2:]
        if kind==1 {
            v = Value{x=tag==0 ? 0 : 1,flag=true}
            continue
        }
        if tag>10 {return nil,nil,false}
        n := 1 << (tag%5)
        if tag==10 {
            if len(raw)<4 {return nil,nil,false}
            n = get32(raw)
            raw = raw[4:]
        }
        if n>len(raw) || n>4096 {return nil,nil,false}
        data := raw[:n]
        raw = raw[n:]
        // Accept sign extensions and strip them before width dispatch.
        if tag==10 {
            for n>1 && ((data[n-1]==0 && data[n-2]<128) || (data[n-1]==255 && data[n-2]>=128)) {n-=1}
        }
        if n>17 || (n==17 && data[16]!=0) {
            v.wide=big_text(signed_number(data[:n]))
            continue
        }
        neg := (tag<5 || tag==10) && n>0 && data[n-1]>=128
        x := i128(-1) if neg else i128(0)
        #reverse for digit in data[:n] {x = (x << 8) | i128(digit)}
        v = Value{x=x,high=x<0 && !neg}
    }
    return values,raw,true
}

// A standalone sized choice is either one record or a choice-free constant.
// Return the raw envelope so compression never changes the consumed payload.
replay_sized :: proc(g: ^Sized_Generator, blob: string) -> (value,consumed:string, ok:bool) {
    raw,valid:=decode_envelope(blob)
    if !valid {return}
    count:=get32(raw)
    if !g.binary && g.count==0 {
        if count!=0 {return}
        return "",base64.encode(make([]byte,5)),true
    }
    if count!=1 || len(raw)<9 || raw[4]!=(g.binary?3:4) {return}
    n:=get32(raw[5:])
    if n<g.minimum || n>g.maximum {return}
    size:=9+n*(g.binary?1:4)
    if len(raw)<size {return}
    if g.binary {
        value=string(raw[9:size])
    } else {
        b:=strings.builder_make()
        for i in 0..<n {
            c:=get32(raw[9+4*i:])
            if c>0x10ffff || (0xd800<=c && c<=0xdfff) {return}
            strings.write_rune(&b,rune(c))
        }
        value=strings.to_string(b)
        if !sized_contains(g,value) {return}
    }
    data:=make([]byte,size+1)
    copy(data[1:],raw[:size])
    return value,base64.encode(data),true
}

// Children have their own count but no envelope or compression.
write_records :: proc(raw: ^[dynamic]byte,xs: []Value) {
    put32(raw,len(xs))
    for v in xs {
        if len(v.sized_record)>0 {
            append(raw,..transmute([]byte)v.sized_record)
        } else if len(v.clone_record)>0 {
            append(raw,5)
            append(raw,..transmute([]byte)v.clone_record)
        } else if v.wide!="" {
            data := signed_bytes(big_number(v.wide))
            append(raw,0,10)
            put32(raw,len(data))
            append(raw,..data)
        } else if v.floating {
            append(raw,2)
            for i in 0..<8 {append(raw,byte(v.x >> uint(8*i)))}
        } else if v.flag {
            append(raw,1,byte(v.x))
        } else {
            append(raw,0,10)
            bits := u128(v.x)
            if v.x < 0 && !v.high {bits = ~bits}
            size := int(width(bits))/8+1
            put32(raw,size)
            for i in 0..<min(size,16) {append(raw,byte(v.x >> uint(8*i)))}
            if size == 17 {append(raw,0)}
        }
    }
}
