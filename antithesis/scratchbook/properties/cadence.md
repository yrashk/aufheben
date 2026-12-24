# Interleaved optimization

High confidence, safety and reachability. Follow-up to the competing
labels review at 58e25ffe. The pinned [schedule](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L133-L231)
changes at 1000. The [integer step limit](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L383-L421)
is 2²⁰. A plain generation run supplies each fresh value at its absolute
call index. The [model](https://github.com/yrashk/aufheben/blob/c5e736e84794521c6dd745a6c7be5ce048502ecd/properties/public_history.py#L226-L336)
builds each monotone climb using cumulative steps, doubling then bisecting
to the limit. It includes the unsuccessful opposite probe on every sweep.

## One-draw witness

With seed zero and k=2, score negative distance from 1234567890123456
over [0,2⁵²]. Disable database use. Enable generation and targeting.

* F392 single, split and tail. Budgets 999, 1000 and 1001 give alternating
  phase lengths [499,500], [200,200,200,200,200] and [200,200,200,200,200,1].
  Generation resumes at plain position 401. Quarter varies the first
  allocation. At 1608 fresh records shorten two generation blocks to
  two and 83 cases. Changing one phase or taking the wrong draw at
  position 401 fails even with the same number of calls.
* F393 cut and reach. Fail at 448897693287285. Floor division of the
  available half-budget by four allows 200 probes at 1607 and 201 at
  1608. Only the latter fails. Replay and repair remove scores, use
  the original verified recording and change the predicate by one.

The [first](../../../properties/reports/public-cadence.json) and
[fresh](../../../properties/reports/public-cadence-fresh.json) reports
summarize phase lengths and endpoints. All events enter comparison and
the digest. This model excludes cases too close to the peak to sustain
strict improvement, ties during a climb and nondeterministic objectives.
