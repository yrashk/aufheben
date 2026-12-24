*> SplitMix64 expands the caller's seed into four words.
ah-start.
    if ah-budget < 1
        display "Invalid property budget" upon stderr
        stop run returning 1
    end-if
    move ah-seed to ah-current
    perform varying ah-i from 1 by 1 until ah-i > 4
        compute ah-current = function mod(ah-current + 11400714819323198485, ah-base)
        compute ah-x = ah-current / 1073741824
        call "CBL_XOR" using ah-current ah-x by value 8
        compute ah-x = function mod(ah-x * 13787848793156543929, ah-base)
        compute ah-y = ah-x / 134217728
        call "CBL_XOR" using ah-x ah-y by value 8
        compute ah-y = function mod(ah-y * 10723151780598845931, ah-base)
        compute ah-x = ah-y / 2147483648
        call "CBL_XOR" using ah-y ah-x by value 8
        move ah-x to ah-saved(ah-i)
    end-perform
    move 0 to ah-first
    if ah-budget > 1 move 1 to ah-first end-if.

*> Xoshiro256++ advances only the selected stream.
ah-step.
    compute ah-x = function mod(ah-word(1) + ah-word(4), ah-base)
    compute ah-y = ah-x / 2199023255552
    compute ah-mixed = function mod(ah-x * 8388608 + ah-y + ah-word(1), ah-base)
    compute ah-z = function mod(ah-word(2) * 131072, ah-base)
    move ah-word(1) to ah-x
    call "CBL_XOR" using ah-x ah-word(3) by value 8
    move ah-word(2) to ah-x
    call "CBL_XOR" using ah-x ah-word(4) by value 8
    move ah-word(3) to ah-x
    call "CBL_XOR" using ah-x ah-word(2) by value 8
    move ah-word(4) to ah-x
    call "CBL_XOR" using ah-x ah-word(1) by value 8
    call "CBL_XOR" using ah-z ah-word(3) by value 8
    compute ah-y = ah-word(4) / 524288
    compute ah-word(4) = function mod(ah-word(4) * 35184372088832 + ah-y, ah-base).

ah-unit.
    perform ah-step
    compute ah-x = ah-mixed / 2048
    compute ah-uniform = ah-x / 9007199254740992.

ah-next-case.
    move ah-first to ah-simple
    move 0 to ah-first
    if ah-simple = 1 exit paragraph end-if
    move ah-root to ah-stream
    perform varying ah-i from 1 by 1 until ah-i > 4
        perform ah-step
        move ah-mixed to ah-saved(ah-i)
    end-perform
    *> Swap the stream of four child words with the advanced parent.
    perform varying ah-i from 1 by 1 until ah-i > 4
        move ah-saved(ah-i) to ah-x
        move ah-word(ah-i) to ah-saved(ah-i)
        move ah-x to ah-word(ah-i)
    end-perform
    *> Keep integer weights and consume the float sampler's gamma draws.
    move 0 to ah-total
    perform varying ah-i from 1 by 1 until ah-i > 21
        evaluate ah-i
            when 1 move 0.08 to ah-a
            when 2 move 0.8 to ah-a
            when 3 move 0.12 to ah-a
            when 4 move 2.2 to ah-a
            when 14 thru 18 move 0.125 to ah-a
            when 21 move 4 to ah-a
            when other move 0.25 to ah-a
        end-evaluate
        perform ah-consume-gamma
        if ah-i <= 4
            compute ah-weight(ah-i) = ah-d * ah-v
            if ah-a < 1
                compute ah-weight(ah-i) = ah-weight(ah-i) * ah-uniform ** (1 / ah-a)
            end-if
            add ah-weight(ah-i) to ah-total
        end-if
    end-perform.

ah-consume-gamma.
    compute ah-d = ah-a - 0.33333333333333333
    if ah-a < 1 add 1 to ah-d end-if
    compute ah-c = 1 / function sqrt(9 * ah-d)
    move 0 to ah-done
    perform until ah-done = 1
        perform ah-unit
        compute ah-g = function sqrt(-2 * function log(1 - ah-uniform))
        perform ah-unit
        compute ah-g = ah-g * function cos(ah-uniform * 6.283185307179586)
        compute ah-t = 1 + ah-c * ah-g
        if ah-t > 0
            compute ah-v = ah-t * ah-t * ah-t
            perform ah-unit
            move ah-uniform to ah-u
            if ah-u < 1 - 0.0331 * ah-g * ah-g * ah-g * ah-g
                move 1 to ah-done
            else
                if function log(ah-u) < 0.5 * ah-g * ah-g
                   + ah-d * (1 - ah-v + function log(ah-v))
                    move 1 to ah-done
                end-if
            end-if
        end-if
    end-perform
    if ah-a < 1 perform ah-unit end-if.

