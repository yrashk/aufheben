(Object << #AufhebenStream
    slots: { #a. #b. #c. #d. #weights. #simple. #nodes. #productPrefix };
    classSlots: { #specialPool. #diffusePool };
    package: 'Aufheben') install!

!AufhebenStream class methodsFor: 'instance creation'!
seed: seed
    | mix |
    (seed isInteger and: [seed between: 0 and: 16rFFFFFFFFFFFFFFFF])
        ifFalse: [self error: 'Expected an unsigned 64-bit seed'].
    mix := [:i | | x |
        x := (seed + (i * 16r9E3779B97F4A7C15)) bitAnd: 16rFFFFFFFFFFFFFFFF.
        x := ((x bitXor: x >> 30) * 16rBF58476D1CE4E5B9) bitAnd: 16rFFFFFFFFFFFFFFFF.
        x := ((x bitXor: x >> 27) * 16r94D049BB133111EB) bitAnd: 16rFFFFFFFFFFFFFFFF.
        x bitXor: x >> 31].
    ^ self new initializeWords: ((1 to: 4) collect: mix)
! !

!AufhebenStream methodsFor: 'stream'!
initialize
    super initialize.
    simple := true.
    nodes := OrderedCollection new
!
initializeWords: words
    a := words first. b := words second. c := words third. d := words fourth.
    simple := false
!
rotate: x by: n
    ^ ((x << n) bitOr: (x >> (64 - n))) bitAnd: 16rFFFFFFFFFFFFFFFF
!
word
    | output t |
    output := (a + (self rotate: (a + d bitAnd: 16rFFFFFFFFFFFFFFFF) by: 23))
        bitAnd: 16rFFFFFFFFFFFFFFFF.
    t := b << 17 bitAnd: 16rFFFFFFFFFFFFFFFF.
    c := c bitXor: a. d := d bitXor: b.
    b := b bitXor: c. a := a bitXor: d.
    c := c bitXor: t. d := self rotate: d by: 45.
    ^ output
!
unit
    ^ self word >> 11 / 9007199254740992.0
!
child
    ^ (self class new initializeWords: ((1 to: 4) collect: [:i | self word]))
        parameters
!
parameters
    | sum |
    weights := #(0.08 0.8 0.12 2.2) collect: [:shape | self gamma: shape].
    sum := weights sum.
    weights := weights collect: [:x | x / sum].
    "Boolean and integer cases also consume the float parameters."
    9 timesRepeat: [self gamma: 0.25].
    5 timesRepeat: [self gamma: 0.125].
    2 timesRepeat: [self gamma: 0.25].
    self gamma: 4.0
!
gamma: shape
    | delta factor x t v u |
    shape < 1 ifTrue: [
        ^ (self gamma: shape + 1) * (self unit raisedTo: 1.0 / shape)].
    delta := shape - (1.0 / 3).
    factor := 1.0 / (9 * delta) sqrt.
    [true] whileTrue: [
        x := (-2 * (1 - self unit) ln) sqrt * (2 * Float pi * self unit) cos.
        t := 1 + (factor * x).
        t > 0 ifTrue: [
            v := t * t * t.
            u := self unit.
            ((u < (1 - (0.0331 * x * x * x * x))) or: [
                u = 0 or: [u ln < ((0.5 * x * x) + (delta * (1 - v + v ln))) ]])
                ifTrue: [^ delta * v]]]
!
pick: values
    | product hi lo n |
    n := values size.
    product := n * (self word >> 32).
    hi := product >> 32.
    lo := product bitAnd: 16rFFFFFFFF.
    lo > (4294967296 - n) ifTrue: [
        hi := hi + ((lo + (n * (self word >> 32) >> 32)) >> 32)].
    ^ values at: hi + 1
! !

!AufhebenStream class methodsFor: 'landmarks'!
special
    | values |
    specialPool ifNotNil: [^ specialPool].
    values := (-8 to: 8) asOrderedCollection.
    4 to: 13 do: [:i | | k |
        k := 1 << i.
        values add: k; add: k - 1; add: k negated; add: 1 - k].
    #(15 31 63) do: [:i | | k |
        k := 1 << i. values add: k - 1; add: k negated].
    ^ specialPool := values asSortedCollection asArray
!
diffuse
    | bases values |
    diffusePool ifNotNil: [^ diffusePool].
    bases := #(510510 6469693230 304250263527210 32589158477190044730) asOrderedCollection.
    16 to: 65 do: [:i | bases add: 1 << i].
    5 to: 19 do: [:i | bases add: (10 raisedToInteger: i)].
    9 to: 20 do: [:i | bases add: i factorial].
    values := Set new.
    bases do: [:base |
        base - 1 to: base + 1 do: [:v | values add: v; add: v negated]].
    ^ diffusePool := values asSortedCollection asArray
! !

!AufhebenStream methodsFor: 'distribution'!
cdf: x
    | z f k outer |
    (x between: -256 and: 256) ifTrue: [
        ^ 0.4544300216602538 + (0.09113995667949251 * (x + 256 / 512))].
    f := 1.0 + x abs.
    k := f exponent.
    z := k + ((f / (1 << k)) ln / 2.0 ln) / 13.
    outer := 0.5 + (x sign * 0.5 * (z / (2 + (z * z)) sqrt)).
    ^ x < -256
        ifTrue: [1.5128493557095921 * outer]
        ifFalse: [0.4544300216602538 + 0.09113995667949251 +
            (1.5128493557095921 * (outer - 0.6996197804195076))]
!
inverse: u
    | edge beta alpha p y |
    edge := 0.4544300216602538. beta := 0.09113995667949251. alpha := 1.5128493557095921.
    (u > edge and: [u < (edge + beta)])
        ifTrue: [^ -256 + (512 * (u - edge / beta))].
    p := u <= edge
        ifTrue: [u / alpha]
        ifFalse: [0.6996197804195076 + (u - edge - beta / alpha)].
    y := 13 * ((2 * p - 1) / (2 * p * (1 - p)) sqrt).
    ^ y sign * (self expm1: y abs * 2.0 ln)
!
expm1: v
    "SunPro positive argument reduction. See LICENSE.expm1."
    | k hi lo x correction h poly t e scale |
    k := (v * 1.4426950408889634) rounded.
    hi := v - (k * 0.6931471803691238).
    lo := k * 1.9082149292705877e-10.
    x := hi - lo. correction := hi - x - lo. h := 0.5 * x * x.
    poly := 0.0.
    #(-2.0109921818362437e-7 4.008217827329362e-6 -7.936507578674879e-5
      0.0015873015872548146 -0.03333333333333313 1.0)
        do: [:coef | poly := coef + (h * poly)].
    t := 3.0 - (poly * 0.5 * x).
    e := x * (h * (poly - t / (6.0 - (x * t))) - correction) - correction - h.
    scale := (1 << k) asFloat.
    k > 56 ifTrue: [^ x - e + 1.0 * scale - 1.0].
    k < 20 ifTrue: [^ x - e + (1.0 - (1.0 / scale)) * scale].
    ^ x - (e + (1.0 / scale)) + 1.0 * scale
