*> Save one nonnegative integer with a one-byte signed representation.
rec-save-small.
    move 1 to rec-small-count
    move rec-small to rec-small-choice(1)
    perform rec-save-choices.

rec-save-choices.
    move 0 to rec-ok
    move spaces to rec-canonical
    if rec-small-count < 0 or rec-small-count > 66 exit paragraph end-if
    move low-values to rec-envelope(1:5)
    move function char(rec-small-count + 1) to rec-envelope(2:1)
    move 5 to rec-written
    perform varying rec-i from 1 by 1 until rec-i > rec-small-count
        if rec-small-choice(rec-i) > 127 exit paragraph end-if
        move x'000a01000000' to rec-envelope(rec-written + 1:6)
        move function char(rec-small-choice(rec-i) + 1) to rec-envelope(rec-written + 7:1)
        add 7 to rec-written
    end-perform
    perform rec-encode
    move 1 to rec-ok.

rec-replay.
    move 0 to rec-list-mode
    move 1 to rec-needed
    perform rec-prefix.

rec-replay-dependent.
    move 5 to rec-list-mode
    move 3 to rec-needed
    perform rec-prefix.

rec-dependent-choice.
    if rec-taken <= 2
        move rec-value to rec-parent(rec-taken)
    end-if
    evaluate rec-taken
      when 2
        move rec-parent(1) to rec-a move rec-parent(2) to rec-b
        perform rec-compare
        if rec-order > 0
            move rec-parent(2) to rec-inner-low
            move rec-parent(1) to rec-inner-high
        else
            move rec-parent(1) to rec-inner-low
            move rec-parent(2) to rec-inner-high
        end-if
      when 3
        *> Both parents already passed the outer check. The last
        *> choice must also fit the interval they determined.
        move rec-inner-low to rec-a move rec-value to rec-b perform rec-compare
        if rec-order > 0 move 0 to rec-ok exit paragraph end-if
        move rec-value to rec-a move rec-inner-high to rec-b perform rec-compare
        if rec-order > 0 move 0 to rec-ok end-if
    end-evaluate.

rec-replay-product.
    move 0 to rec-ok rec-list-sum
    if rec-needed < 1 or rec-needed > 64 exit paragraph end-if
    move 4 to rec-list-mode
    perform rec-prefix.

rec-product-choice.
    compute rec-slot-index = rec-taken + 1
    evaluate rec-kind(rec-slot-index)
      when 'I'
        if rec-tag not = 0 move 0 to rec-ok exit paragraph end-if
        move rec-minimum(rec-slot-index) to rec-low
        move rec-maximum(rec-slot-index) to rec-high
        move 1 to rec-capture
        exit paragraph
      when 'B'
        if rec-tag not = 1 or rec-pos > rec-size
            move 0 to rec-ok exit paragraph
        end-if
        if rec-data(rec-pos:1) = x'00' move 0 to rec-digit
        else move 1 to rec-digit end-if
      when '0' move 0 to rec-digit
      when '1' move 1 to rec-digit
      when other move 0 to rec-ok exit paragraph
    end-evaluate
    add 1 to rec-taken
    if rec-digit = 0
        move '0' to rec-element(rec-taken)
        move x'0100' to rec-envelope(rec-written + 1:2)
    else
        move '1' to rec-element(rec-taken)
        move x'0101' to rec-envelope(rec-written + 1:2)
    end-if
    add 2 to rec-written
    if rec-taken = rec-needed set rec-done to true end-if.

rec-replay-list.
    move rec-list-size to rec-list-min rec-list-max
    perform rec-replay-bounded-list.

rec-replay-bounded-list.
    move 0 to rec-ok rec-list-sum
    move spaces to rec-list-values rec-canonical
    if rec-list-min < 0 or rec-list-max > 128 or rec-list-min > rec-list-max
        exit paragraph
    end-if
    *> Preserve the signed 32-bit contract of this entry.
    move 1 to rec-ok rec-list-mode
    move '-2147483648' to rec-a move rec-low to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-high to rec-a move '2147483647' to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    perform rec-read-list.

