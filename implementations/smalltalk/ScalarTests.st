| check result trace accepted short filtered stats |
"Project the same failure window two ways. The original integer chooses
the tape and the order of probes, even when the map reverses the order."
check := [:budget |
    AufhebenScalarShrink seed: 42 cases: budget from: -100 to: 100
        map: [:x | 7 - (2 * x)]
        judge: [:v | v <= -13 ifTrue: [#fail] ifFalse: [#pass]]
        suppressFilter: false].
short := check value: 2.
result := check value: 3.
trace := result at: 'trace'.
((short at: 'trace') = (trace first: 2) and: [((short at: 'result') at: 'status') = 'pass'])
    ifFalse: [self error: 'Expected a first failure on the third draw'].
accepted := trace select: [:event | event at: 'accepted' ifAbsent: [false]].
(accepted collect: [:event | (event at: 'draws') first]) = #(-51 -19 -15 -13)
    ifFalse: [self error: 'Incorrect mapped shrink sequence'].
(trace size = 37 and: [(AufhebenIntegerTape decode: ((result at: 'result') at: 'blob')) = 10])
    ifFalse: [self error: 'Expected underlying choice 10'].

0 to: 23 do: [:seed | | raw mapped first second |
    raw := AufhebenScalarShrink seed: seed cases: 40 from: -100 to: 100
        map: [:x | x] judge: [:v | v >= 10 ifTrue: [#fail] ifFalse: [#pass]]
        suppressFilter: false.
    mapped := AufhebenScalarShrink seed: seed cases: 40 from: -100 to: 100
        map: [:x | 7 - (2 * x)] judge: [:v | v <= -13 ifTrue: [#fail] ifFalse: [#pass]]
        suppressFilter: false.
    first := raw at: 'trace'. second := mapped at: 'trace'.
    first size = second size ifFalse: [self error: 'A projection changed the number of callbacks'].
    first with: second do: [:left :right |
        (left copy
            at: 'draws' put: {7 - (2 * (left at: 'draws') first)};
            yourself) = right ifFalse: [self error: 'A projection changed the underlying reduction']].
    ((raw at: 'result') at: 'blob') = ((mapped at: 'result') at: 'blob')
        ifFalse: [self error: 'Different blobs for the same choices']].

filtered := AufhebenScalarShrink seed: 42 cases: 64 from: -100 to: 100
    map: [:x | x]
    judge: [:v | v odd ifTrue: [#reject] ifFalse: [v >= 9 ifTrue: [#fail] ifFalse: [#pass]]]
    suppressFilter: false.
((filtered at: 'result') at: 'draws') = #(10)
    ifFalse: [self error: 'The smallest failure must still satisfy the assumption'].
stats := (filtered at: 'trace') select: [:event |
    (event at: 'phase') = 'shrink' and: [(event at: 'verdict') = 'reject']].
(stats notEmpty and: [stats noneSatisfy: [:event | event at: 'accepted']])
    ifFalse: [self error: 'Rejected shrink attempts cannot be accepted']!
