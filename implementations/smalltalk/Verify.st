| matched skipped calls root |
matched := 0. skipped := 0. calls := 0.
root := '../../fixtures' asFileReference.
{root. root / 'oracle'} do: [:dir |
    (dir files select: [:f | f extension = 'json']) do: [:file | | data |
        data := STONJSON fromString: file contents.
        (data at: 'runs') do: [:run | | program req result |
            program := run at: 'program'.
            ((#('boolean' 'weighted' 'integer' 'dependent' 'affine' 'sample') includes: (program at: 'kind'))
                and: [(program includesKey: 'fail_at') not]) ifTrue: [
                req := Dictionary newFrom: {
                    'program' -> program. 'seed' -> (run at: 'seed').
                    'budget' -> (run at: 'budget' ifAbsent: [(data at: 'settings') at: 'test_cases'])}.
                result := AufhebenProtocol encode: (AufhebenProtocol answer: (AufhebenProtocol decode: req)).
                ((result at: 'trace') = (run at: 'trace') and: [(result at: 'result') = (run at: 'result')])
                    ifFalse: [self error: file basename, ' ', (run at: 'seed') printString].
                matched := matched + 1.
                calls := calls + (run at: 'trace') size]
            ifFalse: [skipped := skipped + 1]]]].
matched = 0 ifTrue: [self error: 'No supported histories'].
Stdio stdout print: matched; nextPutAll: ' histories, '; print: calls;
    nextPutAll: ' callbacks, '; print: skipped; nextPutAll: ' skipped'; lf!
