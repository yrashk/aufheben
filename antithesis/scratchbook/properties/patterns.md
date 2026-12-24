# Character and pattern replay

High priority. At 2b5c5ba6 the [scan](../existing-assertions.md)
identified two public history gaps. The pinned Python frontend constructs
[characters as length-one strings](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/strings.py#L335-L347)
and [translates compiled flags and byte patterns](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/strings.py#L408-L492).

* F428 integrity. Seed zero and budget one, literal é and byte e9.
  Inspect the scalar choice, interval constraints, byte representation,
  suffix seven and identical recording. Replay a character recording
  through Unicode and ASCII word classes and flip the expected type.
* F429 recovery. Literal éA and suffix seven. Lowercase a requires
  search and case folding together. Compare full matches under
  Unicode and ASCII with a word class versus a literal prefix.
* F430 wildcard. A singleton é consumes a different random schedule
  from a literal pattern. Replay both recordings as one-character
  text and reject the two-character input as a single character.
  A supplementary scalar matches dot but lies outside Latin-1.

The [driver](../../../baselines/python_history.py#L1114-L1134) preserves
byte hex and the Python result type. The [model](../../../properties/public_history.py#L2464-L2554)
uses Python re on the recorded scalar, checks the choice payload and
distinguishes four interrupted calls from four completed misses.
[Primary](../../../properties/reports/public-patterns.json) and
[fresh](../../../properties/reports/public-patterns-fresh.json) results
leave native regex support and character confirmation open. These
bounded inputs do not cover arbitrary pattern syntax or Unicode versions.
