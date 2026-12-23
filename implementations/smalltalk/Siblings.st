"Two sibling streams, one bounded integer each. Choice order follows
creation while callback order follows the steps that consume them.
Adapted from the Python sibling reducer (LICENSE.hegel)."
(Object << #AufhebenSiblings
    slots: { #trace. #best. #bounds. #order. #outcomes. #judge };
    package: 'Aufheben') install!

(AufhebenChildShrink << #AufhebenSiblingSearch
    slots: { #parent. #slot };
    package: 'Aufheben') install!

!AufhebenSiblingSearch methodsFor: 'one sibling'!
minimize: value at: index parent: owner bounds: domain trace: events cache: known
    parent := owner. slot := index. depth := 1.
    trace := events. coarse := false. improvements := 0.
    minimum := domain at: 'min_value'.
    maximum := domain at: 'max_value'.
    origin := (0 max: minimum) min: maximum.
    direction := maximum negative ifTrue: [-1] ifFalse: [1].
    low := maximum negative ifTrue: [0] ifFalse: [minimum - origin].
    high := maximum negative ifTrue: [maximum - minimum] ifFalse: [maximum - origin].
    best := direction * (value - origin).
    "Project the parent's cache onto this axis. A dry run on a
    previously completed pair must not add another callback."
    outcomes := Dictionary new.
    known keysAndValuesDo: [:x :status |
        outcomes at: direction * (x - origin) put: status].
    self scalarPasses.
    ^ origin + (direction * best)
!
evaluate: x phase: phase
    ^ parent probe: origin + (direction * x) at: slot
!
emptyAt: level
    trace add: ((parent probe: nil at: slot) at: 'accepted' put: false; yourself)
! !

!AufhebenSiblings methodsFor: 'candidates'!
probe: value at: index
    | pair event |
    pair := best copy.
    pair at: index put: value.
    event := self event: pair phase: 'shrink'.
    value ifNotNil: [outcomes at: pair put: (event at: 'verdict')].
    ^ event
!
event: pair phase: phase
    | root streams draws status missing choices |
    root := AufhebenStream new.
    streams := pair collect: [:x | root branch].
    draws := OrderedCollection new.
    "Allocation precedes the first draw. An absent second stream
    consumes no values, even if the first one has a usable integer."
    pair size = 2 ifTrue: [
        order do: [:i |
            missing ifNil: [
                (pair at: i)
                    ifNil: [missing := i]
                    ifNotNil: [:x | | domain |
                        domain := bounds at: i.
                        draws add: ((streams at: i) recordInteger: x
                            from: (domain at: 'min_value') to: (domain at: 'max_value'))]]]].
    choices := root finishBranches.
    missing ifNotNil: [
        ((choices at: missing) at: 'constraints') at: 'spans'
            put: (AufhebenStreams spansFor: 'integer' start: 0 size: 0)].
    status := draws size = 2
        ifTrue: [judge value: draws asArray]
        ifFalse: [#interrupted].
    ^ Dictionary newFrom: {'phase' -> phase. 'draws' -> draws asArray. 'verdict' -> status asString.
        'choice_nodes' -> (phase = 'unreported' ifTrue: [nil] ifFalse: [choices])}
!
interrupt: pair
    trace add: ((self event: pair phase: 'shrink') at: 'accepted' put: false; yourself)
!
donorPrefix
    | low high source target |
    low := bounds first at: 'min_value'.
    high := bounds first at: 'max_value'.
    (best second between: low and: high) ifTrue: [^ best second].
    source := (0 max: (bounds second at: 'min_value')) min: (bounds second at: 'max_value').
    target := (0 max: low) min: high.
    best second = source ifTrue: [^ target].
    ^ target < high ifTrue: [target + 1] ifFalse: [low max: target - 1]
!
structural: first
    | prefix |
    prefix := first ifTrue: [self donorPrefix] ifFalse: [best second].
    (outcomes keys anySatisfy: [:pair | pair first = prefix])
        ifFalse: [2 timesRepeat: [self interrupt: {best second}]].
    best first = best second ifTrue: [self interrupt: #(nil nil)].
    self interrupt: #(nil nil).
    self interrupt: {nil. best second}.
    self interrupt: {best first. nil}
!
descend
    1 to: 2 do: [:i | | known other x |
        other := 3 - i.
        known := Dictionary new.
        outcomes keysAndValuesDo: [:pair :verdict |
            (pair at: other) = (best at: other)
                ifTrue: [known at: (pair at: i) put: verdict]].
        x := AufhebenSiblingSearch new minimize: (best at: i) at: i parent: self
            bounds: (bounds at: i) trace: trace cache: known.
        best := best copy.
        best at: i put: x]
! !

!AufhebenSiblings methodsFor: 'checking'!
reduceTrace: events program: program judge: predicate
    | initial original previous leaf final steps |
    trace := events. judge := predicate.
    steps := program at: 'steps'.
    order := (steps select: [:step | step first = 'int']) collect: [:step | step second].
    (steps size = 4 and: [(steps first: 2) = #(('clone' 0) ('clone' 0))
        and: [order sorted = #(1 2)]]) ifFalse: [self error: 'Expected one integer per sibling'].
    initial := trace last at: 'choice_nodes'.
    leaf := initial collect: [:node | (node at: 'value') first].
    bounds := leaf collect: [:node | node at: 'constraints'].
    best := leaf collect: [:node | node at: 'value'].
    outcomes := Dictionary newFrom: {best -> 'fail'}.
    5 timesRepeat: [trace add: (self event: best phase: 'unreported')].
    self structural: true.
    original := best.
    [previous ~= best] whileTrue: [previous := best. self descend].
    best ~= original ifTrue: [self descend. self structural: false].
    final := self event: best phase: 'final'.
    trace add: final.
    ^ Dictionary newFrom: {'status' -> 'fail'. 'draws' -> (final at: 'draws').
        'blob' -> (AufhebenBranchTape encodeNodes: (final at: 'choice_nodes'))}
! !
