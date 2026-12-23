package hegel_tests

import h "../hegel"
import "core:strings"
import "core:testing"

@(test)
negative_decimal :: proc(t:^testing.T) {
    context.allocator=context.temp_allocator
    for n in ([]int{624,1024}) {
        text:=strings.concatenate({"-1",strings.repeat("0",n)})
        raw: [dynamic]byte
        h.write_records(&raw,[]h.Value{{wide=text}})
        testing.expect(t,raw[len(raw)-1]==(n==624 ? 0xfe : 0xfc))
        decoded,ok:=h.decode(h.encode([]h.Value{{wide=text}}))
        testing.expect(t,ok && decoded[0].wide==text)
    }
}