rec-replay-wide-list.
    move 0 to rec-ok rec-list-sum
    move spaces to rec-list-values rec-canonical
    if rec-list-min < 0 or rec-list-max > 128 or rec-list-min > rec-list-max
        exit paragraph
    end-if
    move 1 to rec-ok rec-list-mode
    move '-9223372036854775808' to rec-a move rec-low to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-high to rec-a move '9223372036854775807' to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    perform rec-read-list.

rec-read-list.
    move rec-low to rec-a move rec-high to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-list-max to rec-needed
    if rec-list-min < rec-list-max
        move 2 to rec-list-mode
        perform rec-probability
    end-if
    perform rec-prefix
    move rec-taken to rec-list-size.

rec-replay-counted.
    move 0 to rec-ok rec-list-sum rec-list-size
    move spaces to rec-list-values rec-canonical
    if rec-low not = '0' or rec-high(1:1) = '-' or (rec-sized not = 0 and rec-sized not = 1)
        exit paragraph
    end-if
    move 1 to rec-ok
    move rec-high to rec-a move '2147483647' to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-high to rec-element-high
    move 3 to rec-list-mode
    move 1 to rec-needed
    perform rec-prefix.

rec-check-counted.
    if rec-ok = 0 exit paragraph end-if
    if rec-by-total = 1 move rec-list-sum to rec-subject
    else move rec-list-size to rec-subject end-if
    if rec-multiple < 1 move 0 to rec-ok exit paragraph end-if
    if function mod(rec-subject, rec-multiple) not = 0
        or (rec-even-only = 1 and function mod(rec-subject, 2) not = 0)
        move 0 to rec-ok exit paragraph
    end-if
    move rec-subject to rec-subject-text
    move function trim(rec-subject-text) to rec-window-value
    perform rec-check-window.

rec-check-window.
    move 0 to rec-failed
    if rec-fail-at = space exit paragraph end-if
    move rec-fail-at to rec-a move rec-window-value to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 exit paragraph end-if
    if rec-fail-through not = space
        move rec-window-value to rec-a move rec-fail-through to rec-b perform rec-compare
        if rec-ok = 0 or rec-order > 0 exit paragraph end-if
    end-if
    move 1 to rec-failed.

*> Rust computes 1 - 2 / (4 + twice the desired extra length).
*> Round the quotient on its binary64 grid first. The subtraction
*> rounds again on the grid of 2**-53 between one half and one.
rec-probability.
    compute rec-denominator = 4 + function min(rec-list-max - rec-list-min,
        function max(10, 2 * rec-list-min))
    move 1 to rec-factor
    perform until 4 * rec-factor >= rec-denominator
        multiply 2 by rec-factor
    end-perform
    compute rec-units rounded mode is nearest-even =
        18014398509481984 * rec-factor / rec-denominator
    compute rec-units rounded mode is nearest-even = rec-units / rec-factor
    compute rec-list-probability rounded =
        (9007199254740992 - rec-units) / 9007199254740992.

rec-prefix.
    move 1 to rec-ok
    move spaces to rec-value rec-canonical
    perform rec-unpack
    if rec-ok = 0 exit paragraph end-if
    move 0 to rec-taken
    move 5 to rec-written
    move low-values to rec-envelope(1:5)
    move function char(rec-needed + 1) to rec-envelope(2:1)
    evaluate true
      when rec-list-mode = 2 set rec-marker to true
      when rec-needed = 0 set rec-done to true
      when other set rec-integer to true
    end-evaluate
    perform rec-choices
    if rec-list-mode = 4
        *> Only forced slots can extend past the declared input count.
        move -1 to rec-tag
        perform until rec-done or rec-ok = 0
            perform rec-product-choice
        end-perform
    end-if
    if not rec-done move 0 to rec-ok end-if
    if rec-ok = 1
        if rec-list-mode = 2
            *> 128 entries use 257 choices including the stop.
            compute rec-count = 2 * rec-taken + 1
            divide rec-count by 256 giving rec-i remainder rec-j
            move function char(rec-j + 1) to rec-envelope(2:1)
            move function char(rec-i + 1) to rec-envelope(3:1)
        end-if
        perform rec-encode
    end-if.

