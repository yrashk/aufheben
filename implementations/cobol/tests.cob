identification division.
program-id. native-checks.
data division.
working-storage section.
copy "aufheben-data.cpy".
01 case-number usage binary-long.
01 first-failure usage binary-long value 0.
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
    display "COBOL properties passed"
    goback.
copy "aufheben.cpy".
