identification division.
program-id. aufheben-worker.
environment division.
input-output section.
file-control.
    select requests assign to keyboard
        organization is line sequential
        file status is request-status.
data division.
file section.
fd requests.
01 input-line pic x(32768).
working-storage section.
copy "aufheben-data.cpy".
copy "counted-data.cpy".
01 require-even binary-char.
01 request-status pic xx.
01 scan-at usage binary-long.
01 end-at usage binary-long.
01 input-size usage binary-long.
01 compact-line pic x(32768).
01 field-name pic x(24).
01 field-token pic x(16386).
copy "recordings-data.cpy".
01 replay-draw pic x(4096).
01 replay-affine usage binary-char.
01 replay-counted usage binary-char.
01 replay-dependent usage binary-char.
01 replay-list usage binary-char.
01 replay-index usage binary-long.
01 replay-p pic 9.9(18).
01 scalar-factor pic x(513).
01 scalar-bias pic x(513).
01 scalar-rem pic 9(18) packed-decimal.
01 modulus-size binary-long.
01 modulus-digits pic x(4097).
01 modulus-rem pic x(4097).
01 modulus-next pic x(4097).
01 modulus-at binary-long.
01 modulus-digit binary-long.
01 modulus-borrow binary-long.
01 scalar-at binary-long.
01 scalar-end binary-long.
01 replay-text pic -(37)9.
01 replay-number pic x(4096).
01 remaining-text pic x(32768).
01 start-at usage binary-long.
01 valid-count usage binary-long.
01 rejected usage binary-long.
copy "inputs-data.cpy".
copy "scalar-data.cpy".
01 divisor pic 9(18) packed-decimal.
01 scalar-window binary-char.
01 replay-rejected binary-char.
01 boolean-case usage binary-char.
01 suppress-health usage binary-char.
01 p-text pic x(48).
01 forced-text pic x(5).
01 verdict-text pic x(6).
01 output-number pic -(19)9.
01 lo-text pic -(19)9.
01 hi-text pic -(19)9.
01 value-text pic x(20).
01 result-text pic x(128).
01 parse-error usage binary-char.
01 pos-in-program usage binary-long.
01 depth-now usage binary-long.
01 item-count usage binary-long.
01 plan-size usage binary-long.
01 step-at usage binary-long.
01 item-at usage binary-long.
01 draw-plan pic x(8192).
01 replay-product binary-char.
01 lower-start binary-long.
01 upper-start binary-long.
01 bound-at binary-long.
01 bound-level binary-long.
01 bound-order binary-char.
01 bound-token pic x(530).
01 factor-text pic x(513).
01 bias-text pic x(513).
01 image-text pic x(536).
01 token-start usage binary-long.
01 factor-sign pic s9(23) packed-decimal.
01 bias-sign usage binary-long.
01 factor-size usage binary-long.
01 bias-size usage binary-long.
01 factor-at usage binary-long.
01 bias-at usage binary-long.
01 image-start usage binary-long.
01 image-at usage binary-long.
01 column-sum pic s9(23) packed-decimal.
01 column-digit usage binary-long.
01 column-carry pic s9(23) packed-decimal.
01 tuple-shape.
    02 frame occurs 32 times.
        03 frame-kind pic x(12).
        03 frame-p pic x(48).
        03 frame-low pic x(64).
        03 frame-high pic x(64).
        03 frame-scale pic x(515).
        03 frame-offset pic x(515).
        03 has-parts usage binary-char.
        03 child-count usage binary-long.
        03 frame-span usage binary-long.
01 tuple-slots.
    02 leaf-item occurs 64 times.
        03 leaf-kind pic x.
        03 leaf-low usage binary-long.
        03 leaf-high usage binary-long.
        03 leaf-scale pic x(513).
        03 leaf-offset pic x(513).
        03 flag-probability pic 9v9(37) packed-decimal.
        03 flag-p-text pic x(48).
        03 flag-forced pic x(5).
        03 leaf-value pic x(6).
copy "tuple-data.cpy".
procedure division.
    open input requests
    perform forever
        read requests
        evaluate request-status
          when "10" exit perform
          when "00" perform request-case
          when "04" perform unsupported
          when "06"
            *> Drain all pieces of a split request before issuing one reply.
            perform until request-status not = "06"
                read requests
            end-perform
            perform unsupported
            if request-status = "10" exit perform end-if
          when other exit perform
        end-evaluate
    end-perform
    close requests
    goback.

