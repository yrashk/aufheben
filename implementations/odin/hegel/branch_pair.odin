package hegel

// Search coordinates in the order 0,+1,-1,..., followed by the longer
// side of the domain once the shorter side runs out.
branch_position :: proc(a:Branch_Axis,x:i128) -> i128 {
    paired:=min(-a.lo,a.hi)
    return abs(x)<=paired ? branch_rank(x) : abs(x)+paired
}

branch_at :: proc(a:Branch_Axis,j:i128) -> i128 {
    paired:=min(-a.lo,a.hi)
    if j<=2*paired {return j%2==1 ? (j+1)/2 : -(j/2)}
    return a.lo==0 || a.hi > -a.lo ? j-paired : paired-j
}

Branch_Move :: enum {Offset,Invert,Together,Shift,Double,Step}

branch_move :: proc(s:^Branch_Search,kind:Branch_Move,p:Pair,k:i128) -> bool {
    x,y:=p[0],p[1]
    sign:=x<0 ? i128(-1) : i128(1)
    switch kind {
    case .Offset,.Invert:
        if k>min(abs(x),abs(y)) {return false}
        d:=kind==.Invert ? i128(-1) : i128(1)
        return branch_attempt(s,{d*(x-sign*k),d*(y-(y<0 ? -k : k))})
    case .Together:
        if k>abs(x) {return false}
        return branch_attempt(s,{x-sign*k,y-sign*k})
    case .Shift:
        v:=k>=127 ? i128(0) : sign*(abs(x)>>uint(k))
        return branch_attempt(s,{v,v})
    case .Double,.Step:
        v:=s.best[0]-sign*k*(kind==.Double ? 2 : 1)
        return branch_attempt(s,{v,v})
    }
    return false
}

branch_explore :: proc(s:^Branch_Search,kind:Branch_Move,p:Pair) {
    k:=i128(1)
    for branch_move(s,kind,p,k) {k=k<5 ? k+1 : k*2}
    if k<=5 {return}
    for a:=k/2;k-a>1; {
        m:=(a+k)/2
        if branch_move(s,kind,p,m) {a=m} else {k=m}
    }
}

branch_offset :: proc(s:^Branch_Search) {
    p:=s.best
    if !s.changed[0] || !s.changed[1] || p[0]==0 || p[1]==0 {return}
    branch_explore(s,.Offset,p)
    if s.axes[0].lo<0 {branch_explore(s,.Invert,p)}
    s.changed={}
    s.checkpoint=s.best
}

branch_transfer :: proc(s:^Branch_Search) {
    for {
        x,y:=s.best[0],s.best[1]
        if x==0 || branch_attempt(s,{0,x+y}) {return}
        a,b:=i128(0),abs(x)
        for b-a>1 {
            mid:=(a+b)/2
            v:=x<0 ? -mid : mid
            if branch_attempt(s,{v,x+y-v}) {b=mid} else {a=mid}
        }
        if s.best[0]==x {return}
    }
}

branch_bump :: proc(s:^Branch_Search) {
    x,y:=s.best[0],s.best[1]
    axis:=s.axes[0]
    j:=branch_position(axis,x)
    if j==0 {return}
    if x<0 {branch_attempt(s,{-x,-y})}
    limit:=s.axes[1].hi-axis.lo
    for a in ([2]i128{0,branch_at(axis,j-1)}) {
        branch_attempt(s,{a,y})
        branch_attempt(s,{a,0})
        moved:=false
        for k in ([3]i128{1,2,4}) {
            b:=branch_position(axis,y)+k
            if b<=limit && branch_attempt(s,{a,branch_at(axis,b)}) {moved=true;break}
        }
        if !moved {
            for k:=i128(1);k<=min(128,limit);k*=2 {
                branch_attempt(s,{a,branch_at(axis,k-1)})
                branch_attempt(s,{a,branch_at(axis,k)})
            }
            branch_attempt(s,{a,branch_at(axis,limit)})
        }
        if j==1 {break}
    }
}

