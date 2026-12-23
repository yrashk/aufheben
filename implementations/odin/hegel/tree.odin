package hegel

// Leaves and branches produce the same type. The root span opened by
// draw owns the target, every abandoned attempt and the final stop.
binary_tree :: proc(leaf: Generator($T), branch: proc(a,b: T) -> T,
                    max_depth, max_leaves: int) -> Generator(T) {
    generate :: proc(tc: ^Test_Case, data: rawptr) -> T {
        tree := (^Tree_Spec(T))(data)
        if tree.depth<0 || tree.limit<1 {usage_error(tc,"invalid binary tree budget")}
        target := 1
        if tree.limit>=2 && boolean_choice(tc,0.75) {
            target = tree_target(tc,tree.limit)
        }
        retries := 0
        for attempt in 0..<9 {
            goal := max(1,target >> uint(attempt))
            budget := tree_budget(tree.depth,goal,attempt)
            result,ok := subtree(tc,tree,&budget,0)
            if !ok {continue}
            retry := budget.leaves*2<goal && f64(goal)<=2*budget.reachable
            if !tree_marker(tc,0.5,retry,retries>=2) {return result}
            retries += 1
        }
        interrupt(tc)
    }
    spec := Tree_Spec(T){leaf,branch,max_depth,max_leaves}
    return {generate,new_clone(spec),label_of("hegel_odin.binary_tree")}
}

@(private)
Tree_Spec :: struct($T: typeid) {
    leaf: Generator(T),
    branch: proc(a,b: T) -> T,
    depth,limit: int,
}

@(private)
Tree_Budget :: struct {
    leaves,boundary: int,
    middle,tail,reachable: f64,
}

// The expected number of leaves after adding a level is (1-p)+2*p*x.
// Interpolate the transition between high-growth and tail probabilities.
@(private)
tree_budget :: proc(depth,goal,attempt: int) -> (b: Tree_Budget) {
    grow := f64(0.95)
    b.tail = 1/f64(3+2*attempt)
    low := (1-b.tail)/(1-2*b.tail)
    high := (1-grow)+2*grow*low
    for high<f64(goal) && b.boundary<depth {
        low = high
        high = (1-grow)+2*grow*low
        b.boundary+=1
    }
    if high<=f64(goal) {
        b.middle = grow
    } else if low>=f64(goal) {
        b.middle = b.tail
    } else {
        b.middle = b.tail+(grow-b.tail)*((f64(goal)-low)/(high-low))
    }
    b.reachable = 1
    if depth>0 {
        for _ in 0..=depth {
            if 2*b.reachable>=f64(goal) {break}
            b.reachable = (1-grow)+2*grow*b.reachable
        }
    }
    return
}

@(private)
subtree :: proc(tc: ^Test_Case, tree: ^Tree_Spec($T), budget: ^Tree_Budget, level: int) -> (value: T, ok: bool) {
    if level>0 {
        start_span(tc,label_of("hegel_odin.binary_tree"))
    }
    defer if level>0 {stop_span(tc)}
    split: bool
    if level>=tree.depth {
        split = tree_marker(tc,0,false,true)
    } else {
        p := level<budget.boundary ? 0.95 : level==budget.boundary ? budget.middle : budget.tail
        split = boolean_choice(tc,p)
    }
    if !split {
        // Overflow consumes the split decision, but no integer or retry marker.
        if budget.leaves>=tree.limit {return}
        budget.leaves+=1
        return draw(tc,tree.leaf),true
    }
    start_span(tc,label_of("hegel_odin.tree_pair"))
    defer stop_span(tc)
    left := subtree(tc,tree,budget,level+1) or_return
    right := subtree(tc,tree,budget,level+1) or_return
    return tree.branch(left,right),true
}

// A target uses a uniform 64-bit product, not the edge-biased integer sampler.
@(private)
tree_target :: proc(tc: ^Test_Case, limit: int) -> int {
    s := tc._case
    start_span(tc,label_of("raw.integer"))
    defer stop_span(tc)
    x := 2
    if s.replay && (s.stream==nil || len(s.nodes)<len(s.tape)) {
        v := next_value(tc)
        if !v.flag && !v.high && v.x>=2 && v.x<=i128(limit) {
            x = int(v.x)
        } else if s.stream!=nil {
            x = min(3,limit)
        } else {abort(tc,.Overrun)}
    } else if s.stream!=nil {
        n := u64(limit-1)
        product := u128(word(&s.stream.root))*u128(n)
        x += int(product >> 64)
        low := u64(product)
        if low>0-n && low+u64((u128(word(&s.stream.root))*u128(n)) >> 64)<low {x+=1}
    }
    append(&s.nodes,Node{value={x=i128(x)},lo=2,hi=i128(limit)})
    return x
}

// A forced decision owns its tape position even when that slot is missing
// or has a different type. An ordinary retry must be present during replay.
@(private)
tree_marker :: proc(tc: ^Test_Case, p: f64, proposed,forced: bool) -> bool {
    s := tc._case
    start_span(tc,label_of("raw.boolean"))
    defer stop_span(tc)
    x := false
    if !forced {
        if s.replay && (s.stream==nil || len(s.nodes)<len(s.tape)) {
            v := next_value(tc)
            if !v.flag && s.stream==nil {abort(tc,.Overrun)}
            x = !v.flag || v.x==1
        } else {x = proposed && s.stream!=nil}
    }
    append(&s.nodes,Node{value={x=x ? 1 : 0,flag=true},p=p,forced=forced})
    return x
}
