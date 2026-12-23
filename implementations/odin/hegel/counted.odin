package hegel

import "core:slice"

Counted :: struct {
    high: int,
    sized: bool,
}

element_limit :: proc(spec: Counted,n: int) -> int {
    return spec.sized ? spec.high/max(n,1) : spec.high
}

// The count is returned at index zero. Only a standalone sequence
// records its shape for reduction.
counted_integers :: proc(tc: ^Test_Case,high: int,sized:=false) -> []int {
    s := tc._case
    if high<0 || (high>1024 && !s.capturing) {abort(tc,.Error,"Unsupported count range")}
    spec := Counted{high,sized}
    if len(tc._case.nodes)==0 {tc._case.counted=spec}
    n := draw(tc,integers(int,0,high))
    // A wide domain needs no extra storage. Check the recorded count
    // against the remaining choices before allocating the result.
    if s.capturing && n>len(s.tape)-len(s.nodes) {abort(tc,.Overrun)}
    xs := make([]int,n+1)
    xs[0] = n
    gen := integers(int,0,element_limit(spec,n))
    for i in 1..=n {xs[i]=draw(tc,gen)}
    return xs
}

Count_Search :: struct {
    e: ^Engine,
    root: ^Root,
    spec: Counted,
    best: []int,
    known: map[string]bool,
}

count_key :: proc(xs: []int) -> string {
    return string(slice.to_bytes(xs))
}

// Only a proposal with an explicit allowance may extend an incomplete
// prefix. Even a complete proposal can consume a child stream.
count_probe :: proc(s: ^Count_Search,prefix: []int,extra:=0,accept:=false) -> []int {
    n := prefix[0]
    xs := make([]int,min(n+1,len(prefix)+extra))
    copy(xs,prefix)
    if extra>0 {
        stream := child(s.root)
        for i in len(prefix)..<len(xs) {
            xs[i]=int(integer_sample(&stream,0,i128(element_limit(s.spec,n)),false))
        }
    }
    tape := make([]Value,len(xs))
    for x,i in xs {tape[i].x=i128(x)}
    trial := execute(s.e,"shrink",tape=tape,eligible=accept)
    if trial.kind==.Failed && len(xs)==n+1 {
        for x,i in xs {
            if x<s.best[i] {s.best=xs; break}
            if x>s.best[i] {break}
        }
    }
    return xs
}

count_attempt :: proc(s: ^Count_Search,xs: []int,accept:=false,extra:=0) {
    if count_key(xs) in s.known {return}
    tested := count_probe(s,xs,extra,accept)
    s.known[count_key(tested)]=true
}

zero_count :: proc(k: int) -> []int {
    xs := make([]int,k+1)
    xs[0]=k
    return xs
}

reduce_counted :: proc(e: ^Engine,root: ^Root,spec: Counted,values: []Value) -> []Value {
    initial := make([]int,len(values))
    for v,i in values {initial[i]=int(v.x)}
    s := Count_Search{e=e,root=root,spec=spec,best=initial}
    n,hi := initial[0],spec.high
    if n>10 {
        for x,i in initial {
            if x>0 && x<=10 {
                xs := slice.clone(initial)
                xs[i]=0
                count_probe(&s,xs)
            }
        }
        // The preceding zero probes are observational. Do not carry their
        // tentative choices into the first duplicate reduction.
        s.best = initial
        seen: map[int]bool
        for x in initial {
            if x==0 || x in seen {continue}
            seen[x]=true
            if slice.count(initial,x)<2 {continue}
            if x==n {break}
            xs := slice.clone(s.best)
            for &v in xs {if v==x {v=0}}
            count_probe(&s,xs,0,true)
        }
    }
    if n>0 {count_probe(&s,[]int{0},0,n>10)}
    if s.best[0]==0 {
        for _ in 0..<(n>10 ? 2 : 1) {
            if hi>0 {count_probe(&s,[]int{1},16)}
            if hi>1 {count_probe(&s,[]int{hi},16)}
            for _ in 0..<6 {
                for k in 2..<min(hi,6) {
                    if k!=n {count_probe(&s,[]int{k})}
                }
            }
        }
    } else if hi<=10 {
        count_positive(&s,initial)
    }
    result := make([]Value,len(s.best))
    for x,i in s.best {result[i].x=i128(x)}
    return result
}

