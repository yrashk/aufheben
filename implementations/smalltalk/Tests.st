| square fail sample forced repeated values dependent base rejects request program response |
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
0 to: 31 do: [:seed | | plain prefixed nested pair fields choices |
    plain := (AufhebenStream seed: seed) child.
    prefixed := (AufhebenStream seed: seed) child.
    pair := {[:c | c boolean: 0.5]. [:c | c boolean: 0.25]}.
    nested := {[:c | c boolean: 0.0]. [:c | c boolean: 1.0]. [:c | c tuple: pair]}.
    fields := prefixed tuple: nested.
    fields = {false. true. plain tuple: pair} ifFalse: [self error: 'Wrong nested draws'].
    choices := prefixed nodes.
    (choices collect: [:node | node at: 'was_forced']) = #(true true false false)
        ifFalse: [self error: 'Wrong forced nodes'].
    (choices collect: [:node | (node at: 'constraints') at: 'p']) = #(0.0 1.0 0.5 0.25)
        ifFalse: [self error: 'Leaf constraints lost'].
    plain word = prefixed word ifFalse: [self error: 'Forced prefix advanced stream']].
repeated := AufhebenBooleanProduct probabilities: #((0.5 0.0) (0.5 1.0)).
2 timesRepeat: [
    values := OrderedCollection new.
    Aufheben seed: 1 cases: 12 draw: repeated
        check: [:fields | values add: fields. true].
    (values at: 10) = #((false false) (true true))
        ifFalse: [self error: 'Wrong copy source'].
    (values at: 11) = #((false false) (false true))
        ifFalse: [self error: 'Did not restore the forced final flag'].
    (values at: 12) = (values at: 11)
        ifFalse: [self error: 'Incorrect child stream after copy']].
repeated := AufhebenProduct fields: {{0.5. -5 to: -3}. {0.5. 8 to: 10}}.
values := OrderedCollection new.
Aufheben seed: 1 cases: 12 draw: repeated check: [:fields | values add: fields. true].
(values at: 10) = #((false -4) (true 10)) ifFalse: [self error: 'Mixed source'].
(values at: 11) = #((false -4) (false 9)) ifFalse: [self error: 'Unrepaired integer'].
(values at: 12) = #((true -4) (true 10)) ifFalse: [self error: 'Mixed copy cursor'].
repeated := AufhebenProduct fields: {
    (0 to: 9) -> [:x | x * 2].
    (0 to: 9) -> [:x | x * 2 + 1]}.
values := OrderedCollection new.
Aufheben seed: 0 cases: 12 draw: repeated
    judge: [:pair | #pass] suppressFilter: false
    observe: [:pair :verdict :nodes |
        values add: {nodes collect: [:node | node at: 'value']. pair}].
(values at: 10) = #((5 3) (10 7)) ifFalse: [self error: 'Wrong source digits'].
(values at: 11) = #((5 5) (10 11)) ifFalse: [self error: 'Wrong destination map'].
(values at: 12) = #((2 1) (4 3)) ifFalse: [self error: 'Wrong stream after mapped copy'].
dependent := AufhebenDependent from: -100 to: 94.
2 timesRepeat: [
    values := OrderedCollection new.
    Aufheben seed: 0 cases: 12 draw: dependent
        judge: [:triple | #pass] suppressFilter: false
        observe: [:triple :verdict :nodes | | bounds |
            bounds := nodes third at: 'constraints'.
            (bounds at: 'min_value') = (triple first min: triple second)
                ifFalse: [self error: 'Stale lower bound'].
            (bounds at: 'max_value') = (triple first max: triple second)
                ifFalse: [self error: 'Stale upper bound'].
            values add: triple].
    (values at: 10) = #(7 -27 3) ifFalse: [self error: 'Wrong source triple'].
    (values at: 11) = #(-27 -27 -27) ifFalse: [self error: 'Stale third choice'].
    (values at: 12) = #(7 7 7) ifFalse: [self error: 'Lost original source']].

base := 1 << 130.
values := OrderedCollection new.
Aufheben seed: 0 cases: 12 draw: (AufhebenDependent from: base to: base + 127)
    check: [:triple | values add: (triple collect: [:v | v - base]). true].
(values at: 10) = #(66 14 52) ifFalse: [self error: 'Wide dependent draw'].
(values at: 11) = #(14 14 14) ifFalse: [self error: 'Wide dependent copy'].
(values at: 12) = #(66 66 66) ifFalse: [self error: 'Wide dependent source'].
#(0 7 8 15 16 63 64 127 128 129 256 1024 2048) do: [:bit |
    #(-1 0 1) do: [:delta | | n |
        n := (1 << bit) + delta.
        {n. n negated} do: [:x |
            (AufhebenIntegerTape decode: (AufhebenIntegerTape encode: x)) = x
                ifFalse: [self error: 'Signed round trip']]]].
(AufhebenIntegerTape decode: 'AXicY2QAAi5BIMHHgApYAANpAC8=') = (base + 14)
    ifFalse: [self error: 'Compressed integer lost high bytes'].
(AufhebenIntegerTape encodeAll: #(-63 -1811 6103 428 28664 -128 -2603 -2218 32766 417 -6769 2983 -8 12456 27038 -2876 -371 6469 2019 -407 -29 -20379 -24741 335 -981 -32768 20419 -571 17403 8989 -3263))
    = 'AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw='
    ifFalse: [self error: 'Seven-bit header for a reduced signed list'].
"Compare complete V1 recordings with hegeltest 0.6.1 / libhegel 0.53.8.
 The first two cases straddle a tie. The next two straddle 48 bytes."
#((48 'AAEAAAAACgcAAAAAAAAAAAAB')
  (56 'AXicY2QAAi4OBjhgBAABBwAV')
  (288 'AXicY2QAAi5VBuIAIwAH8AAy')
  (296 'AXicjcAxAQAAAAFBvwqif0QiODSOThQISwAz')) do: [:pair |
    (AufhebenIntegerTape encode: 1 << pair first) = pair second
        ifFalse: [self error: 'Unexpected recording for bit ', pair first printString]].
91020243411355680035258945 in: [:marker | | x blob |
    x := marker + (marker << 32400) + (1 << 32680).
    blob := 'AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW'.
    (AufhebenIntegerTape encode: x) = blob ifFalse: [self error: '4,050-byte distance'].
    (AufhebenIntegerTape decode: blob) = x ifFalse: [self error: '4,096-byte body']].
(1 << 111) + 1 in: [:marker | | positive |
    positive := (marker << (999 * 8)) + marker.
    {positive. -1 - positive}
        with: #('AXic7dOxDQAABEXBJzpTm1pNKUaQfzucMaIcjCURkX9O8wYH1AIH'
            'AXic7dM5DQAACAPAEjZM45qRZyRIID0PJxgWCmQtXkT0z2ne3K/yOg==')
        do: [:x :expected |
            (AufhebenIntegerTape encode: x) = expected ifFalse: [self error: 'Long-distance copy'].
            (AufhebenIntegerTape decode: expected) = x ifFalse: [self error: 'Wrong sign']]].
