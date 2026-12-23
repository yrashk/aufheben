import aufheben

# The callback returns a verdict for each generated integer.
integers(-100, 100).check(
  proc(x: int): bool = x * x >= 0,
  seed = 123, cases = 100)
echo "Squares passed"
