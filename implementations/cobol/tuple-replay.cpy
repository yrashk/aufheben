*> Keep positions in the request so bounds may precede the tuple plan.
skip-bound.
    if compact-line(pos-in-program:1) not = '['
        move 1 to parse-error exit paragraph
    end-if
    move 0 to bound-level
    perform until pos-in-program > end-at
        evaluate compact-line(pos-in-program:1)
          when '[' add 1 to bound-level
          when ']' subtract 1 from bound-level
        end-evaluate
        add 1 to pos-in-program
        if bound-level = 0 exit paragraph end-if
    end-perform
    move 1 to parse-error.

replay-tuple.
    perform varying item-at from 1 by 1 until item-at > item-count
        evaluate true
          when leaf-kind(item-at) = 'I'
            move 'I' to rec-kind(item-at)
            move leaf-low(item-at) to lo-text
            move leaf-high(item-at) to hi-text
            move function trim(lo-text) to rec-minimum(item-at)
            move function trim(hi-text) to rec-maximum(item-at)
          when flag-forced(item-at) = 'false' move 'B' to rec-kind(item-at)
          when flag-probability(item-at) = 1 move '1' to rec-kind(item-at)
          when other move '0' to rec-kind(item-at)
        end-evaluate
    end-perform
    move item-count to rec-needed
    perform rec-replay-product
    if rec-ok = 0 perform unsupported exit paragraph end-if
    perform varying item-at from 1 by 1 until item-at > item-count
        compute current-value(item-at) = function numval(rec-element(item-at))
    end-perform
    move 'fail' to verdict-text
    if lower-start > 0
        move lower-start to bound-at perform compare-product
        if bound-order < 0 move 'pass' to verdict-text end-if
    end-if
    if upper-start > 0
        move upper-start to bound-at perform compare-product
        if bound-order > 0 move 'pass' to verdict-text end-if
    end-if
    if parse-error = 1 perform unsupported exit paragraph end-if
    display '{"blob":"' function trim(rec-canonical) '","event":{"phase":"final","verdict":"'
        function trim(verdict-text) '","draws":[' with no advancing
    perform emit-product
    display '}'.

*> Compare the mapped draw, respecting proper prefixes at every depth.
compare-product.
    move 0 to item-at bound-order
    perform varying step-at from 1 by 1 until step-at > plan-size
        evaluate true
          when draw-plan(step-at:1) = compact-line(bound-at:1)
               and (draw-plan(step-at:1) = '[' or ']' or ',')
            add 1 to bound-at
          when compact-line(bound-at:1) = ']'
            move 1 to bound-order exit paragraph
          when draw-plan(step-at:1) = ']'
            move -1 to bound-order exit paragraph
          when draw-plan(step-at:1) = 'A' or 'I' or 'X'
            add 1 to item-at
            move current-value(item-at) to ah-projected
            if draw-plan(step-at:1) = 'A'
                add 1 to step-at
                move current-value(item-at) to ah-value
                move leaf-scale(item-at) to ah-map-scale
                move leaf-offset(item-at) to ah-map-offset
                perform ah-project
            end-if
            move space to bound-token
            unstring compact-line delimited by ',' or ']'
                into bound-token with pointer bound-at
            end-unstring
            subtract 1 from bound-at
            evaluate bound-token
              when 'true' move 1 to bound-value
              when 'false' move 0 to bound-value
              when other
                if function test-numval(bound-token) not = 0
                    or function length(function trim(bound-token)) > 37
                    move 1 to parse-error exit paragraph
                end-if
                compute bound-value = function numval(bound-token)
            end-evaluate
            if ah-projected < bound-value move -1 to bound-order exit paragraph end-if
            if ah-projected > bound-value move 1 to bound-order exit paragraph end-if
          when other move 1 to parse-error exit paragraph
        end-evaluate
    end-perform.
