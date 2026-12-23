identification division.
program-id. read-meter.
data division.
working-storage section.
copy "aufheben-data.cpy".
copy "counted-data.cpy".
01 case-number binary-long.
01 reading-index binary-long.
01 reading-sum binary-long.
01 amount pic zz9.
procedure division.
    move 12 to ah-seed
    move 11 to ah-budget
    move 6 to ah-maximum
    move 1 to ah-sized
    perform ah-start-counted
    perform varying case-number from 1 by 1 until case-number > ah-budget
        perform ah-next-counted
        move 0 to reading-sum
        perform varying reading-index from 1 by 1 until reading-index > ah-count
            add ah-reading(reading-index) to reading-sum
        end-perform
        if reading-sum > ah-maximum stop run returning 1 end-if
        if case-number >= 10
            move ah-count to amount
            display 'Count ' function trim(amount) '   Values' with no advancing
            perform varying reading-index from 1 by 1 until reading-index > ah-count
                move ah-reading(reading-index) to amount
                display ' ' function trim(amount) with no advancing
            end-perform
            display space
        end-if
        perform ah-finish-counted
    end-perform
    goback.
copy "aufheben.cpy".
copy "counted.cpy".
