*> Public interface for one running property.
01 ah-seed usage binary-double unsigned.
01 ah-budget usage binary-long.
01 ah-min usage binary-long-long.
01 ah-max usage binary-long-long.
01 ah-value usage binary-long-long.
01 ah-map-scale pic s9(18) packed-decimal value 1.
01 ah-map-offset pic s9(18) packed-decimal value 0.
01 ah-projected pic s9(37) packed-decimal.
01 ah-probability pic 9v9(37) packed-decimal value 0.5.
01 ah-boolean usage binary-char unsigned.

*> Internal state. Binary words use the machine representation so CBL_XOR
*> can combine corresponding bits regardless of host byte order.
78 ah-base value 18446744073709551616.
78 ah-high value 9223372036854775808.
01 ah-lowest pic s9(19) packed-decimal value -9223372036854775808.
01 ah-root.
   02 ah-saved usage binary-double unsigned occurs 4.
01 ah-stream.
   02 ah-word usage binary-double unsigned occurs 4.
01 ah-mixed usage binary-double unsigned.
01 ah-x usage binary-double unsigned.
01 ah-y usage binary-double unsigned.
01 ah-z usage binary-double unsigned.
01 ah-current usage binary-double unsigned.
01 ah-simple usage binary-char unsigned.
01 ah-first usage binary-char unsigned.
01 ah-i usage binary-long.
01 ah-j usage binary-long-long.
01 ah-k usage binary-long.
01 ah-uniform usage comp-2.
01 ah-a usage comp-2.
01 ah-c usage comp-2.
01 ah-d usage comp-2.
01 ah-g usage comp-2.
01 ah-t usage comp-2.
01 ah-u usage comp-2.
01 ah-v usage comp-2.
01 ah-done usage binary-char unsigned.
01 ah-pool.
   02 ah-element usage binary-long-long occurs 256.
01 ah-size usage binary-long.
01 ah-weights.
   02 ah-weight usage comp-2 occurs 4.
01 ah-total usage comp-2.
01 ah-power pic 9(20) packed-decimal.
01 ah-offset-index binary-long.
01 ah-insert binary-long.
01 ah-cardinality binary-long-long.
01 ah-product-low binary-double unsigned.
01 ah-product-high binary-double unsigned.
01 ah-product-top binary-long-long.
01 ah-product-part pic 9(33) packed-decimal.
01 ah-increment binary-long-long.
01 ah-product-distance binary-long-long.
01 ah-bound usage comp-2.
01 ah-position usage comp-2.
01 ah-left usage comp-2.
01 ah-coordinate usage comp-2.
*> Scale the CDF by dividing out Alpha and centering it at zero.
*> Density is the outer derivative at 256. Offset is outer(256)
*> minus 0.5 minus 256 times that derivative.
78 ah-density value 0.00011766388187814011.
78 ah-offset value 0.16949782665870367.
78 ah-log2 value 0.6931471805599453.
01 ah-threshold pic 9v99.
01 ah-denominator pic 9(36) packed-decimal.
01 ah-significand pic 9(16) packed-decimal.
01 ah-cut pic 9(20) packed-decimal.
01 ah-low usage binary-double unsigned.
copy "tail-data.cpy".
