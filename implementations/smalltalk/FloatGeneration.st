"Distribution and width rules follow the pinned libhegel engine via the
 Python port. A raw choice always has binary64 precision, even for binary32."
(AufhebenStream << #AufhebenFloatGeneration
    slots: {#narrow. #low. #high. #allowNaN. #allowInfinity. #smallest.
        #normal. #tiny. #largest. #mantissa. #bias. #simplest};
    package: 'Aufheben') install!

!AufhebenFloatGeneration class methodsFor: 'portable traces'!
answer: request
    | program budget stream trace |
    program := request at: 'program'.
    (program includesKey: 'fail_at') ifTrue: [self error: 'Float shrinking unsupported'].
    budget := request at: 'budget' ifAbsent: [32].
    (budget isInteger and: [budget > 0]) ifFalse: [self error: 'Invalid budget'].
    stream := self seed: (request at: 'seed').
    trace := (1 to: budget) collect: [:i | | child |
        child := (i = 1 and: [budget > 1]) ifTrue: [self new] ifFalse: [stream child].
        child eventFor: program].
    ^ Dictionary newFrom: {'trace' -> trace. 'result' -> (Dictionary newFrom: {'status' -> 'pass'})}
! !

!AufhebenFloatGeneration methodsFor: 'setup'!
parameters
    "Consume the same integer distributions as a regular child stream."
    | total |
    #(0.08 0.8 0.12 2.2) do: [:shape | self gamma: shape].
    weights := (1 to: 17) collect: [:i |
        self gamma: (i = 17 ifTrue: [4.0] ifFalse: [
            (i between: 10 and: 14) ifTrue: [0.125] ifFalse: [0.25]])].
    total := weights inject: 0.0 into: [:sum :x | sum + x].
    weights := weights collect: [:x | x / total]
!
configure: p
    (#(32 64) includes: (p at: 'width')) ifFalse: [self error: 'Invalid float width'].
    narrow := (p at: 'width') = 32.
    bias := narrow ifTrue: [127] ifFalse: [1023].
    mantissa := narrow ifTrue: [23] ifFalse: [52].
    normal := 1.0 timesTwoPower: 1 - bias.
    tiny := self real: 1.
    largest := self real: ((bias * 2 + 1) << mantissa) - 1.
    low := (p at: 'lo' ifAbsent: [Float negativeInfinity]) asFloat.
    high := (p at: 'hi' ifAbsent: [Float infinity]) asFloat.
    (p at: 'lo_open' ifAbsent: [false]) ifTrue: [low := self nextUp: low].
    (p at: 'hi_open' ifAbsent: [false]) ifTrue: [high := (self nextUp: high negated) negated].
    allowNaN := p at: 'allow_nan' ifAbsent: [low isInfinite and: [high isInfinite]].
    allowInfinity := p at: 'allow_infinity' ifAbsent: [low isInfinite or: [high isInfinite]].
    smallest := (p at: 'snm' ifAbsent: [
        (low < normal and: [high > normal negated]) ifTrue: [tiny] ifFalse: [normal]]) asFloat.
    (low > high or: [low asIEEE64BitWord = 0 and: [high asIEEE64BitWord = (1 << 63)]])
        ifTrue: [self error: 'Empty float range'].
    simplest := self simplestValue
!
bits: x
    ^ narrow ifTrue: [x asIEEE32BitWord] ifFalse: [x asIEEE64BitWord]
!
real: word
    ^ narrow ifTrue: [Float fromIEEE32Bit: word] ifFalse: [Float fromIEEE64Bit: word]
!
nextUp: x
    x = 0 ifTrue: [^ tiny].
    ^ self real: (self bits: x) + (x < 0 ifTrue: [-1] ifFalse: [1])
!
successor: x
    (narrow not and: [x asIEEE64BitWord = (1 << 63)]) ifTrue: [^ 0.0].
    ^ self nextUp: x
!
simplestValue
    low > 0 ifTrue: [^ self simplestFrom: (low max: smallest) to: high].
    high < 0 ifTrue: [^ (self simplestFrom: (high negated max: smallest) to: low negated) negated].
    ^ high = 0 ifTrue: [high] ifFalse: [0.0]
!
simplestFrom: lower to: upper
    | h |
    lower isInfinite ifTrue: [^ lower].
    lower ceiling <= upper ifTrue: [^ lower ceiling asFloat].
    h := upper asIEEE64BitWord.
    [(h bitAnd: 16rFFFFFFFFFFFFF) ~= 0 and: [(h bitAnd: h - 1) >= lower asIEEE64BitWord]]
        whileTrue: [h := h bitAnd: h - 1].
    ^ Float fromIEEE64Bit: h
!
valid: x
    x isNaN ifTrue: [^ allowNaN].
    (x isInfinite and: [allowInfinity not]) ifTrue: [^ false].
    (x between: low and: high) ifFalse: [^ false].
    x = 0 ifTrue: [
        ^ x asIEEE64BitWord = 0
            ifTrue: [high asIEEE64BitWord ~= (1 << 63)]
            ifFalse: [low asIEEE64BitWord ~= 0]].
    ^ x abs >= smallest
! !

!AufhebenFloatGeneration methodsFor: 'sampling'!
flip
    ^ self word >> 63 = 1
!
between: first and: last
    | width product offset remainder |
    width := last - first + 1.
    product := self word * width.
    offset := product >> 64.
    remainder := product bitAnd: 16rFFFFFFFFFFFFFFFF.
    remainder > ((1 << 64) - width) ifTrue: [
        offset := offset + ((remainder + (self word * width >> 64)) >> 64)].
    ^ first + offset
!
candidate: choices
    | valid seen |
    seen := Set new.
    valid := choices select: [:x | (self valid: x) and: [
        (seen includes: x asIEEE64BitWord) ifTrue: [false] ifFalse: [
            seen add: x asIEEE64BitWord. true]]].
    ^ valid isEmpty ifTrue: [nil] ifFalse: [self pick: valid]
!
signed: block
    | first |
    first := self flip.
    {first. first not} do: [:negative | | lower upper value |
        lower := smallest max: (negative ifTrue: [high negated] ifFalse: [low]).
        upper := (Float fromIEEE64Bit: 16r7FEFFFFFFFFFFFFF) min: (negative ifTrue: [low negated] ifFalse: [high]).
        lower <= upper ifTrue: [
            value := block value: lower value: upper.
            value ifNotNil: [^ negative ifTrue: [value negated] ifFalse: [value]]]].
    ^ nil
!
band: start to: end
    ^ self signed: [:lower :upper | | l h base |
        l := (start max: lower) asIEEE64BitWord.
        h := (end min: upper) asIEEE64BitWord.
        l <= h ifTrue: [
            base := (self between: l >> 52 and: h >> 52) << 52.
            Float fromIEEE64Bit: (self between: (base max: l) and: (base + 16rFFFFFFFFFFFFF min: h))]]
!
integralHalf: half
    ^ self signed: [:lower :upper | | l h k shift |
        shift := half ifTrue: [0.5] ifFalse: [0.0].
        l := (half ifTrue: [0] ifFalse: [1]) max: (lower - shift) ceiling.
        h := (half ifTrue: [(1 << mantissa) - 1] ifFalse: [1 << (mantissa + 1)]) min: (upper - shift) floor.
        l <= h ifTrue: [
            k := self pick: (l highBit to: h highBit).
            (self between: (l max: (1 << k) >> 1) and: (h min: (1 << k) - 1)) asFloat + shift]]
!
nearOne: near
    ^ self signed: [:lower :upper | self edgeFrom: lower to: upper near: near]
!
edgeFrom: lower to: upper near: near
    | l h one span sides first last value |
    l := self bits: lower. h := self bits: (upper min: largest).
    near ifTrue: [
        one := self bits: 1.0.
        span := 1 << (mantissa - (self pick: (1 to: mantissa))).
        sides := {{one. one + span - 1}. {one - (span * 2) + 1. one - 1}}.
        self flip ifTrue: [sides := sides reversed].
        sides do: [:side |
            (l max: side first) <= (h min: side last) ifTrue: [
                ^ self real: (self between: (l max: side first) and: (h min: side last))]].
        ^ nil].
    first := 1 max: (l + (1 << mantissa) - 1) >> mantissa.
    last := h >> mantissa.
    first > last ifTrue: [^ nil].
    value := (self between: first and: last) << mantissa.
    (self flip and: [value > l]) ifTrue: [value := value - 1].
    ^ self real: value
!
fraction
    | decimal q n x denominator |
    decimal := self flip.
    q := decimal ifTrue: [10 raisedTo: (self pick: (1 to: 8))]
        ifFalse: [2 * (self between: 1 and: 500) + 1].
    n := self between: 1 and: (decimal ifTrue: [100 * q] ifFalse: [300]).
    (n rem: (decimal ifTrue: [5] ifFalse: [q])) = 0 ifTrue: [n := n + 1].
    x := (self flip ifTrue: [n negated] ifFalse: [n]) asFloat / q.
    (self valid: x) ifTrue: [^ x].
    (self valid: x negated) ifTrue: [^ x negated].
    (high - low) isInfinite ifTrue: [^ nil].
    denominator := 2 * (self between: 1 and: 500) + 1.
    ^ low + ((high - low) * ((self between: 1 and: denominator - 1) asFloat / denominator))
! !

!AufhebenFloatGeneration methodsFor: 'mixture'!
category: index
    | k sign payload limit |
    index = 0 ifTrue: [
        ^ self candidate: {low. high. self successor: low. low + 1. high - 1. (self successor: high negated) negated}].
    index = 1 ifTrue: [^ self band: normal to: (Float fromIEEE64Bit: 0.1 asIEEE64BitWord - 1)].
    index = 2 ifTrue: [^ self band: tiny to: normal - tiny].
    index = 3 ifTrue: [^ self nearOne: true].
    (index = 4 or: [index = 5]) ifTrue: [^ self integralHalf: index = 5].
    index = 6 ifTrue: [^ self band: (1.0 timesTwoPower: bias) to: largest].
    (index = 7 or: [index = 8]) ifTrue: [
        k := index = 7 ifTrue: [(1 + bias) // 2] ifFalse: [(1 - bias) // 2].
        ^ self band: (1.0 timesTwoPower: k - (index = 7 ifTrue: [1] ifFalse: [2]))
            to: (Float fromIEEE64Bit: (1.0 timesTwoPower: k + 1) asIEEE64BitWord - 1)].
    (index = 9 and: [allowNaN]) ifTrue: [
        sign := self flip ifTrue: [1 << 63] ifFalse: [0].
        payload := self flip ifTrue: [1 << 51] ifFalse: [self between: 1 and: 16rFFFFFFFFFFFFF].
        ^ Float fromIEEE64Bit: sign + 16r7FF0000000000000 + payload].
    index = 10 ifTrue: [^ self candidate: {Float infinity. Float negativeInfinity}].
    index = 11 ifTrue: [^ self candidate: {largest. largest negated}].
    index = 12 ifTrue: [
        limit := 1.0 timesTwoPower: mantissa + 1.
        ^ self candidate: {limit. limit negated}].
    index = 13 ifTrue: [^ self candidate: {0.0. 0.0 negated}].
    index = 14 ifTrue: [^ self nearOne: false].
    index = 15 ifTrue: [^ self fraction].
    ^ nil
!
floatSample
    | u acc x |
    simple ifTrue: [^ simplest].
    u := self unit. acc := 0.0.
    1 to: weights size do: [:i |
        acc := acc + (weights at: i).
        u < acc ifTrue: [
            x := self category: i - 1.
            (x notNil and: [self valid: x]) ifTrue: [^ x].
            ^ self fallback]].
    ^ self fallback
!
fallback
    | x max t |
    max := Float fromIEEE64Bit: 16r7FEFFFFFFFFFFFFF.
    self flip ifTrue: [
        x := self band: smallest to: max.
        x ifNotNil: [^ x]].
    t := self unit.
    x := ((low max: max negated) * (1.0 - t)) + ((high min: max) * t).
    ^ (self valid: x) ifTrue: [x] ifFalse: [simplest]
!
rounded: raw
    | x lower upper |
    (narrow not or: [raw isInfinite or: [raw isNaN]]) ifTrue: [^ raw].
    x := self real: (self bits: raw).
    x isInfinite ifFalse: [^ x].
    lower := low max: largest negated. upper := high min: largest.
    ^ self real: (self bits: lower + ((upper - lower) *
        ((raw asIEEE64BitWord bitAnd: 16rFFFFFFFFFFFFF) asFloat / 16rFFFFFFFFFFFFF)))
!
wire: value
    (value isNaN or: [value isInfinite or: [value asIEEE64BitWord = (1 << 63)]])
        ifTrue: [^ {'float'. value asIEEE64BitWord}].
    ^ value
!
eventFor: p
    self configure: p.
    ^ self eventFrom: self floatSample
!
replay: blob program: p
    | bytes word raw event |
    self configure: p.
    bytes := AufhebenIntegerTape payload: blob.
    (bytes size >= 13 and: [(bytes unsignedLongAt: 1 bigEndian: false) > 0 and: [bytes fifth = 2]])
        ifFalse: [self error: 'Expected a floating-point choice'].
    AufhebenIntegerTape new read: bytes taking: 0.
    word := 0.
    13 to: 6 by: -1 do: [:i | word := (word << 8) + (bytes at: i)].
    raw := Float fromIEEE64Bit: word.
    (self valid: raw) ifFalse: [self error: 'Float outside current bounds'].
    event := self eventFrom: raw.
    event at: 'phase' put: 'final'; at: 'verdict' put: 'fail'.
    ^ Dictionary newFrom: {'event' -> event.
        'blob' -> (#[0 1 0 0 0 2], (bytes copyFrom: 6 to: 13)) base64Encoded}
!
eventFrom: raw
    | digits constraints node |
    digits := ((self rounded: raw) asIEEE64BitWord printStringBase: 16) asLowercase.
    constraints := Dictionary newFrom: {'min_value' -> (self wire: low). 'max_value' -> (self wire: high).
        'allow_nan' -> allowNaN. 'allow_infinity' -> allowInfinity.
        'smallest_nonzero_magnitude' -> smallest}.
    node := Dictionary newFrom: {'type' -> 'float'. 'constraints' -> constraints.
        'value' -> (self wire: raw). 'was_forced' -> false}.
    ^ Dictionary newFrom: {'phase' -> 'generate'. 'verdict' -> 'pass'. 'choice_nodes' -> {node}.
        'draws' -> {{'f64'. (String new: 16 - digits size withAll: $0), digits}}}
! !
