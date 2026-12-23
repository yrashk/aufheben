package hegel

import "core:math/big"
import "core:fmt"

// Encode each leaf as a signed distance from the nearest legal zero.
// Entirely negative intervals are reflected. Even an arbitrary-size
// origin needs only a small coordinate for a narrow interval.
Branch_Axis :: struct {
    origin: string,
    sign,lo,hi: i128,
}
Branch_Search :: struct {
    report: ^Branch_Report,
    property: Branch_Property,
    data: rawptr,
    axes: [2]Branch_Axis,
    depth,count: int,
    together: bool,
    best,checkpoint: Pair,
    changed: [2]bool,
    seen: map[Pair]bool,
}

branch_axis :: proc(b: Big_Bounds,v: Value) -> (axis:Branch_Axis,pos:i128,ok:bool) {
    lo,hi:=big_number(b.lo),big_number(b.hi)
    if bit_length(difference(hi,lo))>61 {return}
    origin:=big_center(lo,hi)
    axis.origin=big_text(origin)
    axis.sign=hi.sign==.Negative ? -1 : 1
    if axis.sign<0 {
        axis.hi,_=big.get_i128(difference(hi,lo))
    } else {
        axis.lo,_=big.get_i128(difference(lo,origin))
        axis.hi,_=big.get_i128(difference(hi,origin))
    }
    pos,_=big.get_i128(difference(big_number(v.wide),origin))
    pos*=axis.sign
    return axis,pos,true
}

branch_restore :: proc(a:Branch_Axis,x:i128) -> Value {
    delta:=big_number(fmt.tprintf("%d",a.sign*x))
    return {wide=big_text(plus(big_number(a.origin),delta))}
}

branch_values :: proc(s:^Branch_Search,p:Pair) -> []Value {
    xs:=make([]Value,s.count)
    for &x,i in xs {x=branch_restore(s.axes[i],p[i])}
    return xs
}

branch_rank :: proc(x:i128) -> i128 {return 2*abs(x)-(x>0 ? 1 : 0)}

branch_attempt :: proc(s:^Branch_Search,p:Pair,mode:=Mode.Reduce,resume:=false) -> bool {
    for i in 0..<s.count {
        if p[i]<s.axes[i].lo || p[i]>s.axes[i].hi {return false}
    }
    lower:=branch_rank(p[0])<branch_rank(s.best[0]) ||
           (p[0]==s.best[0] && branch_rank(p[1])<branch_rank(s.best[1]))
    if !lower && mode==.Reduce {return false}
    eligible:=lower && mode!=.Inspect
    failed,known:=s.seen[p]
    if !known || resume {
        xs:=branch_values(s,p)
        failed=s.property(xs,s.data)
        s.seen[p]=failed
        append(&s.report.trace,Branch_Trial{phase="shrink",draws=xs,
            verdict=failed ? .Failed : .Passed,accepted=eligible && failed})
    }
    if !eligible || !failed {return false}
    s.best=p
    for x,i in p {if x!=s.checkpoint[i] {s.changed[i]=true}}
    return true
}

branch_put :: proc(s:^Branch_Search,index:int,x:i128,mode:=Mode.Reduce) -> bool {
    if s.best[index]==x {return true}
    p:=s.best
    p[index]=x
    return branch_attempt(s,p,mode)
}

branch_cut :: proc(s:^Branch_Search,depth:int,used:=0,donor:=i128(0)) {
    xs:[]Value
    if used>0 {
        xs=make([]Value,1)
        xs[0]=branch_restore(s.axes[0],donor)
    }
    append(&s.report.trace,Branch_Trial{phase="shrink",verdict=.Overrun,depth=depth,draws=xs})
}

branch_scalar :: proc(s:^Branch_Search,index:int) -> Reducer {
    a:=s.axes[index]
    x:=s.best[index]
    return {branch=s,index=index,left=u128(-a.lo),right=u128(a.hi),
            best=u128(abs(x)),negative=x<0,reflected=a.sign<0}
}

