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

## Nested Boolean properties

A tuple sends a nested list to the property. This check fixes two Boolean
endpoints and leaves the other choices free.

```logtalk
:- object(endpoints).
    :- public(holds/1).
    holds([false, [true, _], _]).
:- end_object.

:- object(product_example).
    :- public(run/0).
    run :-
        G = tuple([boolean(0.0), tuple([boolean(1.0), boolean(0.5)]), boolean(0.25)]),
        hegel::check(G, 42, 24, endpoints, passed(24)).
:- end_object.
```

## Reproduce

Tested on Logtalk 3.104.0 with SWI-Prolog 9.2.9. Set the standard
`LOGTALKHOME` and `LOGTALKUSER` variables and run here.

```sh
swipl -q -f none -s "$LOGTALKHOME/integration/logtalk_swi.pl" -s loader.pl -g test -t halt
./worker.sh
```

The worker matched 126 inputs across 21 sampled generation families.
Its trace endpoint shares the [SWI-Prolog engine](../prolog/README.md).
The four Boolean stream campaigns matched 192 histories and
1,024 callbacks. The object tests exercise property dispatch separately. Scalar filters
and exhaustion are supported by the shared endpoint. Failure blobs,
general shrinking and variable-length sequences remain open.
