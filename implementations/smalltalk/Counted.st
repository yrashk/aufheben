"Draw a count and then that many integers. The count and its elements
are separate public draws. After a copy, the count may change both the
number of remaining draws and their domains."
(AufhebenListGeneration << #AufhebenCounted
    slots: { #trace. #high. #rng. #initial. #minimum. #bound. #known };
    package: 'Aufheben') install!

!AufhebenCounted class methodsFor: 'checking'!
upTo: maximum sized: sized
    ^ self program: (Dictionary newFrom: {'lo' -> 0. 'hi' -> maximum. 'sized' -> sized})
!
limitFor: count program: p
    ^ (p at: 'sized' ifAbsent: [false])
        ifTrue: [(p at: 'hi') // (count max: 1)]
        ifFalse: [p at: 'hi']
!
verdictFor: count program: p
    | start |
    (((p at: 'even_only' ifAbsent: [false]) and: [count odd]) or: [
        (count rem: (p at: 'multiple_of' ifAbsent: [1])) ~= 0]) ifTrue: [^ #reject].
    start := p at: 'fail_at' ifAbsent: [^ #pass].
    ^ (count between: start and: (p at: 'fail_through' ifAbsent: [count]))
        ifTrue: [#fail] ifFalse: [#pass]
!
answer: request
    | p trace result rng byTotal failure |
    p := request at: 'program'.
    byTotal := (p at: 'kind' ifAbsent: ['counted']) = 'counted-sum'.
    (byTotal and: [(p includesKey: 'fail_at') not or: [
        (p at: 'shrink' ifAbsent: [nil]) ~= false and: [
            (p at: 'shrink' ifAbsent: [nil]) ~= true or: [(#(0 1) includes: (p at: 'fail_at')) not]]]])
        ifTrue: [self error: 'Totals can shrink to zero or one'].
    trace := OrderedCollection new.
    result := Aufheben seed: (request at: 'seed') cases: (request at: 'budget' ifAbsent: [32])
        draw: (self program: p)
        judge: [:xs | self verdictFor: (byTotal
            ifTrue: [xs allButFirst inject: 0 into: [:sum :x | sum + x]]
            ifFalse: [xs first]) program: p]
        suppressFilter: (p at: 'suppress_filter' ifAbsent: [false])
        observe: [:xs :verdict :nodes |
            trace add: (Dictionary newFrom: {'phase' -> 'generate'. 'draws' -> xs.
                'choice_nodes' -> nodes. 'verdict' -> verdict asString})]
        onFailure: [:stream | rng := stream].
    rng ifNotNil: [(byTotal and: [(p at: 'shrink') not])
        ifTrue: [
            failure := trace last.
            4 timesRepeat: [trace add: (failure copy at: 'phase' put: 'unreported';
                at: 'choice_nodes' put: nil; yourself)].
            trace add: (failure copy at: 'phase' put: 'final'; yourself).
            result := Dictionary newFrom: {'status' -> 'fail'. 'draws' -> (failure at: 'draws').
                'blob' -> (AufhebenIntegerTape encodeAll: (failure at: 'draws'))}]
        ifFalse: [result := self new reduce: p history: trace stream: rng]].
    ^ Dictionary newFrom: {'trace' -> trace asArray. 'result' -> result}
! !

!AufhebenCounted methodsFor: 'drawing'!
value: stream
    | count lo hi |
    spans := OrderedDictionary new.
    count := self drawIntegerFrom: (shape at: 'lo') to: (shape at: 'hi') on: stream.
    count < 0 ifTrue: [self error: 'Negative count'].
    hi := self class limitFor: count program: shape.
    lo := (shape at: 'sized' ifAbsent: [false]) ifTrue: [0] ifFalse: [shape at: 'lo'].
    ^ {count}, ((1 to: count) collect: [:i | self drawIntegerFrom: lo to: hi on: stream])
! !

!AufhebenCounted methodsFor: 'minimization'!
reduce: p history: history stream: stream
    | best |
    shape := p. trace := history. rng := stream.
    initial := trace last at: 'draws'. high := shape at: 'hi'.
    minimum := (0 to: initial first) detect: [:k |
        (self class verdictFor: k program: shape) = #fail].
    ((shape at: 'lo') = 0 and: [minimum = 0 or: [high <= 10]])
        ifFalse: [self error: 'Unsupported counted predicate'].
    bound := self limit: minimum.
    5 timesRepeat: [trace add: (trace last copy at: 'phase' put: 'unreported';
        at: 'choice_nodes' put: nil; yourself)].
    minimum = 0 ifTrue: [self empty] ifFalse: [self nonempty].
    best := self minimumTape.
    self event: best phase: 'final' accepted: false.
    ^ Dictionary newFrom: {'status' -> 'fail'. 'draws' -> best.
        'blob' -> (AufhebenIntegerTape encodeAll: best)}
!
limit: count
    ^ self class limitFor: count program: shape
!
minimumTape
    ((shape at: 'kind' ifAbsent: ['counted']) = 'counted-sum' and: [minimum > 0]) ifTrue: [
        (minimum = 1 and: [initial second > 0]) ifFalse: [self error: 'Unsupported sum prefix'].
        ^ #(1 1) copy].
    ^ self zeros: minimum
!
zeros: count
    ^ (Array new: count + 1 withAll: 0) at: 1 put: count; yourself
!
event: xs phase: phase accepted: accepted
    | stream verdict event |
    stream := AufhebenStream new.
    stream recordInteger: xs first from: 0 to: high.
    xs allButFirstDo: [:x | stream recordInteger: x from: 0 to: (self limit: xs first)].
    verdict := xs size = (xs first + 1)
        ifTrue: [self class verdictFor: ((shape at: 'kind' ifAbsent: ['counted']) = 'counted-sum'
            ifTrue: [xs allButFirst inject: 0 into: [:sum :x | sum + x]]
            ifFalse: [xs first]) program: shape]
        ifFalse: [#interrupted].
    event := Dictionary newFrom: {'phase' -> phase. 'draws' -> xs.
        'choice_nodes' -> stream nodes. 'verdict' -> verdict asString}.
    phase = 'shrink' ifTrue: [event at: 'accepted' put: accepted].
    trace add: event
!
probe: prefix extra: allowance accepted: accept
    | child xs |
    xs := prefix.
    allowance > 0 ifTrue: [
        child := rng child.
        xs := prefix, ((1 to: (allowance min: prefix first + 1 - prefix size))
            collect: [:i | child sampleFrom: 0 to: (self limit: prefix first)])].
    self event: xs phase: 'shrink' accepted: accept.
    ^ xs
!
attempt: xs accepted: accepted
    (known includes: xs) ifFalse: [
        known add: xs.
        self probe: xs extra: 0 accepted: accepted]
!
empty
    | n best |
    n := initial first.
    (n between: 1 and: 10) ifTrue: [self probe: #(0) extra: 0 accepted: false].
    n > 10 ifTrue: [
        initial withIndexDo: [:x :i | (x between: 1 and: 10) ifTrue: [
            self probe: (initial copy at: i put: 0; yourself) extra: 0 accepted: false]].
        best := initial.
        (self unique: initial) do: [:x |
            (x > 0 and: [(initial occurrencesOf: x) > 1]) ifTrue: [
                x = n ifTrue: [^ self finishEmpty].
                best := best collect: [:v | v = x ifTrue: [0] ifFalse: [v]].
                self probe: best extra: 0 accepted: true]]].
    self finishEmpty
!
finishEmpty
    initial first > 10 ifTrue: [self probe: #(0) extra: 0 accepted: true].
    (initial first > 10 ifTrue: [2] ifFalse: [1]) timesRepeat: [
        high > 0 ifTrue: [(self unique: {1. high}) do: [:k |
            self probe: {k} extra: 16 accepted: false]].
        6 timesRepeat: [2 to: (high min: 6) - 1 do: [:k |
            k = initial first ifFalse: [self probe: {k} extra: 0 accepted: false]]]]
!
nonempty
    | a b shorter |
    self probe: #(0) extra: 0 accepted: false.
    a := initial second.
    minimum = 1 ifTrue: [
        initial first > 1 ifTrue: [self probe: {1. a} extra: 0 accepted: true].
        a > 0 ifTrue: [self probe: #(1 0) extra: 0 accepted: false].
        (a > 1 and: [self minimumTape second = 1]) ifTrue: [
            a = initial first ifFalse: [
                2 timesRepeat: [self probe: {a} extra: 0 accepted: false]].
            self probe: #(1 1) extra: 0 accepted: true].
        known := Set with: {1. a}.
        ^ self sweep].
    known := Set with: initial.
    1 to: minimum - 1 do: [:k |
        known add: (self probe: ({k}, (initial copyFrom: 2 to: k+1)) extra: 0 accepted: false).
        3 timesRepeat: [known add: (self probe: {k} extra: 16 accepted: false)]].
    initial first > minimum ifTrue: [
        known add: (self probe: ({minimum}, (initial copyFrom: 2 to: minimum+1)) extra: 0 accepted: true)].
    minimum > 2 ifTrue: [^ self many].
    b := initial third.
    a > 0 ifTrue: [self probe: {2. 0. b} extra: 0 accepted: false].
    b > 0 ifTrue: [self probe: {2. a. 0} extra: 0 accepted: false].
    shorter := [:x | x <= bound ifTrue: [self attempt: {1. x} accepted: false]].
    a = 2 ifTrue: [shorter value: 1].
    (a > 0 and: [b > 0]) ifTrue: [self probe: #(2 0 0) extra: 0 accepted: true].
    {0. 1. 2. 4. 3. 7. 8. bound} do: shorter.
    known := Set with: {2. a. 0} with: {2. 0. b}.
    self sweep
!
elements: values extra: extra
    2 to: minimum + 1 do: [:i | values do: [:x | | xs |
        xs := self zeros: minimum.
        xs at: i put: x.
        (known includes: xs) ifFalse: [
            known add: xs.
            self probe: xs extra: extra accepted: false]]]
!
sweep
    | changed base |
    base := self minimumTape second.
    changed := (initial copyFrom: 2 to: minimum + 1) anySatisfy: [:x | x ~= base].
    (changed ifTrue: [2] ifFalse: [1]) timesRepeat: [
        (self unique: {minimum+1. high}) do: [:k |
            (k between: minimum + 1 and: high) ifTrue: [
                self probe: (self minimumTape at: 1 put: k; yourself) extra: 16 accepted: false]].
        self elements: {(base + 1 min: bound). bound} extra: 16.
        6 timesRepeat: [
            1 to: 5 do: [:delta | | k |
                k := minimum + delta.
                k <= high ifTrue: [
                    (delta > 1 and: [k ~= high and: [k ~= initial first or: [changed]]]) ifTrue: [
                        self probe: (self minimumTape at: 1 put: k; yourself) extra: 0 accepted: false].
                    (self limit: k) ~= bound ifTrue: [
                        5 timesRepeat: [self probe: {k} extra: minimum accepted: false]]].
                k := minimum - delta.
                (minimum >= 3 and: [k > 0]) ifTrue: [
                    self attempt: (self zeros: k) accepted: false]].
            self elements: (base + 1 to: (base + 5 min: bound)) extra: 0]]
! !

!AufhebenCounted methodsFor: 'minimization'!
unique: xs
    | values |
    values := OrderedCollection new.
    xs do: [:x | (values includes: x) ifFalse: [values add: x]].
    ^ values
! !

!AufhebenCounted methodsFor: 'minimization'!
smallerCountsDo: block
    | k |
    k := minimum // 2.
    [k < minimum] whileTrue: [
        block value: k.
        k := (k + 1) max: (minimum + k) // 2]
!
many
    "Count-only shrink passes follow the Python port (LICENSE.hegel).
    Replay known tapes silently, retaining incomplete probes unless an
    earlier successful read already contains the entire prefix."
    | best before masked |
    best := {minimum}, (initial copyFrom: 2 to: minimum + 1).
    2 to: minimum + 1 do: [:i |
        self attempt: (best copy at: i put: 0; yourself) accepted: false].
    [
        before := best.
        (self unique: before) do: [:x |
            (x > 0 and: [(best occurrencesOf: x) > 1]) ifTrue: [
                x = minimum ifTrue: [
                    {minimum // 2. minimum - 2. minimum - 1} do: [:k |
                        self attempt: ((best first: k + 1) collect: [:v |
                            v = minimum ifTrue: [k] ifFalse: [v]]) accepted: false]].
                (best allButFirst occurrencesOf: x) > 1 ifTrue: [
                    best := {minimum}, (best allButFirst collect: [:v |
                        v = x ifTrue: [0] ifFalse: [v]]).
                    self attempt: best accepted: true]]].
        before = best
    ] whileFalse.
    2 to: minimum + 1 do: [:i |
        best := best copy at: i put: 0; yourself.
        self attempt: best accepted: true].
    (1 max: minimum - 8) to: minimum - 1 do: [:i | | xs |
        xs := (self zeros: minimum - 1) first: i + 1.
        (known anySatisfy: [:t | t size >= xs size and: [(t first: xs size) = xs]])
            ifFalse: [self attempt: xs accepted: false]].
    masked := minimum - (1 << (minimum highBit - 1)).
    {1. masked. minimum // 2. minimum // 3. minimum // 5. minimum // 7.
        minimum // 10. minimum - 2. minimum - 1} do: [:k |
            k > 0 ifTrue: [self attempt: (self zeros: k) accepted: false]].
    self smallerCountsDo: [:k | self attempt: (self zeros: k) accepted: false].
    1 to: (8 min: minimum) - 1 do: [:i |
        self smallerCountsDo: [:k |
            (i <= k and: [minimum - k <= bound]) ifTrue: [
                self attempt: ((self zeros: k) at: i + 1 put: minimum - k; yourself) accepted: false]]].
    1 to: (4 min: minimum) - 1 do: [:i |
        {2. 4. 3. 7. 8. bound} do: [:x |
            x <= bound ifTrue: [
                self attempt: ((self zeros: minimum - 1) at: i + 1 put: x; yourself) accepted: false]]].
    self sweep
! !
