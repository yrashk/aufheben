*> Single DEFLATE block for a short V1 tape. Follows miniz_oxide
*> 0.8.9 and Aufheben's short_deflate.py. See LICENSE.miniz.
df-compress.
    compute df-size = rec-size - 1
    if df-size < 9 or df-size > length of df-raw exit paragraph end-if
    move rec-envelope(2:df-size) to df-raw
    initialize df-tables df-chain
    move 1 to df-power(1)
    perform varying df-i from 2 by 1 until df-i > 16
        compute df-power(df-i) = 2 * df-power(df-i - 1)
    end-perform
    perform df-tokenize
    move x'789c' to df-zlib(1:2)
    move 2 to df-last
    move 0 to df-pending df-used
    if df-size < 48
        perform df-fixed
    else
        perform df-dynamic
    end-if
    if df-last >= df-size exit paragraph end-if
    perform df-write-tokens
    if df-used > 0
        move 0 to df-data
        compute df-nbits = 8 - df-used
        perform df-emit
    end-if
    *> The envelope flag costs one byte in either format. Ties stay raw.
    if df-last + 4 >= df-size exit paragraph end-if
    perform df-checksum
    move x'01' to rec-envelope(1:1)
    move df-zlib(1:df-last) to rec-envelope(2:df-last)
    compute rec-size = df-last + 1.

df-tokenize.
    *> The reference chain starts at offset one, the second byte.
    perform varying df-i from 2 by 1 until df-i > df-size - 2
        compute df-hash = (function ord(df-raw(df-i:1)) - 1) * 1024
        compute df-x = (function ord(df-raw(df-i + 1:1)) - 1) * 32
        call "CBL_XOR" using df-x df-hash by value 4
        compute df-x = function ord(df-raw(df-i + 2:1)) - 1
        call "CBL_XOR" using df-x df-hash by value 4
        compute df-hash = 1 + function mod(df-hash, 32768)
        move df-head(df-hash) to df-prior(df-i)
        move df-i to df-head(df-hash)
    end-perform
    move 0 to df-count
    move 1 to df-cursor
    perform until df-cursor > df-size
        move df-cursor to df-start
        move 2 to df-best
        perform df-match
        move df-best to df-length
        move df-offset to df-distance
        *> Delay a short match if the next position has a longer one.
        *> miniz_oxide skips three-byte matches 8 KiB or more away.
        if df-length = 3 and df-distance >= 8192 move 0 to df-distance end-if
        perform until df-distance = 0 or df-length >= 128
            compute df-start = df-cursor + 1
            move df-length to df-best
            perform df-match
            if df-offset = 0 exit perform end-if
            perform df-literal
            move df-best to df-length
            move df-offset to df-distance
        end-perform
        if df-distance = 0
            perform df-literal
        else
            add 1 to df-count
            move 29 to df-i
            perform until df-length-base(df-i) <= df-length
                subtract 1 from df-i
            end-perform
            compute df-symbol(df-count) = 256 + df-i
            compute df-extra(df-count) = df-length - df-length-base(df-i)
            add 1 to df-frequency(1, df-symbol(df-count) + 1)
            move 28 to df-i
            perform until df-distance-base(df-i) <= df-distance
                subtract 1 from df-i
            end-perform
            move df-i to df-offset-code(df-count)
            compute df-offset-extra(df-count) = df-distance - df-distance-base(df-i)
            add 1 to df-frequency(2, df-i)
            add df-length to df-cursor
        end-if
    end-perform
    add 1 to df-count
    move 256 to df-symbol(df-count)
    add 1 to df-frequency(1, 257).

df-literal.
    add 1 to df-count
    compute df-symbol(df-count) = function ord(df-raw(df-cursor:1)) - 1
    add 1 to df-frequency(1, df-symbol(df-count) + 1)
    add 1 to df-cursor.

df-match.
    move 0 to df-offset
    compute df-limit = function min(258, df-size - df-start + 1)
    if df-best >= df-limit exit paragraph end-if
    move df-start to df-j
    if df-best < 32 move 43 to df-budget else move 11 to df-budget end-if
    perform varying df-probe from 1 by 1 until df-probe > df-budget
        perform varying df-trial from 1 by 1 until df-trial > 3
            move df-prior(df-j) to df-j
            if df-j = 0 exit paragraph end-if
            if df-raw(df-start + df-best - 1:2) = df-raw(df-j + df-best - 1:2)
                move 0 to df-k
                perform until df-k >= df-limit
                    if df-raw(df-j + df-k:1) not = df-raw(df-start + df-k:1) exit perform end-if
                    add 1 to df-k
                end-perform
                if df-k > df-best
                    move df-k to df-best
                    compute df-offset = df-start - df-j
                    if df-best = df-limit exit paragraph end-if
                end-if
                exit perform
            end-if
        end-perform
    end-perform.

