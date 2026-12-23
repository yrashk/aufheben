ah-start-counted.
    if ah-maximum < 0 or ah-maximum > 65 or ah-budget > 1000
        or (ah-shrink-total = 1 and ah-fail-at > 1)
        or (ah-shrink-total = 1 and ah-fail-at = 1 and
            (ah-maximum < 1 or ah-maximum > 10 or ah-divisor not = 1 or ah-even = 1))
        or (ah-total-only = 1 and ah-shrink-total = 0 and (ah-maximum < 1 or ah-maximum > 10 or ah-budget > 24))
        display 'Counted maximum or budget outside supported range' upon stderr
        stop run returning 1
    end-if
    perform ah-start
    move 0 to ah-counted-valid ah-retries ah-seen-count.

ah-next-counted.
    move 0 to ah-prefix
    if ah-retries > 0
        move ah-root to ah-stream
        perform until ah-retries = 0 or ah-prefix > 0
            subtract 1 from ah-retries
            perform ah-copy-counted
        end-perform
        move ah-stream to ah-root
    end-if
    perform ah-next-case
    move 0 to ah-min
    if ah-prefix = 0
        move ah-maximum to ah-max
        perform ah-draw-integer
        move ah-value to ah-count
    end-if
    move ah-maximum to ah-limit
    if ah-sized = 1 and ah-count > 0
        compute ah-limit = ah-maximum / ah-count
    end-if
    move ah-limit to ah-max
    perform varying ah-pos from 1 by 1 until ah-pos > ah-count
        evaluate true
          when ah-pos >= ah-prefix
            perform ah-draw-integer
            move ah-value to ah-reading(ah-pos)
          when ah-reading(ah-pos) > ah-limit
            *> A copied count can reduce the share for an existing item.
            move 1 to ah-reading(ah-pos)
        end-evaluate
    end-perform
    if ah-seen-count >= 101500
        display 'Counted callback limit reached' upon stderr
        stop run returning 1
    end-if
    add 1 to ah-seen-count
    move ah-counted-tape to ah-seen(ah-seen-count)
    move 1 to ah-accepted.

ah-finish-counted.
    if ah-accepted = 0 exit paragraph end-if
    add 1 to ah-counted-valid
    if ah-counted-valid >= 10 and ah-prefix = 0 and ah-count > 0
        move ah-counted-tape to ah-donor
        move 5 to ah-retries
    end-if.

ah-copy-counted.
    *> Each integer has both a generator span and a primitive span.
    move 2 to ah-size
    perform ah-random-index
    compute ah-size = ah-old-count + 1
    perform ah-random-index
    compute ah-first-slot = ah-k + 1
    subtract 1 from ah-size
    perform ah-random-index
    compute ah-second-slot = ah-k + 1
    if ah-second-slot >= ah-first-slot add 1 to ah-second-slot end-if
    if ah-sized = 1 and ah-old-count > 1 and (ah-first-slot = 1 or ah-second-slot = 1)
        exit paragraph
    end-if
    move ah-donor to ah-counted-tape
    perform ah-step
    if (ah-first-slot < ah-second-slot and ah-mixed >= ah-high)
        or (ah-first-slot > ah-second-slot and ah-mixed < ah-high)
        move ah-slot(ah-first-slot) to ah-slot(ah-second-slot)
    else
        move ah-slot(ah-second-slot) to ah-slot(ah-first-slot)
    end-if
    *> A changed count cannot match a completed tape of the old length.
    if ah-count = ah-old-count
        perform varying ah-pos from 1 by 1 until ah-pos > ah-seen-count
            if ah-seen(ah-pos)(1:ah-old-count + 1) = ah-counted-tape(1:ah-old-count + 1)
                exit paragraph
            end-if
        end-perform
    end-if
    compute ah-prefix = ah-old-count + 1.
