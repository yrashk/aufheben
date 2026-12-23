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
      when ah-count >= ah-fail-at and ah-count <= ah-fail-through move 'fail' to ah-verdict
      when other move 'pass' to ah-verdict
    end-evaluate.

ah-probe-counted.
    perform ah-judge-counted
    if ah-count = 1 and ah-consumed = 1 and ah-maximum <= 10
        move 1 to ah-single-tried(ah-reading(1) + 1)
    end-if
    perform ah-observe-counted.

ah-extend-counted.
    perform ah-next-case
    compute ah-consumed = function min(ah-kept + ah-extra, ah-count)
    move 0 to ah-min
    move ah-maximum to ah-max
    if ah-sized = 1 compute ah-max = ah-maximum / ah-count end-if
    perform varying ah-pos from ah-kept by 1 until ah-pos >= ah-consumed
        perform ah-draw-integer
        move ah-value to ah-reading(ah-pos + 1)
    end-perform
    perform ah-probe-counted.

*> A filter may exclude every count in the failure window.
ah-find-minimum.
    move -1 to ah-minimum
    perform varying ah-candidate from ah-fail-at by 1
        until ah-candidate > function min(ah-maximum, ah-fail-through)
        if function mod(ah-candidate, ah-divisor) = 0
            and (ah-even = 0 or function mod(ah-candidate, 2) = 0)
            move ah-candidate to ah-minimum
            exit perform
        end-if
    end-perform.

*> The original failure must have a count in ah-fail-at..ah-fail-through.
*> A minimum of one or two requires a maximum up to ten.
ah-reduce-counted.
    move ah-counted-tape to ah-donor
    move ah-count to ah-consumed
    move 0 to ah-improved
    move 'unreported' to ah-phase
    perform 5 times perform ah-probe-counted end-perform
    move 'shrink' to ah-phase
    move 0 to ah-kept
    move 16 to ah-extra
    perform ah-find-minimum
    if ah-minimum > 0
        perform ah-reduce-short
        exit paragraph
    end-if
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

ah-reduce-short.
    initialize ah-single-cache ah-site-cache
    move 0 to ah-count ah-consumed
    perform ah-probe-counted
    move ah-maximum to ah-short-bound
    if ah-sized = 1 compute ah-short-bound = ah-maximum / ah-minimum end-if
    if ah-minimum = 2
        *> Cache all singletons before trying deletions.
        move 1 to ah-count ah-consumed
        perform ah-probe-counted
        perform 3 times perform ah-extend-counted end-perform
    end-if
    move ah-donor to ah-counted-tape
    move ah-minimum to ah-count ah-consumed
    if ah-old-count > ah-minimum
        move 1 to ah-improved
        perform ah-probe-counted
        move 0 to ah-improved
    end-if
    if ah-minimum = 2
        perform ah-reduce-pair
    else
        if ah-old-reading(1) > 0
            move 0 to ah-reading(1)
            perform ah-probe-counted
        end-if
    end-if
    move 1 to ah-sweeps
    perform varying ah-coordinate-index from 1 by 1 until ah-coordinate-index > ah-minimum
        move ah-old-reading(ah-coordinate-index) to ah-candidate
        move 1 to ah-site-tried(ah-coordinate-index, ah-candidate + 1)
        if ah-candidate > 0 move 2 to ah-sweeps end-if
    end-perform
    compute ah-first-longer = ah-minimum + 1
    perform ah-sweeps times
        move ah-minimum to ah-kept
        move 16 to ah-extra
        move low-values to ah-counted-tape
        if ah-maximum >= ah-first-longer
            move ah-first-longer to ah-count perform ah-extend-counted
        end-if
        if ah-maximum > ah-first-longer move ah-maximum to ah-count perform ah-extend-counted end-if
        perform varying ah-coordinate-index from 1 by 1 until ah-coordinate-index > ah-minimum
            move 1 to ah-candidate perform ah-try-element
            move ah-short-bound to ah-candidate perform ah-try-element
        end-perform
        perform 6 times
            perform varying ah-neighbour from ah-first-longer by 1
                until ah-neighbour > function min(ah-minimum + 5, ah-maximum)
                move low-values to ah-counted-tape
                move ah-neighbour to ah-count
                if ah-neighbour not = ah-first-longer and ah-neighbour not = ah-maximum
                    and (ah-neighbour not = ah-old-count or ah-sweeps = 2)
                    move ah-minimum to ah-consumed
                    perform ah-probe-counted
                end-if
                compute ah-short-share = ah-maximum / ah-neighbour
                if ah-sized = 1 and ah-short-share not = ah-short-bound
                    *> A changed share triggers five prefix repairs.
                    move 0 to ah-kept
                    move ah-minimum to ah-extra
                    perform 5 times perform ah-extend-counted end-perform
                end-if
            end-perform
            move 0 to ah-extra
            perform varying ah-coordinate-index from 1 by 1 until ah-coordinate-index > ah-minimum
                perform varying ah-candidate from 1 by 1 until ah-candidate > function min(5, ah-short-bound)
                    perform ah-try-element
                end-perform
            end-perform
        end-perform
    end-perform
    move 'final' to ah-phase
    move low-values to ah-counted-tape
    move ah-minimum to ah-count ah-consumed
    perform ah-probe-counted.

ah-reduce-pair.
    if ah-old-reading(1) > 0
        move 0 to ah-reading(1) perform ah-probe-counted
        move ah-old-reading(1) to ah-reading(1)
    end-if
    if ah-old-reading(2) > 0
        move 0 to ah-reading(2) perform ah-probe-counted
    end-if
    if ah-old-reading(1) = 2 move 1 to ah-candidate perform ah-shorter end-if
    if ah-old-reading(1) > 0 and ah-old-reading(2) > 0
        move 2 to ah-count ah-consumed
        move 0 to ah-reading(1) ah-reading(2)
        move 1 to ah-improved perform ah-probe-counted
        move 0 to ah-improved
    end-if
    perform varying ah-order-index from 1 by 1 until ah-order-index > length of ah-order
        compute ah-candidate = function numval(ah-order(ah-order-index:1))
        perform ah-shorter
    end-perform
    move ah-short-bound to ah-candidate perform ah-shorter.

ah-shorter.
    if ah-candidate > ah-short-bound exit paragraph end-if
    if ah-single-tried(ah-candidate + 1) = 1 exit paragraph end-if
    move 1 to ah-count ah-consumed
    move ah-candidate to ah-reading(1)
    perform ah-probe-counted.

ah-try-element.
    if ah-site-tried(ah-coordinate-index, ah-candidate + 1) = 1 exit paragraph end-if
    move 1 to ah-site-tried(ah-coordinate-index, ah-candidate + 1)
    move low-values to ah-counted-tape
    move ah-minimum to ah-count ah-consumed
    move ah-candidate to ah-reading(ah-coordinate-index)
    *> Size probes consume a child stream even with a complete prefix.
    if ah-extra > 0 perform ah-next-case end-if
    perform ah-probe-counted.
