package hegel

import "core:slice"

foreign import libm "system:m"
foreign libm {
    log   :: proc "c" (x: f64) -> f64 ---
    log2  :: proc "c" (x: f64) -> f64 ---
    sqrt  :: proc "c" (x: f64) -> f64 ---
    cos   :: proc "c" (x: f64) -> f64 ---
    pow   :: proc "c" (x, y: f64) -> f64 ---
    round :: proc "c" (x: f64) -> f64 ---
}

Root :: [4]u64
Stream :: struct {
    root: Root,
    weights: [4]f64,
}

seeded :: proc(seed: u64) -> (r: Root) {
    for &w,i in r {
        x := seed + u64(i+1)*0x9e3779b97f4a7c15
        y := (x ~ (x >> 30))*0xbf58476d1ce4e5b9
        z := (y ~ (y >> 27))*0x94d049bb133111eb
        w = z ~ (z >> 31)
    }
    return
}

rot :: proc(x: u64, n: uint) -> u64 { return (x << n) | (x >> (64-n)) }
word :: proc(r: ^Root) -> u64 {
    a,b := r[0], r[1]
    out := rot(a+r[3],23)+a
    c,d := r[2] ~ a, r[3] ~ b
    r^ = {a ~ d, b ~ c, c ~ (b << 17), rot(d,45)}
    return out
}

unit :: proc(r: ^Root) -> f64 { return f64(word(r) >> 11)/9007199254740992 }
gamma :: proc(r: ^Root, shape: f64) -> f64 {
    if shape < 1 {
        g := gamma(r, shape+1)
        return g*pow(unit(r),1/shape)
    }
    d := shape-1.0/3
    for {
        radius := sqrt(-2*log(1-unit(r)))
        x := radius*cos(6.283185307179586*unit(r))
        t := 1+1/sqrt(9*d)*x
        if t <= 0 {continue}
        v := t*t*t
        u := unit(r)
        if u < 1-0.0331*x*x*x*x || u == 0 || log(u) < 0.5*x*x+d*(1-v+log(v)) {
            return d*v
        }
    }
}

// Each child consumes only four parent words. All mixtures are allocated
// eagerly, including the float weights on integer-only paths.
child :: proc(parent: ^Root) -> (s: Stream) {
    for &w in s.root { w = word(parent) }
    total: f64
    for k,i in ([4]f64{0.08, 0.8, 0.12, 2.2}) {
        s.weights[i] = gamma(&s.root,k)
        total += s.weights[i]
    }
    for &w in s.weights { w /= total }
    for i in 0..<17 {
        gamma(&s.root, i == 16 ? 4.0 : (i >= 9 && i <= 13 ? 0.125 : 0.25))
    }
    return
}

EDGE :: 0.4544300216602538
BETA :: 0.09113995667949251
ALPHA :: 1.5128493557095921
RIGHT :: 0.6996197804195076

cdf :: proc(x: f64) -> f64 {
    if abs(x) <= 256 {return f64(EDGE)+BETA*((x+256)/512)}
    z := log2(1+abs(x))/13
    p := 0.5 + (x < 0 ? -0.5 : 0.5)*(z/sqrt(2+z*z))
    if x < 0 {return ALPHA*p}
    return f64(EDGE)+f64(BETA)+ALPHA*(p-RIGHT)
}

// SunPro positive-tail reduction. See LICENSE.expm1.
tail :: proc(v: f64) -> f64 {
    k := round(v*1.4426950408889634)
    hi := v-k*0.6931471803691238
    lo := k*1.9082149292705877e-10
    x := hi-lo
    c := hi-x-lo
    h := 0.5*x*x
    poly: f64
    for a in ([?]f64{-2.0109921818362437e-7,4.008217827329362e-6,-7.936507578674879e-5,
                    0.0015873015872548146,-0.03333333333333313,1}) {
        poly = a + h*poly
    }
    t := 3-poly*0.5*x
    e := x*(h*((poly-t)/(6-x*t))-c)-c-h
    scale := pow(2,k)
    if k > 56 {return (x-e+1)*scale-1}
    if k < 20 {return (x-e+(1-1/scale))*scale}
    return (x-(e+1/scale)+1)*scale
}

sample :: proc(r: ^Root, a,b: f64) -> f64 {
    u := a+unit(r)*(b-a)
    if u > EDGE && u < f64(EDGE)+f64(BETA) {return round(-256+512*((u-EDGE)/BETA))}
    p := u <= EDGE ? u/ALPHA : RIGHT+(u-EDGE-BETA)/ALPHA
    y := 13*((2*p-1)/sqrt(2*p*(1-p)))
    v := round(tail(abs(y)*log(2)))
    return y < 0 ? -v : v
}

width :: proc(x: u128) -> (n: uint) {
    for v := x; v > 0; v >>= 1 {n += 1}
    return
}

pick :: proc(r: ^Root, xs: []i128) -> i128 {
    return xs[pick_index(r,len(xs))]
}

