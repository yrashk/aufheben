!AufhebenStream methodsFor: 'collection decisions'!
choiceCount
    ^ nodes size
!
pendingChoice
    productPrefix ifNil: [^ nil].
    ^ productPrefix at: nodes size + 1 ifAbsent: [nil]
!
listContinuation: probability
    "Collection decisions compare the low byte, unlike a weighted draw."
    | threshold more |
    threshold := (((1.0 - probability) * 256) truncated max: 1) min: 255.
    more := self pendingChoice
        ifNil: [simple not and: [(self word bitAnd: 255) >= threshold]]
        ifNotNil: [:v | v ~~ false].
    ^ self recordBoolean: more probability: probability forced: false
!
collectionIntegerFrom: low to: high
    "Changing a branch may exhaust the copied prefix or change its type."
    | choice center |
    low <= high ifFalse: [self error: 'Inverted integer interval'].
    choice := self pendingChoice.
    choice ifNil: [choice := self sampleFrom: low to: high].
    (choice isInteger and: [choice between: low and: high]) ifFalse: [
        center := low max: (0 min: high).
        choice := center < high ifTrue: [center + 1] ifFalse: [low max: center - 1]].
    ^ self recordInteger: choice from: low to: high
!
collectionBoolean: probability
    | forced value |
    (probability between: 0 and: 1) ifFalse: [self error: 'Invalid probability'].
    forced := probability = 0 or: [probability = 1].
    value := forced
        ifTrue: [probability = 1]
        ifFalse: [self pendingChoice
            ifNil: [simple not and: [self word < (probability * (1 << 64)) truncated]]
            ifNotNil: [:v | v ~~ false]].
    ^ self recordBoolean: value probability: probability forced: forced
! !

(AufhebenProduct << #AufhebenListGeneration
    slots: { #spans };
    package: 'Aufheben') install!

!AufhebenListGeneration class methodsFor: 'instance creation'!
from: low to: high minimum: minimum maximum: maximum
    ^ self program: (Dictionary newFrom: {
        'kind' -> 'list'. 'lo' -> low. 'hi' -> high.
        'minimum' -> minimum. 'maximum' -> maximum})
!
program: p
    ^ self new initializeProgram: p
! !

!AufhebenListGeneration methodsFor: 'layout'!
initializeProgram: p
    shape := p
!
label: p
    | kind |
    kind := p at: 'kind'.
    kind = 'weighted' ifTrue: [^ 'boolean'].
    (#('tuple' 'branch') includes: kind) ifTrue: [
        ^ {kind. (p at: 'parts') collect: [:part | self label: part]}].
    kind = 'sequence' ifTrue: [^ {kind. self label: (p at: 'element')}].
    ^ kind
!
span: label on: stream do: block
    "Reserve the group in opening order. Empty spans consume no choices
    but still participate in selecting a group for a copy attempt."
    | group first |
    group := spans at: label ifAbsentPut: [OrderedCollection new].
    first := stream choiceCount + 1.
    ^ block ensure: [group add: first -> (stream choiceCount + 1)]
!
value: stream
    spans := OrderedDictionary new.
    ^ self draw: shape on: stream
! !

!AufhebenListGeneration methodsFor: 'drawing'!
integerFrom: lo to: hi on: stream
    ^ self span: #rawInteger on: stream do: [
        stream collectionIntegerFrom: lo to: hi]
!
drawIntegerFrom: lo to: hi on: stream
    ^ self span: 'integer' on: stream do: [self integerFrom: lo to: hi on: stream]