!
word128
    ^ self word bitOr: self word << 64
!
continuousFrom: low to: high
    | left right n product hi lo x |
    left := self cdf: low - 0.5. right := self cdf: high + 0.5.
    (right - left) < 1.0e-13 ifTrue: [
        n := high - low + 1. product := self word128 * n.
        hi := product >> 128. lo := product bitAnd: (1 << 128) - 1.
        lo > ((1 << 128) - n) ifTrue: [
            hi := hi + ((lo + (self word128 * n >> 128)) >> 128)].
        ^ low + hi].
    x := self inverse: left + (self unit * (right - left)).
    ^ (x rounded max: low) min: high
!
sampleFrom: low to: high
    | u special diffuse pool first second third |
    low = high ifTrue: [^ low].
    simple ifTrue: [^ (0 max: low) min: high].
    u := self unit.
    special := self class special select: [:x | x between: low and: high].
    diffuse := self class diffuse select: [:x | x between: low and: high].
    first := weights first. second := first + weights second. third := second + weights third.
    (low < (1 << 127) negated or: [high >= (1 << 127)]) ifTrue: [
        u < first ifTrue: [^ self pick: ({low. high. low+1. high-1} asOrderedCollection removeDuplicates; yourself)].
        (u < second and: [special notEmpty]) ifTrue: [^ self pick: special].
        u < third ifTrue: [
            pool := OrderedCollection new.
            1 to: ((high-low) highBit min: 128) do: [:i |
                pool add: 1 << i; add: (1 << i) negated].
            pool := pool select: [:x | x between: low and: high].
            pool notEmpty ifTrue: [^ self pick: pool asSortedCollection]].
        ^ self magnitudeFrom: low to: high].
    (high - low) < 256 ifTrue: [
        pool := ({low. high}, special, diffuse) asSet asSortedCollection.
        u < (0.5 min: 0.01 * pool size) ifTrue: [^ self pick: pool]]
    ifFalse: [
        u < first ifTrue: [^ self pick: {low. high. low+1. high-1}].
        (u < second and: [special notEmpty]) ifTrue: [^ self pick: special].
        (u < third and: [diffuse notEmpty]) ifTrue: [^ self pick: diffuse]].
    ^ self continuousFrom: low to: high
