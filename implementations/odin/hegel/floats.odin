// Floating categories and endpoint semantics derived from Hegel. See LICENSE.hegel.
package hegel

import "core:math"

Float_Domain :: struct {
    lo,hi,normal,tiny,largest,minimum: f64,
    m,e: int,
}

FP_MASK :: u64((1<<52)-1)
FP_SIGN :: u64(1<<63)
fp_bits :: proc(x:f64) -> u64 {return transmute(u64)x}
fp_real :: proc(x:u64) -> f64 {return transmute(f64)x}
fp_power :: proc(e:int) -> f64 {return fp_real(u64(1023+e)<<52)}
fp_bit :: proc(k:int) -> u64 {return u64(1)<<uint(k)}
fp_flip :: proc(r:^Root) -> bool {return word(r)>>63!=0}

float_domain :: proc(bits:int,lo,hi:f64) -> (d:Float_Domain,ok:bool) {
    if !(lo<=hi) || fp_bits(lo)==0 && fp_bits(hi)==FP_SIGN {return}
    d.lo,d.hi=lo,hi
    switch bits {
    case 32:
        if lo!=f64(f32(lo)) || hi!=f64(f32(hi)) {return}
        d.normal,d.tiny,d.largest=fp_power(-126),fp_power(-149),f64(f32(math.F32_MAX))
        d.m,d.e=23,127
    case 64:
        d.normal,d.tiny,d.largest=fp_power(-1022),fp_real(1),math.F64_MAX
        d.m,d.e=52,1023
    case: return
    }
    d.minimum=lo<d.normal && hi> -d.normal ? d.tiny : d.normal
    return d,true
}

allow_nan :: proc(d:Float_Domain) -> bool {
    return math.is_inf(d.lo,-1) && math.is_inf(d.hi,1)
}

fp_valid :: proc(d:Float_Domain,x:f64) -> bool {
    if math.is_nan(x) {return allow_nan(d)}
    if x<d.lo || x>d.hi {return false}
    if x==0 {return fp_bits(x)==FP_SIGN ? fp_bits(d.lo)!=0 : fp_bits(d.hi)!=FP_SIGN}
    return abs(x)>=d.minimum
}

fp_simple_positive :: proc(lo,hi:f64) -> f64 {
    if math.ceil(lo)<=hi {return math.ceil(lo)}
    n:=fp_bits(hi)
    for n&FP_MASK!=0 && n&(n-1)>=fp_bits(lo) {n &= n-1}
    return fp_real(n)
}

fp_simplest :: proc(d:Float_Domain) -> f64 {
    if d.lo>0 {return fp_simple_positive(max(d.lo,d.minimum),d.hi)}
    if d.hi<0 {return -fp_simple_positive(max(-d.hi,d.minimum),-d.lo)}
    return d.hi==0 ? d.hi : 0
}

fp_native_bits :: proc(d:Float_Domain,x:f64) -> u64 {
    if d.m==52 {return fp_bits(x)}
    return u64(transmute(u32)f32(x))
}

fp_native_real :: proc(d:Float_Domain,n:u64) -> f64 {
    if d.m==52 {return fp_real(n)}
    return f64(transmute(f32)u32(n))
}

fp_next :: proc(d:Float_Domain,x:f64) -> f64 {
    if d.m==52 && fp_bits(x)==FP_SIGN {return 0}
    if x==0 {return d.tiny}
    n:=fp_native_bits(d,x)
    return fp_native_real(d,x<0 ? n-1 : n+1)
}

fp_pick :: proc(d:Float_Domain,r:^Root,xs:..f64) -> (f64,bool) {
    pool:[6]f64
    n:=0
    outer: for x in xs {
        if !fp_valid(d,x) {continue}
        for y in pool[:n] {if fp_bits(x)==fp_bits(y) {continue outer}}
        pool[n]=x
        n+=1
    }
    if n==0 {return 0,false}
    return pool[pick_index(r,n)],true
}

FP_Mode :: enum {Range,Near_One,Power,Integral,Half}
fp_magnitude :: proc(d:Float_Domain,r:^Root,a,b:f64,mode:FP_Mode) -> (f64,bool) {
    m:=d.m
    switch mode {
    case .Range:
        lo,hi:=fp_bits(a),fp_bits(b)
        base:=uniform64(r,lo>>52,hi>>52)<<52
        return fp_real(uniform64(r,max(lo,base),min(hi,base+FP_MASK))),true
    case .Half,.Integral:
        half:=mode==.Half
        shift:f64=half ? 0.5 : 0
        l:=max(math.ceil(a-shift),half ? f64(0) : f64(1))
        h:=min(math.floor(b-shift),f64(half ? fp_bit(m)-1 : fp_bit(m+1)))
        if l>h {return 0,false}
        low:=int(width(u128(l)))
        k:=low+pick_index(r,int(width(u128(h)))-low+1)
        return f64(uniform64(r,max(u64(l),fp_bit(k)>>1),min(u64(h),fp_bit(k)-1)))+shift,true
    case .Near_One,.Power:
        lo,hi:=fp_native_bits(d,a),fp_native_bits(d,min(b,d.largest))
        if mode==.Near_One {
            one:=fp_native_bits(d,1)
            span:=fp_bit(m-1-pick_index(r,m))
            sides:=[2][2]u64{{one,one+span-1},{one-2*span+1,one-1}}
            if fp_flip(r) {sides[0],sides[1]=sides[1],sides[0]}
            for side in sides {
                x,y:=max(side[0],lo),min(side[1],hi)
                if x<=y {return fp_native_real(d,uniform64(r,x,y)),true}
            }
        } else {
            first:=max(1,(lo+fp_bit(m)-1)>>uint(m))
            if first<=hi>>uint(m) {
                v:=uniform64(r,first,hi>>uint(m))<<uint(m)
                if fp_flip(r) && v>lo {v-=1}
                return fp_native_real(d,v),true
            }
        }
    }
    return 0,false
}

