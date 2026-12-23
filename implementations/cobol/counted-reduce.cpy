*> Include with counted.cpy. Supply ah-observe-counted to inspect each
*> probe. Only the first ah-consumed readings have been drawn.
ah-judge-counted.
    move ah-maximum to ah-limit
    if ah-sized = 1 and ah-count > 0
        compute ah-limit = ah-maximum / ah-count
    end-if
    evaluate true
      when ah-consumed < ah-count move 'interrupted' to ah-verdict
      when function mod(ah-count, ah-divisor) not = 0
      when ah-even = 1 and function mod(ah-count, 2) not = 0
        move 'reject' to ah-verdict
      when ah-count <= ah-fail-through move 'fail' to ah-verdict
      when other move 'pass' to ah-verdict
    end-evaluate.

ah-probe-counted.
    perform ah-judge-counted
    perform ah-observe-counted.

ah-extend-counted.
    perform ah-next-case
    compute ah-consumed = function min(16, ah-count)
    move 0 to ah-min
    move ah-maximum to ah-max
    if ah-sized = 1 compute ah-max = ah-maximum / ah-count end-if
    perform varying ah-pos from 1 by 1 until ah-pos > ah-consumed
        perform ah-draw-integer
        move ah-value to ah-reading(ah-pos)
    end-perform
    perform ah-probe-counted.

*> The original failure must have a count in 0..ah-fail-through.
ah-reduce-counted.
    move ah-counted-tape to ah-donor
    move ah-count to ah-consumed
    move 0 to ah-improved
    move 'unreported' to ah-phase
    perform 5 times perform ah-probe-counted end-perform
    move 'shrink' to ah-phase
    move 1 to ah-sweeps
    if ah-old-count > 10
        move 2 to ah-sweeps
        perform ah-reduce-groups
        move 1 to ah-improved
    end-if
    if ah-old-count > 0
        move 0 to ah-count ah-consumed
        perform ah-probe-counted
    end-if
    move 0 to ah-improved
    perform ah-sweeps times
        if ah-maximum > 0 move 1 to ah-count perform ah-extend-counted end-if
        if ah-maximum > 1 move ah-maximum to ah-count perform ah-extend-counted end-if
        move 0 to ah-consumed
        perform 6 times
            perform varying ah-candidate from 2 by 1 until ah-candidate >= function min(ah-maximum, 6)
                if ah-candidate not = ah-old-count
                    move ah-candidate to ah-count
                    perform ah-probe-counted
                end-if
            end-perform
        end-perform
    end-perform
    move 'final' to ah-phase
    move 0 to ah-count ah-consumed
    perform ah-probe-counted.

ah-reduce-groups.
    initialize ah-frequencies
    perform varying ah-pos from 1 by 1 until ah-pos > ah-old-count
        add 1 to ah-repeats(ah-old-reading(ah-pos) + 1)
        if ah-old-reading(ah-pos) >= 1 and ah-old-reading(ah-pos) <= 10
            move 0 to ah-reading(ah-pos)
            perform ah-probe-counted
            move ah-old-reading(ah-pos) to ah-reading(ah-pos)
        end-if
    end-perform
    *> A duplicate of the count ends the group pass before any item.
    if ah-repeats(ah-old-count + 1) > 0 exit paragraph end-if
    move 1 to ah-improved
    perform varying ah-pos from 1 by 1 until ah-pos > ah-old-count
        move ah-old-reading(ah-pos) to ah-probe-value
        if ah-probe-value > 0 and ah-repeats(ah-probe-value + 1) > 1
            perform varying ah-candidate from 1 by 1 until ah-candidate > ah-old-count
                if ah-reading(ah-candidate) = ah-probe-value
                    move 0 to ah-reading(ah-candidate)
                end-if
            end-perform
            perform ah-probe-counted
            move 0 to ah-repeats(ah-probe-value + 1)
        end-if
    end-perform.
