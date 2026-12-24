*> V1 integers stop at the first byte whose sign extends to the
*> remaining value. Floor division retains the sign for negative inputs.
ah-save-inputs.
    move spaces to rec-canonical
    move low-values to rec-envelope(1:5)
    move function char(ah-arity + 1) to rec-envelope(2:1)
    move 5 to rec-written
    perform varying ah-index from 1 by 1 until ah-index > ah-arity
        move x'000a00000000' to rec-envelope(rec-written + 1:6)
        move ah-input(ah-index) to ah-bits
        move 0 to ah-byte-count
        perform forever
            add 1 to ah-byte-count
            compute ah-byte = function mod(ah-bits, 256)
            move function char(ah-byte + 1) to rec-envelope(rec-written + 6 + ah-byte-count:1)
            if ah-bits >= -128 and ah-bits <= 127 exit perform end-if
            compute ah-bits = (ah-bits - ah-byte) / 256
        end-perform
        move function char(ah-byte-count + 1) to rec-envelope(rec-written + 3:1)
        compute rec-written = rec-written + 6 + ah-byte-count
    end-perform
    perform rec-encode
    move rec-canonical to ah-blob.
