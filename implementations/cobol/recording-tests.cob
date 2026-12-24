identification division.
program-id. recording-tests.
data division.
working-storage section.
copy "recordings-data.cpy".
procedure division.
    move '-200' to rec-low
    move '255' to rec-high
    move 'AAEAAAAABf8=' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '255' stop run returning 1 end-if
    move rec-canonical to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '255' stop run returning 2 end-if
    move 'AXicY2QAAi4mIFH/HwACZwGN' to rec-blob
    perform rec-replay
    if rec-ok not = 0 stop run returning 3 end-if
    move 'AXicY2QAAi4mIFH/HwACZwGMWA==' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '-129' stop run returning 4 end-if
    move '-128' to rec-low
    perform rec-replay
    if rec-ok not = 0 stop run returning 5 end-if
    move 'AXicY2QAAi5RIMHIgAkYAQNlACM=' to rec-blob
    move '1461501637330902918203684832716283019655932542977' to rec-high
    perform rec-replay
    if rec-ok not = 1 or rec-value not = rec-high stop run returning 6 end-if
    move 'AAIAAAAACgEAAAAABQAAAA==' to rec-blob
    perform rec-replay
    if rec-ok not = 0 stop run returning 7 end-if
    move 'AAIAAAAACgEAAAAABQAAAAA=' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '0' stop run returning 8 end-if
    *> The first body ties at 17 bytes. The second compresses from 18 to 17.
    move 'AXicY2QAAi52BhhgBAAA6AAU' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '281474976710656'
        or rec-canonical not = 'AAEAAAAACgcAAAAAAAAAAAAB'
        stop run returning 9
    end-if
    move 'AAEAAAAACggAAAAAAAAAAAAAAQ==' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '72057594037927936'
        or rec-canonical not = 'AXicY2QAAi4OBjhgBAABBwAV'
        stop run returning 10
    end-if
    *> Dynamic Huffman table at 48 bytes, then a 999-byte match distance.
    move all '9' to rec-high
    move 'AAEAAAAACiYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQ==' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-canonical not = 'AXicjcAxAQAAAAFBvwqif0QiODSOThQISwAz'
        stop run returning 11
    end-if
    move 'AXic7dOxDQAABEXBJzpTm1pNKUaQfzucMaIcjCURkX9O8wYH1AIH' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-canonical not = rec-blob stop run returning 12 end-if
    *> The third integer is outside the bounds but the first two are legal.
    move 'AXicY2YAAi5GIMEOoTgZuJiA1H8GAAT4ATU=' to rec-blob
    move '0' to rec-low
    move '9' to rec-high
    move 2 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 1 or rec-list-sum not = 16 or rec-element(1) not = '7'
        or rec-element(2) not = '9' or rec-canonical not = 'AAIAAAAACgEAAAAHAAoBAAAACQ=='
        stop run returning 13
    end-if
    move 3 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 0 stop run returning 14 end-if
    move 0 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 1 or rec-list-sum not = 0 or rec-canonical not = 'AAAAAAA='
        stop run returning 15
    end-if
    *> Legacy unsigned bytes followed by a Boolean. Validate even an unused suffix.
    move 'AAMAAAAABQcABQkBAQ==' to rec-blob
    move 2 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 1 or rec-list-sum not = 16 or rec-canonical not = 'AAIAAAAACgEAAAAHAAoBAAAACQ=='
        stop run returning 16
    end-if
    move 3 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 0 stop run returning 17 end-if
    move 'AAMAAAAABQcABQkB' to rec-blob
    move 2 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 0 stop run returning 18 end-if
    move 'AAIAAAAACgIAAAAAgAAKAgAAAP9/' to rec-blob
    move '-32768' to rec-low
    move '32767' to rec-high
    perform rec-replay-list
    if rec-ok not = 1 or rec-list-sum not = -1 or rec-canonical not = rec-blob
        stop run returning 19
    end-if
    move 3 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 0 stop run returning 20 end-if
    move 64 to rec-list-size
    move 'AXic7cWxDQAAAAEwVlf5/yrekOhSo0S83QLhggMB' to rec-blob
    perform rec-replay-list
    if rec-ok not = 1 or rec-element(64) not = '0' or rec-list-sum not = 0 or rec-canonical not = rec-blob
        stop run returning 21
    end-if
    move 97 to rec-list-size
    perform rec-replay-list
    if rec-ok not = 0 stop run returning 22 end-if
    *> Reduced from seed 713414. Two eight-bit header codes require
    *> redistribution to the seven-bit limit.
    move 31 to rec-list-size
    move spaces to rec-blob
    string
        'AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQByd'
        'VBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhT'
        'W4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw='
        delimited by size into rec-blob
    end-string
    perform rec-replay-list
    if rec-ok not = 1 or rec-canonical not = rec-blob
        stop run returning 23
    end-if
    *> Ninety-six copies of each signed 32-bit endpoint force a wide sum.
    move '-2147483648' to rec-low
    move '2147483647' to rec-high
    move 96 to rec-list-size
    move 'AXic7cYxDQAACAPBDkyoRArSIXXR5G+60euSLWMsbQeeoDWh' to rec-blob
    perform rec-replay-list
    if rec-ok not = 1 or rec-element(96) not = '-2147483648'
        or rec-list-sum not = -206158430208 or rec-canonical not = rec-blob
        stop run returning 24
    end-if
    move 'AXic7caxDQAACMMwBiau5BNOL32jUjJE3nLTnqRDCKXpAbG5VDA=' to rec-blob
    perform rec-replay-list
    if rec-ok not = 1 or rec-element(96) not = '2147483647'
        or rec-list-sum not = 206158430112 or rec-canonical not = rec-blob
        stop run returning 25
    end-if
    move '2147483648' to rec-high
    perform rec-replay-list
    if rec-ok not = 0 stop run returning 26 end-if
    *> Require successively more of the same two readings.
    move '-9' to rec-low
    move '9' to rec-high
    move 'AAUAAAABAAAKAQAAAPsBAAAKAQAAAAQBAA==' to rec-blob
    move 0 to rec-list-min
    move 3 to rec-list-max
    perform rec-replay-bounded-list
    if rec-ok not = 1 or rec-list-size not = 0 or rec-canonical not = 'AAEAAAABAA=='
        stop run returning 27
    end-if
    move 1 to rec-list-min
    perform rec-replay-bounded-list
    if rec-ok not = 1 or rec-list-size not = 1 or rec-list-sum not = -5
        or rec-canonical not = 'AAMAAAABAQAKAQAAAPsBAA=='
        stop run returning 28
    end-if
    move 2 to rec-list-min
    perform rec-replay-bounded-list
    if rec-ok not = 1 or rec-list-size not = 2 or rec-list-sum not = -1
        or rec-canonical not = 'AAUAAAABAQAKAQAAAPsBAQAKAQAAAAQBAA=='
        stop run returning 29
    end-if
    *> An integer in the first forced slot and no final stop.
    move 'AAQAAAAACgEAAAD/AAoBAAAA+wEBAAoBAAAABA==' to rec-blob
    move 1 to rec-list-min
    move 2 to rec-list-max
    perform rec-replay-bounded-list
    if rec-ok not = 1 or rec-canonical not = 'AAUAAAABAQAKAQAAAPsBAQAKAQAAAAQBAA=='
        stop run returning 30
    end-if
    move 3 to rec-list-max
    perform rec-replay-bounded-list
    if rec-ok not = 0 stop run returning 31 end-if
    *> 128 readings occupy 257 slots. Reading one fewer drops back to 255.
    move '-2147483648' to rec-low
    move '2147483647' to rec-high
    move 0 to rec-list-min
    move 128 to rec-list-max
    move 'AXic7caxDQAwDMMwGejUp3O6c0i0MYGE/4C2o7XW+pBZTUPGEw==' to rec-blob
    perform rec-replay-bounded-list
    if rec-ok not = 1 or rec-list-size not = 128 or rec-element(128) not = '2147483647'
        or rec-list-sum not = 274877906816 or rec-canonical not = rec-blob
        stop run returning 32
    end-if
    move 127 to rec-list-max
    perform rec-replay-bounded-list
    if rec-ok not = 1 or rec-list-size not = 127 or rec-list-sum not = 272730423169
        or rec-canonical not = 'AXic7caxDQAwCMRAI6XK0oz+MAdydRegiv/WJO299/74GQXCw4Q='
        stop run returning 33
    end-if
    move 129 to rec-list-max
    perform rec-replay-bounded-list
    if rec-ok not = 0 stop run returning 34 end-if
    *> A 1,536-byte integer repeats ASCII A..K at distance 1,500.
    move all '9' to rec-high
    move 'AXic7dQ5EQAgEATBvYQAV/yffz8ggfhqWkSbnqggpVxq62OufQQA8OHjdrvGvwYX' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-canonical not = rec-blob stop run returning 35 end-if
    move 'AXicY2YAAi5GIMEEoaA8BgACLAAn' to rec-blob
    move '0' to rec-low
    move '4' to rec-high
    move 1 to rec-sized
    perform rec-replay-counted
    if rec-ok not = 1 or rec-list-size not = 2 or rec-element-high not = '2'
        or rec-element(1) not = '0' or rec-element(2) not = '0'
        or rec-canonical not = rec-blob stop run returning 51 end-if
    move 'AXicpcUxEQAADMJAuhb/foFDAhnyhPvLCkYEGegAjw==' to rec-blob
    move '10' to rec-high
    move 0 to rec-sized
    perform rec-replay-counted
    if rec-ok not = 1 or rec-list-size not = 10 or rec-element-high not = '10'
        or rec-element(10) not = '0' or rec-canonical not = rec-blob stop run returning 52 end-if
    move 'AXicY2YAAi5GIMEEoRghlCIAAlUASQ==' to rec-blob
    move '0' to rec-low
    move '66' to rec-high
    move 1 to rec-sized
    perform rec-replay-counted
    if rec-ok not = 1 or rec-list-size not = 2 or rec-element-high not = '33'
        or rec-element(1) not = '1' or rec-element(2) not = '33'
        stop run returning 36
    end-if
    move 1 to rec-by-total
    move 17 to rec-multiple
    move '34' to rec-fail-at rec-fail-through
    perform rec-check-counted
    if rec-ok not = 1 or rec-failed not = 1 or rec-list-sum not = 34 stop run returning 53 end-if
    move '0' to rec-fail-at move '33' to rec-fail-through
    perform rec-check-counted
    if rec-ok not = 1 or rec-failed not = 0 stop run returning 54 end-if
    move 3 to rec-multiple
    perform rec-check-counted
    if rec-ok not = 0 stop run returning 55 end-if
    move '65' to rec-high
    perform rec-replay-counted
    if rec-ok not = 0 stop run returning 37 end-if
    move 0 to rec-sized
    perform rec-replay-counted
    if rec-ok not = 1 or rec-element-high not = '65' stop run returning 38 end-if
    *> The first two prices recur near the end of an 8,192-byte body.
    move 'AXic7dmhDQAhFAPQzwV102BhOkYHgmAAkM/0JRVdoClHxP/NiLytZdumafWPWdudJEmSJEmSJEmSJEleez7+Aal9Kc4=' to rec-blob
    move '12346' to rec-high
    perform rec-replay-counted
    if rec-ok not = 1 or rec-list-size not = 1024 or rec-element(1) not = '12345'
        or rec-element(1024) not = '12346' or rec-canonical not = rec-blob
        stop run returning 39
    end-if
    move 'AXic7drBCYAwFETBVQJC7lZnMVZoTd+ENJHDXJbZHt7RkvRzTFr6PPf3XEtV9RIRERERERERERERERERERERERHRvprV3w9D0iR4' to rec-blob
    move '2147483647' to rec-high
    perform rec-replay-counted
    if rec-ok not = 1 or rec-canonical not = rec-blob stop run returning 40 end-if
    move 'AXic7cWxEQAgCASwh6Ni/4HVNbw0SU+S7UtNtt6SJEmSJEmSJEmS/ukAeS4wJA==' to rec-blob
    perform rec-replay-counted
    if rec-ok not = 0 stop run returning 41 end-if
    move 0 to rec-small
    perform rec-save-small
    if rec-ok not = 1 or rec-canonical not = 'AAEAAAAACgEAAAAA' stop run returning 42 end-if
    move 2 to rec-small-count
    move 1 to rec-small-choice(1)
    move 0 to rec-small-choice(2)
    perform rec-save-choices
    if rec-ok not = 1 or rec-canonical not = 'AAIAAAAACgEAAAABAAoBAAAAAA==' stop run returning 43 end-if
    move rec-canonical to rec-blob
    move '4' to rec-high
    perform rec-replay-counted
    if rec-ok not = 1 or rec-list-size not = 1 or rec-element(1) not = '0' stop run returning 44 end-if
    move 'AAEAAAAACgEAAAAA' to rec-blob
    perform rec-replay-counted
    move '0' to rec-fail-at rec-fail-through
    perform rec-check-counted
    if rec-ok not = 1 or rec-failed not = 1 or rec-list-sum not = 0 stop run returning 56 end-if
    move 'AXicY2YAAi5GIMHEwMUCpP7//1+PYAEAOQcHJQ==' to rec-blob
    move '2147483647' to rec-high
    perform rec-replay-counted
    move '4294967294' to rec-fail-at rec-fail-through
    move 4294967294 to rec-multiple
    perform rec-check-counted
    if rec-ok not = 1 or rec-failed not = 1 or rec-list-sum not = 4294967294
        stop run returning 57 end-if
    *> A forced position advances over an incompatible record. A stored
    *> Boolean and the next bounded integer still need their own slots.
    move 3 to rec-needed
    move '1' to rec-kind(1)
    move 'B' to rec-kind(2)
    move 'I' to rec-kind(3)
    move '1' to rec-minimum(3)
    move '9' to rec-maximum(3)
    move 'AAMAAAAACgEAAAAFAQEACgEAAAAG' to rec-blob
    perform rec-replay-product
    if rec-ok not = 1 or rec-canonical not = 'AAMAAAABAQEBAAoBAAAABg=='
       or rec-element(3) not = '6' stop run returning 58 end-if
    move '5' to rec-maximum(3)
    perform rec-replay-product
    if rec-ok not = 0 stop run returning 59 end-if
    move '9' to rec-maximum(3)
    move 'AAIAAAAACgEAAAAFAAoBAAAABg==' to rec-blob
    move 2 to rec-needed
    perform rec-replay-product
    if rec-ok not = 0 stop run returning 60 end-if
    move 'I' to rec-kind(2)
    move '1' to rec-minimum(2) move '9' to rec-maximum(2)
    perform rec-replay-product
    if rec-ok not = 1 or rec-canonical not = 'AAIAAAABAQAKAQAAAAY='
        stop run returning 61 end-if
    move 'AAEAAAAACgEAAAAF' to rec-blob
    perform rec-replay-product
    if rec-ok not = 0 stop run returning 62 end-if
    move 3 to rec-needed
    move 'I' to rec-kind(1)
    move '1' to rec-minimum(1) move '9' to rec-maximum(1)
    move '0' to rec-kind(2) move '1' to rec-kind(3)
    perform rec-replay-product
    if rec-ok not = 1 or rec-canonical not = 'AAMAAAAACgEAAAAFAQABAQ=='
        stop run returning 63 end-if
    *> The two legacy payloads differ only in signedness.
    move '-9223372036854775808' to rec-low
    move '9223372036854775808' to rec-high
    move 'AAMAAAAAAwAAAAAAAACAAAgAAAAAAAAAgAAAAA==' to rec-blob
    perform rec-replay-dependent
    if rec-ok not = 1 or rec-parent(1) not = rec-low or rec-parent(2) not = rec-high
        or rec-value not = '0' or rec-canonical not = 'AXicY2YAAi4OBjhoYODiROYxcDGCGAAU1QE0'
        stop run returning 64 end-if
    move rec-canonical to rec-blob
    move '0' to rec-fail-at rec-fail-through
    move rec-value to rec-window-value perform rec-check-window
    if rec-failed not = 1 stop run returning 65 end-if
    perform rec-replay-dependent
    move '1' to rec-fail-at rec-fail-through
    move rec-value to rec-window-value perform rec-check-window
    if rec-ok not = 1 or rec-failed not = 0 stop run returning 66 end-if
    move '-1' to rec-low move '1' to rec-high
    move 'AXicY2YAAi5GIMEIof5DKAYAChUBJQ==' to rec-blob
    perform rec-replay-dependent
    if rec-ok not = 1 or rec-parent(1) not = '1' or rec-parent(2) not = '-1'
        or rec-inner-low not = '-1' or rec-inner-high not = '1'
        stop run returning 67 end-if
    move 'AXicY2YAAi5GIMEIoaC8/wADHAEl' to rec-blob
    perform rec-replay-dependent
    if rec-ok not = 0 stop run returning 68 end-if
    move 'AXicY2YAAi5GBjj1H0IxAgAKBwEl' to rec-blob
    perform rec-replay-dependent
    if rec-ok not = 0 stop run returning 69 end-if
    move 'AXicY2YAAi5GBnSKEQACDwAm' to rec-blob
    perform rec-replay-dependent
    if rec-ok not = 0 stop run returning 70 end-if
    move 'AXicY2YAAi5GBgwKAAIOACU=' to rec-blob
    perform rec-replay-dependent
    if rec-ok not = 1 or rec-value not = '0' stop run returning 71 end-if
    *> The same marked tape cancels to zero at four readings but
    *> overflows a signed word when the stop is forced at two.
    move '-4611686018427387904' to rec-low
    move '4611686018427387904' to rec-high
    move 'AXichcehAQAACMOwzgFXcTqn4TCIxSUBiQpOm887CzTiAls=' to rec-blob
    move 1 to rec-list-min
    move 4 to rec-list-max
    perform rec-replay-wide-list
    if rec-ok not = 1 or rec-list-size not = 4 or rec-list-sum not = 0
        or rec-blob not = rec-canonical stop run returning 72 end-if
    move 2 to rec-list-max
    perform rec-replay-wide-list
    if rec-ok not = 1 or rec-list-size not = 2 or rec-list-sum not = 9223372036854775808
        or rec-canonical not = 'AXicY2VgYGBkZODiYIADBww+AwAJ+ACv' stop run returning 73 end-if
    move '9223372036854775808' to rec-fail-at rec-fail-through rec-window-value
    perform rec-check-window
    if rec-failed not = 1 stop run returning 74 end-if
    move rec-canonical to rec-blob
    perform rec-replay-wide-list
    move '9223372036854775809' to rec-fail-at rec-fail-through
    perform rec-check-window
    if rec-ok not = 1 or rec-list-sum not = 9223372036854775808 or rec-failed not = 0
        stop run returning 75 end-if
    display 'COBOL recording checks passed'
    goback.
copy "recordings.cpy".
