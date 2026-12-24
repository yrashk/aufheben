identification division.
program-id. property-tests.
data division.
working-storage section.
copy "property-data.cpy".
01 law pic x(20).
01 calls-made binary-long.
01 saved pic x(16384).
procedure division.
    move 42 to ah-seed
    move 32 to ah-budget
    move -100 to ah-min
    move 100 to ah-max
    move 2 to ah-arity
    move 'subtract' to law
    perform ah-check
    if not ah-failed or ah-cases not = 2 or ah-probes < 3
        or ah-input(1) not = 0 or ah-input(2) not = -1
        or ah-blob not = 'AXicY2IAAi5GBjj1HwACBAEY'
        display "Pair reduction failed" stop run returning 1
    end-if
    move ah-blob to saved
    move 0 to ah-seed ah-budget
    perform ah-replay
    if not ah-failed or ah-cases not = 1 or ah-probes not = 0
        or ah-blob not = saved or ah-input(2) not = -1
        display "Replay consumed generator state" stop run returning 1
    end-if
    move 'add' to law
    perform ah-replay
    if not ah-fixed or ah-blob not = saved
        display "Repair went undetected" stop run returning 1
    end-if
    move 32 to ah-budget
    perform ah-check
    if not ah-passed or ah-cases not = 32 or ah-blob not = space
        or ah-initial-blob not = space or ah-probes not = 0
        display "Stale result on reuse" stop run returning 1
    end-if
    move 0 to calls-made ah-min
    move saved to ah-blob
    perform invalid-tape
    move "not a recording" to ah-blob
    perform invalid-tape
    move 'AAEAAAAACgEAAAAB' to ah-blob
    perform invalid-tape
    move 129 to ah-arity
    perform ah-check
    if not ah-invalid or calls-made not = 0 stop run returning 1 end-if
    move 0 to ah-arity
    perform ah-check
    if not ah-invalid or calls-made not = 0 stop run returning 1 end-if
    move 1 to ah-arity
    move 42 to ah-seed
    move 9999 to ah-max
    move 'threshold' to law
    perform ah-check
    if not ah-failed or ah-input(1) not = 55
        or ah-initial-blob not = 'AAEAAAAACgIAAAD/AA=='
        display "Threshold search failed" stop run returning 1
    end-if
    move 0 to ah-shrink
    perform ah-check
    if not ah-failed or ah-probes not = 0 or ah-input(1) not = 255
        or ah-initial-blob not = ah-blob stop run returning 1 end-if
    move 1 to ah-shrink
    move 0 to calls-made
    move 'unstable' to law
    perform ah-check
    if not ah-unstable or ah-blob not = space or ah-initial-blob = space
        display "Missed unstable property" stop run returning 1
    end-if
    move 2135 to ah-seed
    move -38 to ah-min
    move 38 to ah-max
    move 'negative' to law
    perform ah-check
    if not ah-failed or ah-input(1) not = -3 or ah-blob not = 'AAEAAAAACgEAAAD9'
        display "Signed scalar reduction failed" stop run returning 1
    end-if
    perform ah-replay
    if not ah-failed stop run returning 1 end-if
    move 'threshold' to law
    perform ah-replay
    if not ah-fixed or ah-input(1) not = -3 stop run returning 1 end-if
    move 4 to ah-seed
    move 1 to ah-budget
    move 65000 to ah-min
    move 65535 to ah-max
    move 'upper' to law
    perform ah-check
    if not ah-failed or ah-initial-blob not = 'AAEAAAAACgMAAAD//wA='
        or ah-input(1) not = 65499 or ah-blob not = 'AAEAAAAACgMAAADb/wA='
        display "Upper scalar reduction failed" stop run returning 1
    end-if
    perform ah-replay
    if not ah-failed stop run returning 1 end-if
    move 'negative' to law
    perform ah-replay
    if not ah-fixed or ah-input(1) not = 65499 stop run returning 1 end-if
    move 'always' to law
    move 32768 to ah-min
    perform ah-check
    if not ah-failed or ah-blob not = 'AAEAAAAACgMAAAAAgAA=' stop run returning 1 end-if
    move 32 to ah-budget
    move -32768 to ah-min
    move 32767 to ah-max
    move 2 to ah-arity
    move -32768 to ah-input(1)
    move 32767 to ah-input(2)
    perform ah-save-inputs
    if ah-blob not = 'AAIAAAAACgIAAAAAgAAKAgAAAP9/' stop run returning 1 end-if
    perform ah-replay
    if not ah-failed or ah-input(1) not = -32768 or ah-input(2) not = 32767
        display "Signed endpoints lost" stop run returning 1
    end-if
    move 4 to ah-arity
    move -128 to ah-input(1)
    move -129 to ah-input(2)
    move 127 to ah-input(3)
    move 128 to ah-input(4)
    perform ah-save-inputs
    if ah-blob not = 'AXicY2EAAi5GINHAwMUEpOr/Q7j1EG4DAwAtrwMw'
        display "Signed extension lost" stop run returning 1
    end-if
    move 1 to ah-arity
    perform ah-replay
    if not ah-failed or ah-input(1) not = -128
        or ah-blob not = 'AAEAAAAACgEAAACA' stop run returning 1 end-if
    move 128 to ah-arity
    perform ah-check
    if not ah-failed or ah-blob not = 'AXic7cUxAQAADMIw9k410sEFT/PEqj8R0aYAc2kGAQ=='
        display "Maximum arity failed" stop run returning 1
    end-if
    perform ah-replay
    if not ah-failed or ah-input(128) not = 0 stop run returning 1 end-if
    *> Shrink by rank even though the absolute origin exceeds 32 bits.
    move 1 to ah-arity ah-shrink
    move 0 to ah-seed
    move 20 to ah-budget
    move 4611686018427387827 to ah-min
    move 4611686018427388082 to ah-max
    move 'shifted' to law
    perform ah-check
    if not ah-failed or ah-input(1) not = 4611686018427387905
        or ah-blob not = 'AAEAAAAACggAAAABAAAAAAAAQA==' or ah-probes < 6
        display "Shifted reduction failed " ah-input(1) stop run returning 1
    end-if
    perform ah-replay
    if not ah-failed or ah-cases not = 1 stop run returning 1 end-if
    move 'raised' to law
    perform ah-replay
    if not ah-fixed or ah-input(1) not = 4611686018427387905 stop run returning 1 end-if
    move 'always' to law
    move ah-lowest to ah-min ah-max
    perform ah-check
    if not ah-failed or ah-blob not = 'AXicY2QAAi4OBjhoAAABhgCU'
        display "Signed minimum failed " ah-input(1) stop run returning 1
    end-if
    perform ah-replay
    if not ah-failed or ah-input(1) not = ah-lowest stop run returning 1 end-if
    compute ah-max = ah-min + 98304
    perform ah-check
    if not ah-invalid stop run returning 1 end-if
    move 0 to ah-seed ah-shrink
    move 1 to ah-budget ah-arity
    move 140737488355328 to ah-min
    move 140737488420863 to ah-max
    perform ah-check
    if not ah-failed or ah-input(1) not = 140737488406935
        or ah-blob not = 'AAEAAAAACgcAAACXyQAAAIAA'
        display "Positive tail failed " ah-input(1) stop run returning 1
    end-if
    move ah-blob to saved
    perform ah-replay
    if not ah-failed or ah-blob not = saved stop run returning 1 end-if
    move 'raised' to law
    perform ah-replay
    if not ah-fixed or ah-input(1) not = 140737488406935 stop run returning 1 end-if
    move 'always' to law
    move -140737488420863 to ah-min
    move -140737488355328 to ah-max
    perform ah-check
    if not ah-failed or ah-input(1) not = -140737488369256
        display "Negative tail failed " ah-input(1) stop run returning 1
    end-if
    display "Paragraph checks passed"
    goback.
invalid-tape.
    perform ah-replay
    if not ah-invalid or calls-made not = 0
        display "Invalid tape reached callback" stop run returning 1
    end-if.
ah-property.
    add 1 to calls-made
    evaluate law
        when 'subtract'
            if ah-input(1) not = ah-input(2) set ah-failed to true end-if
        when 'add'
            if ah-input(1) + ah-input(2) not = ah-input(2) + ah-input(1)
                set ah-failed to true
            end-if
        when 'shifted'
            if ah-input(1) >= 4611686018427387905 set ah-failed to true end-if
        when 'raised'
            if ah-input(1) >= 4611686018427387906 set ah-failed to true end-if
        when 'upper'
            if ah-input(1) >= 65499 set ah-failed to true end-if
        when 'negative'
            if ah-input(1) <= -3 set ah-failed to true end-if
        when 'threshold'
            if ah-input(1) >= 55 set ah-failed to true end-if
        when 'unstable'
            if calls-made = 1 set ah-failed to true end-if
        when 'always' set ah-failed to true
    end-evaluate.
copy "property.cpy".