!
magnitudeFrom: low to: high
    | center below above span left right sample width magnitude floor room bits value |
    center := (0 max: low) min: high.
    below := center - low. above := high - center. span := below max: above.
    left := self cdf: -0.5.
    "Cap the density argument before binary64 conversion. Keep the integer span intact."
    right := self cdf: (span min: (1 << 1024) - (1 << 971)) + 0.5.
    sample := self inverse: left + (self unit * (right - left)).
    width := span highBit min: sample rounded highBit.
    magnitude := 0.
    width > 0 ifTrue: [
        floor := 1 << (width - 1).
        room := (floor - 1) min: span - floor. bits := room highBit.
        [value := 0.
         0 to: bits - 1 by: 8 do: [:i |
            value := value + ((self word >> 32 bitAnd: 255) << i)].
         value := value bitAnd: (1 << bits) - 1.
         value > room] whileTrue.
        magnitude := floor + value].
    ^ (magnitude <= below and: [magnitude > above or: [(self word >> 63) = 1]])
        ifTrue: [center - magnitude] ifFalse: [center + magnitude]
! !

!AufhebenStream methodsFor: 'drawing'!
integerFrom: low to: high
    | value |
    low <= high ifFalse: [self error: 'Inverted integer interval'].
    value := productPrefix
        ifNil: [self sampleFrom: low to: high]
        ifNotNil: [
            | candidate center |
            candidate := productPrefix at: nodes size + 1.
            (candidate between: low and: high)
                ifTrue: [candidate]
                ifFalse: [
                    center := low max: (0 min: high).
                    center < high
                        ifTrue: [center + 1]
                        ifFalse: [low max: center - 1]]].
    ^ self recordInteger: value from: low to: high
!
recordInteger: value from: low to: high
    | constraints |
    constraints := Dictionary newFrom: {'min_value' -> low. 'max_value' -> high.
        'shrink_towards' -> 0. 'weights' -> nil}.
    nodes add: (Dictionary newFrom: {'type' -> 'integer'. 'value' -> value.
        'constraints' -> constraints. 'was_forced' -> false}).
    ^ value
!
tuple: generators
    "Each field consumes the same case, in order, even inside a nested tuple."
    ^ generators asArray collect: [:generator | generator value: self]
!
productPrefix: values
    productPrefix := values
!
boolean: probability
    | forced value |
    (probability between: 0 and: 1) ifFalse: [self error: 'Probability out of range'].
    forced := probability = 0 or: [probability = 1].
    value := forced
        ifTrue: [probability = 1]
        ifFalse: [productPrefix
            ifNil: [simple not and: [self word < (probability * (1 << 64)) truncated]]
            ifNotNil: [productPrefix at: nodes size + 1]].
    ^ self recordBoolean: value probability: probability forced: forced
!
recordBoolean: value probability: probability forced: forced
    nodes add: (Dictionary newFrom: {'type' -> 'boolean'. 'value' -> value.
        'constraints' -> (Dictionary newFrom: {'p' -> probability}).
        'was_forced' -> forced}).
    ^ value
!
nodes
    ^ nodes asArray
! !

