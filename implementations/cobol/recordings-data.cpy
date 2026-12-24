*> Public inputs and results. Only read the results when rec-ok is 1.
01 rec-small binary-char unsigned.
01 rec-small-count binary-long.
01 rec-small-values.
    02 rec-small-choice binary-char unsigned occurs 66.
01 rec-blob pic x(16384).
01 rec-low pic x(4096).
01 rec-high pic x(4096).
01 rec-value pic x(4096).
*> rec-replay-dependent keeps signed decimal parents in draw order.
01 rec-parents.
    02 rec-parent pic x(4096) occurs 2.
01 rec-inner-low pic x(4096).
01 rec-inner-high pic x(4096).
01 rec-canonical pic x(16384).
01 rec-ok usage binary-char.
*> Fixed lists have no length marker on tape. Supply rec-list-size separately.
01 rec-list-size usage binary-long.
*> A sum of 128 signed 64-bit integers has at most 22 decimal digits.
01 rec-list-sum pic s9(22) packed-decimal.
*> rec-replay-bounded-list takes these bounds and returns rec-list-size.
01 rec-list-min usage binary-long.
01 rec-list-max usage binary-long.
01 rec-list-probability pic 9v9(18) packed-decimal.
01 rec-denominator usage binary-long.
01 rec-factor usage binary-long.
01 rec-units pic 9(19) packed-decimal.
01 rec-next usage binary-char.
    88 rec-done value 0.
    88 rec-marker value 1.
    88 rec-integer value 2.
01 rec-capture usage binary-char.
01 rec-list-values.
    02 rec-element pic x(20) occurs 1024.
*> rec-replay-counted uses the first choice as rec-list-size.
*> Set rec-sized to 1 to divide rec-high by the count for subsequent draws.
01 rec-sized usage binary-char.
*> After rec-replay-counted, rec-list-sum excludes the length.
*> Use rec-check-counted to apply a filter and inclusive failure window.
01 rec-by-total binary-char value 0.
01 rec-even-only binary-char value 0.
01 rec-multiple binary-long-long value 1.
01 rec-fail-at pic x(4096).
01 rec-fail-through pic x(4096).
01 rec-failed binary-char.
01 rec-subject binary-long-long.
01 rec-subject-text pic z(18)9.
01 rec-window-value pic x(4096).
01 rec-element-high pic x(11).
01 rec-share pic z(9)9.
01 rec-list-mode usage binary-char.
01 rec-needed usage binary-long.
01 rec-taken usage binary-long.
01 rec-written usage binary-long.
01 rec-digit usage binary-long.
01 rec-alphabet pic x(64) value 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'.
01 rec-envelope pic x(16384).
01 rec-data pic x(1048576).
01 rec-bytes pic x(1536).
01 rec-size usage binary-long.
01 rec-limit usage binary-long.
01 rec-out-size usage binary-long-long.
01 rec-pos usage binary-long.
01 rec-i usage binary-long.
01 rec-j usage binary-long.
01 rec-k usage binary-long.
01 rec-acc usage binary-long.
01 rec-pad usage binary-long.
01 rec-bits usage binary-long.
01 rec-width usage binary-long.
01 rec-tag usage binary-long.
01 rec-len usage binary-long-long.
01 rec-count usage binary-long-long.
01 rec-depth usage binary-long.
01 rec-frames.
    02 rec-left usage binary-long-long occurs 101.
01 rec-used usage binary-long.
01 rec-negative usage binary-char.
01 rec-limbs.
    02 rec-part usage binary-long occurs 412.
01 rec-carry usage binary-long-long.
01 rec-chunk pic 9(9).
01 rec-leading pic z(8)9.
01 rec-a pic x(4096).
01 rec-b pic x(4096).
01 rec-order usage binary-long.
01 rec-check pic x(4096).
copy "deflate-data.cpy".

*> Product slots use I for an integer, B for a stored Boolean and
*> 0 or 1 for a forced Boolean. Results are in rec-element.
01 rec-product.
    02 rec-slot occurs 64.
        03 rec-kind pic x.
        03 rec-minimum pic x(11).
        03 rec-maximum pic x(11).
01 rec-slot-index binary-long.
