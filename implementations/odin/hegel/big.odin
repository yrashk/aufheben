package hegel

import "core:fmt"
import "core:math/big"
import "core:strconv"

// Canonical decimal strings let nodes survive the per-callback arena
// without sharing the caller's mutable big.Int storage.
Big_Bounds :: struct {lo,hi: string}

@(private)
checked :: proc(err: big.Error) {
    if err!=nil {panic("invalid big integer operation")}
}

big_number :: proc(text: string) -> ^big.Int {
    x := new(big.Int)
    checked(big.set(x,text))
    return x
}

big_text :: proc(x: ^big.Int) -> string {
    s,err := big.int_to_string(x)
    checked(err)
    // Odin dev-2026-08 can pad the most significant decimal group.
    negative := s[0]=='-'
    digits := negative ? s[1:] : s
    if len(digits)<=1 || digits[0]!='0' {return s}
    for len(digits)>1 && digits[0]=='0' {digits=digits[1:]}
    return negative ? fmt.tprintf("-%s",digits) : digits
}

big_cmp :: proc(x,y: ^big.Int) -> int {
    c,err := big.cmp(x,y)
    checked(err)
    return c
}

@(private)
difference :: proc(x,y: ^big.Int) -> ^big.Int {
    z := new(big.Int)
    checked(big.sub(z,x,y))
    return z
}

@(private)
plus :: proc(x,y: ^big.Int) -> ^big.Int {
    z := new(big.Int)
    checked(big.add(z,x,y))
    return z
}

@(private)
power_two :: proc(bits: int) -> ^big.Int {
    x := big_number("1")
    checked(big.shl(x,x,bits))
    return x
}

@(private)
bit_length :: proc(x: ^big.Int) -> int {
    n,err := big.count_bits(x)
    checked(err)
    return n
}

@(private)
big_center :: proc(lo,hi: ^big.Int) -> ^big.Int {
    zero := big_number("0")
    if big_cmp(lo,zero)>0 {return lo}
    if big_cmp(hi,zero)<0 {return hi}
    return zero
}

// An arbitrary-precision draw has a separate large-magnitude distribution
// as soon as either endpoint lies outside i128, even for tiny intervals.
big_integers :: proc(lo,hi: ^big.Int) -> Generator(^big.Int) {
    generate :: proc(tc: ^Test_Case,data: rawptr) -> ^big.Int {
        bounds := (^Big_Bounds)(data)
        lo,hi := big_number(bounds.lo),big_number(bounds.hi)
        if big_cmp(lo,hi)>0 {usage_error(tc,"empty integer range")}
        l,le := big.get_i128(lo)
        h,he := big.get_i128(hi)
        if le==nil && he==nil && fmt.tprintf("%d",l)==bounds.lo && fmt.tprintf("%d",h)==bounds.hi {
            return big_number(fmt.tprintf("%d",integer_choice(tc,l,h)))
        }
        start_span(tc,label_of("raw.integer"))
        defer stop_span(tc)
        s := tc._case
        x := big_center(lo,hi)
        if s.replay && (s.stream==nil || len(s.nodes)<len(s.tape)) {
            v := next_value(tc)
            x = big_number(value_text(v))
            if v.flag || v.floating || big_cmp(x,lo)<0 || big_cmp(x,hi)>0 {
                if s.stream==nil {abort(tc,.Overrun)}
                x = big_center(lo,hi)
            }
        } else if s.stream!=nil {
            x = sample_big(s.stream,lo,hi)
        }
        append(&s.nodes,Node{value={wide=big_text(x)},bounds=bounds^})
        return x
    }
    return {generate,new_clone(Big_Bounds{big_text(lo),big_text(hi)}),label_of("hegel_odin.integers")}
}

value_text :: proc(v: Value) -> string {
    if v.wide!="" {return v.wide}
    if v.high {return fmt.tprintf("%d",u128(v.x))}
    return fmt.tprintf("%d",v.x)
}

@(private)
sample_u128 :: proc(s: ^Stream,lo,hi: u128) -> u128 {
    l,h := big_number(fmt.tprintf("%d",lo)),big_number(fmt.tprintf("%d",hi))
    n,err := big.get_u128(sample_big(s,l,h))
    checked(err)
    return n
}