df-fixed.
    move 3 to df-data df-nbits
    perform df-emit
    move 288 to df-span(1)
    move 32 to df-span(2)
    perform varying df-i from 1 by 1 until df-i > 288
        evaluate true
        when df-i <= 144 move 8 to df-width(1, df-i)
        when df-i <= 256 move 9 to df-width(1, df-i)
        when df-i <= 280 move 7 to df-width(1, df-i)
        when other move 8 to df-width(1, df-i)
        end-evaluate
    end-perform
    perform varying df-i from 1 by 1 until df-i > 32
        move 5 to df-width(2, df-i)
    end-perform
    move 9 to df-max-bits
    move 1 to df-alphabet perform df-codes
    move 2 to df-alphabet perform df-codes.

df-dynamic.
    move 257 to df-span(1)
    move 1 to df-span(2)
    move 19 to df-span(3)
    move 15 to df-max-bits
    move 1 to df-alphabet perform df-build
    move 2 to df-alphabet perform df-build
    perform df-pack-widths
    move 7 to df-max-bits
    move 3 to df-alphabet perform df-build
    move 19 to df-size-order
    perform until df-size-order <= 4 or df-width(3, df-priority(df-size-order) + 1) > 0
        subtract 1 from df-size-order
    end-perform
    move 5 to df-data move 3 to df-nbits perform df-emit
    move 5 to df-nbits
    compute df-data = df-span(1) - 257 perform df-emit
    compute df-data = df-span(2) - 1 perform df-emit
    move 4 to df-nbits
    compute df-data = df-size-order - 4 perform df-emit
    move 3 to df-nbits
    perform varying df-i from 1 by 1 until df-i > df-size-order
        move df-width(3, df-priority(df-i) + 1) to df-data
        perform df-emit
    end-perform
    perform varying df-i from 1 by 1 until df-i > df-runs
        compute df-j = df-repeat(df-i) + 1
        move df-code(3, df-j) to df-data
        move df-width(3, df-j) to df-nbits
        perform df-emit
        move df-value(df-i) to df-data
        move df-bits(df-i) to df-nbits
        perform df-emit
    end-perform.

*> Merge the two lightest nodes. The ascending scan preserves symbol
*> order on ties and places leaves before internal nodes of equal weight.
df-build.
    initialize df-tree
    perform varying df-i from 1 by 1 until df-i > 288
        move df-frequency(df-alphabet, df-i) to df-weight(df-i)
        if df-weight(df-i) > 0 and df-i > df-span(df-alphabet)
            move df-i to df-span(df-alphabet)
        end-if
    end-perform
    move df-span(df-alphabet) to df-next
    perform until 1 = 2
        move 0 to df-first df-second
        perform varying df-i from 1 by 1 until df-i > df-next
            if df-weight(df-i) > 0
                evaluate true
                when df-first = 0 move df-i to df-first
                when df-weight(df-i) < df-weight(df-first)
                    move df-first to df-second move df-i to df-first
                when df-second = 0 move df-i to df-second
                when df-weight(df-i) < df-weight(df-second) move df-i to df-second
                end-evaluate
            end-if
        end-perform
        if df-second = 0 exit perform end-if
        add 1 to df-next
        compute df-weight(df-next) = df-weight(df-first) + df-weight(df-second)
        move 0 to df-weight(df-first) df-weight(df-second)
        move df-next to df-parent(df-first) df-parent(df-second)
    end-perform
    perform varying df-i from 1 by 1 until df-i > df-span(df-alphabet)
        if df-frequency(df-alphabet, df-i) > 0
            move df-i to df-j
            move 0 to df-depth
            perform until df-parent(df-j) = 0
                move df-parent(df-j) to df-j
                add 1 to df-depth
            end-perform
            compute df-depth = function min(df-max-bits, function max(1, df-depth))
            move df-depth to df-width(df-alphabet, df-i)
            add 1 to df-depth-count(df-depth)
            add df-power(df-max-bits - df-depth + 1) to df-occupied
        end-if
    end-perform
    if df-occupied > df-power(df-max-bits + 1) perform df-rebalance end-if
    perform df-codes.

*> Capping the tree can overfill its deepest level. For each excess
*> slot, remove a deepest leaf and split the longest shorter code.
df-rebalance.
    perform until df-occupied = df-power(df-max-bits + 1)
        subtract 1 from df-depth-count(df-max-bits)
        compute df-depth = df-max-bits - 1
        perform until df-depth-count(df-depth) > 0
            subtract 1 from df-depth
        end-perform
        subtract 1 from df-depth-count(df-depth)
        add 2 to df-depth-count(df-depth + 1)
        subtract 1 from df-occupied
    end-perform
    *> Assign shortest codes to the heaviest symbols, larger index first
    *> on a tie. Reuse the discarded merge tree as a selection table.
    perform varying df-i from 1 by 1 until df-i > df-span(df-alphabet)
        move df-frequency(df-alphabet, df-i) to df-weight(df-i)
    end-perform
    perform varying df-depth from 1 by 1 until df-depth > df-max-bits
        perform df-depth-count(df-depth) times
            move 0 to df-best
            perform varying df-i from 1 by 1 until df-i > df-span(df-alphabet)
                if df-weight(df-i) >= df-best
                    move df-weight(df-i) to df-best
                    move df-i to df-first
                end-if
            end-perform
            move df-depth to df-width(df-alphabet, df-first)
            move 0 to df-weight(df-first)
        end-perform
    end-perform.

