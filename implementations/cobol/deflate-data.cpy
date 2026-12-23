*> Bounded V1 compression workspace. Tables use one-based subscripts.
01 df-lengths pic x(87) value '003004005006007008009010011013015017019023027031035043051059067083099115131163195227258'.
01 filler redefines df-lengths.
    02 df-length-base pic 999 occurs 29.
01 df-distances pic x(140) value '00001000020000300004000050000700009000130001700025000330004900065000970012900193002570038500513007690102501537020490307304097061450819312289'.
01 filler redefines df-distances.
    02 df-distance-base pic 99999 occurs 28.
01 df-order pic x(38) value '16171800080709061005110412031302140115'.
01 filler redefines df-order.
    02 df-priority pic 99 occurs 19.

01 df-raw pic x(16384).
01 df-size binary-long.
01 df-chain.
    02 df-head binary-long occurs 32768.
    02 df-prior binary-long occurs 16384.
01 df-hash binary-long.
01 df-i binary-long.
01 df-j binary-long.
01 df-k binary-long.
01 df-cursor binary-long.
01 df-start binary-long.
01 df-budget binary-long.
01 df-probe binary-long.
01 df-trial binary-long.
01 df-limit binary-long.
01 df-best binary-long.
01 df-offset binary-long.
01 df-length binary-long.
01 df-distance binary-long.
01 df-count binary-long.
01 df-tokens.
    02 df-token occurs 16385.
        03 df-symbol binary-long.
        03 df-extra binary-long.
        03 df-offset-code binary-long.
        03 df-offset-extra binary-long.

*> Alphabet 1 holds literals and lengths, 2 distances, 3 code lengths.
01 df-tables.
    02 df-book occurs 3.
        03 df-span binary-long.
        03 df-entry occurs 288.
            04 df-frequency binary-long.
            04 df-width binary-long.
            04 df-code binary-long.
01 df-tree.
    02 df-depth-count binary-long occurs 15.
    02 df-occupied binary-long.
    02 df-node occurs 576.
        03 df-weight binary-long.
        03 df-parent binary-long.
01 df-alphabet binary-long.
01 df-max-bits binary-long.
01 df-first binary-long.
01 df-second binary-long.
01 df-next binary-long.
01 df-depth binary-long.
01 df-number binary-long.
01 df-reverse binary-long.
01 df-widths.
    02 df-w binary-long occurs 320.
    02 df-run occurs 320.
        03 df-repeat binary-long.
        03 df-value binary-long.
        03 df-bits binary-long.
01 df-runs binary-long.
01 df-total binary-long.
01 df-n binary-long.
01 df-size-order binary-long.

01 df-zlib pic x(16384).
01 df-last binary-long.
01 df-pending binary-long.
01 df-used binary-long.
01 df-data binary-long.
01 df-nbits binary-long.
01 df-powers.
    02 df-power binary-long occurs 16.
01 df-x binary-long.
01 df-y binary-long.
01 df-a binary-long.
01 df-b binary-long.
