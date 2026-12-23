package hegel

import "core:slice"

// Only one ordinary nonnegative integer list can use this representation.
// Its choices alternate continuation markers and integers, ending at false.
variable_list :: proc(t: Trial,c: Collection_State) -> bool {
    n := len(t.nodes)
    if c.lo>=c.hi || n<3 || n%2==0 || len(t.spans)==0 || t.spans[0].end!=n ||
       t.spans[0].label!=combine_labels(label_of("hegel_odin.lists"),label_of("hegel_odin.integers")) {
        return false
    }
    high := t.nodes[1].hi
    if high>i128(max(i64)) {return false}
    for node,i in t.nodes {
        if i%2==0 {
            if !node.value.flag || (node.value.x==1)!=(i<n-1) {return false}
        } else if node.value.flag || node.unsigned || node.lo!=0 || node.hi!=high {return false}
    }
    return true
}

List_Search :: struct {
    engine: ^Engine,
    root: ^Root,
    bounds: Collection_State,
    high: i128,
    best,checkpoint: []i128,
    changed: []bool,
    improvements: int,
    seen: map[string]bool,
    partials: [dynamic][]i128,
}

// Slots represent the numeric values of choices. Their types come from
// the position *after* deletion, since an odd cut shifts the suffix.
list_slots :: proc(xs: []i128) -> []i128 {
    ts := make([]i128,2*len(xs)+1)
    for x,i in xs {ts[2*i]=1;ts[2*i+1]=x}
    return ts
}

list_tape :: proc(xs: []i128) -> []Value {
    ts := make([]Value,2*len(xs)+1)
    for x,i in xs {ts[2*i]={flag=true,x=1};ts[2*i+1]={x=x}}
    ts[len(ts)-1].flag=true
    return ts
}

list_key :: proc(xs: []i128) -> string {return string(slice.to_bytes(xs))}

list_lower :: proc(xs,ys: []i128) -> bool {
    if len(xs)!=len(ys) {return len(xs)<len(ys)}
    for x,i in xs {if x!=ys[i] {return x<ys[i]}}
    return false
}

// Inputs are immutable for the lifetime of the run arena. Cached failing
// inspections may be adopted later without a new observed callback.
list_attempt :: proc(s: ^List_Search,xs: []i128,mode:=Mode.Reduce,continuation:=false) -> bool {
    if s.improvements>=500 || len(xs)<s.bounds.lo {return false}
    lower := list_lower(xs,s.best)
    if !lower && mode==.Reduce && !continuation {return false}
    eligible := lower && mode!=.Inspect
    key := list_key(xs)
    fails,known := s.seen[key]
    if !known || continuation {
        if mode==.Probe {child(s.root)}
        fails=execute(s.engine,"shrink",tape=list_tape(xs),eligible=eligible).kind==.Failed
        s.seen[key]=fails
    }
    if !eligible || !fails {return false}
    s.improvements+=1
    s.best=xs
    if len(xs)!=len(s.checkpoint) {
        for &v in s.changed {v=false}
    } else {
        for x,i in xs {if x!=s.checkpoint[i] {s.changed[i]=true}}
    }
    return true
}

list_put :: proc(s: ^List_Search,i:int,x:i128,mode:=Mode.Reduce) -> bool {
    if x==s.best[i] {return true}
    if x<0 || x>s.high {return false}
    xs := slice.clone(s.best)
    xs[i]=x
    return list_attempt(s,xs,mode)
}

List_Step :: enum {Offset, Shift, Two, One}
list_step :: proc(s:^List_Search,kind:List_Step,base:[]i128,indices:[]int,k:i128) -> bool {
    xs := slice.clone(s.best)
    i := indices[0]
    switch kind {
    case .Offset:
        for j in indices {
            if base[j]<k {return false}
            xs[j]=base[j]-k
        }
    case .Shift,.Two,.One:
        v := kind==.Shift ? (k>=64 ? 0 : base[i]>>uint(k)) : xs[i]-k*(kind==.Two ? 2 : 1)
        if v<0 {return false}
        for j in indices {xs[j]=v}
    }
    return list_attempt(s,xs)
}