ah-draw-boolean.
    move 0 to ah-boolean
    evaluate true
        when ah-probability = 1 move 1 to ah-boolean
        when ah-probability = 0 or ah-simple = 1 continue
        when other
            perform ah-step
            perform ah-probability-cut
            if ah-mixed < ah-cut move 1 to ah-boolean end-if
    end-evaluate.

*> Match the binary64 probability represented by the decimal token.
*> Normalize into [2**52, 2**53) and round its significand once.
*> For p below 2**-65 the entire rounded cut is smaller than one.
ah-probability-cut.
    if ah-probability * ah-base < 0.5
        move 0 to ah-cut
        exit paragraph
    end-if
    move 9007199254740992 to ah-denominator
    perform until ah-probability * ah-denominator >= 4503599627370496
        multiply 2 by ah-denominator
    end-perform
    compute ah-significand rounded mode is nearest-even =
        ah-probability * ah-denominator
    compute ah-cut = ah-significand * ah-base / ah-denominator.

*> A map consumes no random words. Keep the original choice available.
ah-project.
    compute ah-projected = ah-value * ah-map-scale + ah-map-offset.

ah-draw-integer.
    if ah-min > ah-max or ah-max - ah-min >= 98304
        display "Invalid integer interval" upon stderr
        stop run returning 1
    end-if
    perform ah-draw-range.

ah-draw-range.
    compute ah-value = function max(ah-min, function min(0, ah-max))
    if ah-simple = 1 or ah-min = ah-max exit paragraph end-if
    perform ah-unit
    if ah-max - ah-min < 256
        perform ah-landmarks
        compute ah-threshold = function min(0.5, ah-size / 100)
        if ah-uniform < ah-threshold
            perform ah-random-index
            move ah-element(ah-k + 1) to ah-value
            exit paragraph
        end-if
    else
        compute ah-u = ah-uniform * ah-total
        if ah-u < ah-weight(1)
            move 4 to ah-size
            perform ah-random-index
            evaluate ah-k
              when 0 move ah-min to ah-value
              when 1 move ah-max to ah-value
              when 2 compute ah-value = ah-min + 1
              when 3 compute ah-value = ah-max - 1
            end-evaluate
            exit paragraph
        end-if
        if ah-u < ah-weight(1) + ah-weight(2)
            perform ah-landmarks
            if ah-size > 0
                perform ah-random-index
                move ah-element(ah-k + 1) to ah-value
                exit paragraph
            end-if
        end-if
        if ah-u < ah-weight(1) + ah-weight(2) + ah-weight(3)
            move 0 to ah-size
            perform ah-diffuse
            if ah-size > 0
                perform ah-random-index
                move ah-element(ah-k + 1) to ah-value
                exit paragraph
            end-if
        end-if
    end-if
    if ah-min >= -255 and ah-max <= 255
        perform ah-unit
        compute ah-k = ah-uniform * (ah-max - ah-min + 1)
        compute ah-value = ah-min + ah-k
    else
        perform ah-invert-interval
    end-if.

*> Narrow ranges merge both pools with their endpoints.
ah-landmarks.
    move 0 to ah-size
    if ah-max - ah-min < 256 move ah-min to ah-j perform ah-offer end-if
    move ah-lowest to ah-j perform ah-offer
    move -2147483648 to ah-j perform ah-offer
    move 2147483647 to ah-j perform ah-offer
    move 9223372036854775807 to ah-j perform ah-offer
    move -32768 to ah-j perform ah-offer
    move 8192 to ah-power
    perform until ah-power < 16
        compute ah-j = 0 - ah-power perform ah-offer
        add 1 to ah-j perform ah-offer
        divide 2 into ah-power
    end-perform
    perform varying ah-j from -8 by 1 until ah-j > 8
        perform ah-offer
    end-perform
    move 16 to ah-power
    perform until ah-power > 8192
        compute ah-j = ah-power - 1 perform ah-offer
        add 1 to ah-j perform ah-offer
        multiply 2 by ah-power
    end-perform
    move 32767 to ah-j perform ah-offer
    if ah-max - ah-min < 256
        move ah-max to ah-j perform ah-offer
        perform ah-diffuse
    end-if.

ah-diffuse.
    if ah-min > -65535 and ah-max < 65535 exit paragraph end-if
    move ah-lowest to ah-j perform ah-offer
    move 65536 to ah-power
    perform 48 times
        perform ah-neighbors
        multiply 2 by ah-power
    end-perform
    move 100000 to ah-power
    perform 14 times
        perform ah-neighbors
        multiply 10 by ah-power
    end-perform
    move 40320 to ah-power
    perform varying ah-i from 9 by 1 until ah-i > 20
        multiply ah-i by ah-power
        perform ah-neighbors
    end-perform
    move 510510 to ah-power perform ah-neighbors
    move 6469693230 to ah-power perform ah-neighbors
    move 304250263527210 to ah-power perform ah-neighbors.

