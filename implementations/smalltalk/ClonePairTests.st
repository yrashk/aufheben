"Two values share a single child. Exhausting the child after one choice
leaves the first draw and a zero-width span for the missing second draw."
| program response trace partial node accepted result changed |
program := Dictionary newFrom: {
    'kind' -> 'streams'. 'lo' -> 0. 'hi' -> 12. 'fail_at' -> 10. 'shrink' -> true.
    'steps' -> #(('clone' 0) ('int' 1) ('int' 1))}.
response := (AufhebenStreams program: program) runSeed: 42 cases: 32.
trace := response at: 'trace'.
(trace size = 74 and: [(trace count: [:e | (e at: 'verdict') = 'interrupted']) = 46])
    ifFalse: [self error: 'Unexpected repeated child deletion schedule'].
partial := trace at: 13.
node := (partial at: 'choice_nodes') first.
((partial at: 'draws') = #(12) and: [(partial at: 'verdict') = 'interrupted' and: [
    ((node at: 'constraints') at: 'spans') =
        ((AufhebenStreams spansFor: 'integer' start: 0 size: 1),
         (AufhebenStreams spansFor: 'integer' start: 1 size: 0))]])
    ifFalse: [self error: 'The partial draw must retain both integer spans'].
accepted := trace select: [:e | e at: 'accepted' ifAbsent: [false]].
(accepted collect: [:e | e at: 'draws']) = #((0 12) (0 10))
    ifFalse: [self error: 'Unexpected child reductions'].

"Three nested streams. The second digit can take only nine units.
Reducing the first below six would remove the failure."
program at: 'hi' put: 256; at: 'fail_at' put: 15;
    at: 'steps' put: #(('clone' 0) ('clone' 1) ('clone' 2) ('int' 3) ('int' 3 0 9)).
response := (AufhebenStreams program: program) runSeed: 42 cases: 32.
trace := response at: 'trace'.
result := response at: 'result'.
(trace size = 243 and: [(result at: 'draws') = #(6 9) and: [
    (result at: 'blob') = 'AXicY2RgYGBlhBNMQIKBC8Rkg1CcAAMJADo=']])
    ifFalse: [self error: 'The sum must fit each destination bound'].
(((AufhebenStreams program: program) replay: (result at: 'blob')) at: 'event') = trace last
    ifFalse: [self error: 'Replaying the pair changed its child observations'].
program at: 'fail_at' put: 16.
changed := (AufhebenStreams program: program) replay: (result at: 'blob').
(((changed at: 'event') at: 'verdict') = 'pass' and: [(changed at: 'blob') = (result at: 'blob')])
    ifFalse: [self error: 'Expected the same pair to pass the changed predicate']!
