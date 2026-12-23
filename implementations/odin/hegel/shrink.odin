package hegel

// A distance and direction avoid abs(min(i128)) and preserve the whole
// unsigned range. Negative-only intervals reflect around the upper bound.
Reducer :: struct {
    engine: ^Engine,
    pair: ^Pair_Search,
    branch: ^Branch_Search,
    list: ^List_Search,
    index: int,
    origin: i128,
    wide_origin: string,
    reflected, unsigned, coarse: bool,
    left,right: u128,
    best: u128,
    negative: bool,
    seen: map[i128]bool,
}
Mode :: enum {Reduce, Probe, Inspect}
restore :: proc(s: ^Reducer,n: u128,negative: bool) -> i128 {
    return (negative || s.reflected) ? s.origin-i128(n) : s.origin+i128(n)
}

attempt :: proc(s: ^Reducer,n: u128,negative:=false,mode:=Mode.Reduce) -> bool {
    neg := negative && n!=0
    if n > (neg ? s.left : s.right) {return false}
    if s.branch!=nil {
        x:=neg ? -i128(n) : i128(n)
        if !branch_put(s.branch,s.index,x,mode) {return false}
        s.best,s.negative=n,neg
        return true
    }
    if s.list!=nil {
        if !list_put(s.list,s.index,i128(n),mode) {return false}
        s.best=u128(s.list.best[s.index])
        return true
    }
    if s.pair!=nil {
        if !pair_put(s.pair,s.index,i128(n),mode) {return false}
        s.best=u128(s.pair.best[s.index])
        return true
    }
    if n==s.best && neg==s.negative {return true}
    better := n<s.best || (n==s.best && !neg && s.negative)
    if !better && mode==.Reduce {return false}
    x := restore(s,n,neg)
    fails,known := s.seen[x]
    if !known {
        tape := [1]Value{{x=x,high=s.unsigned && x<0}}
        if s.wide_origin!="" {tape[0]=wide_candidate(s.wide_origin,n,s.reflected)}
        eligible := better && mode!=.Inspect && !(s.coarse && x==0)
        fails = execute(s.engine,"shrink",tape=tape[:],eligible=eligible).kind==.Failed
        s.seen[x] = fails
    }
    if better && mode!=.Inspect && fails {
        s.best,s.negative = n,neg
        return true
    }
    return false
}

magnitude :: proc(s: ^Reducer,n: u128) -> bool {
    if !attempt(s,n) && (n==0 || !attempt(s,n,true)) {return false}
    if s.branch!=nil && s.branch.together {
        branch_offset(s.branch)
        x:=s.branch.best[s.index]
        s.best,s.negative=u128(abs(x)),x<0
    }
    if s.list!=nil {
        list_offset(s.list)
        s.best=u128(s.list.best[s.index])
    }
    if s.pair!=nil {
        pair_offset(s.pair)
        s.best=u128(s.pair.best[s.index])
    }
    return true
}
Search :: enum {Mask, Shift, Step}
try_step :: proc(s: ^Reducer,kind: Search,base,k,step: u128) -> bool {
    switch kind {
    case .Mask:
        bits := width(base)
        return k<u128(bits) && magnitude(s,base & ((u128(1)<<(bits-uint(k)))-1))
    case .Shift: return k<128 && magnitude(s,base>>uint(k))
    case .Step: return k<=base/step && magnitude(s,base-step*k)
    }
    return false
}

search :: proc(s: ^Reducer,kind: Search,step:=u128(1)) {
    base := s.best
    k := u128(1)
    for try_step(s,kind,base,k,step) {
        if k>max(u128)/2 {return}
        k = k<5 ? k+1 : k*2
    }
    if k>5 {
        for a:=k/2; k-a>1; {
            m := a+(k-a)/2
            if try_step(s,kind,base,m,step) {a=m} else {k=m}
        }
    }
}