fp_signed :: proc(d:Float_Domain,r:^Root,mode:FP_Mode,lo:f64=0,hi:f64=math.F64_MAX) -> (f64,bool) {
    first:=fp_flip(r)
    for neg in ([2]bool{first,!first}) {
        a:=max(lo,d.minimum,neg ? -d.hi : d.lo)
        b:=min(hi,neg ? -d.lo : d.hi)
        if a<=b {
            if x,ok:=fp_magnitude(d,r,a,b,mode); ok {return neg ? -x : x,true}
        }
    }
    return 0,false
}

fp_category :: proc(d:Float_Domain,r:^Root,i:int) -> (f64,bool) {
    a,b,e:=d.lo,d.hi,d.e
    inf:=math.inf_f64(1)
    switch i {
    case 0: return fp_pick(d,r,a,b,fp_next(d,a),a+1,b-1,-fp_next(d,-b))
    case 1: return fp_signed(d,r,.Range,d.normal,fp_real(fp_bits(0.1)-1))
    case 2: return fp_signed(d,r,.Range,d.tiny,d.normal-d.tiny)
    case 3: return fp_signed(d,r,.Near_One)
    case 4: return fp_signed(d,r,.Integral)
    case 5: return fp_signed(d,r,.Half)
    case 6: return fp_signed(d,r,.Range,fp_power(e),d.largest)
    case 7,8:
        k:=(i==7 ? 1+e : 1-e)/2
        return fp_signed(d,r,.Range,fp_power(i==7 ? k-1 : k-2),fp_real(fp_bits(fp_power(k+1))-1))
    case 9:
        if allow_nan(d) {
            sign:=fp_flip(r) ? FP_SIGN : 0
            payload:=fp_flip(r) ? fp_bit(51) : uniform64(r,1,FP_MASK)
            return fp_real(sign | fp_bits(inf) | payload),true
        }
    case 10: return fp_pick(d,r,inf,-inf)
    case 11: return fp_pick(d,r,d.largest,-d.largest)
    case 12:
        limit:=f64(fp_bit(d.m+1))
        return fp_pick(d,r,limit,-limit)
    case 13: return fp_pick(d,r,0,fp_real(FP_SIGN))
    case 14: return fp_signed(d,r,.Power)
    case 15:
        decimal:=fp_flip(r)
        q:=decimal ? u64(pow(10,f64(1+pick_index(r,8)))) : 2*uniform64(r,1,500)+1
        n:=uniform64(r,1,decimal ? 100*q : 300)
        if n%(decimal ? 5 : q)==0 {n+=1}
        x:=f64(n)/f64(q)
        if fp_flip(r) {x= -x}
        if fp_valid(d,x) {return x,true}
        if fp_valid(d,-x) {return -x,true}
        if abs(b-a)<=math.F64_MAX {
            den:=2*uniform64(r,1,500)+1
            return a+(b-a)*(f64(uniform64(r,1,den-1))/f64(den)),true
        }
    }
    return 0,false
}

fp_sample :: proc(d:Float_Domain,s:^Stream) -> f64 {
    r:=&s.root
    u:=unit(r)
    cut:f64
    for w,i in s.float_weights {
        cut+=w
        if u<cut {
            if x,ok:=fp_category(d,r,i); ok && fp_valid(d,x) {return x}
            break
        }
    }
    if fp_flip(r) {
        if x,ok:=fp_signed(d,r,.Range); ok {return x}
    }
    t:=unit(r)
    x:=max(d.lo,-math.F64_MAX)*(1-t)+min(d.hi,math.F64_MAX)*t
    return fp_valid(d,x) ? x : fp_simplest(d)
}

fp_project :: proc(d:Float_Domain,x:f64) -> f64 {
    if d.m==52 || math.is_nan(x) || math.is_inf(x) {return x}
    small:=f32(x)
    if !math.is_inf(small) {return f64(small)}
    // Finite overflow maps the original mantissa into the finite interval.
    a,b:=max(d.lo,-d.largest),min(d.hi,d.largest)
    return f64(f32(a+(b-a)*(f64(fp_bits(x)&FP_MASK)/f64(FP_MASK))))
}

// The worker observes widened projections to preserve binary64 NaN payloads.
floating :: proc(tc:^Test_Case,d:Float_Domain) -> f64 {
    start_span(tc,label_of("raw.float"))
    defer stop_span(tc)
    s:=tc._case
    x:=fp_simplest(d)
    if s.replay && (s.stream==nil || len(s.nodes)<len(s.tape)) {
        v:=next_value(tc)
        raw:=fp_real(u64(v.x))
        if v.floating && fp_valid(d,raw) {x=raw}
        else if s.stream==nil {abort(tc,.Overrun)}
    } else if s.stream!=nil {
        x=fp_sample(d,s.stream)
    }
    append(&s.nodes,Node{value={x=i128(fp_bits(x)),floating=true},domain=d})
    return fp_project(d,x)
}

floats :: proc($T:typeid,lo:Maybe(f64)=nil,hi:Maybe(f64)=nil) -> Generator(T) where T==f32 || T==f64 {
    d,ok:=float_domain(size_of(T)*8,lo.? or_else math.inf_f64(-1),hi.? or_else math.inf_f64(1))
    generate :: proc(tc:^Test_Case,data:rawptr) -> T {
        if data==nil {usage_error(tc,"invalid floating bounds")}
        return T(floating(tc,(^Float_Domain)(data)^))
    }
    return {generate,ok ? new_clone(d) : nil,label_of("hegel_odin.floats")}
}