list_search :: proc(s:^List_Search,kind:List_Step,indices:[]int) {
    base := s.best
    k := i128(1)
    for list_step(s,kind,base,indices,k) {k=k<5 ? k+1 : k*2}
    if k<=5 {return}
    for a:=k/2;k-a>1; {
        mid := (k+a)/2
        if list_step(s,kind,base,indices,mid) {a=mid} else {k=mid}
    }
}

list_offset :: proc(s:^List_Search) {
    active: [dynamic]int
    for x,i in s.best {if x>0 && s.changed[i] {append(&active,i)}}
    if len(active)<2 {return}
    list_search(s,.Offset,active[:])
    for &v in s.changed {v=false}
    s.checkpoint=s.best
}

list_simplify :: proc(s:^List_Search) {
    for {
        before := s.improvements
        for i in 0..<len(s.best) {
            r := Reducer{list=s,index=i,right=u128(s.high),best=u128(s.best[i])}
            minimize(&r)
        }
        if before==s.improvements {return}
    }
}

list_group :: proc(s:^List_Search,places:[]int) {
    xs := slice.clone(s.best)
    for i in places {xs[i]=0}
    list_attempt(s,xs)
    for step in ([3]List_Step{.Shift,.Two,.One}) {list_search(s,step,places)}
}

list_duplicates :: proc(s:^List_Search) {
    if len(s.best)<2 {return}
    list_attempt(s,nil)
    for {
        before := s.improvements
        old := s.best
        for value,i in old {
            if value==0 || slice.contains(old[:i],value) {continue}
            places: [dynamic]int
            for x,j in old {if x==value {append(&places,j)}}
            if len(places)<2 {continue}
            list_group(s,places[:])
            if len(places)>=3 && len(places)<=8 {
                skip_each: for skip in places {
                    sub: [dynamic]int
                    for j in places {
                        if s.best[j]!=value {break skip_each}
                        if j!=skip {append(&sub,j)}
                    }
                    list_group(s,sub[:])
                }
            }
        }
        if before==s.improvements {return}
    }
}

list_cut :: proc(ts:[]i128,start,width:int) -> []i128 {
    shorter := make([]i128,len(ts)-width)
    copy(shorter[:start],ts[:start])
    copy(shorter[start:],ts[start+width:])
    return shorter
}

list_raw :: proc(s:^List_Search,slots:[]i128) {
    if s.improvements>=500 {return}
    xs := make([]i128,len(slots)/2)
    for x,i in slots {
        if i%2!=0 {xs[i/2]=x}
        else if i/2>=s.bounds.lo && x==0 {
            list_attempt(s,xs[:i/2])
            return
        }
    }
    // A longer cached path predicts interruption here. Equal partial
    // paths still have to be executed, even for identical prefixes.
    key := list_key(xs)
    for path in s.seen {
        if len(path)>=len(key) && (len(slots)%2==0 || len(path)>len(key)) && path[:len(key)]==key {return}
    }
    prefix := list_slots(xs)[:len(slots)]
    if len(slots)%2==1 {prefix[len(prefix)-1]=1}
    known := false
    for path in s.partials {
        if len(path)>=len(prefix) && slice.equal(path[:len(prefix)],prefix) {
            if len(path)>len(prefix) {return}
            known=true
        }
    }
    if !known {append(&s.partials,prefix)}
    tape := list_tape(xs)[:len(slots)]
    if len(slots)%2==1 {tape[len(tape)-1].x=1}
    execute(s.engine,"shrink",tape=tape)
}

list_delete :: proc(s:^List_Search) {
    for {
        before := s.improvements
        previous := -1
        for k:=0;k<2*len(s.best);k+=1 {
            i := k/2
            xs := list_cut(s.best,i,1)
            if len(xs)>=s.bounds.lo {list_attempt(s,xs)}
            else if previous!=i {previous=i;list_raw(s,list_slots(xs))}
        }
        if before==s.improvements {return}
    }
}

list_forced :: proc(s:^List_Search,i:int) -> bool {
    return i%2==0 && (i/2<s.bounds.lo || i/2==s.bounds.hi)
}

