| root branch program response trace replay verdict changed |
root := (AufhebenStream seed: 42) child.
branch := root branch.
{branch integerFrom: 0 to: 12. branch boolean: 0.5. root integerFrom: 0 to: 12} = #(2 false 6)
    ifFalse: [self error: 'The child should inherit parameters without sampling them again'].

"Branch creation advances only its parent. Arbitrary extra child draws
leave both the parent's next word and a sibling's next word unchanged."
0 to: 63 do: [:seed | | a b first left right |
    a := (AufhebenStream seed: seed) child.
    b := (AufhebenStream seed: seed) child.
    first := a branch.
    b branch.
    left := a branch.
    right := b branch.
    seed timesRepeat: [first integerFrom: -12 to: 12].
    (a word = b word and: [left word = right word])
        ifFalse: [self error: 'Sibling or parent observed another branch advancing']].

program := Dictionary newFrom: {
    'kind' -> 'streams'. 'lo' -> 0. 'hi' -> 12. 'fail_at' -> 3.
    'steps' -> #(('clone' 0) ('int' 1) ('boolean' 1) ('int' 0))}.
response := (AufhebenStreams program: program) runSeed: 42 cases: 10.
trace := response at: 'trace'.
((trace second at: 'draws') = #(2 false 6) and: [
    ((response at: 'result') at: 'blob') = 'AAIAAAAFAgAAAAAKAQAAAAIBAAAKAQAAAAY='])
    ifFalse: [self error: 'Child choices must stay grouped at the branch point'].
program at: 'steps' put: #(('clone' 0) ('int' 1)); at: 'shrink' put: true.
response := (AufhebenStreams program: program) runSeed: 42 cases: 10.
trace := response at: 'trace'.
(trace size = 28 and: [(trace count: [:event | (event at: 'verdict') = 'interrupted']) = 10])
    ifFalse: [self error: 'Unsuccessful child deletions must be observable'].
replay := (response at: 'result') at: 'blob'.
replay = 'AAEAAAAFAQAAAAAKAQAAAAM='
    ifFalse: [self error: 'Expected a single child containing the integer 3'].
verdict := (AufhebenStreams program: program) replay: replay.
(verdict at: 'event') = trace last
    ifFalse: [self error: 'Expected the full final event on replay'].
program at: 'fail_at' put: 4.
changed := (AufhebenStreams program: program) replay: replay.
(((changed at: 'event') at: 'verdict') = 'pass' and: [(changed at: 'blob') = replay])
    ifFalse: [self error: 'The edited predicate must run on the same choices'].
Stdio stdout nextPutAll: '64 branch isolation seeds and cloned stream regressions passed'; lf!