ah-neighbors.
    if ah-power + 1 < ah-min or 0 - ah-power - 1 > ah-max
        or (ah-power - 1 > ah-max and 1 - ah-power < ah-min)
        exit paragraph
    end-if
    perform varying ah-offset-index from -1 by 1 until ah-offset-index > 1
        if ah-power + ah-offset-index <= 9223372036854775807
            compute ah-j = ah-power + ah-offset-index perform ah-offer
            compute ah-j = 0 - ah-j perform ah-offer
        end-if
    end-perform.

ah-offer.
    if ah-j < ah-min or ah-j > ah-max exit paragraph end-if
    move ah-size to ah-insert
    perform until ah-insert = 0
        if ah-element(ah-insert) = ah-j exit paragraph end-if
        if ah-element(ah-insert) < ah-j exit perform end-if
        subtract 1 from ah-insert
    end-perform
    perform varying ah-k from ah-size by -1 until ah-k <= ah-insert
        move ah-element(ah-k) to ah-element(ah-k + 1)
    end-perform
    add 1 to ah-size
    move ah-j to ah-element(ah-insert + 1).

*> Multiply a low-word-first 128-bit draw by the interval cardinality.
*> Only a remainder within one cardinality of wrap needs a second draw.
ah-uniform-product.
    perform ah-step
    compute ah-product-part = ah-mixed * ah-cardinality
    compute ah-product-low = function mod(ah-product-part, ah-base)
    perform ah-step
    compute ah-product-part = ah-mixed * ah-cardinality +
        function integer(ah-product-part / ah-base)
    compute ah-product-high = function mod(ah-product-part, ah-base)
    compute ah-product-top = ah-product-part / ah-base.

ah-uniform-interval.
    compute ah-cardinality = ah-max - ah-min + 1
    perform ah-uniform-product
    move ah-product-top to ah-increment
    if ah-product-high = 18446744073709551615
        and ah-product-low > ah-base - ah-cardinality
        compute ah-product-distance = ah-base - ah-product-low
        perform ah-uniform-product
        if ah-product-top >= ah-product-distance add 1 to ah-increment end-if
    end-if
    compute ah-value = ah-min + ah-increment.

copy "tail.cpy".

ah-cdf.
    if function abs(ah-bound) <= 256
        compute ah-position = ah-bound * ah-density
    else
        compute ah-coordinate = function log(1 + function abs(ah-bound)) / (13 * ah-log2)
        compute ah-position = 0.5 * ah-coordinate /
            function sqrt(2 + ah-coordinate * ah-coordinate) - ah-offset
        if ah-bound < 0 compute ah-position = 0 - ah-position end-if
    end-if.

ah-invert-interval.
    if ah-min >= 1048576 or ah-max <= -1048576
        perform tail-draw
        exit paragraph
    end-if
    compute ah-bound = ah-min - 0.5
    perform ah-cdf
    move ah-position to ah-left
    compute ah-bound = ah-max + 0.5
    perform ah-cdf
    *> The centered CDF divides out alpha = 1 / (1 - 2 * offset).
    if ah-position - ah-left < 0.0000000000001 * (1 - 2 * ah-offset)
        perform ah-uniform-interval
        exit paragraph
    end-if
    perform ah-unit
    compute ah-position = ah-left + ah-uniform * (ah-position - ah-left)
    if function abs(ah-position) <= 256 * ah-density
        compute ah-value rounded = ah-position / ah-density
    else
        compute ah-coordinate = 2 * (function abs(ah-position) + ah-offset)
        compute ah-bound = function exp(13 * ah-log2 * ah-coordinate *
            function sqrt(2 / (1 - ah-coordinate * ah-coordinate))) - 1
        compute ah-value rounded = ah-bound
        if ah-position < 0 compute ah-value = 0 - ah-value end-if
    end-if
    compute ah-value = function max(ah-min, function min(ah-value, ah-max)).

*> Draw an index from zero through ah-size minus one, with multiply-high
*> correction for residues near the upper end of a 32-bit word.
ah-random-index.
    perform ah-step
    compute ah-x = ah-mixed / 4294967296
    compute ah-k = ah-size * ah-x / 4294967296
    compute ah-low = function mod(ah-size * ah-x, 4294967296)
    if ah-low > 4294967296 - ah-size
        perform ah-step
        compute ah-x = ah-mixed / 4294967296
        compute ah-y = ah-size * ah-x / 4294967296
        if ah-low + ah-y >= 4294967296 add 1 to ah-k end-if
    end-if.
