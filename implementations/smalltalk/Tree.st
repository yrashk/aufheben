!AufhebenStream methodsFor: 'recursive draws'!
treeTarget: maximum
    | size product low value |
    value := self pendingChoice.
    value ifNil: [
        value := 2.
        simple ifFalse: [
            size := maximum - 1.
            product := self word * size.
            low := product bitAnd: 16rFFFFFFFFFFFFFFFF.
            value := value + (product >> 64).
            low > ((1 << 64) - size) ifTrue: [
                value := value + ((low + (self word * size >> 64)) >> 64)]]].
    (value isInteger and: [value between: 2 and: maximum])
        ifFalse: [value := 3 min: maximum].
    ^ self recordInteger: value from: 2 to: maximum
!
treeFinish: retry forced: forced
    | decision |
    decision := forced not and: [
        self pendingChoice
            ifNil: [simple not and: [retry]]
            ifNotNil: [:v | v ~~ false]].
    ^ self recordBoolean: decision probability: 0.5 forced: forced
! !

(AufhebenListGeneration << #AufhebenTree
    slots: { #depthLimit. #maximum. #leaves. #attempt. #target. #reprices. #stop };
    package: 'Aufheben') install!

!AufhebenTree methodsFor: 'growth'!
profile: tail
    "Full growth near the root, one interpolated level, then the tail."
    | lo hi boundary |
    depthLimit = 0 ifTrue: [^ {0. tail. 1.0}].
    lo := (1.0 - tail) / (1.0 - (tail * 2)).
    hi := (1.0 - 0.95) + (1.9 * lo).
    boundary := 0.
    [hi < target and: [boundary < depthLimit]] whileTrue: [
        lo := hi.
        hi := (1.0 - 0.95) + (1.9 * lo).
        boundary := boundary + 1].
    hi <= target ifTrue: [^ {boundary. 0.95. hi}].
    lo >= target ifTrue: [^ {boundary. tail. lo}].
    ^ {boundary. tail + ((0.95 - tail) * ((target - lo) / (hi - lo))). target}
!
probabilityAt: level
    | tail profile |
    level >= depthLimit ifTrue: [^ 0.0].
    tail := 1.0 / (3 + (2 * attempt)).
    target = 1 ifTrue: [^ tail].
    profile := self profile: tail.
    level < profile first ifTrue: [^ 0.95].
    ^ level = profile first ifTrue: [profile second] ifFalse: [tail]
!
subtree: level on: stream
    | branch probability |
    probability := self probabilityAt: level.
    branch := self span: #flag on: stream do: [stream collectionBoolean: probability].
    branch ifFalse: [
        leaves >= maximum ifTrue: [^ stop value].
        leaves := leaves + 1.
        ^ self drawIntegerFrom: (shape at: 'lo') to: (shape at: 'hi') on: stream].
    ^ self span: #pair on: stream do: [
        {self span: 'tree' on: stream do: [self subtree: level + 1 on: stream].
         self span: 'tree' on: stream do: [self subtree: level + 1 on: stream]}]
!
attemptOn: stream
    | result retry |
    stop := [^ nil].
    leaves := 0.
    result := self subtree: 0 on: stream.
    retry := leaves * 2 < target and: [target <= (2 * (self profile: 0.0) third)].
    (self span: #flag on: stream do: [stream treeFinish: retry forced: reprices >= 2])
        ifTrue: [reprices := reprices + 1. ^ nil].
    ^ result
!
drawBody: p on: stream
    | original result |
    maximum := p at: 'leaves'.
    depthLimit := p at: 'depth'.
    ((maximum between: 1 and: 16rFFFFFFFFFFFFFFFF) and: [depthLimit between: 0 and: 1024])
        ifFalse: [self error: 'Invalid tree limits'].
    original := 1.
    (maximum >= 2 and: [self span: #flag on: stream do: [stream collectionBoolean: 0.75]])
        ifTrue: [original := self span: #rawInteger on: stream do: [stream treeTarget: maximum]].
    reprices := 0.
    0 to: 8 do: [:i |
        attempt := i.
        target := (original >> i) max: 1.
        result := self attemptOn: stream.
        result ifNotNil: [^ result]].
    ^ #interrupted
! !
