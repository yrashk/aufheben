import aufheben

proc stamps(grams: int): int =
  (grams + 99) div 100

proc enough(grams: int): bool =
  let n = stamps(grams)
  (n - 1) * 100 < grams and grams <= n * 100

# Include exact stamp boundaries as well as partial weights.
let weights = integers(1, 500)
try:
  weights.check(enough, seed = 17, cases = 64)
  echo "Postage passed"
except PropertyFailure as failure:
  echo failure.msg
  echo "Saved choices: ", failure.blob
  weights.reproduce(enough, failure.blob)
