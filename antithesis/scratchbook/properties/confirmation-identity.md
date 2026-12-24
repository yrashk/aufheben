# confirmation-identity — A hidden exception site changes confirmation

**Safety and reachability, high confidence.** The [scan](../existing-assertions.md)
at 5ba713ce separates failure origins by draw. Retained Python
`tests/test_runner.py:389–408` changes failure to success and lines
739–784 check chaining and multiple failures. Here every callback draws
the same value and raises the same outer exception at the same site.
Only the location of an exception suppressed from display changes.

## Witness

In hegeltest 0.6.1 with libhegel 0.53.8 use seed 0, budget one,
database disabled, generate only, quiet verbosity and
`nondeterminism_strictness=h.NondeterminismStrictness.error`.
Reset calls before every run. Keep the two KeyError sites on separate lines.

```python
def prop(tc):
    calls.append(tc.draw(g.integers(0, 0)))
    try:
        if len(calls) >= n:
            raise KeyError(0)
        raise KeyError(0)
    except LookupError:
        raise ValueError("outer") from None
```

I observed Flaky on exactly call n for each n from 2 through 6. For 2
and 6 the observer saw a failing generation only. At 7 all six calls
completed with the initial identity and the run reported ValueError.
Generation and final observations both carried `AAEAAAAACgEAAAAA`.
This distinguishes a hidden site change even when all classes, arguments
and draw values agree.

## Controls

* Use one inner raise site, `raise typ(i)`, where i is the call number.
  Constant KeyError with changing arguments reports ValueError with
  context KeyError(6). Switching typ from KeyError to IndexError at
  n from 2 through 6 again raises Flaky on n.
* Switch type on 6 with strictness quiet. Across four runs I saw eight
  callbacks and a reported ValueError with context IndexError(6),
  no reproduction note and no final observation. Capturing the last
  exception unconditionally would report the wrong argument.
* Supply the ordinary blob above to the single-site variant. With
  strictness error and n = 1 or 2 the run reports ValueError after one
  call with context IndexError(1) or KeyError(1) respectively. Neither
  emits case observations. The same recording can reproduce either origin.

Python `hegel/runner.py:173–189` follows context when cause is absent.
Lines 454–476 retain exceptions by origin and capture request. The pinned
[confirmation loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L2921-L2943)
checks realized choices and origin. Lines 3229–3244 handle verdict
mismatches in the execution cache. No timing, absolute paths or traceback
text enter this observation. Local original evidence only. No open questions.

## Graph replay follow-up

At switch two the original makes 32 callbacks and emits a graph. At
switches three through five it makes 57 plus the switch index and emits
the same graph for that singleton. A switch at six instead yields no
graph. The driver verifies the state header, longest choice count and
encoded integer and compares full bytes across confirmation histories.

The pinned [state writer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/blob.rs#L135-L142)
includes entropy and graph state. The [reader's retry contract](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L233-L248)
allows a miss when a callback attempts another draw. On the zero
singleton at seed zero, the saved graph was
`Av////8DKX4dFDwiCc4BAAAAAgAAAAABAAAAAwAAAF/5y2MjPKOoAAAAANYbbz3ZQpI7AAAAAB4o6nsx+FcfAAAAAAsAAAABAAAAAAoBAAAAAAEAAAABAAAAAA==`.
Passing or exhausting the tape on calls 1–28 still allows a failure on
call 29. Moving the failure to call 30 gives DidNotReproduce. Replacing
the graph with the ordinary singleton hint stops both controls at four.
Native Python rejects the graph before the callback.