*> The protocol uses canonical scalar or nested tuple records. A tagged seed may
*> exceed the signed 64-bit limit, so retain all its decimal digits.
request-case.
    move 0 to replay-product modulus-size
    move spaces to compact-line
    move 0 to end-at
    compute input-size = function length(function trim(input-line trailing))
    perform varying scan-at from 1 by 1 until scan-at > input-size
        if input-line(scan-at:1) > space
            add 1 to end-at
            move input-line(scan-at:1) to compact-line(end-at:1)
        end-if
    end-perform
    if end-at = 0 or end-at = function length(input-line)
        perform unsupported exit paragraph
    end-if
    move function substitute(compact-line, '["integer","', space, '"]', space) to compact-line
    move '"op":' to field-name perform extract-field
    if field-token = '"replay"'
        perform replay-case
        exit paragraph
    end-if
    if field-token not = space and field-token not = '"run"'
        perform unsupported exit paragraph
    end-if
    *> Locate products before looking up kind. Object member order can put
    *> a nested leaf's kind before that of its parent.
    move '"parts":' to field-name perform extract-field
    if field-token = space
        move '"kind":' to field-name perform extract-field
    else
        move '"tuple"' to field-token
    end-if
    move 0 to ah-total-only ah-shrink-total
    evaluate field-token
      when '"integer"' when '"affine"' when '"counted"' when '"counted-sum"'
        move 0 to boolean-case
        if field-token = '"counted"' or '"counted-sum"' move 3 to boolean-case end-if
        if field-token = '"affine"'
            move 4 to boolean-case
            move 1 to rec-ok
            perform read-scalar-map
            if rec-ok = 0 perform unsupported exit paragraph end-if
        end-if
        if field-token = '"counted-sum"'
            move 1 to ah-total-only
            move '"shrink":' to field-name perform extract-field
            evaluate field-token
              when 'true' move 1 to ah-shrink-total
              when 'false' continue
              when other perform unsupported exit paragraph
            end-evaluate
        end-if
        move '"lo":' to field-name perform extract-field
        if function test-numval(field-token) not = 0 or function length(function trim(field-token)) > 20
            perform unsupported exit paragraph
        end-if
        if function numval(field-token) < ah-lowest
            or function numval(field-token) > 9223372036854775807
            perform unsupported exit paragraph
        end-if
        compute ah-min = function numval(field-token)
        move '"hi":' to field-name perform extract-field
        if function test-numval(field-token) not = 0 or function length(function trim(field-token)) > 20
            perform unsupported exit paragraph
        end-if
        if function numval(field-token) < ah-lowest
            or function numval(field-token) > 9223372036854775807
            perform unsupported exit paragraph
        end-if
        compute ah-max = function numval(field-token)
        *> Large spans support the centered CDF and endpoints on the
        *> binary64 grid beyond the consecutive integer range.
        if ah-min > ah-max or ah-max - ah-min > 137438953472
            or (ah-max - ah-min >= 98304 and
                ((ah-min >= 1048576 and ah-min < 9007199254740992)
                 or (ah-max <= -1048576 and ah-max > -9007199254740992)
                 or (ah-min < 0 and ah-max > 0)))
            perform unsupported exit paragraph
        end-if
        if boolean-case = 3
            if ah-min not = 0 or ah-max > 65 perform unsupported exit paragraph end-if
            if ah-total-only = 1 and ah-shrink-total = 0 and (ah-max < 1 or ah-max > 10)
                perform unsupported exit paragraph
            end-if
            move ah-max to ah-maximum
            move '"sized":' to field-name perform extract-field
            move 0 to ah-sized
            if field-token = 'true' move 1 to ah-sized end-if
        end-if
        move ah-min to lo-text move ah-max to hi-text
      when '"boolean"' when '"weighted"'
        move 1 to boolean-case
        move '"p":' to field-name perform extract-field
        if field-token = space move '0.5' to field-token end-if
        perform parse-probability
        if parse-error = 1 perform unsupported exit paragraph end-if
      when '"tuple"'
        move 2 to boolean-case
        perform parse-tuple
        if parse-error = 1 perform unsupported exit paragraph end-if
      when other
        perform unsupported exit paragraph
    end-evaluate
    move 'generate' to sh-phase
    move 0 to scalar-window
    if boolean-case = 0 or 4
        move '"weights":' to field-name perform extract-field
        if field-token not = space perform unsupported exit paragraph end-if
        move '"shrink_towards":' to field-name perform extract-field
        if field-token not = space perform unsupported exit paragraph end-if
    end-if
    move 0 to ah-fail-at
    move -1 to ah-fail-through
    move '"fail_at":' to field-name perform extract-field
    if ah-total-only = 1 and field-token = space perform unsupported exit paragraph end-if
    if field-token not = space and (boolean-case = 0 or 4)
        move 1 to rec-ok scalar-window
        perform validate-scalar
        if rec-ok = 0 perform unsupported exit paragraph end-if
        move field-token to rec-fail-at
        move '"fail_through":' to field-name perform extract-field
        if field-token not = spaces perform validate-scalar end-if
        if rec-ok = 0 perform unsupported exit paragraph end-if
        move field-token to rec-fail-through
    end-if
    if scalar-window = 0 and field-token not = space
        if boolean-case not = 3 or function trim(field-token) is not numeric
            or function length(function trim(field-token)) > 9
            or (ah-total-only = 0 and function numval(field-token) > 10)
            perform unsupported exit paragraph
        end-if
        compute ah-fail-at = function numval(field-token)
        if ah-shrink-total = 1 and ah-fail-at > 1 perform unsupported exit paragraph end-if
        move ah-maximum to ah-fail-through
        if ah-total-only = 1 compute ah-fail-through = ah-maximum * ah-maximum end-if
        move '"fail_through":' to field-name perform extract-field
        if field-token not = spaces
            if function length(function trim(field-token)) > 9 or function trim(field-token) is not numeric
                perform unsupported exit paragraph
            end-if
            compute ah-fail-through = function numval(field-token)
        end-if
    end-if
    move '"seed":' to field-name perform extract-field
    if function test-numval(field-token) not = 0 or function numval(field-token) < 0
       or function numval(field-token) >= ah-base
        perform unsupported exit paragraph
    end-if
    compute ah-seed = function numval(field-token)
    move '"budget":' to field-name perform extract-field
    if field-token = space move '32' to field-token end-if
    if function test-numval(field-token) not = 0 or function numval(field-token) > 1000
       or function numval(field-token) < 1
        perform unsupported exit paragraph
    end-if
    compute ah-budget = function numval(field-token)
    if ah-total-only = 1 and ah-shrink-total = 0 and ah-budget > 24 perform unsupported exit paragraph end-if
    if boolean-case = 2
        perform run-tuple
        exit paragraph
    end-if
    move '"multiple_of":' to field-name perform extract-field
    move 1 to divisor
    if field-token not = space
        if function trim(field-token) is not numeric or function length(function trim(field-token)) > 18
            perform unsupported exit paragraph
        end-if
        compute divisor = function numval(field-token)
        if divisor < 1 perform unsupported exit paragraph end-if
    end-if
    move '"even_only":' to field-name perform extract-field
    move 0 to require-even
    if field-token = 'true' move 1 to require-even end-if
    move '"suppress_filter":' to field-name perform extract-field
    move 0 to suppress-health
    if field-token = 'true' move 1 to suppress-health end-if
    perform run-property.

