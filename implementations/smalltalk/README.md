# Smalltalk on Pharo

Load [Aufheben.st](Aufheben.st) in Pharo. A generator block receives
one case stream. The property block answers a Boolean. The result is
the first failing value, or `nil` when every example passes.

```smalltalk
| result |
result := Aufheben
    seed: 42 cases: 100
    draw: [:sample | sample integerFrom: -100 to: 100]
    check: [:x | x * x >= 0]
```

Change the property to `[:x | x >= 0]` and the range to −2 through 4.
Zero passes, then −1 fails. The first draw uses the simplest example
when the budget exceeds one. Later cases receive independent streams.
Use `sample boolean: 0.25` for a biased Boolean. Calling a stream several
times advances its choices in order.

## Running the port

Tested on x86-64 Linux with Pharo 13.1.0 snapshot 471805b and VM
10.3.13. Set `PHARO` to the absolute path to the headless launcher
and `PHARO_IMAGE` to the image. In this directory run

```sh
"$PHARO" "$PHARO_IMAGE" st --no-source --quit Aufheben.st Protocol.st Tests.st Verify.st
./worker.sh
```

The [verifier](Verify.st) matched 264 frozen histories and 8,679 callbacks
with 475 histories skipped. The [worker](Protocol.st) matched 126
sampled programs across 21 scalar generation families. These cover
weighted Booleans, landmark and wide integer sampling, filters, health
checks and exhaustion. The public property runner returns unshrunk
examples. General shrinking, failure tapes, replay, mutation and
compound generation traces remain open.
