*> V1 integer choices use minimal signed little-endian bytes. For signed
*> 16-bit inputs a single byte suffices precisely on -128 through 127.
ah-save-inputs.
    move spaces to rec-canonical
    move low-values to rec-envelope(1:5)
    move function char(ah-arity + 1) to rec-envelope(2:1)
    move 5 to rec-written
    perform varying ah-index from 1 by 1 until ah-index > ah-arity
        move x'000a01000000' to rec-envelope(rec-written + 1:6)
        compute ah-bits = function mod(ah-input(ah-index), 65536)
        move function char(function mod(ah-bits, 256) + 1) to rec-envelope(rec-written + 7:1)
        if ah-input(ah-index) < -128 or ah-input(ah-index) > 127
            move x'02' to rec-envelope(rec-written + 3:1)
            divide 256 into ah-bits
            move function char(ah-bits + 1) to rec-envelope(rec-written + 8:1)
            add 1 to rec-written
        end-if
        add 7 to rec-written
    end-perform
    perform rec-encode
    move rec-canonical to ah-blob.
