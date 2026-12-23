import std/json
import bigints, hegel/wire

let one = initBigInt(1)
let marker = (one shl 111) + one
let x = (marker shl (999 * 8)) + marker
for value in [x, -x - one]:
  let saved = blob(@[number(value)])
  doAssert choices(saved)[0].asBig == value
  echo saved
