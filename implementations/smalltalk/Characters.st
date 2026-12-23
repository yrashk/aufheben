(Object << #AufhebenCharacters package: 'Aufheben') install!

!AufhebenCharacters class methodsFor: 'generation'!
program: p
    | intervals |
    intervals := self intervals: p.
    ^ [:sample | sample textFrom: 1 to: 1 intervals: intervals]
!
intervals: p
    "A filter changes membership only at bounds, surrogate boundaries
    or explicit characters. Walk these cut points even for all Unicode."
    | codec limit lo hi include exclude cuts ranges start |
    codec := p at: 'codec' ifAbsent: [nil].
    limit := self limit: codec.
    lo := p at: 'min_codepoint' ifAbsent: [0].
    hi := ((p at: 'max_codepoint' ifAbsent: [nil]) ifNil: [limit]) min: limit.
    (lo between: 0 and: 16r10FFFF) ifFalse: [self error: 'Invalid lower code point'].
    include := self scalars: (p at: 'include_characters' ifAbsent: [nil]).
    exclude := self scalars: (p at: 'exclude_characters' ifAbsent: [nil]).
    include do: [:c |
        (exclude includes: c) ifTrue: [self error: 'Character both included and excluded'].
        (c > limit or: [c between: 16rD800 and: 16rDFFF])
            ifTrue: [self error: 'Character outside codec']].
    cuts := {lo. hi + 1. 16rD800. 16rE000} asSet.
    (include union: exclude) do: [:c | cuts add: c; add: c + 1].
    ranges := OrderedCollection new.
    cuts asSortedCollection do: [:end |
        (start notNil and: [(include includes: start) or: [
            (start between: lo and: hi) and: [
                (start between: 16rD800 and: 16rDFFF) not and: [(exclude includes: start) not]]]])
            ifTrue: [
                (ranges notEmpty and: [ranges last second + 1 = start])
                    ifTrue: [ranges last at: 2 put: end - 1]
                    ifFalse: [ranges add: {start. end - 1}]].
        start := end].
    ranges ifEmpty: [self error: 'Empty character domain'].
    ^ ranges asArray
!
scalars: chars
    ^ ((chars ifNil: ['']) asArray collect: [:c | c codePoint]) asSet
!
limit: codec
    codec = 'ascii' ifTrue: [^ 127].
    (#('iso-8859-1' 'latin-1') includes: codec) ifTrue: [^ 255].
    (codec isNil or: [codec = 'utf-8']) ifTrue: [^ 16r10FFFF].
    self error: 'Unsupported character codec'
! !