(AufhebenIntegerTape decode: 'AAEAAAAABf8=') = 255
    ifFalse: [self error: 'Unsigned byte sign extended'].
program := Dictionary newFrom: {'kind' -> 'integer'. 'lo' -> -256. 'hi' -> 0.
    'fail_at' -> -129. 'fail_through' -> -129}.
request := Dictionary newFrom: {'op' -> 'replay'. 'program' -> program.
    'blob' -> 'AAEAAAAACgQAAAB/////'}.
response := AufhebenProtocol answer: request.
(response at: 'blob') = 'AAEAAAAACgIAAAB//w==' ifFalse: [self error: 'Nonminimal -129'].
((response at: 'event') at: 'verdict') = 'fail' ifFalse: [self error: 'Excluded equality'].
program at: 'fail_at' put: -130; at: 'fail_through' put: -130.
response := AufhebenProtocol answer: request.
((response at: 'event') at: 'verdict') = 'pass' ifFalse: [self error: 'Stale predicate'].
rejects := [:operation |
    ([operation value. false] on: Error do: [:error | true])
        ifFalse: [self error: 'Invalid replay was accepted']].
program at: 'lo' put: -128.
rejects value: [AufhebenProtocol answer: request].
rejects value: [AufhebenIntegerTape decode: 'AAEAAAAACgIAAAB/'].
rejects value: [AufhebenIntegerTape decode: 'AXicY2QAAi4mIFH/HwACZwGN'].
program := Dictionary newFrom: {'kind' -> 'list'. 'lo' -> 0. 'hi' -> 128.
    'minimum' -> 2. 'maximum' -> 2. 'fail_at' -> 135. 'fail_through' -> 135}.
request := Dictionary newFrom: {'op' -> 'replay'. 'program' -> program.
    'blob' -> 'AXicY2YAAi5GIMHOwMUEpBoYIPR/BgAJ1gGt'}.
response := AufhebenProtocol answer: request.
(response at: 'blob') = 'AAIAAAAACgEAAAAHAAoCAAAAgAA='
    ifFalse: [self error: 'Expected the shorter uncompressed recording'].
