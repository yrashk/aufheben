package hegel

// One dynamic RFC 1951 block. Match the lazy parse and equal-weight
// ordering of miniz_oxide 0.8.9 for short tapes (see LICENSE.miniz).
Block :: struct {
    bytes: [dynamic]byte,
    bits, size: int,
}

put_bits :: proc(b: ^Block,x,n: int) {
    b.bits |= x << uint(b.size)
    b.size += n
    for b.size>=8 {
        append(&b.bytes,byte(b.bits))
        b.bits >>= 8
        b.size -= 8
    }
}

Alphabet :: struct {
    frequency, width, code: [288]int,
    size: int,
}

build_codes :: proc(a: ^Alphabet,minimum: int) -> int {
    // Nodes created later lose ties to earlier leaves or branches.
    weights,parents: [576]int
    a.size=minimum
    for f,i in a.frequency {
        if f>0 {weights[i]=f; a.size=max(i+1,a.size)}
    }
    for next:=a.size; ; next+=1 {
        first,second := -1,-1
        for i in 0..<next {
            if weights[i]==0 {continue}
            if first<0 || weights[i]<weights[first] {
                second=first
                first=i
            } else if second<0 || weights[i]<weights[second] {second=i}
        }
        if second<0 {break}
        weights[next]=weights[first]+weights[second]
        weights[first],weights[second]=0,0
        parents[first],parents[second]=next,next
    }
    longest := 0
    for f,i in a.frequency {
        if f==0 {continue}
        n := 0
        for j:=i; parents[j]!=0; j=parents[j] {n+=1}
        a.width[i]=max(1,n)
        longest=max(longest,a.width[i])
    }
    code := 0
    for n in 1..=longest {
        code <<= 1
        for i in 0..<a.size {
            if a.width[i]!=n {continue}
            for j in 0..<n {a.code[i]=(a.code[i]<<1) | ((code>>uint(j))&1)}
            code+=1
        }
    }
    return longest
}

put_symbol :: proc(b: ^Block,a: ^Alphabet,i: int) {
    put_bits(b,a.code[i],a.width[i])
}

longest_match :: proc(data: []byte,i: int) -> (length,distance: int) {
    length=2
    for j:=i-1; j>0; j-=1 {
        n := 0
        for i+n<len(data) && data[i+n]==data[j+n] {n+=1}
        if n>length {length=n; distance=i-j}
    }
    return
}

dynamic_block :: proc(data: []byte) -> []byte {
    if len(data)<48 || len(data)>147 {return nil}
    lengths := [?]int{3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163}
    distances := [?]int{1,2,3,4,5,7,9,13,17,25,33,49,65,97,129}
    order := [?]int{16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15}
    lit,dist,tree: Alphabet
    Token :: struct {symbol,length,index,distance: int}
    items: [dynamic]Token
    for i:=0; i<len(data); {
        n,d := longest_match(data,i)
        after,_ := longest_match(data,i+1)
        if d==0 || after>n {
            append(&items,Token{symbol=int(data[i])})
            i+=1
        } else {
            j,k := 0,0
            for j+1<len(lengths) && lengths[j+1]<=n {j+=1}
            for k+1<len(distances) && distances[k+1]<=d {k+=1}
            append(&items,Token{257+j,n,k,d})
            dist.frequency[k]+=1
            i+=n
        }
    }
    append(&items,Token{symbol=256})
    for item in items {lit.frequency[item.symbol]+=1}
    build_codes(&lit,257)
    build_codes(&dist,1)
    widths: [dynamic]int
    append(&widths,..lit.width[:lit.size])
    append(&widths,..dist.width[:dist.size])
    Run :: struct {symbol,value,width: int}
    runs: [dynamic]Run
    for i:=0; i<len(widths); {
        start,w := i,widths[i]
        for i<len(widths) && widths[i]==w {i+=1}
        n := i-start
        if w!=0 {append(&runs,Run{symbol=w}); n-=1}
        for n>=3 {
            k := min(n,w==0 ? 138 : 6)
            if w!=0 {append(&runs,Run{16,k-3,2})}
            else if k<=10 {append(&runs,Run{17,k-3,3})}
            else {append(&runs,Run{18,k-11,7})}
            n-=k
        }
        for _ in 0..<n {append(&runs,Run{symbol=w})}
    }
    for run in runs {tree.frequency[run.symbol]+=1}
    if build_codes(&tree,19)>7 {return nil}
    count := len(order)
    for count>4 && tree.width[order[count-1]]==0 {count-=1}
    b: Block
    append(&b.bytes,1,0x78,0x9c) // v1 envelope and zlib header
    put_bits(&b,5,3)
    put_bits(&b,lit.size-257,5)
    put_bits(&b,dist.size-1,5)
    put_bits(&b,count-4,4)
    for i in order[:count] {put_bits(&b,tree.width[i],3)}
    for run in runs {
        put_symbol(&b,&tree,run.symbol)
        put_bits(&b,run.value,run.width)
    }
    for item in items {
        put_symbol(&b,&lit,item.symbol)
        if item.distance>0 {
            j,k := item.symbol-257,item.index
            put_bits(&b,item.length-lengths[j],max(0,j/4-1))
            put_symbol(&b,&dist,k)
            put_bits(&b,item.distance-distances[k],max(0,k/2-1))
        }
    }
    if b.size>0 {append(&b.bytes,byte(b.bits))}
    low,high := 1,0
    for x in data {
        low=(low+int(x))%65521
        high=(high+low)%65521
    }
    append(&b.bytes,byte(high>>8),byte(high),byte(low>>8),byte(low))
    return b.bytes[:]
}