rec-unpack.
    compute rec-limit = function length(function trim(rec-blob trailing))
    if rec-limit < 4 or function mod(rec-limit, 4) not = 0
        move 0 to rec-ok exit paragraph
    end-if
    move 0 to rec-size rec-acc rec-bits rec-pad
    perform varying rec-i from 1 by 1 until rec-i > rec-limit
        if rec-blob(rec-i:1) = '='
            add 1 to rec-pad
        else
            perform varying rec-j from 1 by 1 until rec-j > 64
                if rec-alphabet(rec-j:1) = rec-blob(rec-i:1) exit perform end-if
            end-perform
            if rec-j > 64 or rec-pad > 0 move 0 to rec-ok exit paragraph end-if
            compute rec-acc = rec-acc * 64 + rec-j - 1
            add 6 to rec-bits
            if rec-bits >= 8
                subtract 8 from rec-bits
                add 1 to rec-size
                compute rec-k = 2 ** rec-bits
                divide rec-acc by rec-k giving rec-j remainder rec-acc
                move function char(rec-j + 1) to rec-envelope(rec-size:1)
            end-if
        end-if
    end-perform
    if rec-size < 2 or rec-acc not = 0 or rec-bits not = 2 * rec-pad
        move 0 to rec-ok exit paragraph
    end-if
    subtract 1 from rec-size
    evaluate rec-envelope(1:1)
      when x'00'
        move rec-envelope(2:rec-size) to rec-data(1:rec-size)
      when x'01'
        move length of rec-data to rec-out-size
        call static 'uncompress' using by reference rec-data rec-out-size
            rec-envelope(2:rec-size) by value size 8 rec-size returning rec-j
        if rec-j not = 0 move 0 to rec-ok exit paragraph end-if
        move rec-out-size to rec-size
      when other move 0 to rec-ok
    end-evaluate.

rec-read-count.
    move 0 to rec-count
    if rec-pos + 3 > rec-size move 0 to rec-ok exit paragraph end-if
    compute rec-j = rec-pos + 3
    perform until rec-j < rec-pos
        compute rec-count = rec-count * 256 + function ord(rec-data(rec-j:1)) - 1
        subtract 1 from rec-j
    end-perform
    add 4 to rec-pos.

*> Validate the entire declared tape. Only the requested prefix contributes
*> values and canonical records. The suffix may contain other choice types.
rec-choices.
    move 1 to rec-pos rec-depth
    perform rec-read-count
    move rec-count to rec-left(1)
    perform until rec-depth = 0 or rec-ok = 0
        if rec-left(rec-depth) = 0
            subtract 1 from rec-depth
            exit perform cycle
        end-if
        subtract 1 from rec-left(rec-depth)
        if rec-pos > rec-size move 0 to rec-ok exit paragraph end-if
        compute rec-tag = function ord(rec-data(rec-pos:1)) - 1
        add 1 to rec-pos
        move 0 to rec-capture
        if rec-depth = 1
            evaluate true
              when rec-list-mode = 4 and not rec-done
                perform rec-product-choice
                if rec-ok = 0 exit paragraph end-if
              when rec-integer
                if rec-tag not = 0 move 0 to rec-ok exit paragraph end-if
                move 1 to rec-capture
              when rec-marker
                *> Required continuations replace the entire slot, even a clone.
                if rec-taken < rec-list-min
                    perform rec-continue
                else
                    if rec-tag not = 1 or rec-pos > rec-size
                        move 0 to rec-ok exit paragraph
                    end-if
                    if rec-data(rec-pos:1) = x'00'
                        perform rec-stop
                    else
                        perform rec-continue
                    end-if
                end-if
            end-evaluate
        end-if
        evaluate rec-tag
          when 0
            if rec-pos > rec-size move 0 to rec-ok exit paragraph end-if
            compute rec-width = function ord(rec-data(rec-pos:1)) - 1
            add 1 to rec-pos
            evaluate rec-width
              when 0 thru 9 compute rec-len = 2 ** function mod(rec-width, 5)
              when 10 perform rec-read-count move rec-count to rec-len
              when other move 0 to rec-ok exit paragraph
            end-evaluate
          when 1 move 1 to rec-len
          when 2 move 8 to rec-len
          when 3 perform rec-read-count move rec-count to rec-len
          when 4 perform rec-read-count compute rec-len = 4 * rec-count
          when 5
            if rec-depth >= 101 move 0 to rec-ok exit paragraph end-if
            perform rec-read-count
            add 1 to rec-depth
            move rec-count to rec-left(rec-depth)
            exit perform cycle
          when other move 0 to rec-ok exit paragraph
        end-evaluate
        if rec-ok = 0 or rec-pos + rec-len > rec-size + 1
            move 0 to rec-ok exit paragraph
        end-if
        if rec-capture = 1
            if rec-len > length of rec-bytes move 0 to rec-ok exit paragraph end-if
            move rec-len to rec-used
            if rec-used > 0 move rec-data(rec-pos:rec-used) to rec-bytes(1:rec-used) end-if
            if rec-used = 0 or (rec-width >= 5 and rec-width <= 9)
                add 1 to rec-used
                move x'00' to rec-bytes(rec-used:1)
            end-if
            perform rec-consume
        end-if
        add rec-len to rec-pos
    end-perform.

