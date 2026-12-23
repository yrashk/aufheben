package hegel_tests

import h "../hegel"
import "core:testing"
import "core:unicode/utf8"
import "core:mem/virtual"

@(test)
sized_binary :: proc(t: ^testing.T) {
    h.test(t,proc(tc: ^h.Test_Case) {
        seed:=h.draw(tc,h.integers(u64,0,max(u64)))
        a:=h.draw(tc,h.integers(int,0,255))
        g,ok:=h.sized_generator(seed,12,{kind=.Binary,minimum=a,maximum=a+256})
        h.expect(tc,ok)
        for i in 0..<12 {
            xs,more:=h.next_sized(&g)
            h.expect(tc,more && len(xs)>=a && len(xs)<=a+256)
            if i==0 {
                h.expect(tc,len(xs)==a)
                for b in transmute([]u8)xs {h.expect(tc,b==0)}
            }
        }
        _,more:=h.next_sized(&g)
        h.expect(tc,!more)
    },quiet())
}

@(test)
sized_alphabet :: proc(t: ^testing.T) {
    arena: virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    g,ok:=h.sized_generator(1452055,64,{kind=.Alphabet,minimum=2,maximum=12,alphabet="a!0🙂🙂"})
    testing.expect(t,ok && g.count==4)
    first,_:=h.next_sized(&g)
    testing.expect(t,first=="00")
    for _ in 1..<64 {
        s,more:=h.next_sized(&g)
        n:=utf8.rune_count(s)
        testing.expect(t,more && n>=2 && n<=12)
        for c in s {testing.expect(t,c=='a' || c=='!' || c=='0' || c=='🙂')}
    }
    g,ok=h.sized_generator(42,32,{kind=.Alphabet,maximum=4})
    testing.expect(t,ok && g.remaining==1 && len(g.ranges)==0)
}

@(test)
sized_filters :: proc(t: ^testing.T) {
    arena: virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    g,ok:=h.sized_generator(45,128,{kind=.Characters,minimum=1,maximum=1,
                low=0xd7ff,high=0xe001,limit=0x10ffff,include="A",exclude="\ue000"})
    testing.expect(t,ok && g.count==3)
    for _ in 0..<128 {
        s,more:=h.next_sized(&g)
        testing.expect(t,more && (s=="A" || s=="\ud7ff" || s=="\ue001"))
    }
}

@(test)
sized_tape :: proc(t: ^testing.T) {
    arena: virtual.Arena
    assert(virtual.arena_init_growing(&arena)==nil)
    defer virtual.arena_destroy(&arena)
    context.allocator=virtual.arena_allocator(&arena)
    bytes::"AAEAAAADAgAAAAD/"
    smile::"AAEAAAAEAQAAAEL2AQA="
    g,ok:=h.sized_generator(1,1,{kind=.Binary,minimum=2,maximum=2})
    assert(ok)
    value,blob,valid:=h.replay_sized(&g,bytes)
    testing.expect(t,valid && value=="\x00\xff" && blob==bytes)
    for token in ([3]string{smile,"AAEAAAADAAAAAA==","AAAAAAA="}) {
        _,_,valid=h.replay_sized(&g,token)
        testing.expect(t,!valid)
    }
    g,ok=h.sized_generator(1,1,{kind=.Alphabet,alphabet="🙂",minimum=1,maximum=1})
    assert(ok)
    value,blob,valid=h.replay_sized(&g,smile)
    testing.expect(t,valid && value=="🙂" && blob==smile)
    _,_,valid=h.replay_sized(&g,"AAEAAAAEAQAAAADYAAA=")
    testing.expect(t,!valid)
    g,ok=h.sized_generator(1,1,{kind=.Alphabet,alphabet="x",minimum=1,maximum=1})
    assert(ok)
    _,_,valid=h.replay_sized(&g,smile)
    testing.expect(t,!valid)
}
