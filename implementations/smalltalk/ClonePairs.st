"Two integer draws in a single child stream. The pass order follows
hegeldev/hegel and the Python port (LICENSE.hegel). Preserve the original
bounds in observations even when minimizing distances from an endpoint."
(AufhebenChildShrink << #AufhebenClonePairs
    slots: { #secondHigh. #changed. #checkpoint };
    package: 'Aufheben') install!

(AufhebenListElement << #AufhebenCloneElement
    package: 'Aufheben') install!

!AufhebenCloneElement methodsFor: 'integer minimization'!
lower: magnitude
    ^ (super lower: magnitude) or: [magnitude > 0 and: [super lower: magnitude negated]]
! !

!AufhebenClonePairs methodsFor: 'child observations'!
reduceTrace: events judge: predicate
    | fields bounds other final |
    trace := events. judge := predicate.
    fields := trace last at: 'choice_nodes'.
    depth := 0.
    [fields size = 1 and: [(fields first at: 'type') = 'clone']] whileTrue: [
        fields := fields first at: 'value'. depth := depth + 1].
    (depth > 0 and: [fields size = 2 and: [
        fields allSatisfy: [:node | (node at: 'type') = 'integer']]])
        ifFalse: [self error: 'Expected two integers in the same child'].
    bounds := fields first at: 'constraints'.
    other := fields last at: 'constraints'.
    minimum := bounds at: 'min_value'. maximum := bounds at: 'max_value'.
    (bounds = other or: [minimum = 0 and: [(other at: 'min_value') = 0]])
        ifFalse: [self error: 'Expected equal domains or two zero lower bounds'].
    origin := (0 max: minimum) min: maximum.
    direction := maximum negative ifTrue: [-1] ifFalse: [1].
    low := maximum negative ifTrue: [0] ifFalse: [minimum - origin].
    high := maximum negative ifTrue: [maximum - minimum] ifFalse: [maximum - origin].
    secondHigh := origin = 0 ifTrue: [other at: 'max_value'] ifFalse: [high].
    best := fields collect: [:node | direction * ((node at: 'value') - origin)].
    improvements := 0. checkpoint := best. changed := Set new.
    outcomes := Dictionary newFrom: {best -> 'fail'}.
    5 timesRepeat: [trace add: (self evaluate: best phase: 'unreported')].
    self visit: 0.
    final := self evaluate: best phase: 'final'.
    trace add: final.
    ^ Dictionary newFrom: {'status' -> 'fail'. 'draws' -> (final at: 'draws').
        'blob' -> (AufhebenBranchTape encodeNodes: (final at: 'choice_nodes'))}
!
evaluate: xs phase: phase
    | stream draws status |
    stream := AufhebenStream new.
    draws := xs collect: [:x | origin + (direction * x)].
    draws withIndexDo: [:x :i |
        stream recordInteger: x from: minimum
            to: ((i = 2 and: [origin = 0]) ifTrue: [secondHigh] ifFalse: [maximum])].
    status := draws size < 2 ifTrue: [#interrupted] ifFalse: [judge value: draws].
    ^ Dictionary newFrom: {'phase' -> phase. 'draws' -> draws. 'verdict' -> status asString.
        'choice_nodes' -> (phase = 'unreported' ifTrue: [nil]
            ifFalse: [self wrap: stream nodes level: depth])}
!
wrap: fields level: level
    | nodes spans |
    nodes := super wrap: fields level: level.
    level = depth ifTrue: [| child |
        child := nodes first.
        2 to: depth do: [:i | child := (child at: 'value') first].
        spans := (AufhebenStreams constraints: fields) at: 'spans'.
        fields size < 2 ifTrue: [
            spans := spans, (AufhebenStreams spansFor: 'integer' start: fields size size: 0)].
        (child at: 'constraints') at: 'spans' put: spans].
    ^ nodes
!
cut: xs
    | prefix |
    prefix := (xs notEmpty and: [xs first > high]) ifTrue: [{1 min: high}] ifFalse: [xs].
    trace add: ((self evaluate: prefix phase: 'shrink') at: 'accepted' put: false; yourself)
!
deletions
    self cut: #().
    self cut: {best second}.
    self cut: {best first}.
    7 timesRepeat: [self cut: #()].
    self cut: {best second}
! !

!AufhebenClonePairs methodsFor: 'candidates'!
element: i
    ^ best at: i
!
upper: i
    ^ i = 1 ifTrue: [high] ifFalse: [secondHigh]
!
replace: i with: x
    ^ self replace: i with: x mode: #reduce
!
replace: i with: x mode: mode
    ^ (best at: i) = x or: [self attempt: (best copy at: i put: x; yourself) mode: mode]
!
attempt: xs
    ^ self attempt: xs mode: #reduce
!
attempt: xs mode: mode
    | better event accepted status |
    (improvements >= 500 or: [(xs first between: low and: high) not or: [
        (xs last between: low and: secondHigh) not]]) ifTrue: [^ false].
    better := xs first = best first
        ifTrue: [(self rank: xs last) < (self rank: best last)]
        ifFalse: [(self rank: xs first) < (self rank: best first)].
    (better not and: [mode = #reduce]) ifTrue: [^ false].
    status := outcomes at: xs ifAbsent: [nil].
    (status isNil or: [mode = #continuation]) ifTrue: [
        event := self evaluate: xs phase: 'shrink'.
        status := event at: 'verdict'.
        outcomes at: xs put: status].
    accepted := better and: [status = 'fail'].
    event ifNotNil: [trace add: (event at: 'accepted' put: accepted; yourself)].
    accepted ifTrue: [
        best := xs. improvements := improvements + 1.
        xs withIndexDo: [:x :i | x ~= (checkpoint at: i) ifTrue: [changed add: i]]].
    ^ accepted
!
position: x
    | paired |
    paired := low negated min: high.
    ^ x abs <= paired ifTrue: [self rank: x] ifFalse: [x abs + paired]
!
atPosition: index
    | paired |
    paired := low negated min: high.
    ^ index <= (2 * paired)
        ifTrue: [index odd ifTrue: [index + 1 // 2] ifFalse: [(index // 2) negated]]
        ifFalse: [(low = 0 or: [high > low negated]) ifTrue: [index - paired] ifFalse: [paired - index]]
!
probe: i offset: delta from: anchor
    | index |
    index := (self position: anchor) + delta.
    (index between: 0 and: (self upper: i) - low) ifTrue: [
        self replace: i with: (self atPosition: index) mode: #probe]
! !

!AufhebenClonePairs methodsFor: 'passes'!
scalarPasses
    "Called by the inherited traversal at the innermost child."
    self repeatPasses: {
        [self duplicates]. [self trivial]. [self reorder]. [self deletions].
        [self attempt: #(0 0). self trivial].
        [1 to: 2 do: [:i | self replace: i with: 0.
            (best at: i) negative ifTrue: [self replace: i with: (best at: i) negated]]].
        [self binary]. [self bisect]. [self lowerOffset]. [self transfer].
        [self together]. [self bump]. [self shorten]. [self mutate]}
!
duplicates
    | before x sign |
    [best first = best last and: [best first ~= 0 and: [best ~= before]]] whileTrue: [
        before := best.
        self attempt: #(0 0).
        x := best first. sign := x negative ifTrue: [-1] ifFalse: [1].
        self search: [:k | | v | v := sign * (x abs >> k). self attempt: {v. v}].
        #(2 1) do: [:stride |
            best first ~= 0 ifTrue: [
                self search: [:k | | v | v := best first - (sign * k * stride). self attempt: {v. v}]]]]
!
trivial
    | previous |
    [previous ~= best] whileTrue: [
        previous := best. self replace: 1 with: 0. self replace: 2 with: 0]
!
reorder
    (self rank: best last) >= (self rank: best first) ifTrue: [^ self].
    best first <= secondHigh ifTrue: [^ self attempt: best reversed].
    "A moved value outside the destination domain draws the next legal
    choice. Both draw and primitive spans can try the same move."
    2 timesRepeat: [
        (self attempt: {best last. 1 min: secondHigh} mode: #continuation) ifTrue: [^ self]]
!
binary
    | previous |
    [previous ~= best] whileTrue: [
        previous := best.
        1 to: 2 do: [:i | AufhebenCloneElement new reduce: self at: i]]
!
bisect
    | previous |
    direction negative ifTrue: [^ self].
    [previous ~= best] whileTrue: [
        previous := best.
        1 to: 2 do: [:i | | a b mid |
            a := 0. b := best at: i.
            [b - a > 1] whileTrue: [
                mid := a + b // 2.
                (self replace: i with: mid) ifTrue: [b := mid] ifFalse: [a := mid]]]]
!
lowerOffset
    | base limit |
    (changed size = 2 and: [(best includes: 0) not]) ifFalse: [^ self].
    base := best. limit := base first abs min: base second abs.
    (low negative ifTrue: [#(1 -1)] ifFalse: [#(1)]) do: [:sign |
        self search: [:k | k <= limit and: [
            self attempt: (base collect: [:x | sign * (x - (k * x sign))])]]].
    changed removeAll. checkpoint := best
!
transfer
    | previous x sum a b mid v |
    [previous ~= best] whileTrue: [
        previous := best. x := best first. sum := best sum.
        (x = 0 or: [self attempt: {0. sum}]) ifTrue: [^ self].
        a := 0. b := x abs.
        [b - a > 1] whileTrue: [
            mid := a + b // 2. v := mid * x sign.
            (self attempt: {v. sum - v}) ifTrue: [b := mid] ifFalse: [a := mid]]]
!
together
    | x y |
    x := best first. y := best second.
    self search: [:k | k <= x abs and: [self attempt: {x - (k * x sign). y - (k * x sign)}]]
!
bump
    | x y index |
    x := best first. y := best last. index := self position: x.
    index = 0 ifTrue: [^ self].
    x negative ifTrue: [self attempt: {x negated. y negated}].
    self bumpTo: 0 from: y.
    index > 1 ifTrue: [self bumpTo: (self atPosition: index - 1) from: y]
!
bumpTo: a from: y
    | last |
    last := secondHigh - low.
    self attempt: {a. y}. self attempt: {a. 0}.
    #(1 2 4) do: [:step | | b |
        b := (self position: y) + step.
        (b <= last and: [self attempt: {a. self atPosition: b}]) ifTrue: [^ self]].
    #(1 2 4 8 16 32 64 128) do: [:k |
        k <= last ifTrue: [
            self attempt: {a. self atPosition: k - 1}.
            self attempt: {a. self atPosition: k}]].
    self attempt: {a. self atPosition: last}
!
shorten
    1 to: 2 do: [:i |
        self probe: i offset: 1 from: (best at: i).
        self replace: i with: (self atPosition: (self upper: i) - low) mode: #probe]
!
mutate
    best withIndexDo: [:anchor :i |
        1 to: 5 do: [:delta |
            self probe: i offset: delta from: anchor.
            self probe: i offset: delta negated from: anchor]]
! !
