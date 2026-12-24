# origin-persistence — Single reporting can hide a stored shrink discovery

**Safety and reachability, high confidence.** At 32125f28,
`properties/public_history.py:40–65` follows one displaced failure and
lines 66–90 check two origins without storage. The [scan](../existing-assertions.md)
misses the combination. A failure first observed during shrinking can be
saved silently, then win single reporting at reuse. An early exit can
also demote the previously reported failure.

## Witness

I used hegeltest 0.6.1 with libhegel 0.53.8, a fresh local directory per
history, database key A, seed 3 and budget 1. Draw one integer in [255,256].
At two fixed sites raise ValueError(255) for L = 255 and IndexError(256)
for H = 256. Each letter below represents one callback or one reported
exception. Stop is `stop_on_first_failure`, multiple is
`report_multiple_failures`. Only store enables generate and shrink.
All later runs enable reuse alone with no supplied blob.

| Step | Stop | Multiple | Failing values | Calls | Reports |
|---|---|---|---|---|---|
| store | off | off | L H | LLLLLLHHL | L |
| reveal | on | on | L H | HLHL | HL |
| narrow | on | off | L H | HH | H |
| restore | on | on | L H | HH | H |
| revive | on | on | L | HLL | L |
| clear | on | on | none | L | none |
| empty | on | on | L H | none | none |

Store emits one generation observation for L, one shrink observation for H
and one final observation for L. Both recordings survive. At narrow the
first primary failure ends reuse and displaces L to secondary. Restore
still finds H in primary, preventing secondary replay. Passing H exposes L.

## Distinguishing controls

* With stop off only at narrow, calls are HLHL with L reported. Restore
  again calls HLHL and reports HL. Single reporting alone did not demote L.
* The stored integer bytes end in `ff00` for 255 and `0001` for 256, with
  identical prefixes. Shortlex compares serialized bytes. For [256,257],
  reveal calls LHHL and narrow calls LL. Numeric sorting would miss the
  reversal at [255,256].
* On [0,1] the same seed stores an unreported H during shrinking and
  reveal calls LHHL. Omitting shrink at store leaves reveal calling LL
  and a reuse run failing only on H returns after L. This excludes fresh
  generation as the explanation for H.

The pinned [runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L420-L457)
orders primary entries and gates secondary reuse. Lines 522–548 stop
early only when both flags allow it. Lines 897–906 reconcile before
reporting, lines 1018–1038 save all live recordings and demote old ones,
and lines 1079–1086 select the reported minimum. These are local original
observations. No native scores or open questions.