parse-probability.
    move 0 to parse-error
    move field-token to p-text
    move function upper-case(p-text) to field-token
    if function test-numval-f(field-token) not = 0
        move 1 to parse-error exit paragraph
    end-if
    if field-token(1:1) = '-' or function numval-f(field-token) > 1
        move 1 to parse-error exit paragraph
    end-if
    compute ah-probability = function numval-f(field-token)
    *> Positive probabilities below the 37-digit decimal resolution
    *> still consume a word and have an unforced zero threshold.
    if ah-probability = 0
        perform varying scan-at from 1 by 1 until scan-at > length of field-token
            if field-token(scan-at:1) = 'E' or space exit perform end-if
            if field-token(scan-at:1) >= '1' and field-token(scan-at:1) <= '9'
                move 0.0000000000000000000000000000000000001 to ah-probability
                exit perform
            end-if
        end-perform
    end-if
    move 'false' to forced-text
    if ah-probability = 0 or 1 move 'true' to forced-text end-if.

*> Compile the tuple shape before emitting any JSON. Brackets and
*> commas preserve nesting while X and I address Boolean and integer slots.
*> AI wraps a single I slot and gives the map its own copy group.
parse-tuple.
    move 0 to lower-start upper-start
    move 0 to parse-error depth-now plan-size item-count span-count
    move 1 to pos-in-program
    unstring compact-line delimited by '"program":'
        into remaining-text with pointer pos-in-program
    end-unstring
    perform until pos-in-program > end-at or parse-error = 1
        *> Leave room for the longest field name in the lookahead.
        if pos-in-program > length of compact-line - 15
            move 1 to parse-error exit paragraph
        end-if
        evaluate true
          when compact-line(pos-in-program:1) = '{'
            if depth-now > 0
                if has-parts(depth-now) not = 1
                    move 1 to parse-error exit paragraph
                end-if
                if child-count(depth-now) > 0
                    add 1 to plan-size move ',' to draw-plan(plan-size:1)
                end-if
                add 1 to child-count(depth-now)
            end-if
            if depth-now >= 32 move 1 to parse-error exit paragraph end-if
            add 1 to depth-now
            initialize frame(depth-now)
            if span-count >= 2048 move 1 to parse-error exit paragraph end-if
            add 1 to span-count
            move span-count to frame-span(depth-now)
            compute span-at(span-count) = plan-size + 1
            compute span-first(span-count) = item-count + 1
            add 1 to pos-in-program
          when depth-now = 0
            move 1 to parse-error exit paragraph
          when replay-product = 1 and depth-now = 1 and
              compact-line(pos-in-program:10) = '"fail_at":'
            add 10 to pos-in-program
            move pos-in-program to lower-start
            perform skip-bound
          when replay-product = 1 and depth-now = 1 and
              compact-line(pos-in-program:15) = '"fail_through":'
            add 15 to pos-in-program
            move pos-in-program to upper-start
            perform skip-bound
          when compact-line(pos-in-program:7) = '"kind":'
            add 7 to pos-in-program
            unstring compact-line delimited by ',' or '}'
                into frame-kind(depth-now) with pointer pos-in-program
            end-unstring
            subtract 1 from pos-in-program
          when compact-line(pos-in-program:5) = '"lo":'
            add 5 to pos-in-program
            unstring compact-line delimited by ',' or '}'
                into frame-low(depth-now) with pointer pos-in-program
            end-unstring
            subtract 1 from pos-in-program
          when compact-line(pos-in-program:5) = '"hi":'
            add 5 to pos-in-program
            unstring compact-line delimited by ',' or '}'
                into frame-high(depth-now) with pointer pos-in-program
            end-unstring
            subtract 1 from pos-in-program
          when compact-line(pos-in-program:8) = '"scale":'
            add 8 to pos-in-program
            move pos-in-program to token-start
            unstring compact-line delimited by ',' or '}'
                into frame-scale(depth-now) with pointer pos-in-program
            end-unstring
            if pos-in-program - token-start > 516
                move 1 to parse-error exit paragraph
            end-if
            subtract 1 from pos-in-program
          when compact-line(pos-in-program:9) = '"offset":'
            add 9 to pos-in-program
            move pos-in-program to token-start
            unstring compact-line delimited by ',' or '}'
                into frame-offset(depth-now) with pointer pos-in-program
            end-unstring
            if pos-in-program - token-start > 516
                move 1 to parse-error exit paragraph
            end-if
            subtract 1 from pos-in-program
          when compact-line(pos-in-program:4) = '"p":'
            add 4 to pos-in-program
            unstring compact-line delimited by ',' or '}'
                into frame-p(depth-now) with pointer pos-in-program
            end-unstring
            subtract 1 from pos-in-program
          when compact-line(pos-in-program:9) = '"parts":['
            if has-parts(depth-now) not = 0 move 1 to parse-error exit paragraph end-if
            move 1 to has-parts(depth-now)
            add 1 to plan-size move '[' to draw-plan(plan-size:1)
            add 9 to pos-in-program
          when compact-line(pos-in-program:1) = ']'
            if has-parts(depth-now) not = 1 move 1 to parse-error exit paragraph end-if
            move 2 to has-parts(depth-now)
            add 1 to plan-size move ']' to draw-plan(plan-size:1)
            add 1 to pos-in-program
          when compact-line(pos-in-program:1) = ','
            add 1 to pos-in-program
          when compact-line(pos-in-program:1) = '}'
            perform finish-part
            if parse-error = 1 exit paragraph end-if
            move frame-span(depth-now) to span-id
            compute span-size(span-id) = plan-size - span-at(span-id) + 1
            compute span-width(span-id) = item-count - span-first(span-id) + 1
            subtract 1 from depth-now
            if depth-now = 0 exit paragraph end-if
            add 1 to pos-in-program
          when other
            move 1 to parse-error
        end-evaluate
    end-perform
    move 1 to parse-error.