Branch_Pass :: enum {
    Duplicates, Trivial, Reorder, Delete, Zero, Signs, Simplify, Bisect,
    Offset, Transfer, Together, Bump, Bounds, Mutate,
}

branch_pair_pass :: proc(s:^Branch_Search,pass:Branch_Pass) {
    start:=s.best
    x,y:=start[0],start[1]
    axis:=s.axes[0]
    switch pass {
    case .Duplicates:
        if x==y && x!=0 {
            branch_attempt(s,{0,0})
            base:=s.best
            branch_explore(s,.Shift,base)
            if s.best[0]!=0 {branch_explore(s,.Double,base)}
            if s.best[0]!=0 {branch_explore(s,.Step,base)}
        }
    case .Trivial,.Zero,.Signs:
        if pass==.Zero {branch_attempt(s,{0,0})}
        for i in 0..<2 {
            branch_put(s,i,0)
            if pass==.Signs && s.best[i]<0 {branch_put(s,i,-s.best[i])}
        }
    case .Reorder:
        if branch_rank(y)>=branch_rank(x) {return}
        if x<=s.axes[1].hi {branch_attempt(s,{y,x})}
        else {
            // Both generator and primitive retry a displaced donor.
            for _ in 0..<2 {
                if branch_attempt(s,{y,min(1,s.axes[1].hi)},.Probe,true) {break}
            }
        }
    case .Delete:
        donor:=y>axis.hi ? min(1,axis.hi) : y
        branch_cut(s,s.depth)
        branch_cut(s,s.depth,1,donor)
        branch_cut(s,s.depth,1,x)
        for _ in 0..<7 {branch_cut(s,s.depth)}
        branch_cut(s,s.depth,1,donor)
    case .Simplify:
        for i in 0..<2 {
            scalar:=branch_scalar(s,i)
            minimize(&scalar)
        }
    case .Bisect:
        if axis.sign<0 {return}
        for i in 0..<2 {
            a,b:=i128(0),s.best[i]
            for b-a>1 {
                m:=(a+b)/2
                if branch_put(s,i,m) {b=m} else {a=m}
            }
        }
    case .Offset: branch_offset(s)
    case .Transfer: branch_transfer(s)
    case .Together: branch_explore(s,.Together,start)
    case .Bump: branch_bump(s)
    case .Bounds,.Mutate:
        for anchor,i in start {
            limit:=s.axes[i].hi-s.axes[i].lo
            pos:=branch_position(axis,anchor)
            if pass==.Bounds {
                if pos<limit {branch_put(s,i,branch_at(axis,pos+1),.Probe)}
                branch_put(s,i,branch_at(axis,limit),.Probe)
            } else {
                for d in 1..=5 {
                    if pos+i128(d)<=limit {branch_put(s,i,branch_at(axis,pos+i128(d)),.Probe)}
                    if pos>=i128(d) {branch_put(s,i,branch_at(axis,pos-i128(d)),.Probe)}
                }
            }
        }
    }
}

branch_pair_passes :: proc(s:^Branch_Search) {
    order:=[14]Branch_Pass{.Duplicates,.Trivial,.Reorder,.Delete,.Zero,.Signs,.Simplify,
        .Bisect,.Offset,.Transfer,.Together,.Bump,.Bounds,.Mutate}
    for {
        prev:=order
        idle:[14]Branch_Pass
        n,m:=0,0
        for pass in prev {
            start:=s.best
            for {
                before:=s.best
                branch_pair_pass(s,pass)
                if s.best==before || (pass not_in bit_set[Branch_Pass]{.Duplicates,.Trivial,.Simplify,.Bisect}) {break}
            }
            if start!=s.best {order[n]=pass;n+=1} else {idle[m]=pass;m+=1}
        }
        if n==0 {return}
        copy(order[n:],idle[:m])
    }
}
