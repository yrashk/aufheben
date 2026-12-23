*> Span entries are in preorder. Use the brackets and X placeholders
*> as the shape key, so changing a leaf probability keeps the group.
compile-groups.
    move 0 to active-count label-count proposals-left
    if ah-budget <= 10 exit paragraph end-if
    perform varying span-id from 1 by 1 until span-id > span-count
        perform varying label-id from 1 by 1 until label-id > label-count
            move exemplar(label-id) to representative
            if span-size(span-id) = span-size(representative) and
               draw-plan(span-at(span-id):span-size(span-id)) =
               draw-plan(span-at(representative):span-size(representative))
                exit perform
            end-if
        end-perform
        if label-id > label-count
            add 1 to label-count
            move span-id to exemplar(label-id)
            move 0 to label-size(label-id)
        end-if
        move label-id to span-label(span-id)
        add 1 to label-size(label-id)
    end-perform
    perform varying label-id from 1 by 1 until label-id > label-count
        if label-size(label-id) >= 2
            add 1 to active-count
            move label-id to active-label(active-count)
            *> A Boolean leaf has both a generator and a primitive span.
            *> The two groups contain the same positions.
            if span-size(exemplar(label-id)) = 1
                add 1 to active-count
                move label-id to active-label(active-count)
            end-if
        end-if
    end-perform.

*> The parent chooses the spans. An accepted proposal still consumes
*> one child stream before the next attempt uses the parent again.
tuple-next.
    move 0 to has-prefix
    if proposals-left > 0
        move ah-root to ah-stream
        perform until proposals-left = 0 or has-prefix = 1
            subtract 1 from proposals-left
            perform propose-copy
        end-perform
        move ah-stream to ah-root
    end-if
    perform ah-next-case
    perform varying item-at from 1 by 1 until item-at > item-count
        if has-prefix = 0 or flag-forced(item-at) = 'true'
            move flag-probability(item-at) to ah-probability
            perform ah-draw-boolean
            if ah-boolean = 1 move '1' to current-tape(item-at:1)
            else move '0' to current-tape(item-at:1) end-if
        end-if
    end-perform
    move current-tape to seen-tape(valid-count)
    if has-prefix = 0 and valid-count >= 10 and active-count > 0
        move 5 to proposals-left
        move current-tape to donor-tape
    end-if.

propose-copy.
    move active-count to ah-size
    perform ah-random-index
    move active-label(ah-k + 1) to label-id
    move label-size(label-id) to ah-size
    perform ah-random-index
    compute first-pick = ah-k + 1
    subtract 1 from ah-size
    perform ah-random-index
    compute second-pick = ah-k + 1
    if second-pick >= first-pick add 1 to second-pick end-if

    *> Identical product shapes have equal widths and cannot contain
    *> one another. Scan in order to get the left and right offsets.
    move 0 to nth-occurrence left-at
    perform varying span-id from 1 by 1 until span-id > span-count
        if span-label(span-id) = label-id
            add 1 to nth-occurrence
            if nth-occurrence = first-pick or second-pick
                if left-at = 0
                    move span-first(span-id) to left-at
                    move span-width(span-id) to copy-width
                else
                    move span-first(span-id) to right-at
                    exit perform
                end-if
            end-if
        end-if
    end-perform
    if flag-probability(left-at) not = flag-probability(right-at)
        exit paragraph
    end-if
    perform ah-step
    move donor-tape to current-tape
    if ah-mixed >= ah-high
        move donor-tape(left-at:copy-width) to current-tape(right-at:copy-width)
    else
        move donor-tape(right-at:copy-width) to current-tape(left-at:copy-width)
    end-if
    perform varying prior-case from 1 by 1 until prior-case >= valid-count
        if current-tape = seen-tape(prior-case) exit paragraph end-if
    end-perform
    move 1 to has-prefix.
