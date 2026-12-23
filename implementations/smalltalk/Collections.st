(AufhebenListGeneration << #AufhebenCollections package: 'Aufheben') install!

!AufhebenCollections methodsFor: 'drawing'!
drawBody: p on: stream
    | kind |
    kind := p at: 'kind'.
    (#('unique' 'set') includes: kind) ifTrue: [^ self distinct: p on: stream].
    (#('permutation' 'subsequence' 'dict') includes: kind)
        ifTrue: [^ self withoutReplacement: p on: stream].
    kind = 'flatmap' ifTrue: [| n |
        n := self drawIntegerFrom: (p at: 'lo') to: (p at: 'hi') on: stream.
        n < 0 ifTrue: [self error: 'Negative list size'].
        ^ {n. (1 to: n) collect: [:i | self drawBoolean: 0.5 on: stream]}].
    kind = 'filter' ifTrue: [
        3 timesRepeat: [| x |
            x := self span: #attempt on: stream do: [
                self drawIntegerFrom: (p at: 'lo') to: (p at: 'hi') on: stream].
            (x rem: (p at: 'divisor')) ~= 0 ifTrue: [^ x]].
        ^ #interrupted].
    ^ super drawBody: p on: stream
!
distinct: p on: stream
    | values rejected |
    values := OrderedCollection new.
    rejected := 0.
    [| stop |
        stop := rejected > (3 max: 2 * values size).
        (stop and: [values size < (p at: 'minimum')]) ifTrue: [^ #interrupted].
        self more: values size program: p on: stream forcedStop: stop]
        whileTrue: [| x |
            x := self drawIntegerFrom: (p at: 'lo') to: (p at: 'hi') on: stream.
            (values includes: x)
                ifTrue: [rejected := rejected + 1]
                ifFalse: [values add: x]].
    ^ (p at: 'kind') = 'set'
        ifTrue: [{'set'. values asArray sorted}]
        ifFalse: [values asArray]
!
withoutReplacement: p on: stream
    | kind values left chosen associations |
    kind := p at: 'kind'.
    values := p at: 'values'.
    left := (1 to: values size) asOrderedCollection.
    chosen := OrderedCollection new.
    associations := Dictionary new.
    [left notEmpty and: [kind = 'permutation' or: [
        self more: chosen size program: p on: stream forcedStop: false]]]
        whileTrue: [| position |
            position := left removeAt: (self integerFrom: 0 to: left size - 1 on: stream) + 1.
            chosen add: position.
            kind = 'dict' ifTrue: [
                associations at: (values at: position) put: (self drawBoolean: 0.5 on: stream)]].
    kind = 'dict' ifTrue: [^ associations].
    kind = 'subsequence' ifTrue: [chosen sort].
    ^ chosen asArray collect: [:i | values at: i]
! !
