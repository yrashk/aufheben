# More examples

## Replay two readings from a wide range

`counted_integers` supports generation through 1,024. During replay it checks that the tape contains enough choices before allocating the sequence. Try this after building the checker.

```bash
printf '%s\n' '{"op":"replay","program":{"kind":"counted","lo":0,"hi":2147483647,"sized":true,"fail_at":2},"blob":"AAMAAAAACgEAAAACAAoBAAAAAQAKBAAAAP///z8="}' | build/check
```

Expect `draws` of `[2, 1, 1073741823]` and a `fail` verdict because the
count reaches two. With `sized` enabled, the last reading is exactly at
the limit of `floor(2147483647 / 2)`. Change `hi` to `2147483645` and
replay rejects the same tape because the limit falls by one.

## Can a negative number come back positive?

Save −10⁶²⁴. Its last signed byte must be `fe`. Changing it to `7e`
leaves the other 259 bytes alone and turns the number positive. A check
that only looks at the original callback misses this error.

Run `odin test tests -out:build/tests -define:ODIN_TEST_NAMES=hegel_tests.negative_decimal`.
The [test](../tests/decimal_test.odin) checks the last byte before compression,
then opens the saved recording and compares the entire decimal number.
Try −10¹⁰²⁴ as well. Its last byte must be `fc`.

## How far apart are the two copies?

A single integer contains the letters `ABCDEFGHIJK` twice, with a long
run of zeros in between. The second copy starts 4,050 bytes after the
first. The recording can point back to those eleven letters instead of
storing them twice.

Save as `build/distance.odin` and run `odin run build/distance.odin -file`.

```odin
package main

import "../hegel"
import "core:encoding/base64"
import "core:fmt"

main :: proc() {
    saved :: "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
    raw, ok := hegel.decode_envelope(saved)
    assert(ok)
    // Ten bytes describe the list of choices and the integer.
    fmt.println(string(raw[10:21]), string(raw[4060:4071]))
    assert(base64.encode(hegel.short_block(raw)) == saved)
}
```

Expect `ABCDEFGHIJK ABCDEFGHIJK`. Change 4,060 to 4,061 to see the second copy start at B.
The final assertion checks that saving the original choice reproduces the exact recording.