@(private)
sample_big :: proc(s: ^Stream,lo,hi: ^big.Int) -> ^big.Int {
    if big_cmp(lo,hi)==0 {return lo}
    r := &s.root
    u := unit(r)
    span := difference(hi,lo)
    a,b,c := s.weights[0],s.weights[1],s.weights[2]
    pool: [dynamic]^big.Int
    if u<a {
        append(&pool,lo,hi)
        one := big_number("1")
        if big_cmp(span,one)>0 {append(&pool,plus(lo,one))}
        if big_cmp(span,big_number("2"))>0 {append(&pool,difference(hi,one))}
        return pool[pick_index(r,len(pool))]
    }
    if u<a+b {
        for x in SPECIAL_INTEGERS {
            v := big_number(fmt.tprintf("%d",x))
            if big_cmp(lo,v)<=0 && big_cmp(v,hi)<=0 {append(&pool,v)}
        }
        if len(pool)>0 {return pool[pick_index(r,len(pool))]}
    }
    if u<a+b+c {
        n := min(128,bit_length(span))
        for i in -n..=n {
            if i==0 {continue}
            v := power_two(abs(i))
            if i<0 {checked(big.neg(v,v))}
            if big_cmp(lo,v)<=0 && big_cmp(v,hi)<=0 {append(&pool,v)}
        }
        if len(pool)>0 {return pool[pick_index(r,len(pool))]}
    }
    center := big_center(lo,hi)
    below,above := difference(center,lo),difference(hi,center)
    extent := big_cmp(below,above)>0 ? below : above
    f,ok := strconv.parse_f64(big_text(extent))
    if !ok || f>max(f64) {f=max(f64)}
    v := abs(sample(r,cdf(-0.5),cdf(f+0.5)))
    bits := min(bit_length(extent),int((transmute(u64)v)>>52)-1022)
    magnitude := big_number("0")
    if bits>0 {
        floor := power_two(bits-1)
        room := difference(extent,floor)
        if big_cmp(room,floor)>=0 {room=difference(floor,big_number("1"))}
        n := bit_length(room)
        if n>0 {
            bytes := make([]byte,(n+7)/8)
            for {
                for &digit in bytes {digit=byte(word(r)>>32)}
                if n%8!=0 {bytes[len(bytes)-1]&=(1<<uint(n%8))-1}
                checked(big.int_from_bytes_little(magnitude,bytes))
                if big_cmp(magnitude,room)<=0 {break}
            }
        }
        magnitude = plus(floor,magnitude)
    }
    if big_cmp(magnitude,below)<=0 && (big_cmp(magnitude,above)>0 || word(r)>>63!=0) {
        return difference(center,magnitude)
    }
    return plus(center,magnitude)
}

// Hegel uses the shortest little-endian signed representation. For
// negative values, invert the bytes of abs(x)-1 including its sign bit.
@(private)
signed_bytes :: proc(x: ^big.Int) -> []byte {
    neg := x.sign==.Negative
    mag := neg ? difference(big_number("-1"),x) : x
    bits := bit_length(mag)
    data := make([]byte,bits/8+1)
    // Extract only significant bits. A full final byte can cross the
    // last 63-bit limb and pick up unrelated bits before sign extension.
    for offset:=0; offset<bits; offset+=8 {
        b,err:=big.int_bitfield_extract(mag,offset,min(8,bits-offset))
        checked(err)
        data[offset/8]=byte(b)
    }
    if neg {for &d in data {d=~d}}
    return data
}

@(private)
signed_number :: proc(data: []byte) -> ^big.Int {
    neg := data[len(data)-1]>=128
    bytes := data
    if neg {
        bytes=make([]byte,len(data))
        for d,i in data {bytes[i]=~d}
    }
    x := new(big.Int)
    checked(big.int_from_bytes_little(x,bytes))
    return neg ? difference(big_number("-1"),x) : x
}

// One-sided intervals can have a huge origin and a small distance. Keep
// the reducer's search in u128 and reconstruct each actual tape value.
can_reduce_big :: proc(lo,hi: ^big.Int) -> bool {
    return (lo.sign==.Zero_or_Positive || hi.sign==.Negative) && bit_length(difference(hi,lo))<=128
}

@(private)
wide_candidate :: proc(origin: string,delta: u128,reflected: bool) -> Value {
    base := big_number(origin)
    shift := big_number(fmt.tprintf("%d",delta))
    x := reflected ? difference(base,shift) : plus(base,shift)
    return {wide=big_text(x)}
}

@(private)
wide_reducer :: proc(e: ^Engine,node: Node) -> (s: Reducer,ok: bool) {
    lo,hi := big_number(node.bounds.lo),big_number(node.bounds.hi)
    if !can_reduce_big(lo,hi) {return}
    x := big_number(node.value.wide)
    s.engine = e
    s.reflected = hi.sign==.Negative
    s.wide_origin = s.reflected ? node.bounds.hi : node.bounds.lo
    s.right,_ = big.get_u128(difference(hi,lo))
    s.best,_ = big.get_u128(s.reflected ? difference(hi,x) : difference(x,lo))
    return s,true
}