(response at: 'event') in: [:event |
    ((event at: 'draws') = #((7 128)) and: [(event at: 'choice_nodes') size = 2])
        ifFalse: [self error: 'One list draw must consume two choices'].
    (event at: 'verdict') = 'fail' ifFalse: [self error: 'Sum failed at equality']].
program at: 'fail_at' put: 0; at: 'fail_through' put: 134.
(((AufhebenProtocol answer: request) at: 'event') at: 'verdict') = 'pass'
    ifFalse: [self error: 'Sum outside failure window'].
program at: 'hi' put: 127.
rejects value: [AufhebenProtocol answer: request].
program at: 'hi' put: 255.
request at: 'blob' put: 'AAMAAAAACgEAAAAHAAoCAAAAgAABAQ=='.
((AufhebenProtocol answer: request) at: 'blob') = (response at: 'blob')
    ifFalse: [self error: 'Unused Boolean changed prefix'].
program at: 'minimum' put: 3; at: 'maximum' put: 3.
rejects value: [AufhebenProtocol answer: request].
request at: 'blob' put: (response at: 'blob').
rejects value: [AufhebenProtocol answer: request].
program at: 'minimum' put: 0; at: 'maximum' put: 0.
((AufhebenProtocol answer: request) at: 'blob') = 'AAAAAAA='
    ifFalse: [self error: 'Expected empty tape'].
rejects value: [AufhebenIntegerTape decode: 'AAMAAAAACgEAAAAHAAoCAAAAgAAACgIAAAD/' taking: 2].
program at: 'lo' put: -9; at: 'hi' put: 9; at: 'maximum' put: 3;
    at: 'fail_at' put: 0; at: 'fail_through' put: 5.
request at: 'blob' put: 'AAUAAAABAAAKAQAAAAcBAAAKAQAAAP4BAA=='.
#(() (7) (7 -2)) withIndexDo: [:prices :i | | event nodes |
    program at: 'minimum' put: i - 1.
    response := AufhebenProtocol answer: request.
    event := response at: 'event'.
    nodes := event at: 'choice_nodes'.
    ((event at: 'draws') first = prices and: [nodes size = (prices size * 2 + 1)])
        ifFalse: [self error: 'Wrong variable prefix'].
    ((nodes last at: 'was_forced') or: [nodes last at: 'value'])
        ifTrue: [self error: 'Expected optional stop'].
    1 to: prices size do: [:n | | marker |
        marker := nodes at: n * 2 - 1.
        ((marker at: 'value') and: [marker at: 'was_forced'])
            ifFalse: [self error: 'Expected forced continuation']].
    (response at: 'blob') = (#('AAEAAAABAA==' 'AAMAAAABAQAKAQAAAAcBAA=='
        'AAUAAAABAQAKAQAAAAcBAQAKAQAAAP4BAA==') at: i)
        ifFalse: [self error: 'Wrong variable recording']].
((response at: 'event') at: 'verdict') = 'fail' ifFalse: [self error: 'Expected sum of five'].
program at: 'fail_through' put: 4.
(((AufhebenProtocol answer: request) at: 'event') at: 'verdict') = 'pass'
    ifFalse: [self error: 'Window should exclude five'].
program at: 'minimum' put: 1; at: 'maximum' put: 2.
request at: 'blob' put: 'AAQAAAAACgEAAAACAAoBAAAAAQEBAAoBAAAAAQ=='.
response := AufhebenProtocol answer: request.
(response at: 'blob') = 'AXicY2VgYGBkZOBiBNNwBgMAAe4AIw=='
    ifFalse: [self error: 'Must restore the forced stop'].
((response at: 'event') at: 'choice_nodes') in: [:nodes |
    ((nodes last at: 'was_forced') and: [((nodes last at: 'constraints') at: 'p') = 0.6])
        ifFalse: [self error: 'Wrong maximum stop']].
#('AAIAAAABAAAKAQAAAAc=' 'AAMAAAABAAAKAQAAAAcACgEAAAAB') do: [:bad |
    request at: 'blob' put: bad.
    rejects value: [AufhebenProtocol answer: request]].
Stdio stdout nextPutAll: 'Pharo property and protocol checks passed'; lf!

"Reinterpret a list as a count. Only the consumed prefix is saved."
| p req result original rejects |
original := AufhebenIntegerTape encodeAll: #(2 1 5 10).
p := Dictionary newFrom: {'kind' -> 'counted'. 'lo' -> 0. 'hi' -> 10.
    'sized' -> true. 'fail_at' -> 2}.
req := Dictionary newFrom: {'op' -> 'replay'. 'program' -> p. 'blob' -> original}.
result := AufhebenProtocol answer: req.
((result at: 'blob') = (AufhebenIntegerTape encodeAll: #(2 1 5)) and: [
    ((result at: 'event') at: 'draws') = #(2 1 5)])
    ifFalse: [self error: 'Expected the count and exactly two entries'].
rejects := [([AufhebenProtocol answer: req. false] on: Error do: [:error | true])
    ifFalse: [self error: 'Expected an incompatible recording']].
p at: 'hi' put: 9.
rejects value.
p at: 'hi' put: 10.
req at: 'blob' put: (AufhebenIntegerTape encodeAll: #(2 1)).
rejects value.
req at: 'blob' put: original.
p at: 'fail_at' put: 3.
(((AufhebenProtocol answer: req) at: 'event') at: 'verdict') = 'pass'
    ifFalse: [self error: 'Changed predicate must pass'].
p removeKey: 'fail_at'.
p at: 'offset' put: 1; at: 'scale' put: 2.
#('counted' 'integer' 'affine') do: [:kind |
    p at: 'kind' put: kind.
    rejects value]!