pick_index :: proc(r: ^Root,count: int) -> int {
    n := u64(count)
    x := n*(word(r) >> 32)
    if x & 0xffffffff > 0x100000000-n {
        x += (n*(word(r) >> 32)) >> 32
    }
    return int(x >> 32)
}

// High and low halves of a 128 by 128 bit product.
product :: proc(r: ^Root, n: u128) -> (high,low: u128) {
    a := u128(word(r))
    b := u128(word(r))
    c,d := u128(u64(n)), n >> 64
    ac,ad,bc := a*c,a*d,b*c
    middle := (ac >> 64)+u128(u64(ad))+u128(u64(bc))
    return b*d+(ad >> 64)+(bc >> 64)+(middle >> 64), (middle << 64) | u128(u64(ac))
}
uniform :: proc(r: ^Root,n: u128) -> u128 {
    h,l := product(r,n)
    if l > 0-n {
        extra,_ := product(r,n)
        if l+extra < l {h += 1}
    }
    return h
}

// Odin dev-2026-08 routes f64 -> i128 and u128 through 64-bit
// integers. Recover the significand directly for large integral samples.
sample_magnitude :: proc(x: f64) -> u128 {
    if x < 1<<63 {return u128(u64(x))}
    bits := transmute(u64)x
    significand := bits & ((1<<52)-1) | (1<<52)
    return u128(significand) << uint((bits>>52)-1023-52)
}

wide_unsigned :: proc(r: ^Root,lo,hi: u128) -> u128 {
    span := hi-lo
    v := sample(r,cdf(-0.5),cdf(f64(span)+0.5))
    bits := min(width(span), width(sample_magnitude(min(v, f64(1<<127)))))
    if bits == 0 {
        word(r)
        return lo
    }
    floor := u128(1) << (bits-1)
    room := min(floor-1,span-floor)
    w := width(room)
    for {
        n: u128
        for i := uint(0); i < w; i += 8 {
            n |= u128((word(r) >> 32) & 255) << i
        }
        n &= (u128(1) << w)-1
        if n <= room {return lo+floor+n}
    }
}

integer_sample :: proc(s: ^Stream, lo,hi: i128, unsigned: bool) -> i128 {
    if lo == hi {return lo}
    r := &s.root
    u := unit(r)
    span := u128(hi)-u128(lo)
    big := unsigned && hi < 0
    small := !big && span < 256
    pool: [dynamic]i128
    include :: proc(xs: ^[dynamic]i128, lo,hi,x: i128) {
        if lo <= x && x <= hi {append(xs,x)}
    }
    a,b,c := s.weights[0],s.weights[1],s.weights[2]
    if small {
        append(&pool,lo,hi)
    } else if u < a {
        append(&pool,lo,hi)
        if span >= 2 {append(&pool,lo+1)}
        if span >= 3 {append(&pool,hi-1)}
        return pick(r,pool[:])
    }
    upper := big ? max(i128) : hi
    if (!big || lo >= 0) && (small || u < a+b) {
        for i in -8..=8 {include(&pool,lo,upper,i128(i))}
        for i in 4..=13 {
            x := i128(1) << uint(i)
            for y in ([4]i128{x,x-1,-x,1-x}) {include(&pool,lo,upper,y)}
        }
        for i in ([3]uint{15,31,63}) {
            x := i128(1) << i
            include(&pool,lo,upper,-x)
            include(&pool,lo,upper,x-1)
        }
    }
    if small || (len(pool)==0 && u < a+b+c) {
        if big {
            for i := uint(1); i <= min(width(span),127); i += 1 {
                x := u128(1)<<i
                if u128(lo)<=x && x<=u128(hi) {append(&pool,i128(x))}
            }
            if len(pool)>0 {return pick(r,pool[:])}
        } else {
            landmarks: [dynamic]i128
            for i in 16..=65 {append(&landmarks,i128(1)<<uint(i))}
            ten, fact := i128(1), i128(1)
            for i in 1..=20 {
                ten *= 10
                fact *= i128(i)
                if i >= 5 && i <= 19 {append(&landmarks,ten)}
                if i >= 9 {append(&landmarks,fact)}
            }
            append(&landmarks,510510,6469693230,304250263527210,32589158477190044730)
            for x in landmarks {
                for d in -1..=1 {
                    include(&pool,lo,hi,x+i128(d))
                    include(&pool,lo,hi,-x-i128(d))
                }
            }
        }
    }
    if len(pool) > 0 {
        slice.sort(pool[:])
        count := 1
        for x in pool[1:] {
            if x != pool[count-1] {pool[count] = x; count += 1}
        }
        if !small || u < min(0.5,0.01*f64(count)) {return pick(r,pool[:count])}
    }
    if big {return i128(wide_unsigned(r,u128(lo),u128(hi)))}
    l,h := cdf(f64(lo)-0.5),cdf(f64(hi)+0.5)
    if h-l < 1e-13 {return lo+i128(uniform(r,span+1))}
    x := sample(r,l,h)
    if x >= f64(1<<127) {return hi}
    if x <= -f64(1<<127) {return lo}
    n := i128(sample_magnitude(abs(x)))
    return clamp(x < 0 ? -n : n,lo,hi)
}
