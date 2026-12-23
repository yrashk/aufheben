| make result forward backward accepted partial |
"Read the children in either order. Their storage order is fixed at
creation, whereas the public draws follow the requested schedule."
make := [:order | AufhebenStreams program: (Dictionary newFrom: {
    'kind' -> 'streams'. 'lo' -> 0. 'hi' -> 12. 'fail_at' -> 3. 'shrink' -> true.
    'steps' -> (#(('clone' 0) ('clone' 0)), (order collect: [:i | {'int'. i}]))})].
result := (make value: #(2 1)) runSeed: 42 cases: 10.
accepted := (result at: 'trace') select: [:event | event at: 'accepted' ifAbsent: [false]].
(accepted collect: [:event | event at: 'draws']) = #((8 0) (4 0) (3 0))
    ifFalse: [self error: 'Expected minimization by sibling creation order'].
partial := (result at: 'trace') detect: [:event |
    (event at: 'verdict') = 'interrupted' and: [(event at: 'draws') notEmpty]].
(partial at: 'draws') = #(8)
    ifFalse: [self error: 'The second child draws before the first runs out'].
((result at: 'trace') size = 109 and: [
    ((result at: 'result') at: 'blob') = 'AXicY2JgYGBlBBIMXGASic0MAAIzACg='])
    ifFalse: [self error: 'Sibling search or recording changed'].
0 to: 31 do: [:seed | | blob replay |
    forward := ((make value: #(1 2)) runSeed: seed cases: 12) at: 'result'.
    backward := ((make value: #(2 1)) runSeed: seed cases: 12) at: 'result'.
    blob := forward at: 'blob'.
    (backward at: 'blob') = blob ifFalse: [self error: 'Draw order changed the recording'].
    replay := ((make value: #(2 1)) replay: blob) at: 'event'.
    ((forward at: 'draws') reversed = (backward at: 'draws') and: [
        (replay at: 'draws') = (backward at: 'draws')])
        ifFalse: [self error: 'Replay did not follow the new order']].
Stdio stdout nextPutAll: '32 sibling order and replay checks passed'; lf!