// A repeated window permits a cut only when corresponding continuation
// markers have the same forced status. Try rightmost cuts first.
list_repeat_cuts :: proc(s:^List_Search,ts:[]i128) {
    cuts: map[[2]int]bool
    for width:=4;width>0;width-=1 {
        last: map[[5]i128]int
        for i:=0;i+width<=len(ts);i+=1 {
            key: [5]i128
            key[4]=i128(i%2)
            copy(key[:width],ts[i:i+width])
            j,ok := last[key]
            last[key]=i
            if !ok || i-j<2 {continue}
            valid := true
            for k in 0..<width {
                if list_forced(s,i+k)!=list_forced(s,j+k) {valid=false;break}
            }
            if valid {cuts[[2]int{j,i}]=true}
        }
    }
    for j:=len(ts)-3;j>=0;j-=1 {
        for i:=len(ts)-1;i>=j+2;i-=1 {
            if ([2]int{j,i}) in cuts && i<=2*len(s.best)+1 {
                list_raw(s,list_cut(list_slots(s.best),j,i-j))
            }
        }
    }
}

list_chunks :: proc(s:^List_Search) {
    if len(s.best)<2 {return}
    ts := list_slots(s.best)
    n := len(ts)
    for k:=5;k>0;k-=1 {
        for i:=0;i+k<=n;i+=1 {list_raw(s,list_cut(ts,i,k))}
    }
    for k:=min(8,n-1);k>0;k-=1 {
        for i:=n-k-1;i>=0;i-=1 {
            shorter := list_cut(ts,i,k)
            list_raw(s,shorter)
            if i>0 && ts[i-1]!=0 {
                shorter[i-1]-=1
                list_raw(s,shorter)
            }
        }
    }
    list_repeat_cuts(s,ts)
    ts=list_slots(s.best)
    for k:=len(ts);k>0;k>>=1 {
        for i:=0;i+k<=len(ts); {
            if ts[i]==0 {i+=1;continue}
            forced := i+k==len(ts) && len(s.best)==s.bounds.hi
            if !forced && i+i%2<min(i+k,2*s.bounds.lo) {forced=true}
            if !forced {
                zeros := slice.clone(ts)
                for &x in zeros[i:i+k] {x=0}
                list_raw(s,zeros)
            }
            i+=k
        }
    }
}

list_two :: proc(s:^List_Search,i:int,x:i128,j:int,y:i128) -> bool {
    if y>s.high {return false}
    xs := slice.clone(s.best)
    xs[i],xs[j]=x,y
    return list_attempt(s,xs)
}

list_unfinished :: proc(s:^List_Search,xs:[]i128) {
    ts := list_slots(xs)
    ts[len(ts)-1]=1
    for _ in 0..<3 {list_raw(s,ts)}
}

list_coordinated :: proc(s:^List_Search) {
    n := len(s.best)
    for i in 0..<n {
        for j in i+1..<min(n,i+4) {list_search(s,.Offset,[]int{i,j})}
    }
    if n<s.bounds.hi && list_attempt(s,s.best[:n-1]) {return}
    // Gaps count both continuation bits and integers.
    for gap in 1..=3 {
        for i in 0..<n {
            if gap==1 && list_attempt(s,s.best[:i]) {return}
            a := s.best[i]
            if a==0 {continue}
            for v,index in ([2]i128{0,a-1}) {
                if index>0 && v==0 {continue}
                if gap==2 {
                    if i+1>=n {continue}
                    b := s.best[i+1]
                    if list_two(s,i,v,i+1,b+1) || list_two(s,i,v,i+1,b+2) || list_two(s,i,v,i+1,b+4) {continue}
                    for k:=i128(1);k<=min(128,s.high);k*=2 {
                        list_two(s,i,v,i+1,k-1)
                        list_two(s,i,v,i+1,k)
                    }
                    list_two(s,i,v,i+1,s.high)
                } else {
                    xs := slice.clone(s.best)
                    xs[i]=v
                    if gap==1 {list_attempt(s,xs)}
                    size := i+(gap==1 ? 1 : 2)
                    if size<n && list_attempt(s,xs[:size]) {return}
                    if size==n && n<s.bounds.hi {list_unfinished(s,xs)}
                }
            }
        }
    }
}

list_transfer :: proc(s:^List_Search) {
    n := len(s.best)
    for {
        before := s.improvements
        for gap in 1..<min(8,n) {
            for i:=n-gap-1;i>=0;i-=1 {
                j := i+gap
                total := s.best[i]+s.best[j]
                if list_two(s,i,0,j,total) {continue}
                left,right := i128(0),s.best[i]
                for right-left>1 {
                    mid := (left+right)/2
                    if list_two(s,i,mid,j,total-mid) {right=mid} else {left=mid}
                }
            }
        }
        if before==s.improvements {break}
    }
}

