# Logtalk

## Ask an object to check a value

Define a property with a public `holds/1` message. The runner sends that
message once per draw.

```logtalk
:- object(nonnegative).
    :- public(holds/1).
    holds(X) :- X >= 0.
:- end_object.

:- object(example).
    :- public(run/0).
    run :-
        hegel::check(integer(-2,4), 42, 2, nonnegative, Failed),
        Failed = counterexample(-1),
        hegel::replay(nonnegative, Failed, fail).
:- end_object.
```

### What to expect

Zero passes. The second draw is −1, which contradicts the property. The last
message checks that the counterexample still fails.

---

A property object answers `holds/1`. The runner sends that message once
per generated value. Save a counterexample term to check it against
another property.

Load [loader.pl](loader.pl) with the SWI-Prolog integration. The examples
in [properties.lgt](properties.lgt) include replay against a changed
predicate. This replay checks a value directly. It does not decode
failure blobs or shrink counterexamples.

## Reproduce

Tested on Logtalk 3.104.0 with SWI-Prolog 9.2.9. Set the standard
`LOGTALKHOME` and `LOGTALKUSER` variables and run here.

```sh
swipl -q -f none -s "$LOGTALKHOME/integration/logtalk_swi.pl" -s loader.pl -g test -t halt
./worker.sh
```

The worker matched 126 inputs across 21 sampled generation families.
Its trace endpoint shares the [SWI-Prolog engine](../prolog/README.md).
The object tests exercise property dispatch separately. Scalar filters
and exhaustion are supported by the shared endpoint. Failure blobs,
general shrinking and compound traces remain open.
