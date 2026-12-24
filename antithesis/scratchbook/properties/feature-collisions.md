# F526 · Events and target features

Pinned d5c3c738 native/data_source.rs 557–590 records separate target
and event collections shared across clones. test_runner.rs 3284–3314
passes them to observation even on rejection. The integrity, recovery
and wildcard probes agree that the last event wins the visible key
regardless of registration order. The occupied target label must still
reject a duplicate. Removing the masking events on the second callback
must expose that case’s score.

[Programs and reports](../../../properties/README.md#feature-collisions-f526)
compare exact nodes, labels, phases, calls, errors and recordings on
the original Python package and its adaptation. At seed 0 budget 3
the smallest schedule here uses a parent integer and empty child. With
one score and two events on zero the three visible values are −7, 79,
79. A stale-event mutation changes the latter values. Removing failure
replays 79 four times. The adaptation initially stopped at generation.

Sequential handles only. This tests callback lifetime, protocol keys,
retry limits and compatibility with replay. Concurrent event order,
statistics and optimizer learning are separate questions. No distributed
or authorization boundary is involved.
