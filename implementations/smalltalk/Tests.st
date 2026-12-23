| square fail sample forced repeated values dependent base |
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
Stdio stdout nextPutAll: 'Pharo property and protocol checks passed'; lf!
