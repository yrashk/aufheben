*> Include with counted.cpy. Supply ah-observe-counted to inspect each
*> probe. Only the first ah-consumed readings have been drawn.
ah-judge-counted.
    move ah-maximum to ah-limit
    if ah-sized = 1 and ah-count > 0
        compute ah-limit = ah-maximum / ah-count
    end-if
    move ah-count to ah-subject
    if ah-total-only = 1
        move 0 to ah-subject
        perform varying ah-subject-index from 1 by 1 until ah-subject-index > ah-consumed
            add ah-reading(ah-subject-index) to ah-subject
        end-perform
    end-if
    evaluate true
      when ah-consumed < ah-count move 'interrupted' to ah-verdict
      when function mod(ah-subject, ah-divisor) not = 0
      when ah-even = 1 and function mod(ah-subject, 2) not = 0
        move 'reject' to ah-verdict
      when ah-subject >= ah-fail-at and ah-subject <= ah-fail-through move 'fail' to ah-verdict
      when other move 'pass' to ah-verdict
    end-evaluate.

ah-probe-counted.
    perform ah-judge-counted
    if ah-count = 1 and ah-consumed = 1 and ah-maximum <= 10
        move 1 to ah-single-tried(ah-reading(1) + 1)
    end-if
    if ah-minimum >= 3 and (ah-count <= ah-minimum or ah-phase = 'unreported')
        perform ah-remember-counted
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
    if ah-total-only = 1
        if ah-shrink-total = 1 and ah-fail-at = 1 move 1 to ah-minimum end-if
        exit paragraph
    end-if
    perform varying ah-candidate from ah-fail-at by 1
        until ah-candidate > function min(ah-maximum, ah-fail-through)
        if function mod(ah-candidate, ah-divisor) = 0
            and (ah-even = 0 or function mod(ah-candidate, 2) = 0)
            move ah-candidate to ah-minimum
            exit perform
        end-if
    end-perform.