count_positive :: proc(s: ^Count_Search,initial: []int) {
    n,hi := initial[0],s.spec.high
    prior: [dynamic][]int
    for k in 1..<n {
        xs := slice.clone(initial[:k+1])
        xs[0]=k
        append(&prior,count_probe(s,xs,0,true))
        if s.best[0]==k {break}
        for _ in 0..<3 {append(&prior,count_probe(s,[]int{k},16))}
        if s.best[0]==k {break}
    }
    original := s.best
    size := original[0]
    bound := element_limit(s.spec,size)
    if size==1 {
        s.known[count_key(original)]=true
        if original[1]!=0 {count_probe(s,[]int{1,0})}
        if s.best[1]>1 {
            if original[1]!=n {
                for _ in 0..<2 {count_probe(s,[]int{original[1]})}
            }
            count_probe(s,[]int{1,1},0,true)
        }
    } else if size==2 {
        a,b := original[1],original[2]
        seen: map[int]bool
        for xs in prior {if xs[0]==1 {seen[xs[1]]=true}}
        if a!=0 {count_probe(s,[]int{2,0,b})}
        if b!=0 {count_probe(s,[]int{2,a,0})}
        if a==2 && 1 not_in seen {
            seen[1]=true
            count_probe(s,[]int{1,1})
        }
        if a!=0 && b!=0 {count_probe(s,[]int{2,0,0},0,true)}
        for x in ([]int{0,1,2,4,3,7,8,bound}) {
            if x<=bound && x not_in seen {
                seen[x]=true
                count_probe(s,[]int{1,x})
            }
        }
        s.known[count_key(slice.clone([]int{2,a,0}))]=true
        s.known[count_key(slice.clone([]int{2,0,b}))]=true
    } else {
        s.known[count_key(initial)]=true
        for xs in prior {s.known[count_key(xs)]=true}
        count_many(s,original,bound)
    }
    base := s.best[1]
    changed := !slice.equal(original,s.best)
    for _ in 0..<(changed ? 2 : 1) {
        for k in ([]int{size+1,hi}) {
            if k>size && k<=hi {
                prefix := slice.clone(s.best)
                prefix[0]=k
                count_probe(s,prefix,16)
                if k==hi {break}
            }
        }
        for i in 1..=size {
            for x in ([]int{min(base+1,bound),bound}) {
                xs := zero_count(size)
                xs[i]=x
                count_attempt(s,xs,false,16)
            }
        }
        for _ in 0..<6 {
            for delta in 1..=5 {
                k := size+delta
                if k<=hi {
                    if delta!=1 && k!=hi && (k!=n || changed) {
                        prefix := slice.clone(s.best)
                        prefix[0]=k
                        count_probe(s,prefix)
                    }
                    if element_limit(s.spec,k)!=bound {
                        for _ in 0..<5 {count_probe(s,[]int{k},size)}
                    }
                }
                if size>=3 && delta<size {count_attempt(s,zero_count(size-delta))}
            }
            for i in 1..=size {
                for x in base+1..=min(bound,base+5) {
                    xs := zero_count(size)
                    xs[i]=x
                    count_attempt(s,xs)
                }
            }
        }
    }
}

count_many :: proc(s: ^Count_Search,original: []int,bound: int) {
    size := original[0]
    for i in 1..=size {
        xs := slice.clone(original)
        xs[i]=0
        count_attempt(s,xs)
    }
    current := slice.clone(original)
    for {
        before := slice.clone(current)
        seen: map[int]bool
        for x in before {
            if x==0 || x in seen {continue}
            seen[x]=true
            if slice.count(current,x)<2 {continue}
            if x==size {
                for k in ([]int{size/2,size-2,size-1}) {
                    xs := slice.clone(current[:k+1])
                    for &v in xs {if v==size {v=k}}
                    count_attempt(s,xs)
                }
            }
            if slice.count(current[1:],x)>=2 {
                for &v in current[1:] {if v==x {v=0}}
                count_attempt(s,current,true)
            }
        }
        if slice.equal(before,current) {break}
    }
    for i in 1..=size {
        current[i]=0
        count_attempt(s,current,true)
    }
    // Skip prefixes whose overruns are predictable from previous probes.
    for i in max(1,size-8)..<size {
        xs := zero_count(size-1)[:i+1]
        key := count_key(xs)
        found := false
        for prior in s.known {
            if len(prior)>=len(key) && prior[:len(key)]==key {found=true; break}
        }
        if !found {count_attempt(s,xs)}
    }
    power := 1
    for power*2<=size {power*=2}
    for k in ([]int{1,size-power,size/2,size/3,size/5,size/7,size/10,size-2,size-1}) {
        if k>0 {count_attempt(s,zero_count(k))}
    }
    for k:=size/2; k<size; k=max(k+1,(size+k)/2) {count_attempt(s,zero_count(k))}
    for i in 1..<min(8,size) {
        for k:=size/2; k<size; k=max(k+1,(size+k)/2) {
            if i<=k && size-k<=bound {
                xs := zero_count(k)
                xs[i]=size-k
                count_attempt(s,xs)
            }
        }
    }
    for i in 1..<min(size,4) {
        for x in ([]int{2,4,3,7,8,bound}) {
            if x<=bound {
                xs := zero_count(size-1)
                xs[i]=x
                count_attempt(s,xs)
            }
        }
    }
}