finish-part.
    if frame-kind(depth-now) not = '"affine"' and
        (frame-scale(depth-now) not = spaces or frame-offset(depth-now) not = spaces)
        move 1 to parse-error exit paragraph
    end-if
    if frame-kind(depth-now) = '"tuple"'
        if has-parts(depth-now) not = 2 or child-count(depth-now) = 0
            move 1 to parse-error
        end-if
        exit paragraph
    end-if
    if has-parts(depth-now) not = 0 or item-count >= 64
        move 1 to parse-error exit paragraph
    end-if
    add 1 to item-count plan-size
    evaluate frame-kind(depth-now)
      when '"affine"'
        perform compile-affine
        exit paragraph
      when '"integer"'
        perform compile-integer
        exit paragraph
      when '"boolean"' move '0.5' to field-token
      when '"weighted"' move frame-p(depth-now) to field-token
      when other move 1 to parse-error exit paragraph
    end-evaluate
    perform parse-probability
    if parse-error = 1 exit paragraph end-if
    move 'X' to leaf-kind(item-count) draw-plan(plan-size:1)
    move ah-probability to flag-probability(item-count)
    move p-text to flag-p-text(item-count)
    move forced-text to flag-forced(item-count).

compile-affine.
    move function trim(frame-scale(depth-now)) to rec-a
    move function trim(frame-offset(depth-now)) to rec-b
    move 1 to rec-ok
    perform rec-compare
    if span-count >= 2048 or rec-ok = 0
       or (rec-a(513:1) not = space and rec-a(1:1) not = '-') or rec-a(514:1) not = space
       or (rec-b(513:1) not = space and rec-b(1:1) not = '-') or rec-b(514:1) not = space
        move 1 to parse-error exit paragraph
    end-if
    move rec-a to leaf-scale(item-count)
    move rec-b to leaf-offset(item-count)
    *> Keep the mapped node first, then register its underlying integer.
    *> Both refer to a single raw choice in the tape.
    move 'A' to draw-plan(plan-size:1)
    add 1 to span-count plan-size
    move plan-size to span-at(span-count)
    move item-count to span-first(span-count)
    move 1 to span-size(span-count) span-width(span-count)
    perform compile-integer.

compile-integer.
    if function test-numval(frame-low(depth-now)) not = 0
       or function test-numval(frame-high(depth-now)) not = 0
       or function length(function trim(frame-low(depth-now))) > 6
       or function length(function trim(frame-high(depth-now))) > 6
        move 1 to parse-error exit paragraph
    end-if
    compute ah-min = function numval(frame-low(depth-now))
    compute ah-max = function numval(frame-high(depth-now))
    if ah-min < -32768 or ah-max > 65535 or ah-min > ah-max
        move 1 to parse-error exit paragraph
    end-if
    move ah-min to leaf-low(item-count)
    move ah-max to leaf-high(item-count)
    move 'I' to leaf-kind(item-count) draw-plan(plan-size:1).

copy "tuple-copy.cpy".

run-tuple.
    perform ah-start
    perform compile-groups
    display '{"trace":[' with no advancing
    perform varying valid-count from 1 by 1 until valid-count > ah-budget
        perform tuple-next
        if valid-count > 1 display ',' with no advancing end-if
        display '{"phase":"generate","verdict":"pass","draws":[' with no advancing
        perform emit-product
    end-perform
    display '],"result":{"status":"pass"}}'.