(Object << #AufhebenProduct
    slots: { #shape. #groups. #leafCount. #constraints. #seen. #remaining. #source };
    package: 'Aufheben') install!

!AufhebenProduct class methodsFor: 'instance creation'!
fields: aShape
    "An interval draws an integer. Associate it with a block to map that integer."
    ^ self new initializeShape: aShape
!
probabilities: aShape
    ^ self fields: aShape
! !

!AufhebenProduct methodsFor: 'layout'!
initializeShape: aShape
    | spans |
    shape := aShape.
    leafCount := 0.
    spans := OrderedDictionary new.
    self register: shape spans: spans.
    groups := spans values select: [:group | group size > 1]
!
label: part
    "A probability is a constraint, not part of the generator label."
    part isAssociation ifTrue: [^ #mapped].
    ^ part isArray
        ifTrue: [part collect: [:child | self label: child]]
        ifFalse: [part isNumber ifTrue: [#boolean] ifFalse: [#integer]]
!
register: part spans: spans
    | starts first |
    first := leafCount + 1.
    starts := spans at: (self label: part) ifAbsentPut: [OrderedCollection new].
    part isAssociation ifTrue: [
        ((part key isKindOf: Interval) and: [part value isBlock and: [part value numArgs = 1]])
            ifFalse: [self error: 'Expected an integer interval and a unary mapping block'].
        self register: part key spans: spans.
        starts add: (first to: leafCount).
        ^ self].
    part isArray
        ifTrue: [
            part ifEmpty: [self error: 'Expected nonempty tuple'].
            part do: [:child | self register: child spans: spans]]
        ifFalse: [
            | rawLabel |
            part isNumber
                ifTrue: [
                    (part between: 0 and: 1) ifFalse: [self error: 'Invalid probability'].
                    rawLabel := #flag]
                ifFalse: [
                    ((part isKindOf: Interval) and: [
                        part notEmpty and: [part increment = 1 and: [
                        part first isInteger and: [part last isInteger]]]])
                        ifFalse: [self error: 'Unsupported integer interval'].
                    rawLabel := #rawInteger].
            leafCount := leafCount + 1.
            (spans at: rawLabel ifAbsentPut: [OrderedCollection new])
                add: (first to: first)].
    starts add: (first to: leafCount)
!
newSchedule
    ^ self shallowCopy resetSchedule
!
resetSchedule
    seen := Set new.
    remaining := 0
! !

!AufhebenProduct methodsFor: 'copy scheduling'!
remember: nodes
    | values |
    values := nodes collect: [:node | node at: 'value'].
    seen add: values.
    ^ values
!
observe: nodes after: count copied: copied
    | values |
    values := self remember: nodes.
    (count >= 10 and: [copied not and: [groups notEmpty]]) ifTrue: [
        "Capture the donor's bounds once. A copied callback may have
         different bounds and must not change subsequent proposals."
        constraints := nodes collect: [:node | node at: 'constraints'].
        source := values.
        remaining := 5]
!
propose: stream
    [remaining > 0] whileTrue: [| group i j left right target donor candidate |
        remaining := remaining - 1.
        group := stream pick: groups.
        i := stream pick: (1 to: group size).
        j := stream pick: (1 to: group size - 1).
        j >= i ifTrue: [j := j + 1].
        left := group at: (i min: j).
        right := group at: (i max: j).
        (constraints at: left first) = (constraints at: right first) ifTrue: [
            stream word >> 63 = 1
                ifTrue: [donor := left. target := right]
                ifFalse: [donor := right. target := left].
            candidate := source copy.
            candidate replaceFrom: target first to: target last with: source startingAt: donor first.
            "The raw proposal is compared before forced flags are restored."
            (seen includes: candidate) ifFalse: [^ candidate]]].
    ^ nil
!
value: stream
    ^ self draw: shape on: stream
!
draw: part on: stream
    part isAssociation ifTrue: [^ part value value: (self draw: part key on: stream)].
    ^ part isArray
        ifTrue: [part collect: [:child | self draw: child on: stream]]
        ifFalse: [part isNumber
            ifTrue: [stream boolean: part]
            ifFalse: [stream integerFrom: part first to: part last]]
! !

(AufhebenProduct << #AufhebenBooleanProduct package: 'Aufheben') install!

(AufhebenProduct << #AufhebenDependent
    slots: { #low. #high };
    package: 'Aufheben') install!

!AufhebenDependent class methodsFor: 'instance creation'!
from: lower to: upper
    ^ self new initializeFrom: lower to: upper
! !

!AufhebenDependent methodsFor: 'drawing'!
initializeFrom: lower to: upper
    | spans |
    (lower isInteger and: [upper isInteger and: [lower <= upper]])
        ifFalse: [self error: 'Expected ordered integer bounds'].
    low := lower. high := upper.
    "Each draw opens a generator span and a raw integer span."
    spans := (1 to: 3) collect: [:i | i to: i].
    groups := {spans. spans}
!
value: stream
    | x y z |
    x := stream integerFrom: low to: high.
    y := stream integerFrom: low to: high.
    z := stream integerFrom: (x min: y) to: (x max: y).
    ^ {x. y. z}
! !

(Object << #Aufheben package: 'Aufheben') install!

!Aufheben class methodsFor: 'checking'!
seed: seed cases: budget draw: generator check: property
    "Answer the first failing value, or nil if every case passes."
    | result |
    result := self seed: seed cases: budget draw: generator
        judge: [:value | (property value: value) ifTrue: [#pass] ifFalse: [#fail]]
        suppressFilter: false
        observe: [:value :verdict :nodes | ].
    ^ result at: 'counterexample' ifAbsent: [nil]
!
seed: seed cases: budget draw: generator judge: judge suppressFilter: suppress observe: observe
    ^ self seed: seed cases: budget draw: generator judge: judge suppressFilter: suppress
        observe: observe onFailure: [:stream | ]
!
seed: seed cases: budget draw: generator judge: judge suppressFilter: suppress observe: observe onFailure: onFailure
    | stream valid invalid child verdict value copies prefix |
    (budget isInteger and: [budget > 0]) ifFalse: [self error: 'Budget must be positive'].
    stream := AufhebenStream seed: seed.
    valid := 0. invalid := 0.
    (generator isKindOf: AufhebenProduct)
        ifTrue: [copies := generator newSchedule].
    [valid < budget] whileTrue: [
        copies ifNotNil: [prefix := copies propose: stream].
        child := (valid + invalid = 0 and: [budget > 1])
            ifTrue: [AufhebenStream new]
            ifFalse: [stream child].
        prefix ifNotNil: [child productPrefix: prefix].
        value := (copies ifNil: [generator]) value: child.
        verdict := judge value: value.
        observe value: value value: verdict value: child nodes.
        verdict = #fail ifTrue: [
            onFailure value: stream.
            ^ Dictionary newFrom: {'status' -> 'fail'. 'counterexample' -> value}].
        verdict = #pass
            ifTrue: [
                valid := valid + 1.
                child nodes ifEmpty: [^ Dictionary newFrom: {'status' -> 'pass'}].
                copies ifNotNil: [copies observe: child nodes after: valid copied: prefix notNil]]
            ifFalse: [
                "Interrupted prefixes rule out duplicate proposals but never become donors."
                copies ifNotNil: [copies remember: child nodes].
                invalid := invalid + 1.
                (valid < 10 and: [invalid >= 50 and: [suppress not]]) ifTrue: [
                    ^ Dictionary newFrom: {'status' -> 'health_check'. 'check' -> 'filter_too_much'}].
                invalid > (458 + (100 * valid)) ifTrue: [
                    ^ Dictionary newFrom: {'status' -> (valid = 0 ifTrue: ['unsatisfiable'] ifFalse: ['pass'])}]]].
    ^ Dictionary newFrom: {'status' -> 'pass'}
! !

"Single-block DEFLATE for V1 recordings. Match selection, Huffman tie
 order and length runs follow miniz_oxide 0.8.9 via the Python port.
 See LICENSE.miniz and RFC 1951 sections 3.2-3.3."
(Object << #AufhebenShortDeflate
    slots: { #data. #prior. #output. #bits. #pending };
    package: 'Aufheben') install!

!AufhebenShortDeflate methodsFor: 'matches'!
indexTriples
    "The first byte is omitted, since zero is the chain terminator
     in the reference's zero-based indexing."
    | heads |
    heads := Dictionary new.
    prior := Array new: data size withAll: 0.
    2 to: data size - 2 do: [:i | | key |
        key := (((data at: i) << 10 bitXor: (data at: i + 1) << 5)
            bitXor: (data at: i + 2)) bitAnd: 32767.
        prior at: i put: (heads at: key ifAbsent: [0]).
        heads at: key put: i]
!
matchAt: i longerThan: initial
    "Each probe visits up to three candidates, stopping at the first
     matching pair of bytes around the end of the current best match."
    | length distance limit j probes |
    length := initial.
    distance := 0.
    limit := 258 min: data size - i + 1.
    limit <= length ifTrue: [^ {length. distance}].
    j := i.
    probes := initial < 32 ifTrue: [43] ifFalse: [11].
    probes timesRepeat: [ | attempts found |
        attempts := 0. found := false.
        [attempts < 3 and: [found not]] whileTrue: [
            j := prior at: j.
            j = 0 ifTrue: [^ {length. distance}].
            attempts := attempts + 1.
            found := (data at: i + length - 1) = (data at: j + length - 1)
                and: [(data at: i + length) = (data at: j + length)]].
        found ifTrue: [ | n |
            n := 0.
            [n < limit and: [(data at: j + n) = (data at: i + n)]] whileTrue: [n := n + 1].
            n > length ifTrue: [length := n. distance := i - j].
            n = limit ifTrue: [^ {length. distance}]]].
    ^ {length. distance}
!
tokens
    "Literals have one symbol. Matches have a length and a distance."
    | i stream |
    self indexTriples.
    stream := OrderedCollection new.
    i := 1.
    [i <= data size] whileTrue: [ | best next |
        best := self matchAt: i longerThan: 2.
        "Delay a match only when the next position gives a longer one."
        [best second > 0 and: [best first < 128 and: [
            next := self matchAt: i + 1 longerThan: best first.
            next second > 0]]] whileTrue: [
                stream add: {data at: i}.
                i := i + 1.
                best := next].
        best second = 0
            ifTrue: [
                stream add: {data at: i}.
                i := i + 1]
            ifFalse: [
                stream add: (self length: best first distance: best second).
                i := i + best first]].
    stream add: #(256).
    ^ stream
!
length: n distance: d
    | lengths distances a b |
    lengths := #(3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31 35 43 51 59 67 83 99 115 131 163 195 227 258).
    distances := #(1 2 3 4 5 7 9 13 17 25 33 49 65 97 129 193 257 385 513 769 1025 1537 2049 3073 4097 6145).
    a := lengths findLast: [:base | base <= n].
    b := distances findLast: [:base | base <= d].
    ^ {256 + a. n - (lengths at: a). a = 29 ifTrue: [0] ifFalse: [a - 1 // 4 - 1 max: 0].
        b - 1. d - (distances at: b). b - 1 // 2 - 1 max: 0}
! !

!AufhebenShortDeflate methodsFor: 'Huffman coding'!
widths: symbols minimum: minimum limit: limit
    "Break ties first by symbol and then by creation order. Each node
     contains its frequency, ordinal and the list of leaves it covers."
    | counts widths nodes serial |
    counts := Dictionary new.
    symbols do: [:symbol | counts at: symbol put: (counts at: symbol ifAbsent: [0]) + 1].
    serial := symbols inject: minimum into: [:size :symbol | size max: symbol + 1].
    widths := ByteArray new: serial.
    nodes := SortedCollection sortBlock: [:a :b |
        a first = b first ifTrue: [a second < b second] ifFalse: [a first < b first]].
    counts keysAndValuesDo: [:symbol :frequency | nodes add: {frequency. symbol. {symbol}}].
    nodes size = 1 ifTrue: [widths at: nodes first second + 1 put: 1].
    [nodes size > 1] whileTrue: [ | left right leaves |
        left := nodes removeFirst.
        right := nodes removeFirst.
        leaves := left third , right third.
        leaves do: [:v | widths at: v + 1 put: (widths at: v + 1) + 1].
        nodes add: {left first + right first. serial. leaves}.
        serial := serial + 1].
    widths max > limit ifTrue: [self limit: widths to: limit frequencies: counts].
    ^ widths
!
limit: widths to: limit frequencies: counts
    "Clamping can fill more than the available slots. Removing one deepest
     code and splitting a shorter code frees a slot while keeping all leaves."
    | bins occupied ranked w |
    bins := Array new: limit withAll: 0.
    occupied := 0.
    widths do: [:width | width > 0 ifTrue: [ | k |
        k := width min: limit.
        bins at: k put: (bins at: k) + 1.
        occupied := occupied + (1 << (limit - k))]].
    (occupied - (1 << limit)) timesRepeat: [ | k |
        bins at: limit put: bins last - 1.
        k := limit - 1.
        [(bins at: k) = 0] whileTrue: [k := k - 1].
        bins at: k put: (bins at: k) - 1.
        bins at: k + 1 put: (bins at: k + 1) + 2].
    ranked := counts keys sorted: [:a :b |
        (counts at: a) = (counts at: b)
            ifTrue: [a < b]
            ifFalse: [(counts at: a) < (counts at: b)]].
    w := limit.
    ranked do: [:symbol |
        [(bins at: w) = 0] whileTrue: [w := w - 1].
        widths at: symbol + 1 put: w.
        bins at: w put: (bins at: w) - 1]
!
codes: widths
    "Canonical codes run most significant bit first. Reverse once for
     the little-endian bit writer."
    | code table |
    code := 0.
    table := Array new: widths size.
    1 to: widths max do: [:width |
        code := code << 1.
        widths withIndexDo: [:w :i |
            w = width ifTrue: [ | reversed |
                reversed := 0.
                1 to: width do: [:k | reversed := (reversed << 1) + (code bitAt: k)].
                table at: i put: {reversed. width}.
                code := code + 1]]].
    ^ table
!
runs: widths
    | i packed |
    packed := OrderedCollection new.
    i := 1.
    [i <= widths size] whileTrue: [ | first width n |
        first := i.
        width := widths at: i.
        [i <= widths size and: [(widths at: i) = width]] whileTrue: [i := i + 1].
        n := i - first.
        width > 0 ifTrue: [packed add: {width. 0. 0}. n := n - 1].
        [n >= 3] whileTrue: [ | k |
            k := n min: (width = 0 ifTrue: [138] ifFalse: [6]).
            packed add: (width > 0 ifTrue: [{16. k - 3. 2}]
                ifFalse: [k <= 10 ifTrue: [{17. k - 3. 3}] ifFalse: [{18. k - 11. 7}]]).
            n := n - k].
        n timesRepeat: [packed add: {width. 0. 0}]].
    ^ packed
!
header: literals distances: distances
    | order packed widths codes count |
    order := #(16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15).
    packed := self runs: literals , distances.
    widths := self widths: (packed collect: #first) minimum: 19 limit: 7.
    count := (order findLast: [:v | (widths at: v + 1) > 0]) max: 4.
    self put: 5 bits: 3;
        put: literals size - 257 bits: 5;
        put: distances size - 1 bits: 5;
        put: count - 4 bits: 4.
    1 to: count do: [:i | self put: (widths at: (order at: i) + 1) bits: 3].
    codes := self codes: widths.
    packed do: [:item |
        self writeCode: (codes at: item first + 1);
            put: item second bits: item third].
! !

!AufhebenShortDeflate methodsFor: 'writing'!
put: value bits: count
    bits := bits + (value << pending).
    pending := pending + count.
    [pending >= 8] whileTrue: [
        output nextPut: (bits bitAnd: 255).
        pending := pending - 8.
        bits := bits >> 8]
!
writeCode: pair
    self put: pair first bits: pair second
!
finish
    | a b |
    pending > 0 ifTrue: [output nextPut: bits].
    a := 1. b := 0.
    data do: [:byte |
        a := (a + byte) \\ 65521.
        b := (b + a) \\ 65521].
    output nextPut: b >> 8; nextPut: (b bitAnd: 255);
        nextPut: a >> 8; nextPut: (a bitAnd: 255).
    ^ output contents
!
compress: body
    "Return a zlib stream or nil when the body is outside this encoder."
    | items lit dist |
    (body size between: 9 and: 8192) ifFalse: [^ nil].
    data := body.
    bits := pending := 0.
    output := ByteArray new writeStream.
    output nextPut: 120; nextPut: 156.
    items := self tokens.
    data size < 48
        ifTrue: [
            self put: 3 bits: 3.
            lit := (ByteArray new: 144 withAll: 8), (ByteArray new: 112 withAll: 9),
                (ByteArray new: 24 withAll: 7), (ByteArray new: 8 withAll: 8).
            dist := ByteArray new: 32 withAll: 5]
        ifFalse: [
            lit := self widths: (items collect: #first) minimum: 257 limit: 15.
            dist := self widths: ((items select: [:item | item size > 1]) collect: #fourth) minimum: 1 limit: 15.
            self header: lit distances: dist].
    lit := self codes: lit.
    dist := self codes: dist.
    items do: [:item |
        self writeCode: (lit at: item first + 1).
        item size > 1 ifTrue: [
            self put: item second bits: item third;
                writeCode: (dist at: item fourth + 1);
                put: item fifth bits: item sixth]].
    ^ self finish
! !

(Object << #AufhebenIntegerTape
    slots: { #bytes. #cursor };
    package: 'Aufheben') install!

!AufhebenIntegerTape class methodsFor: 'integer replay'!
decode: blob
    ^ (self decode: blob taking: 1) first
!
decode: blob taking: count
    "Read a prefix of integer choices but validate every declared record."
    (count isInteger and: [count between: 0 and: 1025])
        ifFalse: [self error: 'Expected a length from zero to 1025'].
    ^ self new read: (self payload: blob) taking: count
!
replayList: blob minimum: minimum maximum: maximum from: low to: high
    "The length constraints decide whether the tape contains markers."
    | stream values |
    (minimum isInteger and: [maximum isInteger and: [minimum between: 0 and: maximum]])
        ifFalse: [self error: 'Invalid list length'].
    maximum > 1024 ifTrue: [self error: 'List length exceeds 1024'].
    (low isInteger and: [high isInteger and: [low <= high]])
        ifFalse: [self error: 'Expected integer limits'].
    stream := AufhebenStream new.
    values := self new readList: (self payload: blob)
        minimum: minimum maximum: maximum from: low to: high recording: stream.
    ^ {values. stream nodes}
!
payload: blob
    | envelope raw limit |
    limit := 16 << 20.
    (blob isString and: [blob size between: 4 and: 2 * limit])
        ifFalse: [self error: 'Invalid replay blob'].
    envelope := blob base64Decoded.
    (envelope notEmpty and: [envelope base64Encoded = blob])
        ifFalse: [self error: 'Invalid base64'].
    raw := envelope allButFirst.
    envelope first = 1
        ifTrue: [| inflater output |
            inflater := ZLibReadStream on: raw.
            output := ByteArray new writeStream.
            [inflater atEnd] whileFalse: [
                output nextPutAll: (inflater next: 8192).
                output position > limit ifTrue: [self error: 'Oversized tape']].
            raw := output contents]
        ifFalse: [envelope first = 0 ifFalse: [self error: 'Unknown tape envelope']].
    raw size > limit ifTrue: [self error: 'Oversized tape'].
    ^ raw
!
encode: value
    ^ self encodeAll: {value}
!
encodeAll: values
    ^ self encodeAll: values withMarkers: false
!
encodeAll: values withMarkers: variable
    | widths size buffer packed pos count |
    values size > 1025 ifTrue: [self error: 'Too many integers'].
    count := variable ifTrue: [2 * values size + 1] ifFalse: [values size].
    size := 5 + ((count - values size) * 2).
    widths := values collect: [:value | | width |
        value isInteger ifFalse: [self error: 'Expected an integer'].
        width := (value negative ifTrue: [-1 - value] ifFalse: [value]) highBit // 8 + 1.
        size := size + 6 + width.
        width].
    buffer := ByteArray new: size.
    buffer unsignedLongAt: 2 put: count bigEndian: false.
    pos := 6.
    values with: widths do: [:value :width | | magnitude |
        variable ifTrue: [
            buffer at: pos put: 1; at: pos + 1 put: 1.
            pos := pos + 2].
        magnitude := value negative ifTrue: [-1 - value] ifFalse: [value].
        buffer at: pos + 1 put: 10.
        buffer unsignedLongAt: pos + 2 put: width bigEndian: false.
        pos := pos + 6.
        1 to: width do: [:i | | byte |
            byte := magnitude byteAt: i.
            buffer at: pos put: (value negative ifTrue: [255 - byte] ifFalse: [byte]).
            pos := pos + 1]].
    variable ifTrue: [buffer at: pos put: 1]. "False marker ends even a full list."
    buffer size - 1 <= 8192 ifTrue: [
        packed := AufhebenShortDeflate new compress: buffer allButFirst.
        (packed notNil and: [packed size < (buffer size - 1)]) ifTrue: [
            ^ (#[1] , packed) base64Encoded]].
    ^ buffer base64Encoded
! !

!AufhebenIntegerTape methodsFor: 'reading'!
readList: payload minimum: minimum maximum: maximum from: low to: high recording: stream
    | remaining probability values more variable |
    bytes := payload.
    cursor := 1.
    remaining := self length.
    remaining > (1 << 20) ifTrue: [self error: 'Too many choices'].
    values := OrderedCollection new.
    variable := minimum ~= maximum.
    probability := 1.0 - (1.0 / (2 + ((minimum max: 5) min: (maximum - minimum) / 2.0))).
    [more := values size < maximum.
     variable ifTrue: [| forced |
        forced := values size < minimum or: [more not].
        forced
            ifTrue: ["A required decision consumes any complete choice.
                A full list can synthesize its final stop on an exhausted tape."
                remaining > 0 ifTrue: [
                    self skip: self byte depth: 0.
                    remaining := remaining - 1]]
            ifFalse: [
                (remaining > 0 and: [self byte = 1]) ifFalse: [self error: 'Missing list marker'].
                remaining := remaining - 1.
                more := self byte ~= 0].
        stream recordBoolean: more probability: probability forced: forced].
     more] whileTrue: [| x |
        (remaining > 0 and: [self byte = 0]) ifFalse: [self error: 'Missing list element'].
        remaining := remaining - 1.
        x := self integerRecord: true.
        (x between: low and: high) ifFalse: [self error: 'List choice outside interval'].
        values add: (stream recordInteger: x from: low to: high)].
    remaining timesRepeat: [self skip: self byte depth: 0].
    ^ values asArray
!
read: payload taking: count
    bytes := payload.
    cursor := 1.
    ^ self recordsAtDepth: 0 taking: count
!
take: count
    | first |
    first := cursor.
    cursor := cursor + count.
    cursor > (bytes size + 1) ifTrue: [self error: 'Truncated tape'].
    ^ first
!
byte
    ^ bytes at: (self take: 1)
!
length
    ^ bytes unsignedLongAt: (self take: 4) bigEndian: false
!
recordsAtDepth: depth taking: needed
    | count values |
    depth > 100 ifTrue: [self error: 'Nested tape too deep'].
    count := self length.
    count > (1 << 20) ifTrue: [self error: 'Too many choices'].
    count < needed ifTrue: [self error: 'Insufficient choices'].
    values := Array new: needed.
    1 to: count do: [:i | | kind |
        kind := self byte.
        i <= needed
            ifTrue: [
                kind = 0 ifFalse: [self error: 'Expected integer choice'].
                values at: i put: (self integerRecord: true)]
            ifFalse: [self skip: kind depth: depth]].
    ^ values
!
skip: kind depth: depth
    kind = 0 ifTrue: [^ self integerRecord: false].
    kind = 1 ifTrue: [^ self take: 1].
    kind = 2 ifTrue: [^ self take: 8].
    kind = 3 ifTrue: [^ self take: self length].
    kind = 4 ifTrue: [^ self take: 4 * self length].
    kind = 5 ifTrue: [^ self recordsAtDepth: depth + 1 taking: 0].
    self error: 'Unknown choice type'
!
integerRecord: consume
    | tag width start value |
    tag := self byte.
    tag > 10 ifTrue: [self error: 'Unknown integer tag'].
    width := tag = 10 ifTrue: [self length] ifFalse: [1 << (tag \\ 5)].
    start := self take: width.
    (consume not or: [width = 0]) ifTrue: [^ 0].
    value := (LargePositiveInteger new: width)
        replaceFrom: 1 to: width with: bytes startingAt: start;
        normalize.
    ((tag < 5 or: [tag = 10]) and: [(bytes at: cursor - 1) >= 128])
        ifTrue: [^ value - (1 << (8 * width))].
    ^ value
! !
