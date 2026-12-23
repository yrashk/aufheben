package hegel_tests

import h "../hegel"
import "core:encoding/base64"
import "core:math/big"
import "core:mem/virtual"
import "core:testing"

// Child record headers participate in the same match chains as integer bytes.
// The nearby values at 2^480 previously chose a different lazy match.
@(test)
child_blocks :: proc(t:^testing.T) {
    arena:virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    context.temp_allocator=context.allocator
    for bits in ([2]int{480,1024}) {
        a:=h.big_number("1")
        assert(big.shl(a,a,bits)==nil)
        b:=h.big_number("0")
        assert(big.add(b,a,h.big_number(bits==480 ? "1" : "0"))==nil)
        x,y:=h.big_text(a),h.big_text(b)
        steps:=[]h.Branch_Step{{op=.Clone},{op=.Integer,source=1,bounds={x,x}},
                               {op=.Integer,source=1,bounds={y,y}}}
        plan,ok:=h.branch_plan(steps)
        testing.expect(t,ok)
        blob:=h.branch_blob(&plan,[]h.Value{{wide=x},{wide=y}})
        expected:=bits==480 ? "AXicpcwxDQBACMDA9pNf8IR/W5DgAG7oWIH/OkRy4yxkzwI8IgCa" :
                              "AXiczc6xDQAACMOwFImFr/kcvmgzZLaArh+z+FMI4wDkCQEh"
        testing.expect(t,blob==expected)
        draws,valid:=h.branch_replay(&plan,blob)
        testing.expect(t,valid && draws[0].wide==x && draws[1].wide==y)
    }
}

// Independently inflate blocks at every size up to 1,024 bytes. Repetition at a
// distance of one exercises the 258-byte length code without extra bits.
@(test)
short_blocks :: proc(t:^testing.T) {
    arena:virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    context.temp_allocator=context.allocator
    for size in 9..=1024 {
        for period in ([12]int{1,2,4,13,32,49,128,193,257,385,513,769}) {
            raw:=make([]byte,size)
            for &x,i in raw {x=byte((i%period)*131+254)}
            block:=h.short_block(raw)
            restored,ok:=h.decode_envelope(base64.encode(block))
            testing.expect(t,ok && string(raw)==string(restored))
            virtual.arena_free_all(&arena)
        }
    }
}

// F258. A 31-item recording requires a seven-bit header limit.
@(test)
header_limit :: proc(t:^testing.T) {
    arena:virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    context.temp_allocator=context.allocator
    saved :: "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="
    raw,ok:=h.decode_envelope(saved)
    testing.expect(t,ok)
    testing.expect(t,base64.encode(h.short_block(raw))==saved)
}

// A..K occurs twice with a 4,050-byte distance in a 4,096-byte body.
@(test)
distant_block :: proc(t:^testing.T) {
    arena:virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    context.temp_allocator=context.allocator
    saved :: "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
    raw,ok:=h.decode_envelope(saved)
    testing.expect(t,ok && len(raw)==4096)
    testing.expect(t,base64.encode(h.short_block(raw))==saved)
    distant :: "AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4"
    large,valid:=h.decode_envelope(distant)
    testing.expect(t,valid && len(large)==8192)
    testing.expect(t,base64.encode(h.short_block(large))==distant)
    testing.expect(t,h.short_block(make([]byte,8193))==nil)
}