emit-product.
    move 0 to item-at
    perform varying step-at from 1 by 1 until step-at > plan-size
        evaluate draw-plan(step-at:1)
          when 'X'
            add 1 to item-at
            if current-value(item-at) = 1 move 'true' to leaf-value(item-at)
            else move 'false' to leaf-value(item-at) end-if
            display function trim(leaf-value(item-at)) with no advancing
          when 'A'
            *> The I marker that follows owns the only choice node.
            add 1 to item-at step-at
            move current-value(item-at) to output-number
            move function trim(output-number) to leaf-value(item-at)
            perform project-tuple
            perform display-integer
          when 'I'
            add 1 to item-at
            move current-value(item-at) to output-number
            move function trim(output-number) to leaf-value(item-at)
            display function trim(leaf-value(item-at)) with no advancing
          when other
            display draw-plan(step-at:1) with no advancing
        end-evaluate
    end-perform
    display '],"choice_nodes":[' with no advancing
    perform varying item-at from 1 by 1 until item-at > item-count
        if item-at > 1 display ',' with no advancing end-if
        display '{"value":' function trim(leaf-value(item-at)) with no advancing
        if leaf-kind(item-at) = 'I'
            move leaf-low(item-at) to lo-text
            move leaf-high(item-at) to hi-text
            display ',"type":"integer","was_forced":false,"constraints":{"min_value":'
                function trim(lo-text) ',"max_value":' function trim(hi-text)
                ',"weights":null,"shrink_towards":0}}' with no advancing
        else
            display ',"type":"boolean","was_forced":' function trim(flag-forced(item-at))
                ',"constraints":{"p":' function trim(flag-p-text(item-at)) '}}'
                with no advancing
        end-if
    end-perform
    display ']}' with no advancing.

copy "projection.cpy".
copy "tuple-replay.cpy".

extract-field.
    move space to field-token remaining-text
    move 1 to start-at
    unstring compact-line delimited by function trim(field-name)
        into remaining-text with pointer start-at
    end-unstring
    if start-at > function length(compact-line) exit paragraph end-if
    unstring compact-line delimited by "," or "}" into field-token with pointer start-at end-unstring
    move function trim(field-token) to field-token.

unsupported.
    display '{"error":"unsupported scalar request"}'.

run-property.
    if boolean-case = 3
        move divisor to ah-divisor
        move require-even to ah-even
        perform ah-find-minimum
        if ah-minimum > 0 and ah-maximum > 10
            perform unsupported exit paragraph
        end-if
        *> Check the first failing packet before streaming any JSON.
        if ah-shrink-total = 1 and ah-fail-at = 1
            if ah-maximum < 1 or ah-maximum > 10 or ah-divisor not = 1 or ah-even = 1
                perform unsupported exit paragraph
            end-if
            perform ah-start-counted
            perform until ah-counted-valid >= ah-budget
                perform ah-next-counted
                move ah-count to ah-consumed
                perform ah-judge-counted
                if ah-verdict = 'fail'
                    if ah-reading(1) = 0 perform unsupported exit paragraph end-if
                    exit perform
                end-if
                perform ah-finish-counted
            end-perform
        end-if
        perform ah-start-counted
    else
        perform ah-start
    end-if
    move 0 to valid-count rejected
    move '{"status":"pass"}' to result-text
    display '{"trace":[' with no advancing
    perform until valid-count >= ah-budget
        if valid-count + rejected > 0 display ',' with no advancing end-if
        if boolean-case not = 3 perform ah-next-case end-if
        evaluate boolean-case
          when 3
            perform ah-next-counted
            move 'generate' to ah-phase
            move ah-count to ah-consumed
            perform ah-judge-counted
            move ah-subject to ah-value
          when 1
            perform ah-draw-boolean
            move ah-boolean to ah-value
            if ah-boolean = 1 move 'true' to value-text else move 'false' to value-text end-if
          when other
            perform ah-draw-range
            move ah-value to output-number
            move output-number to value-text
        end-evaluate
        perform judge-draw
        if verdict-text = 'reject' add 1 to rejected else add 1 to valid-count end-if
        if boolean-case = 3
            if verdict-text = 'reject' move 0 to ah-accepted end-if
            perform emit-counted
            if ah-verdict = 'fail'
                perform ah-reduce-counted
                compute rec-small-count = ah-count + 1
                move ah-counted-tape to rec-small-values
                perform rec-save-choices
                display '],"result":{"status":"fail","draws":[' with no advancing
                perform emit-counted-values
                display '],"blob":"' function trim(rec-canonical) '"}}'
                exit paragraph
            end-if
            perform ah-finish-counted
        else
            perform emit-event
            if verdict-text = 'fail'
                perform sh-reduce
                move ah-value to ah-input(1)
                perform ah-save-inputs
                display '],"result":{"status":"fail","draws":[' with no advancing
                perform emit-value
                display '],"blob":"' function trim(ah-blob) '"}}'
                exit paragraph
            end-if
        end-if
        if valid-count < 10 and rejected >= 50 and suppress-health = 0
            move '{"status":"health_check","check":"filter_too_much"}' to result-text
            exit perform
        end-if
        if rejected > 458 + 100 * valid-count
            if valid-count = 0 move '{"status":"unsatisfiable"}' to result-text end-if
            exit perform
        end-if
    end-perform
    display '],"result":' function trim(result-text) '}'.

ah-observe-counted.
    display ',' with no advancing
    perform emit-counted.

