identification division.
program-id. native-checks.
data division.
working-storage section.
copy "aufheben-data.cpy".
copy "counted-data.cpy".
01 case-number usage binary-long.
01 first-failure usage binary-long value 0.
01 probe-count binary-long value 0.
01 accepted-count binary-long value 0.
01 interrupted-count binary-long value 0.
01 confirmation-count binary-long value 0.
01 extension-count binary-long value 0.
procedure division.
    move -100 to ah-min
    move 100 to ah-max
    move 0 to ah-seed
    move 32 to ah-budget
    perform ah-start
    perform varying case-number from 1 by 1 until case-number > ah-budget
        perform ah-next-case
        perform ah-draw-integer
        if ah-value < ah-min or ah-value > ah-max
            display "Interval violated" upon stderr
            stop run returning 1
        end-if
        *> A deliberately false property must fail on the first random case.
        if ah-value not = 0 and first-failure = 0
            move case-number to first-failure
        end-if
        if case-number = 2 and ah-value not = 58
            display "Wrong integer draw" upon stderr
            stop run returning 1
        end-if
        move 1 to ah-probability
        perform ah-draw-boolean
        if ah-boolean not = 1 stop run returning 1 end-if
        move 0 to ah-probability
        perform ah-draw-boolean
        if ah-boolean not = 0 stop run returning 1 end-if
    end-perform
    if first-failure not = 2 stop run returning 1 end-if
    move 18446744073709551615 to ah-seed
    move 1 to ah-budget
    perform ah-start
    perform ah-next-case
    perform ah-draw-integer
    if ah-value not = -88 stop run returning 1 end-if
    *> Signed 16-bit sampler. Cross the linear region, sample a tail,
    *> then draw from the four endpoint choices.
    move 970625855966182760 to ah-seed
    move 12 to ah-budget
    move -32768 to ah-min
    move 32767 to ah-max
    perform ah-start
    perform varying case-number from 1 by 1 until case-number > 5
        perform ah-next-case
        perform ah-draw-integer
        evaluate case-number
          when 1 if ah-value not = 0 stop run returning 1 end-if
          when 2 if ah-value not = 111 stop run returning 1 end-if
          when 3 if ah-value not = 562 stop run returning 1 end-if
          when 4 if ah-value not = 32766 stop run returning 1 end-if
          when 5 if ah-value not = -388 stop run returning 1 end-if
        end-evaluate
    end-perform
    move 1 to ah-budget
    *> The adjacent binary64 probabilities straddle the next word.
    move 1543962 to ah-seed
    move 0.706340004723616 to ah-probability
    perform ah-start
    perform ah-next-case
    perform ah-draw-boolean
    if ah-cut not = 13029673296159340544 or ah-boolean not = 0
        stop run returning 1
    end-if
    move 0.7063400047236161 to ah-probability
    perform ah-start
    perform ah-next-case
    perform ah-draw-boolean
    if ah-cut not = 13029673296159342592 or ah-boolean not = 1
        stop run returning 1
    end-if
    move 5.421010862427522e-20 to ah-probability
    perform ah-probability-cut
    if ah-cut not = 1 stop run returning 1 end-if
    *> Two projections can share a single choice.
    move 4 to ah-value
    move 2 to ah-map-scale
    move 1 to ah-map-offset
    perform ah-project
    if ah-projected not = 9 or ah-value not = 4 stop run returning 1 end-if
    move -3 to ah-map-scale
    move 10 to ah-map-offset
    perform ah-project
    if ah-projected not = -2 or ah-value not = 4 stop run returning 1 end-if
    *> Copying 4 into the count of [1,4] leaves room for three new draws.
    move 12 to ah-seed move 11 to ah-budget
    move 6 to ah-maximum move 1 to ah-sized
    perform ah-start-counted
    perform 10 times perform ah-next-counted perform ah-finish-counted end-perform
    if ah-count not = 1 or ah-reading(1) not = 4 stop run returning 1 end-if
    perform ah-next-counted
    if ah-count not = 4 or ah-reading(1) not = 1 or ah-reading(2) not = 0
        or ah-reading(3) not = 1 or ah-reading(4) not = 0 stop run returning 1 end-if
    *> Copying 1 into [2,2,1] drops the second reading.
    move 16 to ah-seed move 0 to ah-sized
    perform ah-start-counted
    perform 10 times perform ah-next-counted perform ah-finish-counted end-perform
    if ah-count not = 2 or ah-reading(1) not = 2 or ah-reading(2) not = 1 stop run returning 1 end-if
    perform ah-next-counted
    if ah-count not = 1 or ah-reading(1) not = 2 stop run returning 1 end-if
    *> Four even counts need ten attempts at this seed.
    move 42 to ah-seed move 4 to ah-budget move 1 to ah-sized
    perform ah-start-counted
    perform 10 times
        perform ah-next-counted
        if function mod(ah-count, 2) = 1 move 0 to ah-accepted end-if
        perform ah-finish-counted
    end-perform
    if ah-counted-valid not = 4 or ah-accepted not = 1 stop run returning 1 end-if
    move 0 to ah-seed
    move 1 to ah-budget ah-sized
    move 17 to ah-maximum ah-fail-through
    perform ah-start-counted
    perform ah-next-counted
    if ah-count not = 14 stop run returning 1 end-if
    perform ah-reduce-counted
    if ah-count not = 0 or ah-phase not = 'final' or ah-verdict not = 'fail'
        or probe-count not = 68 or confirmation-count not = 5
        or interrupted-count not = 50 or extension-count not = 2
        or accepted-count not = 2 stop run returning 1 end-if
    move 4 to ah-maximum ah-fail-through
    move 1 to ah-fail-at
    perform varying ah-sized from 0 by 1 until ah-sized > 1
        move 0 to probe-count interrupted-count accepted-count
        perform ah-start-counted
        perform ah-next-counted
        if ah-count not = 3 stop run returning 1 end-if
        perform ah-reduce-counted
        if ah-phase not = 'final' or ah-count not = 1 or ah-reading(1) not = 0
            or ah-verdict not = 'fail' or accepted-count not = 1 stop run returning 1 end-if
        if ah-sized = 0
            if probe-count not = 28 or interrupted-count not = 12 stop run returning 1 end-if
        else
            if probe-count not = 104 or interrupted-count not = 90 stop run returning 1 end-if
        end-if
    end-perform
    *> Only an even count can fail in the window 1..2.
    move 0 to ah-seed probe-count interrupted-count
    move 12 to ah-budget
    move 1 to ah-sized
    move 2 to ah-divisor ah-fail-through
    perform ah-start-counted
    perform 10 times
        perform ah-next-counted
        move ah-count to ah-consumed
        perform ah-judge-counted
        if ah-verdict = 'reject' move 0 to ah-accepted end-if
        perform ah-finish-counted
    end-perform
    if ah-verdict not = 'fail' or ah-count not = 2
        or ah-reading(1) not = 1 or ah-reading(2) not = 2 stop run returning 1 end-if
    perform ah-reduce-counted
    if probe-count not = 141 or interrupted-count not = 120
        or ah-verdict not = 'fail' or ah-phase not = 'final' or ah-count not = 2
        or ah-reading(1) not = 0 or ah-reading(2) not = 0 stop run returning 1 end-if
    move 3 to ah-divisor
    perform ah-find-minimum
    if ah-minimum not = -1 stop run returning 1 end-if
    *> A ten-count group includes the count and two readings of ten.
    move 0 to ah-seed ah-sized probe-count interrupted-count accepted-count
    move 2 to ah-divisor
    move 20 to ah-budget
    move 10 to ah-maximum ah-fail-at ah-fail-through
    perform ah-start-counted
    perform 15 times
        perform ah-next-counted
        move ah-count to ah-consumed
        perform ah-judge-counted
        if ah-verdict = 'reject' move 0 to ah-accepted end-if
        perform ah-finish-counted
    end-perform
    if ah-verdict not = 'fail' or ah-count not = 10 or ah-reading(1) not = 10
        or ah-reading(9) not = 10 stop run returning 1 end-if
    perform ah-reduce-counted
    if probe-count not = 181 or interrupted-count not = 7 or accepted-count not = 7
        or ah-verdict not = 'fail' or ah-phase not = 'final' or ah-count not = 10
        or ah-counted-tape(2:10) not = low-values stop run returning 1 end-if
    *> Confirm the exact total. The count of three fails the divisor test
    *> on its own, while the sum of the readings is divisible by 13.
    move 275 to ah-seed
    move 1 to ah-budget ah-total-only
    move 0 to ah-sized probe-count confirmation-count
    move 13 to ah-divisor ah-fail-at ah-fail-through
    perform ah-start-counted
    perform ah-next-counted
    move ah-count to ah-consumed
    perform ah-judge-counted
    if ah-verdict not = 'fail' or ah-subject not = 13 stop run returning 1 end-if
    perform ah-reduce-counted
    if confirmation-count not = 4 or probe-count not = 5
        or ah-phase not = 'final' stop run returning 1 end-if
    move 1 to ah-sized ah-divisor
    perform ah-start-counted
    perform ah-next-counted
    move ah-count to ah-consumed
    perform ah-judge-counted
    if ah-count not = 3 or ah-subject > 9 or ah-verdict not = 'pass' stop run returning 1 end-if
    move 1 to ah-shrink-total
    move 0 to ah-sized ah-fail-at confirmation-count
    move 13 to ah-divisor
    perform ah-start-counted
    perform ah-next-counted
    perform ah-reduce-counted
    if confirmation-count not = 5 or ah-phase not = 'final' or ah-count not = 0
        or ah-verdict not = 'fail' stop run returning 1 end-if
    move 38 to ah-seed
    move 1 to ah-fail-at ah-divisor
    perform ah-start-counted
    perform ah-next-counted
    perform ah-reduce-counted
    if ah-count not = 1 or ah-reading(1) not = 1 or ah-verdict not = 'fail'
        stop run returning 1 end-if
    move 275 to ah-seed
    perform ah-start-counted
    perform ah-next-counted
    perform ah-reduce-counted
    if ah-count not = 1 or ah-reading(1) not = 1 or ah-verdict not = 'fail'
        stop run returning 1 end-if
    display "COBOL properties passed"
    goback.
