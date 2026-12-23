*> Set ah-seed, ah-budget, ah-min, ah-max and ah-arity before ah-check.
*> The caller supplies an ah-property paragraph. Read ah-input(1) through
*> ah-input(ah-arity) there and set ah-failed to true on a counterexample.
copy "aufheben-data.cpy".
copy "recordings-data.cpy".
01 ah-arity binary-long value 1.
01 ah-shrink binary-char value 1.
01 ah-inputs.
    02 ah-input binary-long occurs 128.
01 ah-result pic x(16).
    88 ah-passed value 'passed'.
    88 ah-failed value 'failed'.
    88 ah-invalid value 'invalid'.
    88 ah-unstable value 'unstable'.
    88 ah-fixed value 'not reproduced'.
01 ah-cases binary-long.
01 ah-probes binary-long.
01 ah-initial-blob pic x(16384).
01 ah-blob pic x(16384).

*> Private search state.
01 ah-best-inputs.
    02 ah-best binary-long occurs 128.
01 ah-index binary-long.
01 ah-site binary-long.
01 ah-target binary-long.
01 ah-good binary-long.
01 ah-bad binary-long.
01 ah-progress binary-char.
01 ah-bits binary-long.
01 ah-text pic -(10)9.