emit-counted.
    display '{"phase":"' function trim(ah-phase) '","verdict":"' function trim(ah-verdict)
            '","draws":[' with no advancing
    perform emit-counted-values
    if ah-phase = 'unreported'
        display '],"choice_nodes":null}' with no advancing
        exit paragraph
    end-if
    display '],"choice_nodes":[' with no advancing
    move ah-maximum to hi-text
    perform varying item-at from 1 by 1 until item-at > ah-consumed + 1
        if item-at > 1 display ',' with no advancing end-if
        move ah-slot(item-at) to output-number
        display '{"type":"integer","value":' function trim(output-number)
            ',"was_forced":false,"constraints":{"min_value":0,"max_value":'
            function trim(hi-text) ',"weights":null,"shrink_towards":0}}' with no advancing
        move ah-limit to hi-text
    end-perform
    if ah-phase = 'shrink'
        move 'false' to forced-text
        if ah-improved = 1 move 'true' to forced-text end-if
        display '],"accepted":' function trim(forced-text) '}' with no advancing
    else
        display ']}' with no advancing
    end-if.

emit-counted-values.
    perform varying item-at from 1 by 1 until item-at > ah-consumed + 1
        if item-at > 1 display ',' with no advancing end-if
        move ah-slot(item-at) to output-number
        display function trim(output-number) with no advancing
    end-perform.

judge-draw.
    if boolean-case = 4
        compute factor-sign = ah-value * 1
        perform project-scalar
    else
        move ah-value to output-number
        move function trim(output-number) to replay-draw
    end-if
    perform filter-scalar
    if verdict-text = 'reject' exit paragraph end-if
    if scalar-window = 1
        move replay-draw to rec-window-value
        perform rec-check-window
        if rec-failed = 1 move 'fail' to verdict-text end-if
    end-if.

project-scalar.
    move scalar-factor to factor-text
    move scalar-bias to bias-text
    perform project-digits
    move replay-number to replay-draw.

filter-scalar.
    move 'pass' to verdict-text
    if require-even = 0 and divisor = 1 and modulus-size = 0 exit paragraph end-if
    compute scalar-end = function length(function trim(replay-draw))
    if require-even = 1 and function mod(function ord(replay-draw(scalar-end:1)) - 49, 2) not = 0
        move 'reject' to verdict-text exit paragraph
    end-if
    if modulus-size > 0
        perform filter-wide
        exit paragraph
    end-if
    if divisor = 1 exit paragraph end-if
    move 0 to scalar-rem
    move 1 to scalar-at
    if replay-draw(1:1) = '-' move 2 to scalar-at end-if
    perform until scalar-at > scalar-end
        compute scalar-rem = function mod(10 * scalar-rem + function ord(replay-draw(scalar-at:1)) - 49, divisor)
        add 1 to scalar-at
    end-perform
    if scalar-rem not = 0 move 'reject' to verdict-text end-if.

*> A remainder below the divisor needs at most one extra digit on
*> appending the next input digit. Each step subtracts at most nine times.
filter-wide.
    move all '0' to modulus-rem
    move 1 to scalar-at
    if replay-draw(1:1) = '-' move 2 to scalar-at end-if
    perform until scalar-at > scalar-end
        move modulus-rem(2:modulus-size) to modulus-next(1:modulus-size)
        move replay-draw(scalar-at:1) to modulus-next(modulus-size + 1:1)
        move modulus-next(1:modulus-size + 1) to modulus-rem(1:modulus-size + 1)
        perform until modulus-rem(1:modulus-size + 1) < modulus-digits(1:modulus-size + 1)
            move 0 to modulus-borrow
            compute modulus-at = modulus-size + 1
            perform until modulus-at = 0
                compute modulus-digit = function ord(modulus-rem(modulus-at:1))
                    - function ord(modulus-digits(modulus-at:1)) - modulus-borrow
                move 0 to modulus-borrow
                if modulus-digit < 0
                    add 10 to modulus-digit
                    move 1 to modulus-borrow
                end-if
                move function char(49 + modulus-digit) to modulus-rem(modulus-at:1)
                subtract 1 from modulus-at
            end-perform
        end-perform
        add 1 to scalar-at
    end-perform
    if modulus-rem not = all '0' move 'reject' to verdict-text end-if.

sh-evaluate.
    move ah-value to output-number
    move output-number to value-text
    perform judge-draw
    move verdict-text to sh-verdict.

sh-observe.
    display ',' with no advancing
    perform emit-event.
copy "scalar.cpy".
copy "save-inputs.cpy".

emit-value.
    if boolean-case = 4
        move replay-draw to replay-number
        perform display-integer
    else
        perform emit-raw
    end-if.

emit-raw.
    if boolean-case not = 1 and ah-value = ah-lowest
        display '["integer","-9223372036854775808"]' with no advancing
    else
        display function trim(value-text) with no advancing
    end-if.

emit-event.
    display '{"phase":"' function trim(sh-phase) '","verdict":"' function trim(verdict-text)
            '","draws":[' with no advancing
    perform emit-value
    if sh-phase = 'unreported'
        display '],"choice_nodes":null}' with no advancing
        exit paragraph
    end-if
    display '],"choice_nodes":[{"value":' with no advancing
    perform emit-raw
    if boolean-case = 1
        display ',"type":"boolean","was_forced":' function trim(forced-text)
                ',"constraints":{"p":' function trim(p-text) '}}]}' with no advancing
    else
        display ',"type":"integer","was_forced":false,"constraints":{"min_value":'
                with no advancing
        move function trim(lo-text) to replay-number perform display-integer
        display ',"max_value":' with no advancing
        move function trim(hi-text) to replay-number perform display-integer
        display ',"weights":null,"shrink_towards":0}}]' with no advancing
        if sh-phase = 'shrink'
            move 'false' to forced-text
            if sh-accepted = 1 move 'true' to forced-text end-if
            display ',"accepted":' function trim(forced-text) with no advancing
        end-if
        display '}' with no advancing
    end-if.
