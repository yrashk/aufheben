identification division.
program-id. change-due.
data division.
working-storage section.
copy "property-data.cpy".
01 amount-in-cents binary-long.
01 dollars binary-long.
01 cents binary-long.
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move 0 to ah-min
    move 9999 to ah-max
    accept ah-blob from command-line
    if ah-blob = spaces
        *> Run the search only when no saved case was supplied.
        perform ah-check
    else
        perform ah-replay
    end-if
    if ah-passed or ah-fixed
        display "Change " function trim(ah-result)
        goback
    end-if
    if not ah-failed
        display function trim(ah-result)
        stop run returning 1
    end-if
    display function trim(ah-result) " on " amount-in-cents " cents"
    display function trim(ah-blob)
    stop run returning 1.
ah-property.
    move ah-input(1) to amount-in-cents
    perform split-amount
    if cents < 0 or cents >= 100
        or dollars * 100 + cents not = amount-in-cents
        set ah-failed to true
    end-if.
split-amount.
    divide amount-in-cents by 100 giving dollars remainder cents.
copy "property.cpy".
