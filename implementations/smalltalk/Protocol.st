(Object << #AufhebenProtocol package: 'Aufheben') install!

!AufhebenProtocol class methodsFor: 'portable traces'!
encode: x
    (x isInteger and: [x abs >= (1 << 63)]) ifTrue: [^ {'integer'. x printString}].
    (x isArray or: [x isDictionary]) ifTrue: [^ x collect: [:v | self encode: v]].
    ^ x
!
decode: x
    (x isArray and: [x size = 2 and: [x first = 'integer' and: [x second isString]]])
        ifTrue: [^ x second asInteger].
    (x isArray or: [x isDictionary]) ifTrue: [^ x collect: [:v | self decode: v]].
    ^ x
!
productShape: p
    | kind parts |
    kind := p at: 'kind'.
    kind = 'boolean' ifTrue: [^ 0.5].
    kind = 'weighted' ifTrue: [^ p at: 'p'].
    (#('integer' 'affine') includes: kind) ifTrue: [
        | lo hi scale offset |
        lo := p at: 'lo'. hi := p at: 'hi'.
        (lo isInteger and: [hi isInteger and: [lo <= hi]])
            ifFalse: [self error: 'Unsupported integer interval'].
        kind = 'integer' ifTrue: [^ lo to: hi].
        scale := p at: 'scale'. offset := p at: 'offset'.
        ^ (lo to: hi) -> [:x | x * scale + offset]].
    kind = 'tuple' ifFalse: [self error: 'Unsupported tuple leaf'].
    parts := p at: 'parts'.
    (parts isArray and: [parts notEmpty]) ifFalse: [self error: 'Expected tuple fields'].
    ^ parts collect: [:part | self productShape: part]
!
generator: p
    | kind |
    kind := p at: 'kind'.
    kind = 'dependent' ifTrue: [
        ^ AufhebenDependent from: (p at: 'lo') to: (p at: 'hi')].
    kind = 'tuple' ifTrue: [^ AufhebenProduct fields: (self productShape: p)].
    kind = 'integer' ifTrue: [
        ^ [:case | case integerFrom: (p at: 'lo') to: (p at: 'hi')]].
    kind = 'affine' ifTrue: [
        ^ [:case | (case integerFrom: (p at: 'lo') to: (p at: 'hi')) *
            (p at: 'scale') + (p at: 'offset')]].
    kind = 'boolean' ifTrue: [^ [:case | case boolean: 0.5]].
    kind = 'weighted' ifTrue: [^ [:case | case boolean: (p at: 'p')]].
    kind = 'sample' ifTrue: [
        ^ [:case | | xs | xs := p at: 'values'.
            xs at: (case integerFrom: 0 to: xs size - 1) + 1]].
    self error: 'Unsupported generator'
!
verdictFor: x program: p
    | first last |
    first := p at: 'fail_at' ifAbsent: [nil].
    last := p at: 'fail_through' ifAbsent: [x].
    (first isNil or: [first isInteger and: [last isInteger]])
        ifFalse: [self error: 'Expected integer predicate'].
    ^ (first notNil and: [x between: first and: last])
        ifTrue: ['fail'] ifFalse: ['pass']
!
replayList: p blob: blob
    | low high count choices stream sum verdict event |
    (p keys allSatisfy: [:key | #('kind' 'lo' 'hi' 'minimum' 'maximum' 'fail_at' 'fail_through')
        includes: key]) ifFalse: [self error: 'Unsupported list modifier'].
    count := p at: 'minimum'.
    (count = (p at: 'maximum') and: [(p at: 'maximum') isInteger])
        ifFalse: [self error: 'Expected a fixed length'].
    low := p at: 'lo'. high := p at: 'hi'.
    (low isInteger and: [high isInteger and: [low <= high]])
        ifFalse: [self error: 'Expected integer limits'].
    choices := AufhebenIntegerTape decode: blob taking: count.
    "Replay must reject an incompatible prefix before integerFrom:to:
     can repair it as a mutation."
    (choices allSatisfy: [:x | x between: low and: high])
        ifFalse: [self error: 'List choice outside interval'].
    stream := AufhebenStream new productPrefix: choices.
    sum := 0.
    count timesRepeat: [sum := sum + (stream integerFrom: low to: high)].
    verdict := self verdictFor: sum program: p.
    event := Dictionary newFrom: {'phase' -> 'final'. 'draws' -> {choices}.
        'choice_nodes' -> stream nodes. 'verdict' -> verdict}.
    ^ Dictionary newFrom: {'event' -> event. 'blob' -> (AufhebenIntegerTape encodeAll: choices)}
!
replay: request
    | p choice x lo hi sample verdict event |
    p := request at: 'program'.
    (p at: 'kind') = 'list' ifTrue: [^ self replayList: p blob: (request at: 'blob')].
    (#('integer' 'affine') includes: (p at: 'kind'))
        ifFalse: [self error: 'Expected scalar integer'].
    choice := AufhebenIntegerTape decode: (request at: 'blob').
    lo := p at: 'lo'. hi := p at: 'hi'.
    (lo isInteger and: [hi isInteger and: [choice between: lo and: hi]])
        ifFalse: [self error: 'Replay choice outside interval'].
    "Validate the underlying choice before running the same generator as
     generation. Only the projected value participates in the predicate."
    sample := AufhebenStream new productPrefix: {choice}.
    x := (self generator: p) value: sample.
    ((p at: 'even_only' ifAbsent: [false]) and: [x odd])
        ifTrue: [self error: 'Rejected replay choice'].
    (p includesKey: 'multiple_of') ifTrue: [| divisor |
        divisor := p at: 'multiple_of'.
        (divisor isInteger and: [divisor ~= 0 and: [(x rem: divisor) = 0]])
            ifFalse: [self error: 'Rejected replay choice']].
    verdict := self verdictFor: x program: p.
    event := Dictionary newFrom: {'phase' -> 'final'. 'draws' -> {x}.
        'choice_nodes' -> sample nodes. 'verdict' -> verdict}.
    ^ Dictionary newFrom: {'event' -> event. 'blob' -> (AufhebenIntegerTape encode: choice)}
!
answer: request
    | p trace result budget dependent |
    (request at: 'op' ifAbsent: ['run']) = 'replay' ifTrue: [^ self replay: request].
    (request at: 'op' ifAbsent: ['run']) = 'run'
        ifFalse: [self error: 'Unsupported operation'].
    p := request at: 'program'.
    (p includesKey: 'fail_at') ifTrue: [self error: 'Shrinking unsupported'].
    budget := request at: 'budget' ifAbsent: [32].
    dependent := (p at: 'kind') = 'dependent'.
    trace := OrderedCollection new.
    result := Aufheben
        seed: (request at: 'seed')
        cases: budget
        draw: (self generator: p)
        judge: [:x |
            (((p at: 'even_only' ifAbsent: [false]) and: [x odd]) or: [
                (p includesKey: 'multiple_of') and: [(x rem: (p at: 'multiple_of')) ~= 0]])
                ifTrue: [#reject] ifFalse: [#pass]]
        suppressFilter: (p at: 'suppress_filter' ifAbsent: [false])
        observe: [:x :verdict :nodes |
            trace add: (Dictionary newFrom: {'phase' -> 'generate'. 'draws' -> (dependent ifTrue: [x] ifFalse: [{x}]).
                'choice_nodes' -> nodes. 'verdict' -> verdict asString})].
    ^ Dictionary newFrom: {'trace' -> trace asArray. 'result' -> result}
!
response: string
    ^ STONJSON toString: (self encode: (self answer: (self decode: (STONJSON fromString: string))))
!
serve
    | input output byte buffer |
    input := Stdio stdin. output := Stdio stdout.
    buffer := ByteArray new writeStream.
    [(byte := input next) notNil] whileTrue: [
        byte = 10
            ifTrue: [| reply |
                reply := [self response: buffer contents utf8Decoded]
                    on: Error do: [:exception | STONJSON toString:
                        (Dictionary newFrom: {'error' -> exception messageText})].
                output nextPutAll: reply utf8Encoded; lf; flush.
                buffer := ByteArray new writeStream]
            ifFalse: [buffer nextPut: byte]]
! !