*> The original failure must satisfy the selected predicate.
*> A positive minimum requires a maximum up to ten.
ah-reduce-counted.
    if ah-shrink-total = 1 and ah-fail-at = 1 and ah-reading(1) = 0
        display 'Unsupported first reading' upon stderr
        stop run returning 1
    end-if
    move ah-counted-tape to ah-donor
    move ah-count to ah-consumed
    perform ah-find-minimum
    move 0 to ah-improved ah-known-count
    move 'unreported' to ah-phase
    if ah-total-only = 1 and ah-shrink-total = 0
        perform 4 times perform ah-probe-counted end-perform
        move 'final' to ah-phase
        perform ah-probe-counted
        exit paragraph
    end-if
    perform 5 times perform ah-probe-counted end-perform
    move 'shrink' to ah-phase
    move 0 to ah-kept
    move 16 to ah-extra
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
    perform varying ah-candidate from 1 by 1 until ah-candidate >= ah-minimum
        move ah-donor to ah-counted-tape
        move ah-candidate to ah-count ah-consumed
        perform ah-probe-counted
        perform 3 times perform ah-extend-counted end-perform
    end-perform
    move ah-donor to ah-counted-tape
    move ah-minimum to ah-count ah-consumed
    if ah-old-count > ah-minimum
        move 1 to ah-improved
        perform ah-probe-counted
        move 0 to ah-improved
    end-if
    evaluate true
        when ah-minimum >= 3 perform ah-reduce-many
        when ah-minimum = 2 perform ah-reduce-pair
        when ah-old-reading(1) > 0
            move 0 to ah-reading(1)
            perform ah-probe-counted
    end-evaluate
    move 1 to ah-sweeps
    perform varying ah-coordinate-index from 1 by 1 until ah-coordinate-index > ah-minimum
        move ah-old-reading(ah-coordinate-index) to ah-candidate
        if ah-minimum < 3
            move 1 to ah-site-tried(ah-coordinate-index, ah-candidate + 1)
        end-if
        if ah-candidate > 0 move 2 to ah-sweeps end-if
    end-perform
    move 1 to ah-element-start
    if ah-total-only = 1
        move 2 to ah-element-start
        if ah-old-reading(1) = 1
            move 1 to ah-sweeps
        else
            *> Removing the count leaves a bare length, without a child.
            if ah-old-reading(1) not = ah-old-count
                move ah-old-reading(1) to ah-count
                move 0 to ah-consumed
                perform 2 times perform ah-probe-counted end-perform
            end-if
            move 1 to ah-count ah-consumed ah-reading(1) ah-improved
            perform ah-probe-counted
            move 0 to ah-improved
        end-if
    end-if
    compute ah-first-longer = ah-minimum + 1
    perform ah-sweeps times
        move ah-minimum to ah-kept
        move 16 to ah-extra
        move low-values to ah-counted-tape
        if ah-element-start = 2 move 1 to ah-reading(1) end-if
        if ah-maximum >= ah-first-longer
            move ah-first-longer to ah-count perform ah-extend-counted
        end-if
        if ah-maximum > ah-first-longer move ah-maximum to ah-count perform ah-extend-counted end-if
        perform varying ah-coordinate-index from 1 by 1 until ah-coordinate-index > ah-minimum
            if ah-element-start <= ah-short-bound
                move ah-element-start to ah-candidate perform ah-try-element
            end-if
            move ah-short-bound to ah-candidate perform ah-try-element
        end-perform
        perform 6 times
            perform varying ah-distance from 1 by 1 until ah-distance > 5
                compute ah-neighbour = ah-minimum + ah-distance
                if ah-neighbour <= ah-maximum
                    move low-values to ah-counted-tape
                    if ah-element-start = 2 move 1 to ah-reading(1) end-if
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
                end-if
                if ah-minimum >= 3 and ah-distance < ah-minimum
                    move low-values to ah-counted-tape
                    compute ah-count = ah-minimum - ah-distance
                    perform ah-try-new
                end-if
            end-perform
            move 0 to ah-extra
            perform varying ah-coordinate-index from 1 by 1 until ah-coordinate-index > ah-minimum
                perform varying ah-candidate from ah-element-start by 1
                    until ah-candidate > function min(ah-element-start + 4, ah-short-bound)
                    perform ah-try-element
                end-perform
            end-perform
        end-perform
    end-perform
    move 'final' to ah-phase
    move low-values to ah-counted-tape
    if ah-element-start = 2 move 1 to ah-reading(1) end-if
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
    move low-values to ah-counted-tape
    move ah-minimum to ah-count ah-consumed
    move ah-candidate to ah-reading(ah-coordinate-index)
    if ah-minimum >= 3
        perform ah-find-counted
        if ah-known-index <= ah-known-count exit paragraph end-if
    else
        if ah-site-tried(ah-coordinate-index, ah-candidate + 1) = 1 exit paragraph end-if
        move 1 to ah-site-tried(ah-coordinate-index, ah-candidate + 1)
    end-if
    *> Size probes consume a child stream even with a complete prefix.
    if ah-extra > 0 perform ah-next-case end-if
    perform ah-probe-counted.

*> A completed tape also predicts an overrun on a matching short prefix.
ah-find-counted.
    perform varying ah-known-index from 1 by 1 until ah-known-index > ah-known-count
        if ah-width(ah-known-index) >= ah-consumed + 1
            and ah-history-tape(ah-known-index)(1:ah-consumed + 1) =
                ah-counted-tape(1:ah-consumed + 1)
            exit perform
        end-if
    end-perform.

ah-remember-counted.
    if ah-known-count >= 256
        display 'Counted reduction history full' upon stderr
        stop run returning 1
    end-if
    add 1 to ah-known-count
    compute ah-width(ah-known-count) = ah-consumed + 1
    move ah-counted-tape(1:11) to ah-history-tape(ah-known-count).

ah-try-new.
    move ah-count to ah-consumed
    perform ah-find-counted
    if ah-known-index > ah-known-count perform ah-probe-counted end-if.

ah-reduce-many.
    move ah-counted-tape(1:11) to ah-best
    perform varying ah-change-at from 1 by 1 until ah-change-at > ah-minimum
        move ah-best to ah-counted-tape
        move 0 to ah-reading(ah-change-at)
        perform ah-try-new
    end-perform
    perform with test after until ah-prior = ah-best
        move ah-best to ah-prior
        perform ah-reduce-equals
    end-perform
    move 1 to ah-improved
    perform varying ah-change-at from 1 by 1 until ah-change-at > ah-minimum
        move 0 to ah-best-reading(ah-change-at)
        move ah-best to ah-counted-tape
        perform ah-try-new
    end-perform
    move 0 to ah-improved

    move low-values to ah-counted-tape
    compute ah-count = ah-minimum - 1
    compute ah-consumed = function max(1, ah-minimum - 8)
    perform until ah-consumed >= ah-minimum
        perform ah-find-counted
        if ah-known-index > ah-known-count perform ah-probe-counted end-if
        add 1 to ah-consumed
    end-perform
    perform ah-shorten-count
    perform ah-transfer-count.

