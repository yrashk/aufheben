*> Single signed choice. Search in distances from the closest point to
*> zero, reflecting negative-only intervals. Callbacks always see raw input.
sh-reduce.
    move 'unreported' to sh-phase
    move 0 to sh-accepted sh-adopted sh-coarse
    perform 5 times
        perform sh-evaluate
        perform sh-observe
        if sh-verdict not = 'fail' exit paragraph end-if
    end-perform
    move spaces to sh-cache
    perform sh-find-slot
    move 'F' to sh-cache(sh-slot:1)
    if ah-min = 0 and ah-value <= 10 move 1 to sh-coarse end-if
    if ah-max < 0
        move -1 to sh-direction
        move ah-max to sh-origin
        move 0 to sh-lo
        compute sh-hi = ah-max - ah-min
    else
        move 1 to sh-direction
        compute sh-origin = function max(ah-min, 0)
        compute sh-lo = ah-min - sh-origin
        compute sh-hi = ah-max - sh-origin
    end-if
    compute sh-best = (ah-value - sh-origin) * sh-direction
    compute sh-paired = function min(0 - sh-lo, sh-hi)
    move 'shrink' to sh-phase
    perform varying sh-i from 1 by 1 until sh-i > 7
        move sh-i to sh-pass(sh-i)
    end-perform
    *> Stable partition after each sweep. Successful passes run first.
    perform forever
        move 0 to sh-m sh-n
        perform varying sh-i from 1 by 1 until sh-i > 7
            move sh-best to sh-start
            perform sh-run-pass
            if sh-start = sh-best
                add 1 to sh-m
                move sh-pass(sh-i) to sh-idle(sh-m)
            else
                add 1 to sh-n
                move sh-pass(sh-i) to sh-productive(sh-n)
            end-if
        end-perform
        if sh-n = 0 exit perform end-if
        perform varying sh-i from 1 by 1 until sh-i > sh-n
            move sh-productive(sh-i) to sh-pass(sh-i)
        end-perform
        perform varying sh-i from 1 by 1 until sh-i > sh-m
            move sh-idle(sh-i) to sh-pass(sh-n + sh-i)
        end-perform
    end-perform
    move 'final' to sh-phase
    compute ah-value = sh-origin + sh-direction * sh-best
    perform sh-evaluate
    perform sh-observe.

*> Direct indexing for small domains. Resolve collisions by raw choice
*> for larger domains, including the initial failure.
sh-find-slot.
    compute sh-slot = function mod(ah-value - ah-min, length of sh-cache) + 1
    perform length of sh-cache times
        if sh-cache(sh-slot:1) = space or sh-key(sh-slot) = ah-value
            move ah-value to sh-key(sh-slot)
            exit paragraph
        end-if
        add 1 to sh-slot
        if sh-slot > length of sh-cache move 1 to sh-slot end-if
    end-perform
    display "Scalar candidate cache exhausted" upon stderr
    stop run returning 1.

*> R reduces, I only inspects, P also probes larger ranks.
sh-try.
    move 0 to sh-ok sh-accepted
    if sh-v = sh-best move 1 to sh-ok exit paragraph end-if
    if sh-v < sh-lo or sh-v > sh-hi or sh-adopted >= 500 exit paragraph end-if
    compute sh-rank = 2 * function abs(sh-v)
    if sh-v > 0 subtract 1 from sh-rank end-if
    compute sh-best-rank = 2 * function abs(sh-best)
    if sh-best > 0 subtract 1 from sh-best-rank end-if
    if sh-mode = 'R' and sh-rank >= sh-best-rank exit paragraph end-if
    compute ah-value = sh-origin + sh-direction * sh-v
    perform sh-find-slot
    if sh-cache(sh-slot:1) = space
        perform sh-evaluate
        if sh-verdict = 'fail' move 'F' to sh-cache(sh-slot:1)
        else move 'P' to sh-cache(sh-slot:1) end-if
        if sh-verdict = 'fail' and sh-mode not = 'I' and sh-rank < sh-best-rank
            and (sh-coarse = 0 or sh-v not = 0)
            move 1 to sh-accepted
        end-if
        perform sh-observe
    end-if
    if sh-mode not = 'I' and sh-rank < sh-best-rank and sh-cache(sh-slot:1) = 'F'
        move sh-v to sh-best
        add 1 to sh-adopted
        move 1 to sh-ok
    end-if.

sh-run-pass.
    move 'R' to sh-mode
    evaluate sh-pass(sh-i)
      when 1 move 0 to sh-v perform sh-try
      when 2
        if sh-best < 0 compute sh-v = 0 - sh-best perform sh-try end-if
      when 3
        perform with test after until sh-best = sh-old
            move sh-best to sh-old
            perform sh-minimize
        end-perform
      when 4 when 5
        perform with test after until sh-best = sh-old
            move sh-best to sh-old sh-b
            move 0 to sh-a
            perform until sh-direction < 0 or sh-b - sh-a <= 1
                compute sh-v = (sh-a + sh-b) / 2
                perform sh-try
                if sh-ok = 1 move sh-v to sh-b else move sh-v to sh-a end-if
            end-perform
        end-perform
        if sh-pass(sh-i) = 5 and sh-best not = 0
            move 'I' to sh-mode
            move sh-best to sh-v
            if sh-v < 0 add 1 to sh-v else subtract 1 from sh-v end-if
            perform sh-try
        end-if
      when 6
        move 'P' to sh-mode
        move sh-best to sh-anchor
        move 1 to sh-delta
        perform sh-neighbor
        if 0 - sh-lo >= sh-hi move sh-lo to sh-v else move sh-hi to sh-v end-if
        perform sh-try
      when 7
        move 'P' to sh-mode
        move sh-best to sh-anchor
        perform varying sh-j from 1 by 1 until sh-j > 5
            move sh-j to sh-delta perform sh-neighbor
            compute sh-delta = 0 - sh-j perform sh-neighbor
        end-perform
    end-evaluate.

