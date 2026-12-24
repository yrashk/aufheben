# Byte targets

High priority, safety and reachability. The [existing scan](../existing-assertions.md)
at bf8590da distinguishes numeric scores but cannot test width retention.
The pinned [byte step](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L480-L497)
treats bytes as unsigned big-endian, pads to the current width and
validates length. The [law](https://github.com/yrashk/aufheben/blob/c5e736e84794521c6dd745a6c7be5ce048502ecd/properties/public_history.py#L1405-L1445)
uses a plain ten-draw warm-up to verify the starting value before comparing
the [public calls](https://github.com/yrashk/aufheben/blob/c5e736e84794521c6dd745a6c7be5ce048502ecd/baselines/python_history.py#L539-L547).
A single raw byte record uses tag 03, a little-endian length and the
unaltered bytes. Compare the independently assembled hint before accepting
the replay checks.

## Seed seven, budget fifteen

* F394 carry. Score proximity to 256. With lengths 1–2 the probes ff,
  0100, 0102, 00ff fail on the padded 255. Bounded uses length one
  and fails on fe after ff. A mutation replaces the saved 00ff by ff,
  changing an interrupted replay to a completed miss on both frontends.
* F395 empty. Allow lengths 0–2, reward proximity to one and fail on 00.
  The empty warm-up leader takes steps to 01, 03 and 00. Padded uses a
  generated fixed width of three to eight bytes. Its first improvement
  reaches one without shortening.

Replay preserves the predicate. Repair toggles one leading zero, preserving
the numeric value. Short allows one fewer byte and records every interrupted
callback. See [first](../../../properties/reports/public-octets.json) and
[fresh](../../../properties/reports/public-octets-fresh.json) reports.
All scoring histories error on native Python. Unscored replay agreement
does not establish native search support.
