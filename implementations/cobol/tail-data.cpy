*> Binary64 constants for the pinned log-Student distribution in
*> units of 2**-64. Alpha, beta, edge and outer(256) follow state.rs
*> and the derivation in ../c/hegel.c, quantile.
01 tail-alpha pic 9(20) packed-decimal value 27907144886851231744.
01 tail-beta pic 9(20) packed-decimal value 1681235455755573760.
01 tail-edge pic 9(20) packed-decimal value 8382754308976990208.
01 tail-outer pic 9(20) packed-decimal value 12905707038303528960.
01 tail-ln2 pic 9(20) packed-decimal value 12786308645202655232.
01 tail-lo binary-long-long.
01 tail-hi binary-long-long.
01 tail-bound pic s9(20)v9 packed-decimal.
01 tail-left pic 9(20) packed-decimal.
01 tail-width pic 9(20) packed-decimal.
01 tail-raw pic s9(22)v9(15) packed-decimal.
01 tail-value pic s9(22) packed-decimal.
01 tail-z pic s9(22) packed-decimal.
01 tail-q pic s9(22) packed-decimal.
01 tail-scale pic 9(6) packed-decimal.
01 tail-units pic s9(17) packed-decimal.
01 tail-argument pic 99v9(35) packed-decimal.
01 tail-one pic 9(20) packed-decimal value 18446744073709551616.
01 tail-grid pic 9(5) packed-decimal.
01 tail-rounded pic s9(22) packed-decimal.
01 tail-exponential pic 9(20)v9(17) packed-decimal.
