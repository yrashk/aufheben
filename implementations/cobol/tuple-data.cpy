*> A path has at most 32 levels and at most 64 leaves. Each span
*> owns a contiguous slice of the draw plan and one of the choice tape.
01 span-table.
   02 span-record occurs 2048.
      03 span-at usage binary-long.
      03 span-size usage binary-long.
      03 span-first usage binary-long.
      03 span-width usage binary-long.
      03 span-label usage binary-long.
01 label-table.
   02 label-record occurs 2048.
      03 exemplar usage binary-long.
      03 label-size usage binary-long.
01 candidates-table.
   02 active-label usage binary-long occurs 2050.
01 span-count usage binary-long.
01 label-count usage binary-long.
01 active-count usage binary-long.
01 span-id usage binary-long.
01 label-id usage binary-long.
01 representative usage binary-long.
01 proposals-left usage binary-long.
01 has-prefix usage binary-char.
01 first-pick usage binary-long.
01 second-pick usage binary-long.
01 left-at usage binary-long.
01 right-at usage binary-long.
01 copy-width usage binary-long.
01 nth-occurrence usage binary-long.
01 prior-case usage binary-long.
01 copy-offset usage binary-long.
01 donor-tape.
   02 donor-value usage binary-short occurs 64.
01 current-tape.
   02 current-value usage binary-short occurs 64.
01 seen-table.
   02 seen-tape pic x(128) occurs 1000.