rec-continue.
    move x'0101' to rec-envelope(rec-written + 1:2)
    add 2 to rec-written
    set rec-integer to true.

rec-stop.
    move x'0100' to rec-envelope(rec-written + 1:2)
    add 2 to rec-written
    set rec-done to true.

rec-consume.
    move spaces to rec-value
    perform rec-decimal
    move rec-low to rec-a move rec-value to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-value to rec-a
    if rec-list-mode = 3 move rec-element-high to rec-b
    else move rec-high to rec-b end-if
    perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    add 1 to rec-taken
    evaluate true
      when rec-list-mode = 3 and rec-taken = 1
        if function numval(rec-value) > 1024 move 0 to rec-ok exit paragraph end-if
        compute rec-list-size = function numval(rec-value)
        compute rec-needed = rec-list-size + 1
        divide rec-needed by 256 giving rec-i remainder rec-j
        move function char(rec-j + 1) to rec-envelope(2:1)
        move function char(rec-i + 1) to rec-envelope(3:1)
        if rec-sized = 1 and rec-list-size > 0
            compute rec-share = function numval(rec-high) / rec-list-size
            move function trim(rec-share) to rec-element-high
        end-if
      when rec-list-mode = 3
        move rec-value to rec-element(rec-taken - 1)
        compute rec-list-sum = rec-list-sum + function numval(rec-value)
      when rec-list-mode = 5
        perform rec-dependent-choice
        if rec-ok = 0 exit paragraph end-if
      when rec-list-mode not = 0
        move rec-value to rec-element(rec-taken)
        compute rec-list-sum = rec-list-sum + function numval(rec-value)
    end-evaluate
    *> rec-envelope is available for output once rec-unpack fills rec-data.
    move x'000a00000000' to rec-envelope(rec-written + 1:6)
    divide rec-used by 256 giving rec-i remainder rec-j
    move function char(rec-j + 1) to rec-envelope(rec-written + 3:1)
    move function char(rec-i + 1) to rec-envelope(rec-written + 4:1)
    add 6 to rec-written
    move rec-bytes(1:rec-used) to rec-envelope(rec-written + 1:rec-used)
    add rec-used to rec-written
    evaluate true
      when rec-list-mode = 2
        *> The final forced stop needs no input record.
        if rec-taken = rec-list-max perform rec-stop
        else set rec-marker to true end-if
      when rec-taken = rec-needed set rec-done to true
    end-evaluate.

