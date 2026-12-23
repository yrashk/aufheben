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
tupleGenerator: p
    | parts generators |
    parts := p at: 'parts'.
    (parts isArray and: [parts notEmpty]) ifFalse: [self error: 'Expected tuple fields'].
    generators := parts collect: [:field |
        (#('boolean' 'weighted' 'tuple') includes: (field at: 'kind'))
            ifFalse: [self error: 'Unsupported tuple leaf'].
        self generator: field].
    ^ [:case | case tuple: generators]
!
generator: p
    | kind |
    kind := p at: 'kind'.
    kind = 'tuple' ifTrue: [^ self tupleGenerator: p].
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
answer: request
    | p trace result budget |
    (request at: 'op' ifAbsent: ['run']) = 'run'
        ifFalse: [self error: 'Unsupported operation'].
    p := request at: 'program'.
    (p includesKey: 'fail_at') ifTrue: [self error: 'Shrinking unsupported'].
    budget := request at: 'budget' ifAbsent: [32].
    ((p at: 'kind') = 'tuple' and: [budget > 10])
        ifTrue: [self error: 'Tuple mutation unsupported'].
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
            trace add: (Dictionary newFrom: {'phase' -> 'generate'. 'draws' -> {x}.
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
