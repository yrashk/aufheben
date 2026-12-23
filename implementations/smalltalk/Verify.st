| matched calls replays root |
matched := 0. calls := 0. replays := 0.
root := '../../fixtures' asFileReference.
{root. root / 'oracle'} do: [:dir |
    (dir files select: [:f | f extension = 'json']) do: [:file | | data |
        data := AufhebenProtocol normalize: (STONJSON fromString: file contents).
        (data at: 'runs') do: [:run | | req result witness context |
            context := file basename, ' ', (run at: 'seed') printString.
            req := Dictionary newFrom: {
                'program' -> (run at: 'program'). 'seed' -> (run at: 'seed').
                'budget' -> (run at: 'budget' ifAbsent: [(data at: 'settings') at: 'test_cases'])}.
            result := AufhebenProtocol encode: (AufhebenProtocol answer: (AufhebenProtocol decode: req)).
            ((result at: 'trace') = (run at: 'trace') and: [(result at: 'result') = (run at: 'result')])
                ifFalse: [self error: 'History mismatch in ', context].
            matched := matched + 1.
            calls := calls + (run at: 'trace') size.
            ((result at: 'result') at: 'status') = 'fail' ifTrue: [
                witness := (result at: 'result') at: 'blob'.
                req at: 'op' put: 'replay'; at: 'blob' put: witness.
                result := AufhebenProtocol encode: (AufhebenProtocol answer: (AufhebenProtocol decode: req)).
                ((result at: 'event') = (run at: 'trace') last and: [(result at: 'blob') = witness])
                    ifFalse: [self error: 'Replay mismatch in ', context].
                replays := replays + 1]]]].
(matched > 0 and: [replays > 0]) ifFalse: [self error: 'Missing histories or replays'].
Stdio stdout print: matched; nextPutAll: ' histories, '; print: calls;
    nextPutAll: ' callbacks, '; print: replays; nextPutAll: ' replays, 0 skipped'; lf!
