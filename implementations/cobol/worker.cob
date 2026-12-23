identification division.
program-id. scalar-worker.
data division.
working-storage section.
copy "aufheben-data.cpy".
01 input-line pic x(8192).
01 scan-at usage binary-long.
01 end-at usage binary-long.
01 input-size usage binary-long.
01 compact-line pic x(8192).
01 field-name pic x(24).
01 field-token pic x(64).
01 remaining-text pic x(8192).
01 start-at usage binary-long.
01 valid-count usage binary-long.
01 rejected usage binary-long.
01 divisor usage binary-long.
01 boolean-case usage binary-char.
01 suppress-health usage binary-char.
01 p-text pic x(48).
01 forced-text pic x(5).
01 verdict-text pic x(6).
01 output-number pic -(4)9.
01 lo-text pic -(4)9.
01 hi-text pic -(4)9.
01 value-text pic x(5).
01 result-text pic x(64).
procedure division.
    perform forever
        move spaces to input-line
        accept input-line
          on exception exit perform
        end-accept
        if input-line = spaces exit perform end-if
        perform request-case
    end-perform
    goback.

*> The protocol uses canonical flat scalar records. A tagged seed may
*> exceed the signed 64-bit limit, so retain all its decimal digits.
request-case.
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
    if field-token not = space and field-token not = '"run"'
        perform unsupported exit paragraph
    end-if
    move '"fail_at":' to field-name perform extract-field
    if field-token not = space perform unsupported exit paragraph end-if
    move '"kind":' to field-name perform extract-field
    evaluate field-token
      when '"integer"'
        move 0 to boolean-case
        move '"lo":' to field-name perform extract-field
        if function test-numval(field-token) not = 0 or function length(function trim(field-token)) > 4
            perform unsupported exit paragraph
        end-if
        compute ah-min = function numval(field-token)
        move '"hi":' to field-name perform extract-field
        if function test-numval(field-token) not = 0 or function length(function trim(field-token)) > 4
            perform unsupported exit paragraph
        end-if
        compute ah-max = function numval(field-token)
        if ah-min < -255 or ah-max > 255 or ah-min > ah-max or ah-max - ah-min > 255
            perform unsupported exit paragraph
        end-if
        move ah-min to lo-text move ah-max to hi-text
      when '"boolean"' when '"weighted"'
        move 1 to boolean-case
        move '"p":' to field-name perform extract-field
        if field-token = space move '0.5' to field-token end-if
        move field-token to p-text
        move function upper-case(p-text) to field-token
        if function test-numval-f(field-token) not = 0
            perform unsupported exit paragraph
        end-if
        if field-token(1:1) = '-' or function numval-f(field-token) > 1
            perform unsupported exit paragraph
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
        if ah-probability = 0 or 1 move 'true' to forced-text end-if
      when other
        perform unsupported exit paragraph
    end-evaluate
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
    move '"multiple_of":' to field-name perform extract-field
    move 1 to divisor
    if field-token not = space
        compute divisor = function numval(field-token)
        if divisor < 1 perform unsupported exit paragraph end-if
    end-if
    move '"even_only":' to field-name perform extract-field
    if field-token = 'true' move 2 to divisor end-if
    move '"suppress_filter":' to field-name perform extract-field
    move 0 to suppress-health
    if field-token = 'true' move 1 to suppress-health end-if
    perform run-property.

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
    perform ah-start
    move 0 to valid-count rejected
    move '{"status":"pass"}' to result-text
    display '{"trace":[' with no advancing
    perform until valid-count >= ah-budget
        perform ah-next-case
        if valid-count + rejected > 0 display ',' with no advancing end-if
        if boolean-case = 1
            perform ah-draw-boolean
            move ah-boolean to ah-value
            if ah-boolean = 1 move 'true' to value-text else move 'false' to value-text end-if
        else
            perform ah-draw-integer
            move ah-value to output-number
            move output-number to value-text
        end-if
        if function mod(ah-value, divisor) = 0
            add 1 to valid-count
            move 'pass' to verdict-text
        else
            add 1 to rejected
            move 'reject' to verdict-text
        end-if
        perform emit-event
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

emit-event.
    display '{"phase":"generate","verdict":"' function trim(verdict-text)
            '","draws":[' function trim(value-text) '],"choice_nodes":[{"value":'
            function trim(value-text) with no advancing
    if boolean-case = 1
        display ',"type":"boolean","was_forced":' function trim(forced-text)
                ',"constraints":{"p":' function trim(p-text) '}}]}' with no advancing
    else
        display ',"type":"integer","was_forced":false,"constraints":{"min_value":'
                function trim(lo-text) ',"max_value":' function trim(hi-text)
                ',"weights":null,"shrink_towards":0}}]}' with no advancing
    end-if.
copy "aufheben.cpy".
