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
    *> Small intervals do not consult the selected weights, but generating
    *> both sets of weights still advances the child by a variable amount.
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
    if ah-a < 1 perform ah-step end-if.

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

ah-draw-integer.
    if ah-min < -255 or ah-max > 255 or ah-min > ah-max or ah-max - ah-min > 255
        display "Invalid small interval" upon stderr
        stop run returning 1
    end-if
    compute ah-value = function max(ah-min, function min(0, ah-max))
    if ah-simple = 1 or ah-min = ah-max exit paragraph end-if
    move 0 to ah-size
    perform varying ah-j from ah-min by 1 until ah-j > ah-max
        compute ah-absolute = function abs(ah-j)
        if ah-j = ah-min or ah-max or ah-absolute <= 8
          or ah-absolute = 15 or 16 or 31 or 32 or 63 or 64 or 127 or 128 or 255
            add 1 to ah-size
            move ah-j to ah-element(ah-size)
        end-if
    end-perform
    perform ah-unit
    compute ah-threshold = ah-size / 100
    if ah-uniform < ah-threshold
        perform ah-random-index
        move ah-element(ah-k + 1) to ah-value
    else
        perform ah-unit
        compute ah-k = ah-uniform * (ah-max - ah-min + 1)
        compute ah-value = ah-min + ah-k
    end-if.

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
