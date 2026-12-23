"Clone semantics and span labels follow the pinned Python frontend and
libhegel. See LICENSE.hegel. The stream has its own generator state,
but inherits the parent's sampling parameters."
(AufhebenProduct << #AufhebenStreams package: 'Aufheben') install!
!AufhebenStream methodsFor: 'cloned streams'!
branch
    | child |
    child := self class new.
    simple ifFalse: [
        child initializeWords: ((1 to: 4) collect: [:i | self word]).
        child inheritedWeights: weights].
    self pendingChoice ifNotNil: [:choices |
        choices isArray ifFalse: [self error: 'Expected a child recording'].
        child productPrefix: choices].
    nodes add: (Dictionary newFrom: {'type' -> 'clone'. 'value' -> child. 'was_forced' -> false}).
    ^ child
!
inheritedWeights: vector
    weights := vector
!
finishBranches
    "Resolve the tree after all streams have finished, in creation order."
    nodes do: [:node |
        (node at: 'type') = 'clone' ifTrue: [
            | child |
            child := (node at: 'value') finishBranches.
            node at: 'value' put: child.
            node at: 'constraints' put: (AufhebenStreams constraints: child)]].
    ^ self nodes
! !

(AufhebenIntegerTape << #AufhebenBranchTape package: 'Aufheben') install!

!AufhebenBranchTape class methodsFor: 'binary recordings'!
encodeNodes: nodes
    | raw packed |
    raw := ByteArray streamContents: [:out | self write: nodes on: out].
    raw size <= 8192 ifTrue: [
        packed := AufhebenShortDeflate new compress: raw.
        (packed notNil and: [packed size < raw size])
            ifTrue: [^ (#[1], packed) base64Encoded]].
    ^ (#[0], raw) base64Encoded
!
write: nodes on: out
    out nextPutAll: (nodes size asByteArrayOfSize: 4) reversed.
    nodes do: [:node | | kind x width |
        kind := node at: 'type'.
        x := node at: 'value'.
        kind = 'clone'
            ifTrue: [out nextPut: 5. self write: x on: out]
            ifFalse: [kind = 'boolean'
                ifTrue: [out nextPut: 1; nextPut: x asBit]
                ifFalse: [
                    width := (x negative ifTrue: [-1 - x] ifFalse: [x]) highBit // 8 + 1.
                    out nextPut: 0; nextPut: 10; nextPutAll: (width asByteArrayOfSize: 4) reversed.
                    width timesRepeat: [out nextPut: (x bitAnd: 255). x := x >> 8]]]]
! !

!AufhebenBranchTape methodsFor: 'binary recordings'!
branches: blob
    bytes := self class payload: blob.
    cursor := 1.
    ^ self readLevel: 0
!
readLevel: depth
    | count |
    depth > 100 ifTrue: [self error: 'Too many chained children'].
    count := self length.
    count > (1 << 20) ifTrue: [self error: 'Too many choices'].
    ^ (1 to: count) collect: [:i | self nextAt: depth]
!
nextAt: depth
    | type |
    type := self byte.
    type = 5 ifTrue: [^ self readLevel: depth + 1].
    type = 0 ifTrue: [^ self integerRecord: true].
    type = 1 ifTrue: [^ self byte ~= 0].
    self skip: type depth: depth.
    ^ #unused
! !



!AufhebenStreams class methodsFor: 'child observations'!
spansFor: kind start: i size: n
    | labels |
    labels := kind = 'integer'
        ifTrue: [#('12151622342271564127' '4292566895643532246')]
        ifFalse: [#('11831254163728645249' '14264759746430117512')].
    ^ labels collect: [:id | {id. i. i + n. false}]
!
constraints: fields
    | spans |
    spans := OrderedCollection new.
    fields withIndexDo: [:node :index |
        (node at: 'type') = 'clone' ifFalse: [
            spans addAll: (self spansFor: (node at: 'type') start: index - 1 size: 1)]].
    ^ Dictionary newFrom: {'spans' -> spans asArray}
!
choices: nodes
    ^ nodes collect: [:node |
        (node at: 'type') = 'clone'
            ifTrue: [self choices: (node at: 'value')]
            ifFalse: [node at: 'value']]
!
program: p
    ^ self new initializeProgram: p
!
answer: request
    | op generator |
    op := request at: 'op' ifAbsent: ['run'].
    generator := self program: (request at: 'program').
    op = 'replay' ifTrue: [^ generator replay: (request at: 'blob')].
    op = 'run' ifFalse: [self error: 'Expected run or replay'].
    ^ generator runSeed: (request at: 'seed') cases: (request at: 'budget' ifAbsent: [32])
! !

!AufhebenStreams methodsFor: 'drawing'!
initializeProgram: p
    | rootIndex spans |
    shape := p.
    rootIndex := 0.
    spans := OrderedDictionary new.
    "Only the root's matching draw spans produce copies. Clones
    occupy a slot but contribute no such span to their parent."
    (shape at: 'steps') do: [:step |
        step second = 0 ifTrue: [
            rootIndex := rootIndex + 1.
            step first = 'clone' ifFalse: [
                (spans at: step first ifAbsentPut: [OrderedCollection new])
                    add: (rootIndex to: rootIndex)]]].
    groups := OrderedCollection new.
    spans valuesDo: [:set | set size > 1 ifTrue: [groups add: set; add: set]]
!
remember: nodes
    | values |
    values := self class choices: nodes.
    seen add: values.
    ^ values
!
value: root
    | streams draws depths |
    streams := OrderedCollection with: root.
    depths := OrderedCollection with: 0.
    draws := OrderedCollection new.
    (shape at: 'steps') do: [:step | | stream op index |
        op := step first.
        index := step second + 1.
        stream := streams at: index.
        op = 'clone'
            ifTrue: [
                (depths at: index) >= 100 ifTrue: [self error: 'Too many chained children'].
                depths add: (depths at: index) + 1.
                streams add: stream branch]
            ifFalse: [
                op = 'int'
                    ifTrue: [draws add: (stream integerFrom: (step at: 3 ifAbsent: [shape at: 'lo'])
                        to: (step at: 4 ifAbsent: [shape at: 'hi']))]
                    ifFalse: [
                        op = 'boolean' ifFalse: [self error: 'Unknown stream step'].
                        draws add: (stream boolean: 0.5)]]].
    root finishBranches.
    ^ draws asArray
!
verdict: draws
    | total |
    (shape includesKey: 'fail_at') ifFalse: [^ #pass].
    total := draws inject: 0 into: [:sum :x | sum + (x isInteger ifTrue: [x] ifFalse: [x asBit])].
    ^ (total between: (shape at: 'fail_at') and: (shape at: 'fail_through' ifAbsent: [total]))
        ifTrue: [#fail] ifFalse: [#pass]
!
replay: blob
    | root tape draws event |
    tape := AufhebenBranchTape new branches: blob.
    root := AufhebenStream new.
    root productPrefix: tape.
    draws := self value: root.
    (self matches: (self class choices: root nodes) against: tape)
        ifFalse: [self error: 'Invalid replay choices'].
    event := Dictionary newFrom: {'phase' -> 'final'. 'draws' -> draws.
        'verdict' -> (self verdict: draws) asString. 'choice_nodes' -> root nodes}.
    ^ Dictionary newFrom: {'event' -> event. 'blob' -> (AufhebenBranchTape encodeNodes: root nodes)}
!
matches: values against: tape
    values size > tape size ifTrue: [^ false].
    values withIndexDo: [:x :index | | recorded |
        recorded := tape at: index.
        (x isArray
            ifTrue: [recorded isArray and: [self matches: x against: recorded]]
            ifFalse: [x = recorded]) ifFalse: [^ false]].
    ^ true
! !

(AufhebenScalarShrink << #AufhebenChildShrink
    slots: { #depth };
    package: 'Aufheben') install!

!AufhebenChildShrink methodsFor: 'child choices'!
reduceTrace: events judge: predicate
    | fields bounds result |
    trace := events. judge := predicate. project := [:x | x].
    fields := trace last at: 'choice_nodes'.
    depth := 0.
    [fields size = 1 and: [(fields first at: 'type') = 'clone']] whileTrue: [
        fields := fields first at: 'value'.
        depth := depth + 1].
    (depth > 0 and: [fields size = 1 and: [(fields first at: 'type') = 'integer']])
        ifFalse: [self error: 'Expected one integer in a child stream'].
    bounds := fields first at: 'constraints'.
    result := self reduce: (fields first at: 'value') from: (bounds at: 'min_value')
        to: (bounds at: 'max_value').
    result at: 'blob' put: (AufhebenBranchTape encodeNodes: (trace last at: 'choice_nodes')).
    ^ result
!
wrap: fields level: level
    | children spans |
    children := fields.
    level to: 1 by: -1 do: [:i |
        spans := i = depth
            ifTrue: [AufhebenStreams spansFor: 'integer' start: 0 size: fields size]
            ifFalse: [#()].
        children := {Dictionary newFrom: {'type' -> 'clone'. 'value' -> children.
            'constraints' -> (Dictionary newFrom: {'spans' -> spans}). 'was_forced' -> false}}].
    ^ children
!
event: value nodes: nodes verdict: verdict phase: phase
    ^ super event: value nodes: (nodes ifNotNil: [self wrap: nodes level: depth])
        verdict: verdict phase: phase
!
emptyAt: level
    trace add: (Dictionary newFrom: {'phase' -> 'shrink'. 'verdict' -> 'interrupted'.
        'draws' -> #(). 'accepted' -> false. 'choice_nodes' -> (self wrap: #() level: level)})
!
deleteAt: level
    "One single deletion and eight chunk sizes all exhaust the child."
    level > 0 ifTrue: [9 timesRepeat: [self emptyAt: level]]
!
schedule
    coarse := false.
    self visit: 0
!
visit: level
    level = depth ifTrue: [^ self scalarPasses].
    self repeatPasses: {
        [self deleteAt: level].
        [self emptyAt: level + 1].
        [| previous | [previous ~= best] whileTrue: [previous := best. self visit: level + 1]]}
!
scalarPasses
    self repeatPasses: {
        [self replace: 0].
        [self deleteAt: depth].
        [best negative ifTrue: [self replace: best negated]].
        [| previous | [previous ~= best] whileTrue: [previous := best. self minimize]].
        [self bisect].
        [self bisect. best ~= 0 ifTrue: [self replace: best - best sign mode: #inspect]].
        [self probeOffset: 1 from: best.
         self replace: (low negated >= high ifTrue: [low] ifFalse: [high]) mode: #probe].
        [| anchor | anchor := best.
         1 to: 5 do: [:delta |
            self probeOffset: delta from: anchor.
            self probeOffset: delta negated from: anchor]]}
!
repeatPasses: initial
    | passes improved idle old |
    passes := initial.
    [
        improved := OrderedCollection new. idle := OrderedCollection new.
        passes do: [:pass |
            old := best. pass value.
            (old = best ifTrue: [idle] ifFalse: [improved]) add: pass].
        passes := improved, idle.
        improved notEmpty
    ] whileTrue
! !

!AufhebenStreams methodsFor: 'running'!
runSeed: seed cases: budget
    | trace result |
    trace := OrderedCollection new.
    result := Aufheben seed: seed cases: budget draw: self
        judge: [:draws | self verdict: draws] suppressFilter: false
        observe: [:draws :verdict :nodes |
            trace add: (Dictionary newFrom: {'phase' -> 'generate'. 'verdict' -> verdict asString.
                'draws' -> draws. 'choice_nodes' -> nodes})].
    (result at: 'status') = 'fail' ifTrue: [
        result := (shape at: 'shrink' ifAbsent: [false])
            ifTrue: [self shrinkHistory: trace]
            ifFalse: [self confirm: trace]].
    ^ Dictionary newFrom: {'trace' -> trace asArray. 'result' -> result}
!
confirm: trace
    | blob final |
    blob := AufhebenBranchTape encodeNodes: (trace last at: 'choice_nodes').
    4 timesRepeat: [
        trace add: (((self replay: blob) at: 'event')
            at: 'phase' put: 'unreported'; at: 'choice_nodes' put: nil; yourself)].
    final := (self replay: blob) at: 'event'.
    trace add: final.
    ^ Dictionary newFrom: {'status' -> 'fail'. 'draws' -> (final at: 'draws'). 'blob' -> blob}
! !

!Aufheben class methodsFor: 'recorded properties'!
recordSeed: seed cases: budget draw: generator check: property
    "Return the failing value and its original choices. Keep the ordinary
    check selector's first-failure convention, including nil for success."
    | failure |
    self seed: seed cases: budget
        draw: [:stream | | value |
            value := generator value: stream.
            stream finishBranches.
            value]
        judge: [:value | (property value: value) ifTrue: [#pass] ifFalse: [#fail]]
        suppressFilter: false
        observe: [:value :verdict :nodes |
            verdict = #fail ifTrue: [
                self validateRecording: nodes.
                failure := Dictionary newFrom: {
                    'value' -> value.
                    'blob' -> (AufhebenBranchTape encodeNodes: nodes)}]].
    ^ failure
!
validateRecording: nodes
    nodes do: [:node | | kind |
        kind := node at: 'type'.
        kind = 'clone'
            ifTrue: [self validateRecording: (node at: 'value')]
            ifFalse: [(#('integer' 'boolean') includes: kind)
                ifFalse: [self error: 'Expected integer or Boolean draws']]]
!
replay: blob draw: generator check: property
    "Reject a changed draw before calling the predicate. A changed predicate
    may pass, which is useful for testing the repair."
    | stream tape value nodes |
    tape := AufhebenBranchTape new branches: blob.
    stream := AufhebenStream new.
    stream productPrefix: tape.
    value := generator value: stream.
    nodes := stream finishBranches.
    self validateRecording: nodes.
    (AufhebenStreams new matches: (AufhebenStreams choices: nodes) against: tape)
        ifFalse: [self error: 'Incompatible recording'].
    ^ property value: value
! !