*> Alternate signs up to the shorter endpoint, then traverse the tail.
sh-neighbor.
    if function abs(sh-anchor) <= sh-paired
        compute sh-pos = 2 * function abs(sh-anchor)
        if sh-anchor > 0 subtract 1 from sh-pos end-if
    else
        compute sh-pos = function abs(sh-anchor) + sh-paired
    end-if
    add sh-delta to sh-pos
    if sh-pos < 0 or sh-pos > sh-hi - sh-lo exit paragraph end-if
    evaluate true
      when sh-pos <= 2 * sh-paired
        if function mod(sh-pos, 2) = 1 compute sh-v = (sh-pos + 1) / 2
        else compute sh-v = 0 - sh-pos / 2 end-if
      when sh-hi > 0 - sh-lo compute sh-v = sh-pos - sh-paired
      when other compute sh-v = sh-paired - sh-pos
    end-evaluate
    perform sh-try.

sh-lower.
    move sh-mag to sh-v
    perform sh-try
    if sh-ok = 0 and sh-mag > 0
        compute sh-v = 0 - sh-mag
        perform sh-try
    end-if.

sh-measure.
    compute sh-base = function abs(sh-best)
    move 0 to sh-width
    perform until 2 ** sh-width > sh-base
        add 1 to sh-width
    end-perform.

sh-step.
    move 0 to sh-ok
    evaluate sh-kind
      when 0
        if sh-k >= sh-width exit paragraph end-if
        compute sh-mag = function mod(sh-base, 2 ** (sh-width - sh-k))
      when 1
        if sh-k >= sh-width move 0 to sh-mag
        else compute sh-mag = sh-base / (2 ** sh-k) end-if
      when 2 compute sh-mag = sh-base - 2 * sh-k
      when 3 compute sh-mag = sh-base - sh-k
    end-evaluate
    if sh-mag >= 0 perform sh-lower end-if.

sh-search.
    perform sh-measure
    move 1 to sh-k
    perform forever
        perform sh-step
        if sh-ok = 0 exit perform end-if
        if sh-k < 5 add 1 to sh-k else multiply 2 by sh-k end-if
    end-perform
    if sh-k <= 5 exit paragraph end-if
    compute sh-left = sh-k / 2
    move sh-k to sh-right
    perform until sh-right - sh-left <= 1
        compute sh-k = (sh-left + sh-right) / 2
        perform sh-step
        if sh-ok = 1 move sh-k to sh-left else move sh-k to sh-right end-if
    end-perform.

sh-minimize.
    move 0 to sh-mag perform sh-lower
    move 1 to sh-mag perform sh-lower
    move 0 to sh-kind perform sh-search
    perform sh-measure
    if sh-width > 8
        compute sh-mag = sh-base / (2 ** (sh-width - 8)) perform sh-lower
        compute sh-mag = function mod(sh-base, 256) perform sh-lower
    end-if
    perform until sh-best = 0
        compute sh-previous = function abs(sh-best)
        move 1 to sh-kind perform sh-search
        perform varying sh-d from 3 by 1 until sh-d > 10
            if (sh-d = 3 or 5 or 7 or 10) and function abs(sh-best) >= sh-d
                compute sh-mag = function abs(sh-best) / sh-d perform sh-lower
            end-if
        end-perform
        compute sh-factor = function abs(sh-best)
        perform varying sh-d from 2 by 1 until sh-d > 1000 or sh-d * sh-d > sh-factor
            if function mod(sh-factor, sh-d) = 0
                if sh-d > 7
                    compute sh-mag = function abs(sh-best) / sh-d perform sh-lower
                end-if
                perform until function mod(sh-factor, sh-d) not = 0
                    divide sh-d into sh-factor
                end-perform
            end-if
        end-perform
        if sh-factor > 7
            compute sh-mag = function abs(sh-best) / sh-factor perform sh-lower
        end-if
        perform varying sh-radix from 10 by -8 until sh-radix < 2
            compute sh-factor = function abs(sh-best)
            move sh-radix to sh-power
            perform until sh-power >= sh-factor or function mod(sh-factor, sh-power) not = 0
                if function mod(sh-factor, sh-power * sh-radix) not = 0
                    move sh-power to sh-mag perform sh-lower exit perform
                end-if
                multiply sh-radix by sh-power
            end-perform
        end-perform
        move 2 to sh-kind perform sh-search
        move 3 to sh-kind perform sh-search
        if sh-previous = function abs(sh-best) exit perform end-if
    end-perform
    perform sh-measure
    move 1 to sh-stride
    move 2 to sh-keep
    perform until sh-width <= 8 or sh-keep >= sh-width
        compute sh-v = sh-base / (2 ** (sh-width - sh-keep))
        if sh-best < 0 compute sh-v = 0 - sh-v end-if
        perform sh-try
        if sh-ok = 1 exit perform end-if
        if sh-keep = 8 or 16 or 32 compute sh-stride = sh-keep / 2 end-if
        add sh-stride to sh-keep
    end-perform.