copy "aufheben.cpy".
copy "counted.cpy".
copy "counted-reduce.cpy".
ah-observe-counted.
    add 1 to probe-count
    if ah-shrink-total = 1
        if ah-phase = 'unreported' add 1 to confirmation-count end-if
        exit paragraph
    end-if
    if ah-total-only = 1
        if ah-phase = 'unreported' add 1 to confirmation-count end-if
        if ah-counted-tape(1:4) not = x'03070303' or ah-verdict not = 'fail'
            or ah-improved not = 0 stop run returning 1 end-if
        exit paragraph
    end-if
    if ah-fail-at = 10
        if ah-verdict = 'interrupted'
            add 1 to interrupted-count
            if ah-count not = 9 or ah-consumed >= 9 stop run returning 1 end-if
        end-if
        if ah-improved = 1
            add 1 to accepted-count
            if ah-count not = 10 or ah-verdict not = 'fail' stop run returning 1 end-if
            if accepted-count = 1 and ah-counted-tape(2:10) not = x'00060102090903080008'
                stop run returning 1
            end-if
        end-if
        exit paragraph
    end-if
    if ah-divisor = 2
        if ah-verdict = 'interrupted'
            add 1 to interrupted-count
            if ah-consumed not = 2 or ah-count <= 2 stop run returning 1 end-if
        end-if
        if ah-count = 1 and ah-verdict not = 'reject' stop run returning 1 end-if
        exit paragraph
    end-if
    if ah-fail-at = 1
        if ah-count = 0 and ah-verdict not = 'pass' stop run returning 1 end-if
        if ah-verdict = 'interrupted'
            add 1 to interrupted-count
            if ah-consumed not = 1 or ah-count < 2 stop run returning 1 end-if
        end-if
        if ah-improved = 1
            add 1 to accepted-count
            if ah-count not = 1 stop run returning 1 end-if
        end-if
        exit paragraph
    end-if
    if ah-phase = 'unreported' add 1 to confirmation-count end-if
    if ah-verdict = 'interrupted'
        add 1 to interrupted-count
        if ah-count = 17
            add 1 to extension-count
            if ah-consumed not = 16 stop run returning 1 end-if
        else
            if ah-consumed not = 0 stop run returning 1 end-if
        end-if
    end-if
    if ah-improved = 1
        add 1 to accepted-count
        if ah-phase not = 'shrink' or (ah-count not = 14 and ah-count not = 0)
            stop run returning 1
        end-if
        perform varying case-number from 1 by 1 until case-number > ah-count
            if ah-reading(case-number) not = 0 stop run returning 1 end-if
        end-perform
    end-if.
