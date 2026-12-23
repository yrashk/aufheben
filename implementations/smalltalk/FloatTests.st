| simple zero left right domain mixed |
simple := AufhebenFloatGeneration new.
simple configure: (Dictionary newFrom: {'width' -> 64. 'lo' -> 0.125. 'hi' -> 0.75}).
simple floatSample = 0.5 ifFalse: [self error: 'Simplest fractional draw'].
zero := Dictionary newFrom: {'width' -> 64. 'lo' -> (Float fromIEEE64Bit: 1) negated.
    'hi' -> (Float fromIEEE64Bit: 1). 'lo_open' -> true. 'hi_open' -> true}.
(simple eventFor: zero) in: [:event | | bounds |
    bounds := ((event at: 'choice_nodes') first at: 'constraints').
    (bounds at: 'min_value') = {'float'. 1 << 63} ifFalse: [self error: 'Expected negative zero'].
    (bounds at: 'max_value') asIEEE64BitWord = 0 ifFalse: [self error: 'Expected positive zero']].
domain := Dictionary newFrom: {'width' -> 32. 'lo' -> -1.25. 'hi' -> 3.75}.
mixed := false.
0 to: 63 do: [:seed | | raw rounded |
    left := (AufhebenFloatGeneration seed: seed) child.
    right := (AufhebenStream seed: seed) child.
    left word = right word ifFalse: [self error: 'Float parameter schedule changed'].
    left configure: domain.
    raw := left floatSample.
    rounded := left rounded: raw.
    (rounded between: -1.25 and: 3.75) ifFalse: [self error: 'Binary32 result outside interval'].
    (Float fromIEEE32Bit: rounded asIEEE32BitWord) = rounded
        ifFalse: [self error: 'Draw retained excess precision'].
    raw ~= rounded ifTrue: [mixed := true]].
mixed ifFalse: [self error: 'Rounding path never exercised'].
Stdio stdout nextPutAll: '64 floating-point property seeds passed'; lf!

| program blob reply event rejects |
program := Dictionary newFrom: {'kind' -> 'float'. 'width' -> 32}.
blob := 'AAEAAAACAAAAEAAA8D8='.
reply := AufhebenFloatGeneration new replay: blob program: program.
event := reply at: 'event'.
(((event at: 'draws') first second = '3ff0000000000000') and: [
    (((event at: 'choice_nodes') first at: 'value') asIEEE64BitWord = 16r3FF0000010000000)
        and: [(reply at: 'blob') = blob]])
    ifFalse: [self error: 'The public value rounds, the recording does not'].
rejects := [:record |
    ([AufhebenFloatGeneration new replay: record program: program. false]
        on: Error do: [:error | true]) ifFalse: [self error: 'Invalid float accepted']].
rejects value: 'AAAAAAACAAAAEAAA8D8='.
rejects value: 'AAEAAAAACgEAAAAA'.
program at: 'hi' put: 1.0.
rejects value: blob!