minimize :: proc(s: ^Reducer) {
    magnitude(s,0)
    magnitude(s,1)
    search(s,.Mask)
    x := s.best
    if x>255 {
        magnitude(s,x>>(width(x)-8))
        magnitude(s,x & 255)
    }
    for s.best>0 {
        before := s.best
        search(s,.Shift)
        for d in ([4]u128{3,5,7,10}) {
            if s.best>=d {magnitude(s,s.best/d)}
        }
        n := s.best
        for d:=u128(2); d<=1000 && d*d<=n; d+=1 {
            if n%d==0 {
                if d>7 {magnitude(s,s.best/d)}
                for n%d==0 {n/=d}
            }
        }
        if n>7 {magnitude(s,s.best/n)}
        for d in ([2]u128{10,2}) {
            v := s.best
            for v>0 && v%d==0 {v/=d}
            if v>1 && v<s.best {magnitude(s,s.best/v)}
        }
        search(s,.Step,2)
        search(s,.Step)
        if before==s.best {break}
    }
    bits := width(s.best)
    if bits>8 {
        step := uint(1)
        for k:=uint(2); k<bits; k+=step {
            if attempt(s,s.best>>(bits-k),s.negative) {break}
            if k>=8 && (k & (k-1))==0 {step=k/2}
        }
    }
}

neighbor :: proc(s: ^Reducer,base: u128,neg: bool,delta: int) {
    paired := min(s.left,s.right)
    j := base+min(base,paired)
    if base<=paired && !neg && base>0 {j-=1}
    if delta<0 && u128(-delta)>j || delta>0 && u128(delta)>s.left+s.right-j {return}
    j += u128(delta)
    if j>paired*2 {
        attempt(s,j-paired,s.left>=s.right,.Probe)
    } else {
        attempt(s,j/2+j%2,j%2==0,.Probe)
    }
}

Pass :: enum {Zero, Sign, Magnitude, Bind, Individual, Shorten, Mutate, Delete_Leaf}
run_pass :: proc(s: ^Reducer,p: Pass) {
    old,neg := s.best,s.negative
    switch p {
    case .Delete_Leaf:
        for _ in 0..<9 {branch_cut(s.branch,s.branch.depth,s.index,s.branch.best[0])}
    case .Zero: attempt(s,0)
    case .Sign: if neg {attempt(s,old)}
    case .Magnitude: minimize(s)
    case .Bind,.Individual:
        if !neg && !s.reflected {
            a,b := u128(0),old
            for b-a>1 {
                m := a+(b-a)/2
                if attempt(s,m) {b=m} else {a=m}
            }
        }
        if p==.Individual && old==s.best && old!=0 {
            attempt(s,old-1,neg,.Inspect)
        }
    case .Shorten:
        neighbor(s,old,neg,1)
        attempt(s,max(s.left,s.right),s.left>=s.right,.Probe)
    case .Mutate:
        for d in 1..=5 {
            neighbor(s,old,neg,d)
            neighbor(s,old,neg,-d)
        }
    }
}

reduce_integer :: proc(e: ^Engine,node: Node) -> Value {
    x := node.value.x
    s := Reducer{engine=e,unsigned=node.unsigned,coarse=node.lo==0 && u128(x)<=10}
    if node.value.wide!="" {
        wide,ok := wide_reducer(e,node)
        if !ok {return node.value}
        s = wide
        x = restore(&s,s.best,false)
    } else if node.unsigned || node.lo>=0 {
        s.origin = node.lo
        s.right = u128(node.hi)-u128(node.lo)
        s.best = u128(x)-u128(node.lo)
    } else if node.hi<0 {
        s.origin = node.hi
        s.reflected = true
        s.right = u128(node.hi)-u128(node.lo)
        s.best = u128(node.hi)-u128(x)
    } else {
        s.left,s.right = 0-u128(node.lo),u128(node.hi)
        s.best = x<0 ? 0-u128(x) : u128(x)
        s.negative = x<0
    }
    s.seen[x] = true
    passes := [7]Pass{.Zero,.Sign,.Magnitude,.Bind,.Individual,.Shorten,.Mutate}
    prioritize(&s,&passes)
    if s.wide_origin!="" {return wide_candidate(s.wide_origin,s.best,s.reflected)}
    best := restore(&s,s.best,s.negative)
    return {x=best,high=s.unsigned && best<0}
}

prioritize :: proc(s:^Reducer,passes:^[$N]Pass) {
    for {
        previous := passes^
        idle: [N]Pass
        n,m := 0,0
        for p in previous {
            initial,negative := s.best,s.negative
            for {
                old,neg := s.best,s.negative
                run_pass(s,p)
                if p==.Mutate || old==s.best && neg==s.negative {break}
            }
            if initial==s.best && negative==s.negative {
                idle[m]=p
                m+=1
            } else {
                passes^[n]=p
                n+=1
            }
        }
        if n==0 {break}
        copy(passes^[n:],idle[:m])
    }
}