copy "aufheben.cpy".
copy "counted.cpy".
copy "counted-reduce.cpy".

copy "recordings.cpy".

read-blob.
    move 0 to rec-ok
    move '"blob":' to field-name perform extract-field
    compute scan-at = function length(function trim(field-token))
    if scan-at < 3 exit paragraph end-if
    if field-token(1:1) not = '"' or field-token(scan-at:1) not = '"'
        exit paragraph
    end-if
    move field-token(2:scan-at - 2) to rec-blob
    move 1 to rec-ok.

replay-case.
    move '"parts":' to field-name perform extract-field
    if field-token not = spaces
        move 1 to replay-product
        perform parse-tuple
        if parse-error = 1 perform unsupported exit paragraph end-if
        perform read-blob
        if rec-ok = 0 perform unsupported exit paragraph end-if
        perform replay-tuple
        exit paragraph
    end-if
    move 0 to replay-dependent replay-list replay-affine replay-counted rec-by-total rec-even-only
    move 1 to rec-multiple
    move '"kind":' to field-name perform extract-field
    evaluate field-token
      when '"integer"' continue
      when '"dependent"' move 1 to replay-dependent
      when '"list"' move 1 to replay-list
      when '"counted"' move 1 to replay-counted
      when '"counted-sum"' move 1 to replay-counted rec-by-total
      when '"affine"' move 1 to replay-affine
      when other perform unsupported exit paragraph
    end-evaluate
    move 0 to replay-rejected
    if replay-list = 1
        move '"even_only":' to field-name perform extract-field
        if field-token not = spaces perform unsupported exit paragraph end-if
        move '"multiple_of":' to field-name perform extract-field
        if field-token not = spaces perform unsupported exit paragraph end-if
    end-if
    move '"weights":' to field-name perform extract-field
    if field-token not = spaces perform unsupported exit paragraph end-if
    move '"shrink_towards":' to field-name perform extract-field
    if field-token not = spaces perform unsupported exit paragraph end-if
    perform read-blob
    if rec-ok = 0 perform unsupported exit paragraph end-if
    move '"lo":' to field-name perform replay-field move field-token to rec-low
    move '"hi":' to field-name perform replay-field move field-token to rec-high
    move '"fail_at":' to field-name perform replay-field move field-token to rec-fail-at
    if replay-list = 0 and rec-fail-at = spaces perform unsupported exit paragraph end-if
    move '"fail_through":' to field-name perform replay-field move field-token to rec-fail-through
    if rec-ok = 0 perform unsupported exit paragraph end-if
    evaluate true
      when replay-counted = 1
        move '"sized":' to field-name perform extract-field
        evaluate field-token
          when 'true' move 1 to rec-sized
          when 'false' when spaces move 0 to rec-sized
          when other perform unsupported exit paragraph
        end-evaluate
        perform rec-replay-counted
        if rec-ok = 0 perform unsupported exit paragraph end-if
        move '"even_only":' to field-name perform extract-field
        if field-token = 'true' move 1 to rec-even-only end-if
        move '"multiple_of":' to field-name perform extract-field
        if field-token not = spaces
            if function length(function trim(field-token)) > 18 or function trim(field-token) is not numeric
                perform unsupported exit paragraph
            end-if
            compute rec-multiple = function numval(field-token)
        end-if
        perform rec-check-counted
        move rec-list-size to replay-text
        move function trim(replay-text) to replay-draw
      when replay-dependent = 1
        perform rec-replay-dependent
        move rec-value to replay-draw
      when replay-list = 1 perform bounded-list-replay
      when other
        perform rec-replay
        move rec-value to replay-draw
    end-evaluate
    if rec-ok = 0 perform unsupported exit paragraph end-if
    if replay-affine = 1
        if function length(function trim(rec-value)) > 20
            perform unsupported exit paragraph
        end-if
        perform read-scalar-map
        if rec-ok = 0 perform unsupported exit paragraph end-if
        compute factor-sign = function numval(rec-value)
        perform project-scalar
    end-if
    if replay-list = 0 and replay-counted = 0
        move 1 to divisor
        move '"multiple_of":' to field-name perform extract-field
        if field-token not = spaces
            if function trim(field-token) is not numeric or field-token(1:1) = '0'
                perform unsupported exit paragraph
            end-if
            compute modulus-size = function length(function trim(field-token))
            evaluate true
              when modulus-size <= 18
                compute divisor = function numval(field-token)
                move 0 to modulus-size
              when modulus-size <= length of replay-draw
                move '0' to modulus-digits(1:1)
                move field-token(1:modulus-size) to modulus-digits(2:modulus-size)
              when other perform unsupported exit paragraph
            end-evaluate
        end-if
        move '"even_only":' to field-name perform extract-field
        move 0 to require-even
        if field-token = 'true' move 1 to require-even end-if
        perform filter-scalar
        if verdict-text = 'reject'
            move '"observe_rejection":' to field-name perform extract-field
            if field-token not = 'true' perform unsupported exit paragraph end-if
            move 1 to replay-rejected
        end-if
    end-if
    if replay-counted = 0
        move replay-draw to rec-window-value
        perform rec-check-window
    end-if
    if rec-failed = 1 move 'fail' to verdict-text else move 'pass' to verdict-text end-if
    if replay-rejected = 1 move 'reject' to verdict-text end-if
    if rec-ok = 0 perform unsupported exit paragraph end-if
    display '{"blob":"' function trim(rec-canonical) '","event":{"phase":"final","verdict":"'
        function trim(verdict-text) '","draws":[' with no advancing
    evaluate true
      when replay-dependent = 1
        perform varying replay-index from 1 by 1 until replay-index > 2
            move rec-parent(replay-index) to replay-number perform display-integer
            display ',' with no advancing
        end-perform
        move replay-draw to replay-number perform display-integer
        display '],"choice_nodes":[' with no advancing
        perform varying replay-index from 1 by 1 until replay-index > 2
            move rec-parent(replay-index) to replay-number perform display-node
            display ',' with no advancing
        end-perform
        move rec-inner-low to rec-low move rec-inner-high to rec-high
        move replay-draw to replay-number perform display-node
      when replay-counted = 1
        display function trim(replay-draw) with no advancing
        perform varying replay-index from 1 by 1 until replay-index > rec-list-size
            display ',' function trim(rec-element(replay-index)) with no advancing
        end-perform
        display '],"choice_nodes":[' with no advancing
        move replay-draw to replay-number perform display-node
        move rec-element-high to rec-high
        perform varying replay-index from 1 by 1 until replay-index > rec-list-size
            display ',' with no advancing
            move rec-element(replay-index) to replay-number perform display-node
        end-perform
      when replay-list = 1
        display '[' with no advancing
        perform varying replay-index from 1 by 1 until replay-index > rec-list-size
            if replay-index > 1 display ',' with no advancing end-if
            display function trim(rec-element(replay-index)) with no advancing
        end-perform
        display ']],"choice_nodes":[' with no advancing
        perform varying replay-index from 1 by 1 until replay-index > rec-list-size
            if replay-index > 1 display ',' with no advancing end-if
            if rec-list-mode = 2
                move 'false' to forced-text
                if replay-index <= rec-list-min move 'true' to forced-text end-if
                move rec-list-probability to replay-p
                display '{"type":"boolean","value":true,"was_forced":'
                    function trim(forced-text) ',"constraints":{"p":' replay-p '}},'
                    with no advancing
            end-if
            move rec-element(replay-index) to replay-number
            perform display-node
        end-perform
        if rec-list-mode = 2
            if rec-list-size > 0 display ',' with no advancing end-if
            move 'false' to forced-text
            if rec-list-size = rec-list-max move 'true' to forced-text end-if
            move rec-list-probability to replay-p
            display '{"type":"boolean","value":false,"was_forced":'
                function trim(forced-text) ',"constraints":{"p":' replay-p '}}'
                with no advancing
        end-if
      when other
        move replay-draw to replay-number perform display-integer
        display '],"choice_nodes":[' with no advancing
        move rec-value to replay-number
        perform display-node
    end-evaluate
    display ']}}'.

