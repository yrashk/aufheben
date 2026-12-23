| check trace result accepted interrupted witness |
check := [:seed |
    AufhebenListShrink seed: seed cases: 32 upTo: 9 maximum: 6
        check: [:xs | (xs inject: 0 into: [:sum :x | sum + x]) < 7]].
result := check value: 42.
trace := result at: 'trace'.
((trace second at: 'draws') = #((4 4 2 6 0 5)) and: [trace size = 69])
    ifFalse: [self error: 'Unexpected first failing list or callback count'].
accepted := trace select: [:event | event at: 'accepted' ifAbsent: [false]].
(accepted collect: [:event | (event at: 'draws') first]) =
    #((4 2 6 0 5) (2 6 0 5) (2 0 5) (2 5) (0 7) (7))
    ifFalse: [self error: 'Expected deletion, transfer and deletion again'].
interrupted := trace select: [:event | (event at: 'verdict') = 'interrupted'].
(interrupted notEmpty and: [interrupted allSatisfy: [:event |
    (event at: 'draws') isEmpty and: [(event at: 'accepted') not]]])
    ifFalse: [self error: 'Interrupted tapes must not produce a list'].
0 to: 31 do: [:seed | | failure replay |
    failure := (check value: seed) at: 'result'.
    witness := failure at: 'blob'.
    replay := AufhebenIntegerTape replayList: witness minimum: 0 maximum: 6 from: 0 to: 9.
    ((failure at: 'draws') = #((7)) and: [replay first = #(7)])
        ifFalse: [self error: 'The reduced list must replay from its own recording']].
(check value: 42) = result ifFalse: [self error: 'Seeded replay history changed']!

"One extra continuation flag is recorded when the eight-value extension
budget runs out. A minimum reached midway through a deletion sweep can
also expose the same mandatory prefix twice."
| probe long required partial |
probe := [:seed :minimum |
    (AufhebenListShrink answer: (Dictionary newFrom: {
        'seed' -> seed. 'budget' -> 1.
        'program' -> (Dictionary newFrom: {'kind' -> 'list'. 'lo' -> 0.
            'hi' -> 1. 'minimum' -> minimum. 'maximum' -> 10. 'fail_at' -> 1})}))
        at: 'trace'].
long := (probe value: 12128749746589185329 value: 1) at: 12.
((long at: 'verdict') = 'interrupted' and: [
    (long at: 'choice_nodes') size = 19 and: [((long at: 'choice_nodes') last at: 'value') == true]])
    ifFalse: [self error: 'The continuation budget includes the last flag'].
required := probe value: 12128749746589177137 value: 2.
partial := required at: 17.
((partial at: 'verdict') = 'interrupted' and: [
    (partial at: 'choice_nodes') size = 3 and: [partial = (required at: 18)]])
    ifFalse: [self error: 'Expected consecutive interruptions at the lower bound']!