*> The count and any readings equal to it form the first group.
ah-reduce-equals.
    initialize ah-frequencies
    perform varying ah-scan from 1 by 1 until ah-scan > ah-minimum
        add 1 to ah-repeats(ah-best-reading(ah-scan) + 1)
    end-perform
    if ah-repeats(ah-minimum + 1) > 0
        compute ah-candidate = ah-minimum / 2 perform ah-lower-group
        compute ah-candidate = ah-minimum - 2 perform ah-lower-group
        compute ah-candidate = ah-minimum - 1 perform ah-lower-group
    end-if
    move 1 to ah-improved
    perform varying ah-change-at from 0 by 1 until ah-change-at > ah-minimum
        if ah-change-at = 0
            move ah-minimum to ah-candidate
        else
            move ah-best-reading(ah-change-at) to ah-candidate
        end-if
        if ah-candidate > 0 and ah-repeats(ah-candidate + 1) >= 2
            perform varying ah-scan from 1 by 1 until ah-scan > ah-minimum
                if ah-best-reading(ah-scan) = ah-candidate
                    move 0 to ah-best-reading(ah-scan)
                end-if
            end-perform
            move 0 to ah-repeats(ah-candidate + 1)
            move ah-best to ah-counted-tape
            perform ah-try-new
        end-if
    end-perform
    move 0 to ah-improved.

ah-lower-group.
    move ah-best to ah-counted-tape
    move ah-candidate to ah-count
    perform varying ah-scan from 1 by 1 until ah-scan > ah-count
        if ah-reading(ah-scan) = ah-minimum move ah-candidate to ah-reading(ah-scan) end-if
    end-perform
    perform ah-try-new.

ah-shorten-count.
    move 1 to ah-high-bit ah-length-probe(1)
    perform until ah-high-bit * 2 > ah-minimum multiply 2 by ah-high-bit end-perform
    compute ah-length-probe(2) = ah-minimum - ah-high-bit
    compute ah-length-probe(3) = ah-minimum / 2
    compute ah-length-probe(4) = ah-minimum / 3
    compute ah-length-probe(5) = ah-minimum / 5
    compute ah-length-probe(6) = ah-minimum / 7
    compute ah-length-probe(7) = ah-minimum / 10
    compute ah-length-probe(8) = ah-minimum - 2
    compute ah-length-probe(9) = ah-minimum - 1
    perform varying ah-scan from 1 by 1 until ah-scan > 9
        move ah-length-probe(ah-scan) to ah-count
        if ah-count > 0 perform ah-try-new end-if
    end-perform.

ah-transfer-count.
    *> First delete a suffix, then move the lost count to a surviving position.
    perform varying ah-change-at from 0 by 1 until ah-change-at >= function min(8, ah-minimum)
        compute ah-candidate = ah-minimum / 2
        perform until ah-candidate >= ah-minimum
            move low-values to ah-counted-tape
            move ah-candidate to ah-count
            evaluate true
              when ah-change-at = 0 perform ah-try-new
              when ah-change-at <= ah-count and ah-minimum - ah-count <= ah-short-bound
                compute ah-reading(ah-change-at) = ah-minimum - ah-count
                perform ah-try-new
            end-evaluate
            compute ah-candidate = function max(ah-candidate + 1, (ah-minimum + ah-candidate) / 2)
        end-perform
    end-perform
    perform varying ah-change-at from 1 by 1 until ah-change-at >= function min(4, ah-minimum)
        move low-values to ah-counted-tape
        compute ah-count = ah-minimum - 1
        perform varying ah-scan from 1 by 1 until ah-scan > length of ah-bump-order
            compute ah-candidate = function numval(ah-bump-order(ah-scan:1))
            if ah-candidate <= ah-short-bound
                move ah-candidate to ah-reading(ah-change-at)
                perform ah-try-new
            end-if
        end-perform
        move ah-short-bound to ah-reading(ah-change-at)
        perform ah-try-new
    end-perform.
