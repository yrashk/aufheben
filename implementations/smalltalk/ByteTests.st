| plain nilVersion sample empty |
plain := AufhebenStream new uuidVersion: 0 allowNil: false.
plain = '00000000000000000000000000000001'
    ifFalse: [self error: 'UUID with two zero words must become one'].
nilVersion := AufhebenStream new uuidVersion: 4 allowNil: false.
nilVersion = '00000000000040008000000000000000'
    ifFalse: [self error: 'Incorrect UUID version or variant'].
(AufhebenStream new ipv4Base: 16rC0000201 prefix: 32) = '192.0.2.1'
    ifFalse: [self error: 'IPv4 host network changed'].
sample := AufhebenStream new.
(sample textFrom: 1 to: 5 intervals: #((0 0) (48 48) (128578 128578))) = '0'
    ifFalse: [self error: 'Digit must precede NUL in scalar order'].
empty := AufhebenByteGeneration answer: (Dictionary newFrom: {
    'seed' -> 11. 'budget' -> 20. 'program' -> (Dictionary newFrom: {
        'kind' -> 'text'. 'minimum' -> 0. 'maximum' -> 5. 'alphabet' -> ''})}).
((empty at: 'trace') size = 1 and: [((empty at: 'trace') first at: 'choice_nodes') isEmpty])
    ifFalse: [self error: 'Empty alphabet must exhaust with no choices'].
0 to: 63 do: [:seed | | raw masked host expected version bytes text |
    raw := (AufhebenStream seed: seed) child.
    masked := (AufhebenStream seed: seed) child.
    raw uuidVersion: 0 allowNil: false.
    version := masked uuidVersion: 5 allowNil: false.
    (raw nodes = masked nodes and: [(version at: 13) = $5 and: ['89ab' includes: (version at: 17)]])
        ifFalse: [self error: 'UUID masking changed the recorded words'].
    host := (AufhebenStream seed: seed) child.
    expected := (AufhebenStream seed: seed) child.
    host ipv4Base: 16rC0000200 prefix: 24.
    expected integerFrom: 16rC0000200 to: 16rC00002FF.
    host nodes = expected nodes ifFalse: [self error: 'Prefix must draw the network interval'].
    bytes := (AufhebenStream seed: seed) child binaryFrom: 3 to: 9.
    (bytes second base64Decoded size between: 3 and: 9)
        ifFalse: [self error: 'Invalid byte count'].
    text := (AufhebenStream seed: seed) child textFrom: 1 to: 8 intervals: #((48 49) (128578 128578)).
    ((text size between: 1 and: 8) and: [text allSatisfy: [:c | #(48 49 128578) includes: c codePoint]])
        ifFalse: [self error: 'Text outside the requested domain']].
Stdio stdout nextPutAll: '64 byte, address and text property seeds passed'; lf!
