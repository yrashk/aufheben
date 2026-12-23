# More examples

## Why does the sign need its own byte?

Set the first and last bits of a 14-byte marker. Copy the marker 999 bytes
to the left, leaving a long run of zeros between the copies. The top bit
is one, so a signed reader would see a negative number without a final
zero byte. Flip every bit with `-x - 1` and the extra byte becomes `ff`.

```nim
import std/json
import bigints, hegel/wire

let one = initBigInt(1)
let marker = (one shl 111) + one
let x = (marker shl (999 * 8)) + marker
for value in [x, -x - one]:
  let saved = blob(@[number(value)])
  doAssert choices(saved)[0].asBig == value
  echo saved
```

Run [the example](../tests/sign.nim) with
`nim c -r --path:src -o:build/sign tests/sign.nim`. Both recordings have
1,014 signed bytes plus ten bytes of metadata before compression. The
assertion opens each saved recording and checks every bit. The two lines
below are the corresponding Rust reference recordings, positive first.

```text
AXic7dOxDQAABEXBJzpTm1pNKUaQfzucMaIcjCURkX9O8wYH1AIH
AXic7dM5DQAACAPAEjZM45qRZyRIID0PJxgWCmQtXkT0z2ne3K/yOg==
```

Change the shift from 111 to 110. The top bit now fits below the sign bit,
so each uncompressed recording loses one byte.

## How far apart are the two copies?

A single integer contains the letters `ABCDEFGHIJK` twice, with a long
run of zeros in between. The second copy starts 4,050 bytes after the
first. The recording can point back to those eleven letters instead of
storing them twice.

Save as `build/distance.nim` and run `nim c -r --path:src build/distance.nim`.

```nim
import bigints, hegel/wire

let saved = "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
let xs = choices(saved)
let x = xs[0].asBig
let mask = (initBigInt(1) shl 88) - initBigInt(1)
echo x and mask
echo (x shr (4050 * 8)) and mask
doAssert blob(xs) == saved
```

The mask selects eleven bytes. Both lines print `91020243411355680035258945`, the value of those letters in little-endian order. Change 4,050 to 4,051 to see the two numbers diverge.
The final assertion checks that saving the original choice reproduces the exact recording.
