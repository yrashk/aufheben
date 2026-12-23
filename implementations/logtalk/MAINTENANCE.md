# Maintenance

## Replaying an object property

The `check/6` and `replay/5` messages delegate integer and dependent
draws to the [shared reducer](../prolog/MAINTENANCE.md#reducing-a-callback-failure).
Each trial dispatches `holds/1` to the supplied object. The caller receives
the history and `counterexample(Value, Blob)` separately. Replay checks
the final tape with the current object and generator. Keep the history
if you need earlier attempts. The older `replay/3` checks a term directly.

The clock examples in [properties.lgt](properties.lgt) compare `rem` with
`mod` on the recorded −1. The distance example checks a genuinely shorter
trip and replays it with both equations. Final values and blobs agree
with the pinned reference on those examples. The local reducer uses its
own probe order.

```sh
swipl -q -f none -s "$LOGTALKHOME/integration/logtalk_swi.pl" \
  -s loader.pl -g test -t halt
```

## Reproduce

The worker matched all 24 ranked IP address and UUID histories.
Its trace endpoint shares the [SWI-Prolog engine](../prolog/README.md).
The four Boolean stream campaigns matched 192 histories and
1,024 callbacks. The object tests exercise property dispatch separately. Scalar filters
and exhaustion are supported by the shared endpoint. Replay covers single floats, integers and integer lists. Variable-length integer lists support replay. General shrinking and variable-length generation remain open.
