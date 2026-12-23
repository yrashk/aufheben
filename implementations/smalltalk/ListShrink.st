"Integer list passes follow libhegel and the Python port (LICENSE.hegel).
Cache completed lists and interrupted prefixes separately. An interrupted
callback that consumes an identical partial tape can be observed again."
(Object << #AufhebenListShrink
    slots: { #minimum. #maximum. #high. #probability. #judge. #trace.
        #best. #changed. #checkpoint. #outcomes. #partials. #rng. #improvements };
    package: 'Aufheben') install!

(AufhebenScalarShrink << #AufhebenListElement
    slots: { #list. #index };
    package: 'Aufheben') install!

!AufhebenListElement methodsFor: 'integer minimization'!
reduce: owner at: position
    list := owner. index := position.
    best := list element: index.
    self minimize
!
replace: x
    | accepted |
    accepted := list replace: index with: x.
    best := list element: index.
    ^ accepted
!
lower: x
    (self replace: x) ifFalse: [^ false].
    list lowerOffset.
    best := list element: index.
    ^ true
! !

!AufhebenListShrink class methodsFor: 'checking'!
answer: request
    | p first last |
    p := request at: 'program'.
    first := p at: 'fail_at'. last := p at: 'fail_through' ifAbsent: [nil].
    ^ self new runSeed: (request at: 'seed') cases: (request at: 'budget' ifAbsent: [32])
        program: p check: [:values | | total |
            total := values inject: 0 into: [:sum :value | sum + value].
            total < first or: [last notNil and: [total > last]]]
!
seed: seed cases: budget pairUpTo: upper check: property
    ^ self new runSeed: seed cases: budget program: (Dictionary newFrom: {
        'kind' -> 'list'. 'lo' -> 0. 'hi' -> upper. 'minimum' -> 2. 'maximum' -> 2})
        check: property
!
seed: seed cases: budget upTo: upper maximum: count check: property
    ^ self new runSeed: seed cases: budget program: (Dictionary newFrom: {
        'kind' -> 'list'. 'lo' -> 0. 'hi' -> upper. 'minimum' -> 0. 'maximum' -> count})
        check: property
! !

!AufhebenListShrink methodsFor: 'running'!
runSeed: seed cases: budget program: p check: property
    | result |
    minimum := p at: 'minimum'. maximum := p at: 'maximum'. high := p at: 'hi'.
    ((p at: 'lo') = 0 and: [minimum >= 0 and: [(maximum > minimum or: [self fixedPair]) and: [high > 0]]])
        ifFalse: [self error: 'Expected a variable list or pair of nonnegative integers'].
    probability := 1.0 - (1.0 / (2 + ((minimum max: 5) min: (maximum - minimum) / 2.0))).
    judge := [:xs | (property value: xs) ifTrue: [#pass] ifFalse: [#fail]].
    trace := OrderedCollection new.
    result := Aufheben seed: seed cases: budget draw: (AufhebenListGeneration program: p)
        judge: judge suppressFilter: false
        observe: [:xs :verdict :nodes |
            trace add: (self event: xs nodes: nodes verdict: verdict phase: 'generate')]
        onFailure: [:stream | rng := stream].
    (result at: 'status') = 'fail' ifTrue: [result := self reduce: (result at: 'counterexample')].
    ^ Dictionary newFrom: {'trace' -> trace asArray. 'result' -> result}
!
event: values nodes: nodes verdict: verdict phase: phase
    ^ Dictionary newFrom: {'phase' -> phase. 'draws' -> {values}.
        'choice_nodes' -> nodes. 'verdict' -> verdict asString}
!
fixedPair
    ^ minimum = 2 and: [maximum = 2]
!
nodes: values
    | stream |
    stream := AufhebenStream new.
    self fixedPair ifTrue: [
        values do: [:x | stream recordInteger: x from: 0 to: high].
        ^ stream nodes].
    values withIndexDo: [:x :i |
        stream recordBoolean: true probability: probability forced: i <= minimum.
        stream recordInteger: x from: 0 to: high].
    stream recordBoolean: false probability: probability forced: values size = maximum.
    ^ stream nodes
!
tape: values
    | tape |
    tape := Array new: values size * 2 + 1 withAll: true.
    values withIndexDo: [:x :i | tape at: i * 2 put: x].
    tape at: tape size put: false.
    ^ tape
!
reduce: values
    best := values. checkpoint := best. changed := Set new.
    outcomes := Dictionary newFrom: {best -> #fail}.
    partials := Set new. improvements := 0.
    5 timesRepeat: [trace add: (self event: values nodes: nil verdict: (judge value: values) phase: 'unreported')].
    best withIndexDo: [:x :i | x <= 10 ifTrue: [self replace: i with: 0 mode: #inspect]].
    self fixedPair ifTrue: [self attempt: #(0 0)].
    self schedule.
    trace add: (self event: best nodes: (self nodes: best) verdict: (judge value: best) phase: 'final').
    ^ Dictionary newFrom: {'status' -> 'fail'. 'draws' -> {best}.
        'blob' -> (AufhebenIntegerTape encodeAll: best withMarkers: self fixedPair not)}
! !

!AufhebenListShrink methodsFor: 'candidates'!
better: values
    values size = best size ifFalse: [^ values size < best size].
    values withIndexDo: [:x :i | x = (best at: i) ifFalse: [^ x < (best at: i)]].
    ^ false
!
attempt: values
    ^ self attempt: values mode: #reduce
!
attempt: values mode: mode
    | better fresh verdict accepted event |
    (values size < minimum or: [improvements >= 500]) ifTrue: [^ false].
    better := self better: values.
    (better not and: [mode = #reduce]) ifTrue: [^ false].
    fresh := mode = #continuation or: [(outcomes includesKey: values) not].
    fresh ifTrue: [outcomes at: values put: (judge value: values)].
    verdict := outcomes at: values.
    accepted := better and: [mode ~= #inspect and: [verdict = #fail]].
    fresh ifTrue: [
        mode = #probe ifTrue: [rng child].
        event := self event: values nodes: (self nodes: values) verdict: verdict phase: 'shrink'.
        event at: 'accepted' put: accepted.
        trace add: event].
    accepted ifTrue: [
        best := values. improvements := improvements + 1.
        best size = checkpoint size
            ifTrue: [best withIndexDo: [:x :i | x ~= (checkpoint at: i) ifTrue: [changed add: i]]]
            ifFalse: [changed removeAll]].
    ^ accepted
!
element: index
    ^ best at: index
!
replace: i with: x
    ^ self replace: i with: x mode: #reduce
!
replace: i with: x mode: mode
    ^ (best at: i) = x or: [(x between: 0 and: high) and: [
        self attempt: (best copy at: i put: x; yourself) mode: mode]]
!
replace: i with: x and: j with: y
    ^ self attempt: (best copy at: i put: x; at: j put: y; yourself)
!
interrupted: values pending: pending probe: probe
    | prefix nodes |
    improvements >= 500 ifTrue: [^ self].
    prefix := (self tape: values) allButLast.
    pending ifTrue: [prefix := prefix, #(true)].
    probe ifFalse: [
        (partials anySatisfy: [:path | path size > prefix size and: [path beginsWith: prefix]])
            ifTrue: [^ self]].
    partials add: prefix.
    (probe not and: [outcomes keys anySatisfy: [:xs | (self tape: xs) beginsWith: prefix]])
        ifTrue: [^ self].
    nodes := (self nodes: values) allButLast.
    pending ifTrue: [
        nodes := nodes, {(Dictionary newFrom: {'type' -> 'boolean'.
            'constraints' -> (Dictionary newFrom: {'p' -> probability}).
            'value' -> true. 'was_forced' -> (values size < minimum)})}].
    trace add: (Dictionary newFrom: {'phase' -> 'shrink'. 'draws' -> #().
        'choice_nodes' -> nodes. 'verdict' -> 'interrupted'. 'accepted' -> false})
!
raw: slots
    | xs |
    xs := OrderedCollection new.
    slots withIndexDo: [:x :i |
        i even ifTrue: [xs add: (x isInteger ifTrue: [x] ifFalse: [x asBit])]
        ifFalse: [((x == false or: [x = 0]) and: [xs size >= minimum])
            ifTrue: [^ self attempt: xs asArray]]].
    self interrupted: xs asArray pending: slots size odd probe: false
! !

!AufhebenListShrink methodsFor: 'passes'!
schedule
    | passes shorter improved idle old |
    passes := self fixedPair
        ifTrue: [#(duplicates zeroElements reorder fixedProbes binary bisect lowerOffset transfer lowerTogether neighbors)]
        ifFalse: [#(deleteSpans duplicates simplify reorder chunks binary bisect lowerOffset transfer lowerTogether neighbors)].
    [
        shorter := OrderedCollection new. improved := OrderedCollection new. idle := OrderedCollection new.
        passes do: [:pass |
            old := best. self perform: pass.
            best size < old size
                ifTrue: [shorter add: pass]
                ifFalse: [(old = best ifTrue: [idle] ifFalse: [improved]) add: pass]].
        passes := shorter, improved, idle.
        shorter notEmpty or: [improved notEmpty]
    ] whileTrue
!
deleteSpans
    | old k previous |
    [old ~= best] whileTrue: [
        old := best. k := 0. previous := nil.
        [k < (best size * 2)] whileTrue: [| shorter |
            shorter := best copyWithoutIndex: k // 2 + 1.
            (best size = minimum and: [previous ~= (k // 2)])
                ifTrue: [previous := k // 2. self raw: (self tape: shorter)]
                ifFalse: [self attempt: shorter].
            k := k + 1]]
!
search: block
    AufhebenScalarShrink new search: block
!
reduceGroup: indexes
    | group value |
    group := [:x | x >= 0 and: [| xs |
        xs := best copy. indexes do: [:i | xs at: i put: x]. self attempt: xs]].
    group value: 0.
    value := best at: indexes first.
    self search: [:k | group value: value >> k].
    #(2 1) do: [:stride |
        (best at: indexes first) ~= 0 ifTrue: [
            self search: [:k | group value: (best at: indexes first) - (k * stride)]]]
!
duplicates
    | old |
    best size <= 1 ifTrue: [^ self].
    minimum = 0 ifTrue: [self attempt: #()].
    [old ~= best] whileTrue: [
        old := best.
        (old asOrderedCollection removeDuplicates; yourself) do: [:x | | indexes |
            indexes := (1 to: old size) select: [:i | (old at: i) = x].
            (x ~= 0 and: [indexes size > 1]) ifTrue: [
                self reduceGroup: indexes.
                (indexes size between: 3 and: 8) ifTrue: [
                    indexes do: [:skip |
                        (indexes allSatisfy: [:i | (best at: i) = x]) ifTrue: [
                            self reduceGroup: (indexes copyWithout: skip)]]]]]]
!
simplify
    | old |
    minimum > 0 ifTrue: [self attempt: (Array new: minimum withAll: 0)].
    [old ~= best] whileTrue: [old := best. self zeroElements]
!
zeroElements
    1 to: best size do: [:i | self replace: i with: 0]
!
fixedProbes
    "No continuation bits separate the two choices. Deleting the first
    leaves one choice. A completed path predicts that prefix, but two
    attempts at the same exhausted tape both reach the callback."
    self zeroElements.
    (improvements >= 500 or: [outcomes keys anySatisfy: [:xs | xs first = best last]])
        ifTrue: [^ self].
    2 timesRepeat: [
        trace add: (Dictionary newFrom: {'phase' -> 'shrink'. 'draws' -> #().
            'choice_nodes' -> (self nodes: {best last}).
            'verdict' -> 'interrupted'. 'accepted' -> false})]
!
reorder
    best size > 1 ifTrue: [self attempt: best sorted]
!
binary
    | old |
    [old ~= best] whileTrue: [
        old := best.
        1 to: best size do: [:i | AufhebenListElement new reduce: self at: i]]
!
bisect
    | old |
    [old ~= best] whileTrue: [
        old := best.
        1 to: best size do: [:i | | a b mid |
            a := 0. b := best at: i.
            [b - a > 1] whileTrue: [
                mid := a + b // 2.
                (self replace: i with: mid) ifTrue: [b := mid] ifFalse: [a := mid]]]]
!
lowerOffset
    | active base limit |
    active := changed select: [:i | (best at: i) ~= 0].
    active size <= 1 ifTrue: [^ self].
    base := best. limit := (active collect: [:i | base at: i]) min.
    self search: [:k | k <= limit and: [| xs |
        xs := base copy. active do: [:i | xs at: i put: (base at: i) - k].
        self attempt: xs]].
    changed removeAll. checkpoint := best
! !

!AufhebenListShrink methodsFor: 'deleting tape slots'!
repeatCuts
    | cuts ns |
    cuts := Set new. ns := self nodes: best.
    4 to: 1 by: -1 do: [:width | | previous |
        previous := Dictionary new.
        1 to: ns size - width + 1 do: [:i | | key j |
            key := (ns copyFrom: i to: i + width - 1) collect: [:node | node at: 'value'].
            j := previous at: key ifAbsent: [nil].
            (j notNil and: [i - j >= 2 and: [
                (ns copyFrom: j to: j + width - 1) = (ns copyFrom: i to: i + width - 1)]])
                ifTrue: [cuts add: j -> i].
            previous at: key put: i]].
    ^ cuts asArray sorted: [:a :b | a key = b key
        ifTrue: [a value > b value] ifFalse: [a key > b key]]
!
chunks
    | slots n k i |
    slots := self tape: best. n := slots size.
    (5 min: n - 1) to: 1 by: -1 do: [:width |
        0 to: n - width do: [:pos |
            self raw: (slots first: pos), (slots allButFirst: pos + width)]].
    (8 min: n - 1) to: 1 by: -1 do: [:width |
        n - width - 1 to: 0 by: -1 do: [:pos | | shorter x |
            shorter := (slots first: pos), (slots allButFirst: pos + width).
            self raw: shorter.
            (pos > 0 and: [(x := slots at: pos) ~= 0]) ifTrue: [
                shorter at: pos put: (x == true ifTrue: [false] ifFalse: [x - 1]).
                self raw: shorter]]].
    self repeatCuts do: [:cut |
        slots := self tape: best.
        cut value <= (slots size + 1) ifTrue: [
            self raw: (slots first: cut key - 1), (slots allButFirst: cut value - 1)]].
    slots := self tape: best. k := slots size.
    [k > 0] whileTrue: [
        i := 0.
        [i + k <= slots size] whileTrue: [| v |
            v := slots at: i + 1.
            (v == false or: [v = 0])
                ifTrue: [i := i + 1]
                ifFalse: [
                    (((0 to: minimum - 1) noneSatisfy: [:j | (2 * j) between: i and: i + k - 1])
                        and: [i + k < slots size or: [best size < maximum]]) ifTrue: [| modified |
                            modified := slots copy.
                            i + 1 to: i + k do: [:p | modified at: p put: (p odd ifTrue: [false] ifFalse: [0])].
                            self raw: modified].
                    i := i + k]].
        k := k // 2]
! !

!AufhebenListShrink methodsFor: 'coordinated changes'!
transfer
    | old n |
    n := best size.
    [old ~= best] whileTrue: [
        old := best.
        1 to: ((n min: 8) - 1) do: [:gap |
            n - gap to: 1 by: -1 do: [:i | | j total left right mid |
                j := i + gap. total := (best at: i) + (best at: j).
                left := 0. right := best at: i.
                (total <= high and: [self replace: i with: 0 and: j with: total]) ifFalse: [
                    [right - left > 1] whileTrue: [
                        mid := left + right // 2.
                        (total - mid <= high and: [self replace: i with: mid and: j with: total - mid])
                            ifTrue: [right := mid] ifFalse: [left := mid]]]]]]
!
targets: x
    ^ x <= 1 ifTrue: [#(0)] ifFalse: [{0. x - 1}]
!
openEnd: values
    3 timesRepeat: [self interrupted: values pending: true probe: false]
!
lowerTogether
    best isEmpty ifTrue: [^ self].
    (best size > 1 and: [best sum > high]) ifTrue: [^ self coordinated].
    self fixedPair ifTrue: [^ self].
    (best size > 1 and: [best size < maximum]) ifTrue: [self attempt: best allButLast].
    1 to: best size - 1 do: [:k |
        k <= best size ifTrue: [self attempt: (best first: k)]].
    (self targets: best last) do: [:v | | lowered |
        lowered := best allButLast, {v}.
        self attempt: lowered.
        best size < maximum ifTrue: [self openEnd: lowered]]
!
coordinated
    | n |
    n := best size.
    1 to: n do: [:i |
        i + 1 to: (n min: i + 3) do: [:j | | a b |
            a := best at: i. b := best at: j.
            self search: [:k | k <= (a min: b) and: [self replace: i with: a - k and: j with: b - k]]]].
    self fixedPair ifTrue: [| a b |
        a := best first. b := best last.
        (self targets: a) do: [:v | v < a ifTrue: [
            self replace: 1 with: v.
            self bumpAfter: 1 replacing: v from: b]].
        ^ self].
    (n < maximum and: [self attempt: best allButLast]) ifTrue: [^ self].
    1 to: n do: [:i | | a |
        (self attempt: (best first: i - 1)) ifTrue: [^ self].
        a := best at: i.
        (self targets: a) do: [:v | v < a ifTrue: [| prefix |
            self replace: i with: v.
            prefix := (best first: i - 1), {v}.
            ((self attempt: prefix) and: [best size < n]) ifTrue: [^ self].
            (i = n and: [n < maximum]) ifTrue: [self openEnd: prefix]]]].
    1 to: n - 1 do: [:i | | a b |
        a := best at: i. b := best at: i + 1.
        (self targets: a) do: [:v | v < a ifTrue: [
            self bumpAfter: i replacing: v from: b]]].
    1 to: n - 2 do: [:i |
        (self targets: (best at: i)) do: [:v |
            (v < (best at: i) and: [self attempt: (best first: i - 1), {v. best at: i + 1}])
                ifTrue: [^ self]]].
    n < maximum ifTrue: [
        (self targets: (best at: n - 1)) do: [:v |
            self openEnd: (best first: n - 2), {v. best last}]]
!
bumpAfter: i replacing: v from: b
    | power |
    #(1 2 4) do: [:bump |
        (b + bump <= high and: [self replace: i with: v and: i + 1 with: b + bump]) ifTrue: [^ self]].
    power := 1.
    [power <= (128 min: high)] whileTrue: [
        self replace: i with: v and: i + 1 with: power - 1.
        self replace: i with: v and: i + 1 with: power.
        power := power * 2].
    self replace: i with: v and: i + 1 with: high
!
neighbors
    1 to: best size do: [:i |
        self replace: i with: (best at: i) + 1 mode: #probe.
        self replace: i with: high mode: #probe].
    (best notEmpty and: [best size < maximum]) ifTrue: [self extend].
    1 to: best size do: [:i |
        1 to: 5 do: [:delta |
            self replace: i with: (best at: i) + delta mode: #inspect.
            self replace: i with: (best at: i) - delta mode: #inspect]]
!
extend
    | child extended |
    child := rng child. extended := best.
    [
        extended := extended, {child integerFrom: 0 to: high}.
        (extended size = maximum or: [(child listContinuation: probability) not])
            ifTrue: [^ self attempt: extended mode: #continuation].
        extended size >= (best size + 8)
            ifTrue: [^ self interrupted: extended pending: true probe: true]
    ] repeat
! !
