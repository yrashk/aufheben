package hegel

import "core:slice"
import "core:strings"
import "core:unicode/utf8"

// The iterator owns a case stream and uses the caller's arena for its
// domain, edge pool and returned data. Bounds count scalars in text mode.
Sized_Kind :: enum {Binary, Text, Alphabet, Characters}
Sized_Options :: struct {
    kind: Sized_Kind,
    minimum, maximum: int,
    alphabet, include, exclude: string,
    low, high, limit: int,
}
Scalar_Interval :: [2]int
Sized_Generator :: struct {
    root: Root,
    remaining: int,
    minimal, binary: bool,
    minimum, maximum: int,
    ranges: [dynamic]Scalar_Interval,
    count, start, stop: int,
    pool: [dynamic]string,
}

sized_at :: proc(g: ^Sized_Generator, index: int) -> rune {
    i := index
    if i<g.stop-g.start { i+=g.start }
    else if i<g.stop { i=g.stop-1-i }
    for r in g.ranges {
        n := r[1]-r[0]+1
        if i<n { return rune(r[0]+i) }
        i-=n
    }
    unreachable()
}

sized_contains :: proc(g: ^Sized_Generator, s: string) -> bool {
    for c in s {
        found:=false
        for r in g.ranges {
            if r[0]<=int(c) && int(c)<=r[1] { found=true; break }
        }
        if !found { return false }
    }
    return true
}

sized_generator :: proc(seed: u64, budget: int, opts: Sized_Options) -> (g: Sized_Generator, ok: bool) {
    a,b:=opts.minimum,opts.maximum
    if budget<1 || a<0 || b<a || b>1024 { return }
    g.root=seeded(seed)
    g.minimum,g.maximum=a,b
    g.remaining,g.minimal=budget,budget>1
    g.binary=opts.kind==.Binary
    if g.binary {
        append(&g.pool,string(make([]byte,a)))
        if a==0 && b>0 { append(&g.pool,"\x00") }
        if a<=1 && b>=1 { append(&g.pool,"\xff") }
        return g,true
    }

    // Scalar domains are sorted disjoint ranges, split around surrogates.
    lo,hi,limit:=0,0x10ffff,0x10ffff
    added: string
    removed: [dynamic]int
    if opts.kind==.Characters {
        if a!=1 || b!=1 || opts.low<0 || opts.high>0x10ffff || opts.low>opts.high { return }
        lo,hi,limit=opts.low,min(opts.high,opts.limit),opts.limit
        added=opts.include
        for c in opts.exclude { append(&removed,int(c)) }
        slice.sort(removed[:])
    } else if opts.kind==.Alphabet {
        lo,hi=1,0
        added=opts.alphabet
    }
    ranges: [dynamic]Scalar_Interval
    for part in ([2]Scalar_Interval{{0,0xd7ff},{0xe000,0x10ffff}}) {
        l,u:=max(lo,part[0]),min(hi,part[1])
        for x in removed {
            if x<l || x>u {continue}
            if l<x {append(&ranges,Scalar_Interval{l,x-1})}
            l=x+1
        }
        if l<=u {append(&ranges,Scalar_Interval{l,u})}
    }
    for c in added {
        if int(c)>limit || slice.contains(removed[:],int(c)) {return}
        append(&ranges,Scalar_Interval{int(c),int(c)})
    }
    slice.sort_by(ranges[:],proc(i,j: Scalar_Interval)->bool{return i[0]<j[0]})
    for r in ranges {
        n:=len(g.ranges)
        if n>0 && g.ranges[n-1][1]+1>=r[0] {
            g.ranges[n-1][1]=max(g.ranges[n-1][1],r[1])
        } else { append(&g.ranges,r) }
    }
    for r in g.ranges {
        g.count+=r[1]+1-r[0]
        g.start+=max(0,min(48,r[1]+1)-r[0])
        g.stop+=max(0,min(90,r[1]+1)-r[0])
    }
    g.stop=min(g.count,g.stop+1)
    if g.count==0 {
        if a!=0 {return}
        append(&g.pool,"")
        g.remaining,g.minimal=1,true
        return g,true
    }
    for n,i in ([4]int{a,0,1,2}) {
        if n<a || n>b || (i==1 && b==0) {continue}
        buf:=strings.builder_make()
        for _ in 0..<n {strings.write_rune(&buf,sized_at(&g,0))}
        append(&g.pool,strings.to_string(buf))
    }
    for s in string_constants {
        n:=utf8.rune_count(s)
        if a<=n && n<=b && sized_contains(&g,s) { append(&g.pool,s) }
    }
    return g,true
}

sized_length :: proc(g: ^Sized_Generator, r: ^Root) -> int {
    a,b:=g.minimum,g.maximum
    if a==b {return a}
    u:=unit(r)
    if u==0 {return b}
    mean:=min(f64(max(a,5)),f64(b-a)/2)
    return min(b,a+int(log(u)/log(1-1/(2+mean))))
}

// Binary values use raw bytes in an Odin string, including invalid UTF-8.
next_sized :: proc(g: ^Sized_Generator) -> (string, bool) {
    if g.remaining==0 { return "",false }
    g.remaining-=1
    if g.minimal { g.minimal=false; return g.pool[0],true }
    s:=child(&g.root)
    r:=&s.root
    if unit(r)<min(0.5,0.01*f64(len(g.pool))) {
        return g.pool[pick_index(r,len(g.pool))],true
    }
    if g.binary {
        buf:=make([]byte,sized_length(g,r))
        for &b in buf {b=u8(word(r)>>32)}
        return string(buf),true
    }
    subset: [10]rune
    size:=1+pick_index(r,min(10,g.count))
    for &c in subset[:size] {
        k:int
        if g.count<=256 {k=pick_index(r,g.count)}
        else if unit(r)<0.2 {k=256+pick_index(r,g.count-256)}
        else {k=pick_index(r,256)}
        c=sized_at(g,k)
    }
    n:=sized_length(g,r)
    result:=strings.builder_make()
    for _ in 0..<n {strings.write_rune(&result,subset[pick_index(r,size)])}
    return strings.to_string(result),true
}
