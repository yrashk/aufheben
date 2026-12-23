| digits ranges draw full |
"Extra characters may extend the numeric interval, and repeated
inclusions must not increase their probability."
digits := Dictionary newFrom: {'codec' -> 'ascii'. 'min_codepoint' -> 48.
    'max_codepoint' -> 57. 'include_characters' -> 'AA/0'. 'exclude_characters' -> '3'}.
ranges := #((47 50) (52 57) (65 65)).
(AufhebenCharacters intervals: digits) = ranges
    ifFalse: [self error: 'Unexpected intervals after merging additions and exclusions'].
draw := AufhebenCharacters program: digits.
0 to: 63 do: [:seed | | a b x y |
    a := (AufhebenStream seed: seed) child.
    b := (AufhebenStream seed: seed) child.
    x := draw value: a.
    y := b textFrom: 1 to: 1 intervals: ranges.
    (x = y and: [a nodes = b nodes and: [a word = b word]])
        ifFalse: [self error: 'A filter changed the single-character draw'].
    (x size = 1 and: ['/012456789A' includes: x first])
        ifFalse: [self error: 'Character outside the allowed alphabet']].
full := Dictionary newFrom: {'codec' -> 'utf-8'. 'min_codepoint' -> 16rD7FE.
    'max_codepoint' -> 16r10FFFF. 'include_characters' -> '0'}.
(AufhebenCharacters intervals: full) = #((48 48) (16rD7FE 16rD7FF) (16rE000 16r10FFFF))
    ifFalse: [self error: 'Surrogates must be absent from the scalar ranges'].
digits at: 'include_characters' put: '3'.
([AufhebenCharacters intervals: digits. false] on: Error do: [:e | true])
    ifFalse: [self error: 'Contradictory character filter accepted'].
Stdio stdout nextPutAll: '64 character filter seeds passed'; lf!