// The zero pass runs before nine interrupted node/chunk deletions.
// An improving pass moves to the front of the next sweep.
branch_leaf :: proc(s:^Branch_Search,index:int) {
    scalar:=branch_scalar(s,index)
    order:=[8]Pass{.Zero,.Delete_Leaf,.Sign,.Magnitude,.Bind,.Individual,.Shorten,.Mutate}
    prioritize(&scalar,&order)
}

branch_structure :: proc(s:^Branch_Search,level:int) {
    if level>0 {for _ in 0..<9 {branch_cut(s,level)}}
    branch_cut(s,level+1)
}

branch_descend :: proc(s:^Branch_Search,level:int) {
    if level==s.depth {
        if s.together {branch_pair_passes(s)} else {branch_leaf(s,0)}
        return
    }
    branch_structure(s,level)
    original:=s.best
    for {
        before:=s.best
        branch_descend(s,level+1)
        if before==s.best {break}
    }
    if original!=s.best {
        branch_descend(s,level+1)
        branch_structure(s,level)
    }
}

// Siblings descend in creation order, which may reverse draw order.
// A deletion can shift the second child's leaf into the first domain.
branch_sibling_cuts :: proc(s:^Branch_Search,i:int,first:bool) {
    j:=1-i
    a:=s.axes[i]
    x,y:=branch_restore(a,s.best[i]),branch_restore(s.axes[j],s.best[j])
    prefix:=y
    if first {
        low,high:=branch_restore(a,a.lo),branch_restore(a,a.hi)
        if a.sign<0 {low,high=high,low}
        n:=big_number(y.wide)
        if big_cmp(n,big_number(low.wide))<0 || big_cmp(n,big_number(high.wide))>0 {
            d:=i128(0)
            if s.best[j]!=0 && a.lo!=a.hi {d=a.hi>0 ? 1 : -1}
            prefix=branch_restore(a,d)
        }
    }
    known:=false
    for point in s.seen {
        if branch_restore(a,point[i])==prefix {known=true;break}
    }
    if !known {branch_cut(s,1);branch_cut(s,1)}
    if x==y {branch_cut(s,2)}
    branch_cut(s,2)
    branch_cut(s,2,i,s.best[0])
    branch_cut(s,2,j,s.best[0])
}

branch_siblings :: proc(s:^Branch_Search,i:int) {
    initial:=s.best
    branch_sibling_cuts(s,i,true)
    for {
        before:=s.best
        branch_leaf(s,i)
        branch_leaf(s,1-i)
        if before==s.best {break}
    }
    if initial!=s.best {
        branch_leaf(s,i)
        branch_leaf(s,1-i)
        branch_sibling_cuts(s,i,false)
    }
}

branch_reduce :: proc(p: ^Branch_Plan,xs: []Value,property: Branch_Property,data:rawptr,r:^Branch_Report) -> ([]Value,bool) {
    depth:=p.streams-1
    if depth<1 || len(xs)<1 || len(xs)>2 {return nil,false}
    s:=Branch_Search{report=r,property=property,data=data,depth=depth,count=len(xs)}
    for step,i in p.steps {
        if i<depth {
            if step.op!=.Clone {return nil,false}
        } else {
            if step.op!=.Integer {return nil,false}
            j:=i-depth
            a,x,ok:=branch_axis(step.bounds,xs[j])
            if !ok {return nil,false}
            s.axes[j],s.best[j]=a,x
        }
    }
    s.checkpoint=s.best
    s.seen[s.best]=true
    if depth==2 && len(xs)==2 && p.steps[1].source==0 && p.draws[0].source+p.draws[1].source==3 {
        branch_siblings(&s,p.draws[0].source-1)
    } else {
        for i in 0..<depth {if p.steps[i].source!=i {return nil,false}}
        for item in p.draws {if item.source!=depth {return nil,false}}
        if len(xs)==2 {
            a,b:=s.axes[0],s.axes[1]
            if a!=b && (a.origin!="0" || b.origin!="0" || a.sign<0 || b.sign<0 || a.lo!=0 || b.lo!=0) {
                return nil,false
            }
            s.together=true
        }
        branch_descend(&s,0)
    }
    return branch_values(&s,s.best),true
}
