| draw failure blob changed |
draw := [:s | (s integerFrom: -100 to: 100) squared].
failure := Aufheben recordSeed: 42 cases: 100 draw: draw check: [:x | x = 0].
blob := failure at: 'blob'.
(failure at: 'value') = 2601 ifFalse: [self error: 'Expected square of -51'].
(AufhebenIntegerTape decode: blob) = -51 ifFalse: [self error: 'Lost original draw'].
(Aufheben replay: blob draw: draw check: [:x | x = 0])
    ifTrue: [self error: 'Expected the original failure'].
(Aufheben replay: blob draw: draw check: [:x | x >= 0])
    ifFalse: [self error: 'Repaired predicate failed'].
(Aufheben recordSeed: 42 cases: 10 draw: draw check: [:x | x >= 0])
    ifNotNil: [self error: 'Recorded a passing case'].
changed := [Aufheben replay: blob draw: [:s | s integerFrom: 1 to: 10] check: [:x | true]].
([changed value. false] on: Error do: [:e | true])
    ifFalse: [self error: 'Replayed incompatible bounds'].
draw := [:s | {s boolean: 0.5. s branch integerFrom: 3 to: 9}].
failure := Aufheben recordSeed: 5 cases: 20 draw: draw check: [:x | false].
(Aufheben replay: (failure at: 'blob') draw: draw check: [:x | x = (failure at: 'value')])
    ifFalse: [self error: 'Wrong nested choices']!