list_lower_together :: proc(s:^List_Search) {
    n := len(s.best)
    if n==0 {return}
    sum: i128
    for x in s.best {sum+=x}
    if sum>s.high {list_coordinated(s);return}
    if n>1 && n<s.bounds.hi {list_attempt(s,s.best[:n-1])}
    for k:=1;k<len(s.best);k+=1 {list_attempt(s,s.best[:k])}
    i := len(s.best)-1
    for v,index in ([2]i128{0,s.best[i]-1}) {
        if index>0 && v<=0 {continue}
        xs := slice.clone(s.best)
        xs[i]=v
        list_attempt(s,xs)
        if len(xs)<s.bounds.hi {list_unfinished(s,xs)}
    }
}

list_probes :: proc(s:^List_Search) {
    for i in 0..<len(s.best) {
        list_put(s,i,s.best[i]+1,.Probe)
        list_put(s,i,s.high,.Probe)
    }
    n := len(s.best)
    if n>0 && n<s.bounds.hi {
        random := child(s.root)
        extended := make([]i128,n+8)
        copy(extended,s.best)
        for j in n..<n+8 {
            extended[j]=integer_sample(&random,0,s.high,false)
            if j+1==s.bounds.hi || word(&random.root)&255 < u64(clamp(256*(1-s.bounds.p),1,255)) {
                list_attempt(s,extended[:j+1],continuation=true)
                break
            }
            if j==n+7 {
                tape := list_tape(extended)
                tape[len(tape)-1].x=1
                execute(s.engine,"shrink",tape=tape)
            }
        }
    }
    for i in 0..<len(s.best) {
        for d:=i128(1);d<=5;d+=1 {
            list_put(s,i,s.best[i]+d,.Inspect)
            list_put(s,i,s.best[i]-d,.Inspect)
        }
    }
}

list_zero :: proc(s:^List_Search) {
    if s.bounds.lo>0 {list_attempt(s,make([]i128,s.bounds.lo))}
    for {
        prior := s.improvements
        for i in 0..<len(s.best) {list_put(s,i,0)}
        if s.improvements==prior {break}
    }
}

list_reorder :: proc(s:^List_Search) {
    if len(s.best)>1 {
        sorted := slice.clone(s.best)
        slice.sort(sorted)
        list_attempt(s,sorted)
    }
}

list_bisect :: proc(s:^List_Search) {
    for {
        prior := s.improvements
        for i in 0..<len(s.best) {
            a,b := i128(0),s.best[i]
            for b-a>1 {
                mid := (a+b)/2
                if list_put(s,i,mid) {b=mid} else {a=mid}
            }
        }
        if s.improvements==prior {break}
    }
}

reduce_list :: proc(e:^Engine,root:^Root,bounds:Collection_State,nodes:[]Node) -> []Value {
    xs := make([]i128,len(nodes)/2)
    for &x,i in xs {x=nodes[2*i+1].value.x}
    s := List_Search{engine=e,root=root,bounds=bounds,high=nodes[1].hi,
                     best=xs,checkpoint=xs,changed=make([]bool,len(xs))}
    s.seen[list_key(xs)]=true
    for x,i in xs {if x<=10 {list_put(&s,i,0,.Inspect)}}
    passes := [?]proc(s:^List_Search){
        list_delete,list_duplicates,list_zero,list_reorder,list_chunks,
        list_simplify,list_bisect,list_offset,list_transfer,list_lower_together,list_probes,
    }
    // Stable insertion keeps the previous order within each progress class.
    for {
        start := s.improvements
        priorities: [len(passes)]int
        for step,i in passes {
            before,size := s.improvements,len(s.best)
            step(&s)
            priority := len(s.best)<size ? 0 : (before!=s.improvements ? 1 : 2)
            j := i
            for j>0 && priorities[j-1]>priority {
                passes[j],priorities[j]=passes[j-1],priorities[j-1]
                j-=1
            }
            passes[j],priorities[j]=step,priority
        }
        if start==s.improvements {return list_tape(s.best)}
    }
}