!
drawBoolean: probability on: stream
    ^ self span: 'boolean' on: stream do: [
        self span: #flag on: stream do: [stream collectionBoolean: probability]]
!
more: n program: p on: stream forcedStop: stop
    | minimum maximum probability |
    minimum := p at: 'minimum'. maximum := p at: 'maximum'.
    minimum = maximum ifTrue: [^ n < maximum].
    probability := 1.0 - (1.0 / (2 + ((minimum max: 5) min: (maximum - minimum) / 2.0))).
    (stop or: [n < minimum or: [n >= maximum]]) ifTrue: [
        ^ stream recordBoolean: (stop not and: [n < minimum]) probability: probability forced: true].
    ^ stream listContinuation: probability
!
draw: p on: stream
    ^ self span: (self label: p) on: stream do: [self drawBody: p on: stream]
!
drawBody: p on: stream
    | kind |
    kind := p at: 'kind'.
    kind = 'constant' ifTrue: [^ p at: 'value'].
    kind = 'integer' ifTrue: [
        ^ self integerFrom: (p at: 'lo') to: (p at: 'hi') on: stream].
    kind = 'affine' ifTrue: [
        ^ (self drawIntegerFrom: (p at: 'lo') to: (p at: 'hi') on: stream)
            * (p at: 'scale') + (p at: 'offset')].
    (#('boolean' 'weighted') includes: kind) ifTrue: [
        ^ self span: #flag on: stream do: [
            stream collectionBoolean: (p at: 'p' ifAbsent: [0.5])]].
    kind = 'sample' ifTrue: [| values |
        values := p at: 'values'.
        ^ values at: (self integerFrom: 0 to: values size - 1 on: stream) + 1].
    kind = 'tuple' ifTrue: [
        ^ (p at: 'parts') collect: [:part | self draw: part on: stream]].
    kind = 'branch' ifTrue: [| parts index |
        parts := p at: 'parts'.
        index := self integerFrom: 0 to: parts size - 1 on: stream.
        ^ self draw: (parts at: index + 1) on: stream].
    (#('sequence' 'list') includes: kind) ifTrue: [| values minimum maximum |
        minimum := p at: 'minimum'. maximum := p at: 'maximum'.
        (minimum isInteger and: [maximum isInteger and: [minimum >= 0 and: [minimum <= maximum]]])
            ifFalse: [self error: 'Expected ordered nonnegative lengths'].
        values := OrderedCollection new.
        [self more: values size program: p on: stream forcedStop: false] whileTrue: [
            values add: (kind = 'list'
                ifTrue: [self drawIntegerFrom: (p at: 'lo') to: (p at: 'hi') on: stream]
                ifFalse: [self draw: (p at: 'element') on: stream])].
        ^ values asArray].
    self error: 'Unsupported collection element'
! !

!AufhebenListGeneration methodsFor: 'copy scheduling'!
observe: nodes after: count copied: copied
    "Refresh the span layout only when adopting a new donor."
    (copied not and: [count >= 10]) ifTrue: [
        groups := (spans values collect: [:group |
            group asSet asSortedCollection: [:a :b |
                a key = b key ifTrue: [a value <= b value] ifFalse: [a key < b key]]])
            select: [:group | group size > 1]].
    super observe: nodes after: count copied: copied
!
propose: stream
    "Unlike fixed products, equal generator labels can span different
    numbers of choices. A copy replaces the entire target interval."
    [remaining > 0] whileTrue: [| group i j left right target donor candidate |
        remaining := remaining - 1.
        group := stream pick: groups.
        i := stream pick: (1 to: group size).
        j := stream pick: (1 to: group size - 1).
        j >= i ifTrue: [j := j + 1].
        left := group at: (i min: j).
        right := group at: (i max: j).
        (left key < left value and: [right key < right value and: [
            (constraints at: left key) = (constraints at: right key)]]) ifTrue: [
            right value <= left value
                ifTrue: [candidate := (source first: right key - 1), (source allButFirst: left key - 1)]
                ifFalse: [
                    stream word >> 63 = 1
                        ifTrue: [donor := left. target := right]
                        ifFalse: [donor := right. target := left].
                    candidate := (source first: target key - 1),
                        (source copyFrom: donor key to: donor value - 1),
                        (source allButFirst: target value - 1)].
            (seen includes: candidate) ifFalse: [^ candidate]]].
    ^ nil
! !
