package hegel

// Fixed two-element nonnegative integer lists. Bounds fit i64 so sums,
// distances and exponential probe steps can use signed i128 throughout.
Pair :: [2]i128
Pair_Search :: struct {
    engine: ^Engine,
    best,checkpoint: Pair,
    high: i128,
    changed: [2]bool,
    improvements: int,
    seen: map[Pair]bool,
}

MAX_PAIR_IMPROVEMENTS :: 500

pair_attempt :: proc(s: ^Pair_Search,x: Pair,mode:=Mode.Reduce) -> bool {
    if s.improvements>=MAX_PAIR_IMPROVEMENTS {return false}
    for v in x {if v<0 || v>s.high {return false}}
    lower := x[0]<s.best[0] || (x[0]==s.best[0] && x[1]<s.best[1])
    if !lower && mode==.Reduce {return false}
    eligible := lower && mode!=.Inspect
    fails,known := s.seen[x]
    if !known {
        tape := [2]Value{{x=x[0]},{x=x[1]}}
        fails=execute(s.engine,"shrink",tape=tape[:],eligible=eligible).kind==.Failed
        s.seen[x]=fails
    }
    if !eligible || !fails {return false}
    s.best=x
    s.improvements+=1
    for v,i in x {if v!=s.checkpoint[i] {s.changed[i]=true}}
    return true
}

pair_put :: proc(s: ^Pair_Search,index: int,value: i128,mode:=Mode.Reduce) -> bool {
    if s.best[index]==value {return true}
    x := s.best
    x[index]=value
    return pair_attempt(s,x,mode)
}

Joint :: enum {Subtract, Shift, Two, One}
joint_step :: proc(s: ^Pair_Search,kind: Joint,base: Pair,k: i128) -> bool {
    switch kind {
    case .Subtract: return pair_attempt(s,{base[0]-k,base[1]-k})
    case .Shift:
        if k>=64 {return false}
        x := base[0]>>uint(k)
        return pair_attempt(s,{x,x})
    case .Two,.One:
        x := s.best[0]-k*(kind==.Two ? 2 : 1)
        return pair_attempt(s,{x,x})
    }
    return false
}

joint :: proc(s: ^Pair_Search,kind: Joint) {
    base := s.best
    k := i128(1)
    for joint_step(s,kind,base,k) {k=k<5 ? k+1 : k*2}
    if k<=5 {return}
    for a:=k/2; k-a>1; {
        m := (k+a)/2
        if joint_step(s,kind,base,m) {a=m} else {k=m}
    }
}

pair_offset :: proc(s: ^Pair_Search) {
    if s.changed[0] && s.changed[1] && min(s.best[0],s.best[1])>0 {
        joint(s,.Subtract)
        s.changed={}
        s.checkpoint=s.best
    }
}

pair_simplify :: proc(s: ^Pair_Search) {
    for {
        before := s.best
        for i in 0..<2 {
            item := Reducer{pair=s,index=i,right=u128(s.high),best=u128(s.best[i])}
            minimize(&item)
        }
        if before==s.best {break}
    }
}

redistribute :: proc(s: ^Pair_Search) {
    for {
        before := s.best
        total := before[0]+before[1]
        if pair_attempt(s,{0,total}) {continue}
        lo,hi := i128(0),before[0]
        for hi-lo>1 {
            m := (lo+hi)/2
            if pair_attempt(s,{m,total-m}) {hi=m} else {lo=m}
        }
        if before==s.best {break}
    }
    joint(s,.Subtract)
    a,b := s.best[0],s.best[1]
    if a==0 {return}
    outer: for x in ([2]i128{0,a-1}) {
        pair_attempt(s,{x,b})
        for k in ([3]i128{1,2,4}) {
            if pair_attempt(s,{x,b+k}) {continue outer}
        }
        for k:=i128(1); k<=min(s.high,128); k*=2 {
            pair_attempt(s,{x,k-1})
            pair_attempt(s,{x,k})
        }
        pair_attempt(s,{x,s.high})
    }
}

reduce_pair :: proc(e: ^Engine,high: i128,values: []Value) {
    initial := Pair{values[0].x,values[1].x}
    s := Pair_Search{engine=e,high=high,best=initial,checkpoint=initial}
    s.seen[initial]=true
    for i in 0..<2 {if s.best[i]<=10 {pair_put(&s,i,0,.Inspect)}}
    pair_attempt(&s,{0,0})
    early := false
    for {
        original := s.best
        if early {pair_simplify(&s)}
        for s.best[0]==s.best[1] && s.best[0]!=0 {
            old := s.best
            pair_attempt(&s,{0,0})
            joint(&s,.Shift)
            joint(&s,.Two)
            joint(&s,.One)
            if old==s.best {break}
        }
        for i in 0..<2 {pair_put(&s,i,0)}
        if pair_attempt(&s,{s.best[1],s.best[0]}) {
            for i in 0..<2 {pair_put(&s,i,0)}
        }
        if s.improvements>=MAX_PAIR_IMPROVEMENTS {break}
        // Both deletion passes interrupt unless a cached tape has this prefix.
        tail := s.best[1]
        known := false
        for key in s.seen {if key[0]==tail {known=true;break}}
        if !known {
            prefix := [1]Value{{x=tail}}
            for _ in 0..<2 {execute(e,"shrink",tape=prefix[:])}
        }
        before := s.best
        if !early {pair_simplify(&s)}
        early=before!=s.best
        for i in 0..<2 {
            lo,hi := i128(0),s.best[i]
            for hi-lo>1 {
                m := (lo+hi)/2
                if pair_put(&s,i,m) {hi=m} else {lo=m}
            }
        }
        pair_offset(&s)
        redistribute(&s)
        for i in 0..<2 {
            pair_put(&s,i,s.best[i]+1,.Probe)
            pair_put(&s,i,s.high,.Probe)
        }
        for i in 0..<2 {
            x := s.best[i]
            for d in 1..=5 {
                pair_put(&s,i,x+i128(d),.Inspect)
                pair_put(&s,i,x-i128(d),.Inspect)
            }
        }
        if original==s.best {break}
    }
    for x,i in s.best {values[i].x=x}
}
