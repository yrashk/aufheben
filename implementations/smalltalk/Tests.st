| square fail sample forced |
square := Aufheben
    seed: 42 cases: 100
    draw: [:case | case integerFrom: -100 to: 100]
    check: [:x | x * x >= 0].
square ifNotNil: [self error: 'A square cannot be negative'].
fail := Aufheben
    seed: 42 cases: 2
    draw: [:case | case integerFrom: -2 to: 4]
    check: [:x | x >= 0].
fail = -1 ifFalse: [self error: 'Expected a counterexample'].
sample := AufhebenStream seed: 42.
forced := sample child.
(forced boolean: 1.0) ifFalse: [self error: 'Forced true'].
(forced boolean: 0.0) ifTrue: [self error: 'Forced false'].
(forced integerFrom: -2 to: 4) = -1 ifFalse: [self error: 'Forced choices consumed a random word'].
(AufhebenProtocol encode: (1 << 64)) = #('integer' '18446744073709551616')
    ifFalse: [self error: 'Wide tag lost'].
((AufhebenStream seed: 3569362060064302749) child integerFrom: 0 to: 1 << 1024) = 52233097932781
    ifFalse: [self error: 'Oversized span changed the quantile'].
Stdio stdout nextPutAll: 'Pharo property and protocol checks passed'; lf!
