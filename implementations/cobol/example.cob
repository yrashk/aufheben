identification division.
program-id. addition.
data division.
working-storage section.
copy "aufheben-data.cpy".
01 callback-number usage binary-long.
01 x usage binary-long.
01 y usage binary-long.
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move -100 to ah-min
    move 100 to ah-max
    perform ah-start
    perform varying callback-number from 1 by 1 until callback-number > ah-budget
        perform ah-next-case
        perform ah-draw-integer
        move ah-value to x
        perform ah-draw-integer
        move ah-value to y
        if x + y not = y + x
            display "Failed on callback " callback-number
            stop run returning 1
        end-if
    end-perform
    goback.
copy "aufheben.cpy".
