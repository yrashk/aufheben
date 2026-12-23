rec-replay.
    move 0 to rec-list-mode
    move 1 to rec-needed
    perform rec-prefix.

rec-replay-list.
    move 0 to rec-ok rec-list-sum
    move spaces to rec-list-values rec-canonical
    if rec-list-size < 0 or rec-list-size > 96 exit paragraph end-if
    *> 96 signed 32-bit elements need at most 39 signed bits for their sum.
    move 1 to rec-ok rec-list-mode
    move '-2147483648' to rec-a move rec-low to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-high to rec-a move '2147483647' to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-low to rec-a move rec-high to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-list-size to rec-needed
    perform rec-prefix.

rec-prefix.
    move 1 to rec-ok
    move spaces to rec-value rec-canonical
    perform rec-unpack
    if rec-ok = 0 exit paragraph end-if
    move 0 to rec-taken
    move 5 to rec-written
    move low-values to rec-envelope(1:5)
    move function char(rec-needed + 1) to rec-envelope(2:1)
    perform rec-choices
    if rec-ok = 1 perform rec-encode end-if.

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
    if rec-count < rec-needed move 0 to rec-ok exit paragraph end-if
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
        if rec-taken < rec-needed and rec-tag not = 0 move 0 to rec-ok exit paragraph end-if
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
        if rec-taken < rec-needed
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

rec-consume.
    move spaces to rec-value
    perform rec-decimal
    move rec-low to rec-a move rec-value to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    move rec-value to rec-a move rec-high to rec-b perform rec-compare
    if rec-ok = 0 or rec-order > 0 move 0 to rec-ok exit paragraph end-if
    add 1 to rec-taken
    if rec-list-mode = 1
        move rec-value to rec-element(rec-taken)
        compute rec-list-sum = rec-list-sum + function numval(rec-element(rec-taken))
    end-if
    *> rec-envelope is available for output once rec-unpack fills rec-data.
    move x'000a00000000' to rec-envelope(rec-written + 1:6)
    divide rec-used by 256 giving rec-i remainder rec-j
    move function char(rec-j + 1) to rec-envelope(rec-written + 3:1)
    move function char(rec-i + 1) to rec-envelope(rec-written + 4:1)
    add 6 to rec-written
    move rec-bytes(1:rec-used) to rec-envelope(rec-written + 1:rec-used)
    add rec-used to rec-written.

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
    if rec-size <= 1025 perform df-compress end-if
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
