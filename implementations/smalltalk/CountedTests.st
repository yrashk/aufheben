| cases run trace event |
"Each of n entries is at most floor(12/n). Check the sum even after
the copy scheduler has changed an element or the length."
0 to: 63 do: [:seed |
    cases := Aufheben seed: seed cases: 16 draw: (AufhebenCounted upTo: 12 sized: true)
        check: [:xs | xs first = (xs size - 1) and: [
            (xs allButFirst inject: 0 into: [:total :x | total + x]) <= 12]].
    cases ifNotNil: [self error: 'Sized draws exceeded their budget']].
run := [:p | AufhebenCounted answer: (Dictionary newFrom: {
    'seed' -> 42. 'budget' -> 12. 'program' -> p})].
trace := (run value: (Dictionary newFrom: {'lo' -> 0. 'hi' -> 5})) at: 'trace'.
(((trace at: 10) at: 'draws') = #(5 4 1 0 3 1) and: [
    ((trace at: 11) at: 'draws') = #(5 4 1 1 3 1)])
    ifFalse: [self error: 'Counted copy changed the donor'].
cases := run value: (Dictionary newFrom: {'lo' -> 0. 'hi' -> 10. 'sized' -> true.
    'fail_at' -> 3. 'multiple_of' -> 3}).
trace := cases at: 'trace'.
(trace size = 390 and: [(trace second at: 'verdict') = 'reject' and: [
    ((trace at: 7) at: 'draws') = #(6 0 1 0 1 1 0) and: [
    ((cases at: 'result') at: 'draws') = #(3 0 0 0) and: [
    ((cases at: 'result') at: 'blob') = 'AXicY2EAAi5GIMEMoRhQKQADtAA0']]]])
    ifFalse: [self error: 'Filtered count did not shrink to three zeroes'].
trace := (run value: (Dictionary newFrom: {'lo' -> 0. 'hi' -> 17. 'sized' -> true.
    'fail_at' -> 0})) at: 'trace'.
event := trace at: 8.
((event at: 'verdict') = 'interrupted' and: [(event at: 'accepted') not and: [
    (event at: 'draws') = #(17 1 0 0 0 0 0 1 1 0 0 1 1 0 1 1 0) and: [
    (event at: 'choice_nodes') size = 17]]])
    ifFalse: [self error: 'Expected 16 fresh draws before overrun'].
Stdio stdout nextPutAll: 'Counted generation and shrinking checks passed'; lf!