*> Reverse canonical Huffman codes once, so all writes are low bit first.
df-codes.
    move 0 to df-number
    perform varying df-depth from 1 by 1 until df-depth > df-max-bits
        multiply 2 by df-number
        perform varying df-i from 1 by 1 until df-i > df-span(df-alphabet)
            if df-width(df-alphabet, df-i) = df-depth
                move df-number to df-reverse
                perform df-depth times
                    divide df-reverse by 2 giving df-reverse remainder df-x
                    compute df-code(df-alphabet, df-i) = df-code(df-alphabet, df-i) * 2 + df-x
                end-perform
                add 1 to df-number
            end-if
        end-perform
    end-perform.

df-pack-widths.
    move 0 to df-total df-runs
    perform varying df-j from 1 by 1 until df-j > 2
        perform varying df-i from 1 by 1 until df-i > df-span(df-j)
            add 1 to df-total
            move df-width(df-j, df-i) to df-w(df-total)
        end-perform
    end-perform
    move 1 to df-i
    perform until df-i > df-total
        move df-w(df-i) to df-j
        move 0 to df-n
        perform until df-i > df-total
            if df-w(df-i) not = df-j exit perform end-if
            add 1 to df-n df-i
        end-perform
        if df-j > 0 perform df-single end-if
        perform until df-n < 3
            add 1 to df-runs
            evaluate true
            when df-j > 0
                compute df-k = function min(df-n, 6)
                move 16 to df-repeat(df-runs)
                compute df-value(df-runs) = df-k - 3
                move 2 to df-bits(df-runs)
            when df-n <= 10
                move df-n to df-k
                move 17 to df-repeat(df-runs)
                compute df-value(df-runs) = df-k - 3
                move 3 to df-bits(df-runs)
            when other
                compute df-k = function min(df-n, 138)
                move 18 to df-repeat(df-runs)
                compute df-value(df-runs) = df-k - 11
                move 7 to df-bits(df-runs)
            end-evaluate
            add 1 to df-frequency(3, df-repeat(df-runs) + 1)
            subtract df-k from df-n
        end-perform
        perform until df-n = 0 perform df-single end-perform
    end-perform.

df-single.
    add 1 to df-runs
    move df-j to df-repeat(df-runs)
    move 0 to df-bits(df-runs) df-value(df-runs)
    add 1 to df-frequency(3, df-j + 1)
    subtract 1 from df-n.

df-write-tokens.
    perform varying df-i from 1 by 1 until df-i > df-count or df-last >= df-size
        compute df-j = df-symbol(df-i) + 1
        move df-code(1, df-j) to df-data
        move df-width(1, df-j) to df-nbits
        perform df-emit
        if df-symbol(df-i) > 256
            if df-symbol(df-i) >= 265 and df-symbol(df-i) < 285
                compute df-nbits = function integer((df-symbol(df-i) - 257) / 4) - 1
                move df-extra(df-i) to df-data
                perform df-emit
            end-if
            move df-offset-code(df-i) to df-j
            move df-code(2, df-j) to df-data
            move df-width(2, df-j) to df-nbits
            perform df-emit
            if df-j > 4
                compute df-nbits = function integer((df-j - 1) / 2) - 1
                move df-offset-extra(df-i) to df-data
                perform df-emit
            end-if
        end-if
    end-perform.

df-emit.
    if df-last >= df-size exit paragraph end-if
    compute df-pending = df-pending + df-data * df-power(df-used + 1)
    add df-nbits to df-used
    perform until df-used < 8
        divide df-pending by 256 giving df-pending remainder df-x
        add 1 to df-last
        move function char(df-x + 1) to df-zlib(df-last:1)
        if df-last >= df-size exit paragraph end-if
        subtract 8 from df-used
    end-perform.

df-checksum.
    move 1 to df-a
    move 0 to df-b
    perform varying df-i from 1 by 1 until df-i > df-size
        compute df-a = function mod(df-a + function ord(df-raw(df-i:1)) - 1, 65521)
        compute df-b = function mod(df-b + df-a, 65521)
    end-perform
    divide df-b by 256 giving df-y remainder df-x
    move function char(df-y + 1) to df-zlib(df-last + 1:1)
    move function char(df-x + 1) to df-zlib(df-last + 2:1)
    divide df-a by 256 giving df-y remainder df-x
    move function char(df-y + 1) to df-zlib(df-last + 3:1)
    move function char(df-x + 1) to df-zlib(df-last + 4:1)
    add 4 to df-last.
