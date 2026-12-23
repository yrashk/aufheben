// Adapted from hegel-odin 19fa871 under Apache-2.0. Native collection state replaces libhegel.
package hegel

import "base:intrinsics"


/*
Slices of `min_size` to `max_size` elements drawn from `elements`. The engine
chooses the length, recording continuation choices separately from
the elements.

	hegel.lists(hegel.integers(int))
	hegel.lists(hegel.booleans(), min_size = 1, max_size = 5)
*/
lists :: proc(elements: Generator($T), min_size := 0, max_size: Maybe(int) = nil) -> Generator([]T) {
	State :: struct {
		elements: Generator(T),
		min_size: int,
		max_size: Maybe(int),
	}
	generate :: proc(tc: ^Test_Case, data: rawptr) -> []T {
		s := (^State)(data)
		coll := new_collection(tc, "lists", s.min_size, s.max_size)
		if len(tc._case.nodes)==0 {tc._case.list_spec=coll.handle^}
		out := make([dynamic]T, 0, s.min_size)
		for collection_more(tc, coll) {
			append(&out, draw(tc, s.elements))
		}
		return out[:]
	}
	state := State{elements, min_size, max_size}
	return {generate, new_clone(state), combine_labels(label_of("hegel_odin.lists"), elements.label)}
}

/*
Slices of distinct elements. Duplicates drawn along the way are rejected and
replaced, so the size bounds still hold.
*/
unique_lists :: proc(elements: Generator($T), min_size := 0, max_size: Maybe(int) = nil) -> Generator([]T) where intrinsics.type_is_comparable(T) {
	State :: struct {
		elements: Generator(T),
		min_size: int,
		max_size: Maybe(int),
	}
	generate :: proc(tc: ^Test_Case, data: rawptr) -> []T {
		s := (^State)(data)
		coll := new_collection(tc, "unique_lists", s.min_size, s.max_size)
		seen := make(map[T]struct{})
		out := make([dynamic]T, 0, s.min_size)
		for collection_more(tc, coll) {
			value := draw(tc, s.elements)
			if value in seen {
				collection_reject(tc, coll, "duplicate element")
				continue
			}
			seen[value] = {}
			append(&out, value)
		}
		return out[:]
	}
	state := State{elements, min_size, max_size}
	return {generate, new_clone(state), combine_labels(label_of("hegel_odin.unique_lists"), elements.label)}
}

// Sets, represented as `map[T]struct{}`, of `min_size` to `max_size` elements.
sets :: proc(elements: Generator($T), min_size := 0, max_size: Maybe(int) = nil) -> Generator(map[T]struct{}) {
	State :: struct {
		elements: Generator(T),
		min_size: int,
		max_size: Maybe(int),
	}
	generate :: proc(tc: ^Test_Case, data: rawptr) -> map[T]struct{} {
		s := (^State)(data)
		coll := new_collection(tc, "sets", s.min_size, s.max_size)
		out := make(map[T]struct{})
		for collection_more(tc, coll) {
			value := draw(tc, s.elements)
			if value in out {
				collection_reject(tc, coll, "duplicate element")
				continue
			}
			out[value] = {}
		}
		return out
	}
	state := State{elements, min_size, max_size}
	return {generate, new_clone(state), combine_labels(label_of("hegel_odin.sets"), elements.label)}
}

// Maps with `min_size` to `max_size` entries, keys drawn from `keys` and
// values from `values`.
maps :: proc(keys: Generator($K), values: Generator($V), min_size := 0, max_size: Maybe(int) = nil) -> Generator(map[K]V) {
	State :: struct {
		keys:     Generator(K),
		values:   Generator(V),
		min_size: int,
		max_size: Maybe(int),
	}
	generate :: proc(tc: ^Test_Case, data: rawptr) -> map[K]V {
		s := (^State)(data)
		coll := new_collection(tc, "maps", s.min_size, s.max_size)
		out := make(map[K]V)
		for collection_more(tc, coll) {
			key := draw(tc, s.keys)
			if key in out {
				collection_reject(tc, coll, "duplicate key")
				continue
			}
			out[key] = draw(tc, s.values)
		}
		return out
	}
	state := State{keys, values, min_size, max_size}
	return {generate, new_clone(state), combine_labels(label_of("hegel_odin.maps"), keys.label, values.label)}
}

// Fixed-size arrays of `N` elements.
arrays :: proc(elements: Generator($T), $N: int) -> Generator([N]T) {
	generate :: proc(tc: ^Test_Case, data: rawptr) -> (out: [N]T) {
		elements := (^Generator(T))(data)
		for &x in out {
			x = draw(tc, elements^)
		}
		return
	}
	return {generate, new_clone(elements), combine_labels(label_of("hegel_odin.arrays"), elements.label)}
}

/*
The engine side of a variable-length draw: call `collection_more` before each
element and stop when it returns false. Use it to write generators for your
own container types.
*/
Collection :: struct {
    handle: ^Collection_State,
}

Collection_State :: struct {
    lo,hi,count,rejections: int,
    p: f64,
}

new_collection :: proc(tc: ^Test_Case, name: string, min_size: int, max_size: Maybe(int)) -> Collection {
    hi := max_size.? or_else max(int)
    if min_size<0 || hi<min_size {usage_error(tc,"%s: invalid size bounds",name)}
    target := min(f64(max(5,min_size)),f64(hi-min_size)/2)
    return {new_clone(Collection_State{lo=min_size,hi=hi,p=1-1/(2+target)})}
}

collection_more :: proc(tc: ^Test_Case, coll: Collection) -> bool {
    c := coll.handle
    stop := c.rejections>max(3,2*c.count)
    if stop && c.count<c.lo {interrupt(tc)}
    more := c.count<c.lo
    if c.lo!=c.hi {
        s := tc._case
        forced := more || stop || c.count>=c.hi
        if !(s.capturing && forced) && s.replay && (s.stream==nil || len(s.nodes)<len(s.tape)) {
            v := next_value(tc)
            if s.stream==nil && (!v.flag || forced && (v.x==1)!=more) {abort(tc,.Overrun)}
            if !forced {more = !v.flag || v.x==1}
        } else if !forced && s.stream!=nil {
            threshold := u64(clamp(256*(1-c.p),1,255))
            more = word(&s.stream.root) & 255 >= threshold
        }
        append(&s.nodes,Node{value={flag=true,x=more ? 1 : 0},forced=forced,p=c.p})
    }
    if more {c.count+=1}
    return more
}

collection_reject :: proc(tc: ^Test_Case, coll: Collection, why := "") {
    c := coll.handle
    if c.count==0 {usage_error(tc,"collection_reject without element: %s",why)}
    c.count-=1
    c.rejections+=1
}
