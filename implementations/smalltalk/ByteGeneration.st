(Object << #AufhebenByteGeneration package: 'Aufheben') install!

!AufhebenByteGeneration class methodsFor: 'portable traces'!
answer: request
    | p trace result budget |
    p := request at: 'program'.
    (p includesKey: 'fail_at') ifTrue: [self error: 'Unsupported byte shrinking'].
    trace := OrderedCollection new.
    budget := request at: 'budget' ifAbsent: [32].
    "No choices means the empty domain is exhausted after one example."
    ((p at: 'kind') = 'text' and: [(self textIntervals: p) isEmpty])
        ifTrue: [budget := budget min: 1].
    result := Aufheben seed: (request at: 'seed') cases: budget
        draw: [:case | self draw: p on: case]
        judge: [:value | #pass] suppressFilter: false
        observe: [:x :verdict :nodes |
            trace add: (Dictionary newFrom: {'phase' -> 'generate'. 'draws' -> {x}.
                'choice_nodes' -> nodes. 'verdict' -> verdict asString})].
    ^ Dictionary newFrom: {'trace' -> trace asArray. 'result' -> result}
!
textIntervals: program
    | intervals scalars |
    (program includesKey: 'alphabet') ifFalse: [
        ^ program at: 'intervals' ifAbsent: [#((0 16rD7FF) (16rE000 16r10FFFF))]].
    intervals := OrderedCollection new.
    scalars := ((program at: 'alphabet') asArray collect: [:c | c codePoint]) asSet asSortedCollection.
    scalars do: [:n |
        (intervals notEmpty and: [intervals last second + 1 = n])
            ifTrue: [intervals last at: 2 put: n]
            ifFalse: [intervals add: {n. n}]].
    ^ intervals asArray
!
draw: program on: stream
    | kind |
    kind := program at: 'kind'.
    kind = 'text' ifTrue: [^ stream textFrom: (program at: 'minimum') to: (program at: 'maximum')
        intervals: (self textIntervals: program)].
    kind = 'binary' ifTrue: [
        ^ stream binaryFrom: (program at: 'minimum') to: (program at: 'maximum')].
    kind = 'uuid' ifTrue: [
        ^ stream uuidVersion: (program at: 'version') allowNil: (program at: 'allow_nil')].
    kind = 'ipv6' ifTrue: [
        ((program at: 'mixed') and: [(stream integerFrom: 0 to: 1) = 0])
            ifTrue: [^ stream ipv4].
        ^ stream ipv6].
    kind = 'ipv4' ifTrue: [
        (program includesKey: 'base') ifFalse: [^ stream ipv4].
        ^ stream ipv4Base: (program at: 'base') prefix: (program at: 'prefix')].
    self error: 'Unsupported byte generator'
! !

!AufhebenStream methodsFor: 'byte strings'!
sizedLengthFrom: minimum to: maximum
    | u probability |
    minimum = maximum ifTrue: [^ minimum].
    u := self unit.
    u = 0 ifTrue: [^ maximum].
    probability := 1 - (1.0 / (2 + ((minimum max: 5) min: (maximum - minimum) / 2))).
    ^ maximum min: minimum + (u ln / probability ln) truncated
!
sizedChoice: type pool: pool constraints: constraints draw: draw
    | value |
    value := simple ifTrue: [pool first] ifFalse: [
        self unit < (0.5 min: pool size * 0.01)
            ifTrue: [self pick: pool] ifFalse: [draw value]].
    nodes add: (Dictionary newFrom: {'type' -> type. 'value' -> value.
        'constraints' -> constraints. 'was_forced' -> false}).
    ^ value
!
binaryFrom: minimum to: maximum
    | pool |
    (minimum between: 0 and: maximum) ifFalse: [self error: 'Invalid byte length'].
    pool := OrderedCollection with: {'bytes'. (ByteArray new: minimum) base64Encoded}.
    (minimum = 0 and: [maximum > 0]) ifTrue: [pool add: {'bytes'. #[0] base64Encoded}].
    (1 between: minimum and: maximum) ifTrue: [pool add: {'bytes'. #[255] base64Encoded}].
    ^ self sizedChoice: 'bytes' pool: pool
        constraints: (Dictionary newFrom: {'min_size' -> minimum. 'max_size' -> maximum})
        draw: [| data |
            data := ByteArray new: (self sizedLengthFrom: minimum to: maximum).
            1 to: data size do: [:i | data at: i put: (self word >> 32 bitAnd: 255)].
            {'bytes'. data base64Encoded}]
! !

!AufhebenStream methodsFor: 'network addresses and identifiers'!
hex128: value
    | digits |
    digits := (value printStringBase: 16) asLowercase.
    ^ (String new: 32 - digits size withAll: $0), digits
!
unsigned64
    ^ self integerFrom: 0 to: 16rFFFFFFFFFFFFFFFF
!
uuidVersion: version allowNil: allowNil
    | hi lo |
    (allowNil and: [self boolean: 0.1]) ifTrue: [^ self hex128: 0].
    hi := self unsigned64. lo := self unsigned64.
    version = 0
        ifTrue: [(hi = 0 and: [lo = 0]) ifTrue: [lo := 1]]
        ifFalse: [
            hi := (hi bitAnd: 16rFFFFFFFFFFFF0FFF) bitOr: version << 12.
            lo := (lo bitAnd: 16r3FFFFFFFFFFFFFFF) bitOr: 16r8000000000000000].
    ^ self hex128: hi << 64 + lo
!
specialAddress: ranges
    | range |
    range := ranges at: (self integerFrom: 0 to: ranges size - 1) + 1.
    ^ range first + (self integerFrom: 0 to: (1 << range second) - 1)
!
dotted: value
    ^ '.' join: (#(24 16 8 0) collect: [:n | (value >> n bitAnd: 255) printString])
!
ipv4Base: base prefix: bits
    | high |
    (bits between: 0 and: 32) ifFalse: [self error: 'Invalid IPv4 prefix'].
    high := base + (1 << (32 - bits)) - 1.
    (base >= 0 and: [high < (1 << 32)]) ifFalse: [self error: 'Invalid IPv4 base'].
    ^ self dotted: (self integerFrom: base to: high)
!
ipv4
    (self integerFrom: 0 to: 1) = 0 ifTrue: [
        ^ '.' join: ((1 to: 4) collect: [:i | (self integerFrom: 0 to: 255) printString])].
    ^ self dotted: (self specialAddress: self class ipv4Ranges)
!
ipv6
    (self integerFrom: 0 to: 1) = 0 ifTrue: [
        | hi |
        hi := self unsigned64.
        ^ self hex128: hi << 64 + self unsigned64].
    ^ self hex128: (self specialAddress: self class ipv6Ranges)
! !

!AufhebenStream class methodsFor: 'special networks'!
ipv4Ranges
    "Network base and host-bit count in Hegel special.rs order. See LICENSE.hegel."
    ^ #(
        (16r0 24)
        (16rA000000 24)
        (16r64400000 22)
        (16r7F000000 24)
        (16rA9FE0000 16)
        (16rAC100000 20)
        (16rC0000000 8)
        (16rC0000000 3)
        (16rC0000008 0)
        (16rC0000009 0)
        (16rC000000A 0)
        (16rC00000AA 0)
        (16rC00000AB 0)
        (16rC0000200 8)
        (16rC01FC400 8)
        (16rC034C100 8)
        (16rC0586300 8)
        (16rC0A80000 16)
        (16rC0AF3000 8)
        (16rC6120000 17)
        (16rC6336400 8)
        (16rCB007100 8)
        (16rF0000000 28)
        (16rFFFFFFFF 0)
    )
!
ipv6Ranges
    "Network base and host-bit count in Hegel special.rs order. See LICENSE.hegel."
    ^ #(
        (16r1 0)
        (16r0 0)
        (16rFFFF00000000 32)
        (16r64FF9B000000000000000000000000 32)
        (16r64FF9B000100000000000000000000 80)
        (16r1000000000000000000000000000000 64)
        (16r20010000000000000000000000000000 105)
        (16r20010000000000000000000000000000 96)
        (16r20010001000000000000000000000001 0)
        (16r20010001000000000000000000000002 0)
        (16r20010002000000000000000000000000 80)
        (16r20010003000000000000000000000000 96)
        (16r20010004011200000000000000000000 80)
        (16r20010010000000000000000000000000 100)
        (16r20010020000000000000000000000000 100)
        (16r20010DB8000000000000000000000000 96)
        (16r20020000000000000000000000000000 112)
        (16r2620004F800000000000000000000000 80)
        (16rFC000000000000000000000000000000 121)
        (16rFE800000000000000000000000000000 118)
    )
! !

!AufhebenStream methodsFor: 'text choices'!
scalarAt: position ranges: ranges start: start stop: stop
    "Prioritize 0 through Z, then the earlier characters in reverse order.
    Positions are zero based and never require materializing the Unicode alphabet."
    | index |
    index := position.
    position < (stop - start)
        ifTrue: [index := position + start]
        ifFalse: [position < stop ifTrue: [index := stop - 1 - position]].
    ranges do: [:range | | length |
        length := range last + 1 - range first.
        index < length ifTrue: [^ Character value: range first + index].
        index := index - length].
    self error: 'Invalid character index'
!
textFrom: minimum to: maximum intervals: ranges
    | size start stop first pool constraints scalar |
    (minimum between: 0 and: maximum) ifFalse: [self error: 'Invalid text size'].
    ranges isEmpty ifTrue: [
        minimum = 0 ifTrue: [^ ''].
        self error: 'Empty character domain'].
    size := 0. start := 0. stop := 0.
    ranges do: [:range | | lo end |
        lo := range first. end := range last + 1.
        size := size + end - lo.
        start := start + (((end min: 48) - lo) max: 0).
        stop := stop + (((end min: 90) - lo) max: 0)].
    stop := stop + 1 min: size.
    scalar := [:i | self scalarAt: i ranges: ranges start: start stop: stop].
    first := scalar value: 0.
    pool := OrderedCollection with: (String new: minimum withAll: first).
    (minimum = 0 and: [maximum > 0]) ifTrue: [pool add: ''].
    #(1 2) do: [:n | (n between: minimum and: maximum) ifTrue: [
        pool add: (String new: n withAll: first)]].
    self class specialStrings do: [:string |
        ((string size between: minimum and: maximum) and: [
            string allSatisfy: [:c | ranges anySatisfy: [:range |
                c codePoint between: range first and: range last]]]) ifTrue: [pool add: string]].
    constraints := Dictionary newFrom: {'min_size' -> minimum. 'max_size' -> maximum.
        'intervals' -> ranges}.
    ^ self sizedChoice: 'string' pool: pool constraints: constraints draw: [
        | subset n |
        subset := (1 to: (self pick: (1 to: (size min: 10)))) collect: [:i |
            | index |
            index := size <= 256
                ifTrue: [self pick: (0 to: size - 1)]
                ifFalse: [
                    self unit < 0.2
                        ifTrue: [self pick: (256 to: size - 1)]
                        ifFalse: [self pick: (0 to: 255)]].
            scalar value: index].
        n := self sizedLengthFrom: minimum to: maximum.
        String streamContents: [:out | n timesRepeat: [out nextPut: (self pick: subset)]]]
! !

!AufhebenStream class methodsFor: 'text constants'!
specialStrings
    "Hegel GLOBAL_CONSTANTS_STRINGS in draw order. See LICENSE.hegel."
    ^ #(
        'undefined'
        'null'
        'NULL'
        'nil'
        'NIL'
        'true'
        'false'
        'True'
        'False'
        'TRUE'
        'FALSE'
        'None'
        'none'
        'if'
        'then'
        'else'
        '__dict__'
        '__proto__'
        '0'
        '1e100'
        '0..0'
        '0/0'
        '1/0'
        '+0.0'
        'Infinity'
        '-Infinity'
        'Inf'
        'INF'
        'NaN'
        '999999999999999999999999999999'
        ',./;''[]\-=<>?:"{}|_+!!@#$%^&*()`~'
        'Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±'
        'Ⱥ'
        'Ⱦ'
        'æœÆŒﬀʤʨß'
        '(╯°□°）╯︵ ┻━┻)'
        '😍'
        '🇺🇸'
        '🏻'
        '👍🏻'
        'الكل في المجمو عة'
        '᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜'
        'กา'
        'ก ำกำ'
        '𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠'
        '𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌'
        '𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈'
        '𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰'
        '𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘'
        'ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥'
        'NUL'
        'COM1'
        'LPT1'
        'Scunthorpe'
        'Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣'
        'मनीष منش'
        'पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله'
        'lorem لا بسم الله ipsum 你好1234你好'
    ), {String streamContents: [:out |
        #(97 10 98 13 99 133 100 11 101 12 102 8232 103 8233 104 13 10 105)
            do: [:n | out nextPut: (Character value: n)]]}
! !
