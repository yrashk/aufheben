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
