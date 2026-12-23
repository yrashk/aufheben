*> Set maximum (0..65), sized (0 or 1) and the usual seed and budget.
*> Set ah-accepted to zero before ah-finish-counted to discard a case.
01 ah-maximum binary-long.
01 ah-sized binary-char.
01 ah-accepted binary-char.
01 ah-counted-tape.
    02 ah-count binary-char unsigned.
    02 ah-reading binary-char unsigned occurs 65.
01 ah-counted-raw redefines ah-counted-tape.
    02 ah-slot binary-char unsigned occurs 66.
01 ah-limit binary-long.
01 ah-donor.
    02 ah-old-count binary-char unsigned.
    02 ah-old-reading binary-char unsigned occurs 65.
01 ah-counted-valid binary-long.
01 ah-retries binary-long.
01 ah-prefix binary-long.
01 ah-pos binary-long.
01 ah-first-slot binary-long.
01 ah-second-slot binary-long.
01 ah-seen-count binary-long.
*> For a budget of 1000 the rejection cutoff is 458 + 100*999.
01 ah-counted-history.
    02 ah-seen pic x(66) occurs 101500.

*> Optional counted-reduce.cpy. A negative upper threshold disables failure.
*> Set ah-total-only for a sum window. Shrinking requires ah-fail-at = 0.
01 ah-shrink-total binary-char value 0.
01 ah-total-only binary-char value 0.
01 ah-subject binary-long.
01 ah-subject-index binary-long.
01 ah-fail-at binary-long value 0.
01 ah-fail-through binary-long value -1.
01 ah-divisor binary-long value 1.
01 ah-even binary-char value 0.
01 ah-phase pic x(10).
01 ah-verdict pic x(11).
01 ah-consumed binary-long.
01 ah-improved binary-char.
01 ah-element-start binary-long.
01 ah-sweeps binary-long.
01 ah-probe-value binary-long.
01 ah-candidate binary-long.
01 ah-frequencies.
    02 ah-repeats binary-long occurs 66.
01 ah-kept binary-long.
01 ah-extra binary-long.
01 ah-neighbour binary-long.
01 ah-single-cache.
    02 ah-single-tried binary-char occurs 11.
01 ah-minimum binary-long.
01 ah-short-bound binary-long.
01 ah-coordinate-index binary-long.
01 ah-first-longer binary-long.
01 ah-site-cache.
    02 ah-site occurs 2.
        03 ah-site-tried binary-char occurs 11.
01 ah-order pic x(7) value '0124378'.
01 ah-order-index binary-long.
01 ah-short-share binary-long.
*> Every cached prefix has one count and up to ten small readings.
01 ah-known-count binary-long.
01 ah-known-index binary-long.
01 ah-known.
    02 ah-cached occurs 256.
        03 ah-width binary-long.
        03 ah-history-tape pic x(11).
01 ah-best.
    02 ah-best-count binary-char unsigned.
    02 ah-best-reading binary-char unsigned occurs 10.
01 ah-prior pic x(11).
01 ah-distance binary-long.
01 ah-change-at binary-long.
01 ah-scan binary-long.
01 ah-high-bit binary-long.
01 ah-length-order.
    02 ah-length-probe binary-long occurs 9.
01 ah-bump-order pic x(5) value '24378'.
