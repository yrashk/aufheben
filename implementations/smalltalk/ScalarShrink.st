"Scalar reduction follows the integer passes in hegeldev/hegel (LICENSE.hegel).
Probe signed distances from the closest feasible value to zero. Preserve the
underlying choice independently of the value presented to the property."
(Object << #AufhebenScalarShrink
    slots: { #minimum. #maximum. #origin. #direction. #low. #high. #project. #judge.
        #trace. #best. #outcomes. #coarse. #improvements };
    package: 'Aufheben') install!

!AufhebenScalarShrink class methodsFor: 'checking'!
seed: seed cases: budget from: lo to: hi map: mapping judge: property suppressFilter: suppress
    ^ self new runSeed: seed cases: budget from: lo to: hi
        map: mapping judge: property suppressFilter: suppress
!
answer: request
    | p scale offset first last divisor |
    p := request at: 'program'.
    scale := (p at: 'kind') = 'affine' ifTrue: [p at: 'scale'] ifFalse: [1].
    offset := (p at: 'kind') = 'affine' ifTrue: [p at: 'offset'] ifFalse: [0].
    first := p at: 'fail_at'.
    last := p at: 'fail_through' ifAbsent: [nil].
    divisor := p at: 'multiple_of' ifAbsent: [1].
    ^ self seed: (request at: 'seed') cases: (request at: 'budget' ifAbsent: [32])
        from: (p at: 'lo') to: (p at: 'hi')
        map: [:x | x * scale + offset]
        judge: [:x |
            (((p at: 'even_only' ifAbsent: [false]) and: [x odd]) or: [(x rem: divisor) ~= 0])
                ifTrue: [#reject]
                ifFalse: [(x >= first and: [last isNil or: [x <= last]])
                    ifTrue: [#fail] ifFalse: [#pass]]]
        suppressFilter: (p at: 'suppress_filter' ifAbsent: [false])
! !

!AufhebenScalarShrink methodsFor: 'running'!
runSeed: seed cases: budget from: lo to: hi map: mapping judge: property suppressFilter: suppress
    | result choice |
    trace := OrderedCollection new.
    project := mapping. judge := property.
    result := Aufheben seed: seed cases: budget
        draw: [:stream | project value: (stream integerFrom: lo to: hi)]
        judge: judge suppressFilter: suppress
        observe: [:value :verdict :nodes |
            trace add: (self event: value nodes: nodes verdict: verdict phase: 'generate')].
    (result at: 'status') = 'fail' ifTrue: [
        choice := (trace last at: 'choice_nodes') first at: 'value'.
        result := self reduce: choice from: lo to: hi].
    ^ Dictionary newFrom: {'trace' -> trace asArray. 'result' -> result}
!
event: value nodes: nodes verdict: verdict phase: phase
    ^ Dictionary newFrom: {'phase' -> phase. 'draws' -> {value}.
        'choice_nodes' -> nodes. 'verdict' -> verdict asString}
!
evaluate: x phase: phase
    | stream value |
    stream := AufhebenStream new.
    value := project value: (stream recordInteger: origin + (direction * x)
        from: minimum to: maximum).
    ^ self event: value nodes: (phase = 'unreported' ifTrue: [nil] ifFalse: [stream nodes])
        verdict: (judge value: value) phase: phase
!
reduce: choice from: lo to: hi
    | final |
    minimum := lo. maximum := hi.
    origin := (0 max: lo) min: hi.
    direction := hi negative ifTrue: [-1] ifFalse: [1].
    low := hi negative ifTrue: [0] ifFalse: [lo - origin].
    high := hi negative ifTrue: [hi - lo] ifFalse: [hi - origin].
    best := direction * (choice - origin).
    coarse := lo = 0 and: [choice <= 10].
    improvements := 0.
    outcomes := Dictionary newFrom: {best -> 'fail'}.
    5 timesRepeat: [trace add: (self evaluate: best phase: 'unreported')].
    self schedule.
    final := self evaluate: best phase: 'final'.
    trace add: final.
    ^ Dictionary newFrom: {'status' -> 'fail'. 'draws' -> (final at: 'draws').
        'blob' -> (AufhebenIntegerTape encode: origin + (direction * best))}
! !

!AufhebenScalarShrink methodsFor: 'candidates'!
rank: x
    ^ 2 * x abs - (x > 0 ifTrue: [1] ifFalse: [0])
!
replace: x
    ^ self replace: x mode: #reduce
!
replace: x mode: mode
    | better accepted event status |
    x = best ifTrue: [^ true].
    ((x between: low and: high) and: [improvements < 500]) ifFalse: [^ false].
    better := (self rank: x) < (self rank: best).
    (mode = #reduce and: [better not]) ifTrue: [^ false].
    status := outcomes at: x ifAbsentPut: [
        event := self evaluate: x phase: 'shrink'.
        event at: 'verdict'].
    accepted := better and: [mode ~= #inspect and: [status = 'fail']].
    event ifNotNil: [
        "The branch probe for small nonnegative domains caches zero before adoption."
        event at: 'accepted' put: (accepted and: [(coarse and: [x = 0]) not]).
        trace add: event].
    accepted ifTrue: [best := x. improvements := improvements + 1].
    ^ accepted
!
probeOffset: delta from: anchor
    | paired index x |
    paired := low negated min: high.
    index := (anchor abs <= paired
        ifTrue: [self rank: anchor]
        ifFalse: [anchor abs + paired]) + delta.
    (index between: 0 and: high - low) ifFalse: [^ self].
    x := index <= (2 * paired)
        ifTrue: [index odd ifTrue: [index + 1 // 2] ifFalse: [(index // 2) negated]]
        ifFalse: [high > low negated ifTrue: [index - paired] ifFalse: [paired - index]].
    self replace: x mode: #probe
!
search: attempt
    | k a b mid |
    k := 1.
    [attempt value: k] whileTrue: [k := k < 5 ifTrue: [k + 1] ifFalse: [k * 2]].
    k > 5 ifTrue: [
        a := k // 2. b := k.
        [b - a > 1] whileTrue: [
            mid := a + b // 2.
            (attempt value: mid) ifTrue: [a := mid] ifFalse: [b := mid]]]
!
lower: magnitude
    ^ (self replace: magnitude) or: [magnitude > 0 and: [self replace: magnitude negated]]
! !

!AufhebenScalarShrink methodsFor: 'passes'!
factorsOf: n do: block
    | d remainder |
    d := 2. remainder := n.
    [d <= 1000 and: [d * d <= remainder]] whileTrue: [
        remainder \\ d = 0 ifTrue: [
            block value: d.
            [remainder \\ d = 0] whileTrue: [remainder := remainder // d]].
        d := d + 1].
    remainder > 1 ifTrue: [block value: remainder]
!
tryPower: radix
    | n power |
    n := best abs. power := radix.
    [power < n and: [n \\ power = 0]] whileTrue: [
        n \\ (power * radix) ~= 0 ifTrue: [^ self lower: power].
        power := power * radix]
!
minimize
    | base bits before keep step |
    self lower: 0. self lower: 1.
    base := best abs. bits := base highBit.
    self search: [:k | k < bits and: [self lower: base \\ (1 << (bits - k))]].
    base := best abs.
    base > 255 ifTrue: [
        self lower: base >> (base highBit - 8).
        self lower: (base bitAnd: 255)].
    [best ~= 0 and: [before ~= best abs]] whileTrue: [
        before := best abs.
        self search: [:k | self lower: before >> k].
        #(3 5 7 10) do: [:d | best abs >= d ifTrue: [self lower: best abs // d]].
        self factorsOf: best abs do: [:d | d > 7 ifTrue: [self lower: best abs // d]].
        self tryPower: 10. self tryPower: 2.
        #(2 1) do: [:stride |
            base := best abs.
            self search: [:k | base >= (k * stride) and: [self lower: base - (k * stride)]]]].
    base := best abs. bits := base highBit.
    keep := 2. step := 1.
    [bits > 8 and: [keep < bits]] whileTrue: [
        (self replace: (base >> (bits - keep)) * best sign) ifTrue: [^ self].
        (keep >= 8 and: [(keep bitAnd: keep - 1) = 0]) ifTrue: [step := keep // 2].
        keep := keep + step]
!
bisect
    | old a b mid |
    direction negative ifTrue: [^ self].
    [old ~= best] whileTrue: [
        old := best. a := 0. b := best.
        [b - a > 1] whileTrue: [
            mid := a + b // 2.
            (self replace: mid) ifTrue: [b := mid] ifFalse: [a := mid]]]
!
schedule
    | passes improved idle old |
    passes := {
        [self replace: 0].
        [best negative ifTrue: [self replace: best negated]].
        [ | previous | [previous ~= best] whileTrue: [previous := best. self minimize]].
        [self bisect].
        [self bisect. best ~= 0 ifTrue: [self replace: best - best sign mode: #inspect]].
        [self probeOffset: 1 from: best.
         self replace: (low negated >= high ifTrue: [low] ifFalse: [high]) mode: #probe].
        [ | anchor | anchor := best.
         1 to: 5 do: [:delta |
            self probeOffset: delta from: anchor.
            self probeOffset: delta negated from: anchor]]}.
    [
        improved := OrderedCollection new. idle := OrderedCollection new.
        passes do: [:pass |
            old := best. pass value.
            (old = best ifTrue: [idle] ifFalse: [improved]) add: pass].
        passes := improved, idle.
        improved notEmpty
    ] whileTrue
! !
