identification division.
program-id. addition.
data division.
working-storage section.
copy "property-data.cpy".
01 x binary-long.
01 y binary-long.
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move -100 to ah-min
    move 100 to ah-max
    *> Request two draws for each call to the addition property.
    move 2 to ah-arity
    perform ah-check
    if ah-passed
        display "Addition passed"
        goback
    end-if
    if not ah-failed
        display function trim(ah-result)
        stop run returning 1
    end-if
    display function trim(ah-result) " on " x " and " y
    display function trim(ah-blob)
    stop run returning 1.
ah-property.
    move ah-input(1) to x
    move ah-input(2) to y
    if x + y not = y + x set ah-failed to true end-if.
copy "property.cpy".
