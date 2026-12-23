| generator histories fixed calls element row pair copies |
"Ten fresh cases establish a donor. Later attempts must leave every
 continuation intact, even where the same Boolean occurs repeatedly."
generator := AufhebenListGeneration from: -3 to: 3 minimum: 2 maximum: 5.
histories := OrderedCollection new.
2 timesRepeat: [| values |
    values := OrderedCollection new.
    Aufheben seed: 42 cases: 18 draw: generator
        judge: [:xs | values add: xs. #pass]
        suppressFilter: false
        observe: [:xs :verdict :nodes |
            (xs size between: 2 and: 5) ifFalse: [self error: 'List size'].
            nodes size = (xs size * 2 + 1) ifFalse: [self error: 'Missing marker'].
            0 to: xs size do: [:i | | decision |
                decision := nodes at: i * 2 + 1.
                ((decision at: 'type') = 'boolean' and: [
                  (decision at: 'value') = (i < xs size) and: [
                  (decision at: 'was_forced') = (i < 2 or: [i = 5])]])
                    ifFalse: [self error: 'Wrong continuation'].
                i < xs size ifTrue: [
                    ((nodes at: i * 2 + 2) at: 'value') = (xs at: i + 1)
                        ifFalse: [self error: 'Wrong integer']]]].
    histories add: values].
histories first = histories second ifFalse: [self error: 'Leaked list copy state'].
(histories first copyFrom: 10 to: 14) asArray =
    #((3 1 2 0 -3) (3 1 2 2 -3) (3 0 2 0 -3) (0 1 2 0 -3) (1 -1 -2))
        ifFalse: [self error: 'Changed donor or copy schedule'].

"A fixed length has no markers. Zero length has no choices, so there is
 only one callback. A singleton integer interval still records a choice."
0 to: 1 do: [:length |
    fixed := AufhebenListGeneration from: 0 to: 0 minimum: length maximum: length.
    calls := 0.
    Aufheben seed: 42 cases: 12 draw: fixed
        judge: [:xs | calls := calls + 1. #pass]
        suppressFilter: false
        observe: [:xs :verdict :nodes |
            (nodes size = length and: [xs size = length])
                ifFalse: [self error: 'Unexpected fixed length markers']].
    calls = (length = 0 ifTrue: [1] ifFalse: [12])
        ifFalse: [self error: 'Incorrect empty schedule']].

"Copy the entire two-element right sequence over the three-element left
 one. The next attempt must still use the original longer left sequence."
element := Dictionary newFrom: {'kind' -> 'integer'. 'lo' -> -2. 'hi' -> 3}.
row := Dictionary newFrom: {'kind' -> 'sequence'. 'element' -> element.
    'minimum' -> 1. 'maximum' -> 3}.
pair := Dictionary newFrom: {'kind' -> 'tuple'. 'parts' -> {row. row}}.
copies := OrderedCollection new.
Aufheben seed: 42 cases: 17 draw: (AufhebenListGeneration program: pair)
    check: [:xs | copies add: xs. true].
(copies copyFrom: 16 to: 17) asArray = #(((3 -1) (3 -1)) ((1 -2 0) (3 3)))
    ifFalse: [self error: 'Incorrect variable-width copy'].
Stdio stdout nextPutAll: 'List generation and copy checks passed'; lf!