rec-decimal.
    perform until rec-used <= 1
        if (rec-bytes(rec-used:1) = x'00' and rec-bytes(rec-used - 1:1) < x'80')
          or (rec-bytes(rec-used:1) = x'ff' and rec-bytes(rec-used - 1:1) >= x'80')
            subtract 1 from rec-used
        else exit perform end-if
    end-perform
    move 0 to rec-negative rec-part(1)
    if rec-bytes(rec-used:1) >= x'80' move 1 to rec-negative end-if
    move 1 to rec-k
    *> Multiply by 256 in base 10^9. For negatives take the complement plus one.
    perform varying rec-i from rec-used by -1 until rec-i = 0
        compute rec-carry = function ord(rec-bytes(rec-i:1)) - 1
        if rec-negative = 1
            compute rec-carry = 255 - rec-carry
            if rec-i = 1 add 1 to rec-carry end-if
        end-if
        perform varying rec-j from 1 by 1 until rec-j > rec-k
            compute rec-carry = rec-carry + 256 * rec-part(rec-j)
            divide rec-carry by 1000000000 giving rec-carry remainder rec-part(rec-j)
        end-perform
        if rec-carry > 0
            add 1 to rec-k
            move rec-carry to rec-part(rec-k)
        end-if
    end-perform
    move 1 to rec-digit
    if rec-negative = 1 string '-' into rec-value pointer rec-digit end-string end-if
    move rec-part(rec-k) to rec-leading
    string function trim(rec-leading) into rec-value pointer rec-digit end-string
    compute rec-i = rec-k - 1
    perform until rec-i = 0
        move rec-part(rec-i) to rec-chunk
        string rec-chunk into rec-value pointer rec-digit end-string
        subtract 1 from rec-i
    end-perform.

rec-compare.
    perform varying rec-i from 1 by 1 until rec-i > 2
        if rec-i = 1 move rec-a to rec-check else move rec-b to rec-check end-if
        compute rec-j = function length(function trim(rec-check trailing))
        move 1 to rec-k
        if rec-check(1:1) = '-' move 2 to rec-k end-if
        if rec-j < rec-k move 0 to rec-ok exit paragraph end-if
        if rec-check(rec-k:rec-j - rec-k + 1) is not numeric
            or (rec-check(rec-k:1) = '0' and rec-check not = '0')
            move 0 to rec-ok exit paragraph
        end-if
    end-perform
    compute rec-i = function length(function trim(rec-a))
    compute rec-j = function length(function trim(rec-b))
    evaluate true
      when rec-a = rec-b move 0 to rec-order
      when rec-a(1:1) = '-' and rec-b(1:1) not = '-' move -1 to rec-order exit paragraph
      when rec-b(1:1) = '-' and rec-a(1:1) not = '-' move 1 to rec-order exit paragraph
      when rec-i < rec-j move -1 to rec-order
      when rec-i > rec-j move 1 to rec-order
      when rec-a < rec-b move -1 to rec-order
      when other move 1 to rec-order
    end-evaluate
    if rec-a(1:1) = '-' compute rec-order = 0 - rec-order end-if.

rec-encode.
    move rec-written to rec-size
    perform df-compress
    move 0 to rec-acc rec-bits rec-pos
    perform varying rec-i from 1 by 1 until rec-i > rec-size
        compute rec-acc = rec-acc * 256 + function ord(rec-envelope(rec-i:1)) - 1
        add 8 to rec-bits
        perform until rec-bits < 6
            subtract 6 from rec-bits
            compute rec-k = 2 ** rec-bits
            divide rec-acc by rec-k giving rec-j remainder rec-acc
            add 1 to rec-pos
            move rec-alphabet(rec-j + 1:1) to rec-canonical(rec-pos:1)
        end-perform
    end-perform
    if rec-bits > 0
        compute rec-j = 1 + rec-acc * 2 ** (6 - rec-bits)
        add 1 to rec-pos
        move rec-alphabet(rec-j:1) to rec-canonical(rec-pos:1)
    end-if
    perform until function mod(rec-pos, 4) = 0
        add 1 to rec-pos move '=' to rec-canonical(rec-pos:1)
    end-perform.

copy "deflate.cpy".
