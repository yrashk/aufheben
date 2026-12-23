copy "aufheben.cpy".
copy "recordings.cpy".

ah-reset-property.
    move 0 to ah-cases ah-probes
    move spaces to ah-blob ah-initial-blob
    initialize ah-inputs
    set ah-passed to true
    if ah-arity < 1 or ah-arity > 128 or ah-min < -32768
        or ah-max > 32767 or ah-min > ah-max
        set ah-invalid to true
    end-if.

ah-check.
    perform ah-reset-property
    if ah-budget < 1 or (ah-shrink not = 0 and ah-shrink not = 1)
        set ah-invalid to true
    end-if
    if ah-invalid exit paragraph end-if
    perform ah-start
    perform until ah-cases = ah-budget
        perform ah-next-case
        perform varying ah-index from 1 by 1 until ah-index > ah-arity
            perform ah-draw-integer
            move ah-value to ah-input(ah-index)
        end-perform
        add 1 to ah-cases
        perform ah-property
        if ah-failed
            perform ah-save-inputs
            move ah-blob to ah-initial-blob
            if ah-shrink = 1 perform ah-reduce-inputs end-if
            exit paragraph
        end-if
    end-perform.

*> Read exactly the requested prefix. A malformed suffix still invalidates
*> the recording. No generator state or search budget is used on replay.
ah-replay.
    move ah-blob to rec-blob
    perform ah-reset-property
    if ah-invalid exit paragraph end-if
    move ah-min to ah-text
    move function trim(ah-text) to rec-low
    move ah-max to ah-text
    move function trim(ah-text) to rec-high
    move ah-arity to rec-list-size
    perform rec-replay-list
    if rec-ok not = 1
        set ah-invalid to true
        exit paragraph
    end-if
    perform varying ah-index from 1 by 1 until ah-index > ah-arity
        compute ah-input(ah-index) = function numval(rec-element(ah-index))
    end-perform
    move rec-canonical to ah-blob
    move 1 to ah-cases
    perform ah-property
    if ah-passed set ah-fixed to true end-if.

ah-probe.
    set ah-passed to true
    add 1 to ah-probes
    perform ah-property.

*> Keep a known failure at the far endpoint of each search. Retry other
*> coordinates after progress because their predicates can interact.
ah-reduce-inputs.
    move ah-inputs to ah-best-inputs
    perform ah-probe
    if not ah-failed
        set ah-unstable to true
        move spaces to ah-blob
        exit paragraph
    end-if
    compute ah-target = function max(ah-min, function min(0, ah-max))
    perform with test after until ah-progress = 0
        move 0 to ah-progress
        perform varying ah-site from 1 by 1 until ah-site > ah-arity
            if ah-best(ah-site) not = ah-target
                perform ah-reduce-site
            end-if
        end-perform
    end-perform
    move ah-best-inputs to ah-inputs
    perform ah-probe
    if ah-failed
        perform ah-save-inputs
    else
        set ah-unstable to true
        move spaces to ah-blob
    end-if.

ah-reduce-site.
    move ah-best-inputs to ah-inputs
    move ah-target to ah-input(ah-site)
    perform ah-probe
    if ah-failed
        move ah-target to ah-bad
    else
        move ah-target to ah-good
        move ah-best(ah-site) to ah-bad
        perform until function abs(ah-bad - ah-good) <= 1
            compute ah-input(ah-site) = (ah-good + ah-bad) / 2
            perform ah-probe
            if ah-failed
                move ah-input(ah-site) to ah-bad
            else
                move ah-input(ah-site) to ah-good
            end-if
        end-perform
    end-if
    if ah-bad not = ah-best(ah-site)
        move ah-bad to ah-best(ah-site)
        move 1 to ah-progress
    end-if.

*> V1 integer choices use minimal signed little-endian bytes. For signed
*> 16-bit inputs a single byte suffices precisely on -128 through 127.
ah-save-inputs.
    move spaces to rec-canonical
    move low-values to rec-envelope(1:5)
    move function char(ah-arity + 1) to rec-envelope(2:1)
    move 5 to rec-written
    perform varying ah-index from 1 by 1 until ah-index > ah-arity
        move x'000a01000000' to rec-envelope(rec-written + 1:6)
        compute ah-bits = function mod(ah-input(ah-index), 65536)
        move function char(function mod(ah-bits, 256) + 1) to rec-envelope(rec-written + 7:1)
        if ah-input(ah-index) < -128 or ah-input(ah-index) > 127
            move x'02' to rec-envelope(rec-written + 3:1)
            divide 256 into ah-bits
            move function char(ah-bits + 1) to rec-envelope(rec-written + 8:1)
            add 1 to rec-written
        end-if
        add 7 to rec-written
    end-perform
    perform rec-encode
    move rec-canonical to ah-blob.