bounded-list-replay.
    move '"minimum":' to field-name perform extract-field
    if function length(function trim(field-token)) > 3
       or function trim(field-token) is not numeric
        move 0 to rec-ok exit paragraph
    end-if
    compute rec-list-min = function numval(field-token)
    move '"maximum":' to field-name perform extract-field
    if function length(function trim(field-token)) > 3
       or function trim(field-token) is not numeric
        move 0 to rec-ok exit paragraph
    end-if
    compute rec-list-max = function numval(field-token)
    perform rec-replay-bounded-list
    move rec-list-sum to replay-text
    move function trim(replay-text) to replay-draw.

display-node.
    display '{"type":"integer","value":' with no advancing
    perform display-integer
    display ',"was_forced":false,"constraints":{"min_value":' with no advancing
    move rec-low to replay-number perform display-integer
    display ',"max_value":' with no advancing
    move rec-high to replay-number perform display-integer
    display ',"weights":null,"shrink_towards":0}}' with no advancing.

replay-field.
    perform extract-field
    if function length(function trim(field-token)) > length of rec-value move 0 to rec-ok end-if.

read-scalar-map.
    move '"scale":' to field-name perform affine-operand
    move field-token to scalar-factor
    move '"offset":' to field-name perform affine-operand
    move field-token to scalar-bias.

affine-operand.
    perform extract-field
    perform validate-scalar
    if function length(function trim(field-token)) > 512 and field-token(1:1) not = '-'
        or function length(function trim(field-token)) > 513
        move 0 to rec-ok
    end-if.

validate-scalar.
    if function length(function trim(field-token)) > length of rec-a
        move 0 to rec-ok exit paragraph
    end-if
    move field-token to rec-a move '0' to rec-b perform rec-compare.

display-integer.
    move replay-number to rec-a
    if rec-a(1:1) = '-'
        move '-9223372036854775808' to rec-b perform rec-compare
        compute rec-order = 0 - rec-order
    else
        move '9223372036854775808' to rec-b perform rec-compare
    end-if
    if rec-order >= 0
        display '["integer","' function trim(replay-number) '"]' with no advancing
    else
        display function trim(replay-number) with no advancing
    end-if.
