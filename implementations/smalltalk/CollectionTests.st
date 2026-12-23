| response trace |
"An interrupted retry consumes its prefix. A repeated prefix must be skipped."
response := AufhebenProtocol answer: (Dictionary newFrom: {
    'program' -> (Dictionary newFrom: {
        'kind' -> 'filter'. 'lo' -> -5. 'hi' -> 5. 'divisor' -> 2}).
    'budget' -> 64. 'seed' -> 8316709377445111068}).
trace := response at: 'trace'.
(trace size = 76 and: [((trace at: 59) at: 'draws') = #(1)])
    ifFalse: [self error: 'Reused an interrupted filter attempt'].
