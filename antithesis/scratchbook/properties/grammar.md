# Explicit terminal replay

High priority, safety and reachability. The [prior scan](../existing-assertions.md)
at 2f2c9234 covers size limits without comparing continuation progress.
The integrity and wildcard reviews identified the loss of a silent draw.
The recovery review found earlier acceptance after a Unicode edit.

The pinned [Python binding](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/grammar.py#L91-L118)
resolves explicit terminal generators by name and draws silently.
The [template marker](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/lark/compile.rs#L60-L68)
occupies one position in the grammar. The [splice loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/lark/grammar_draw.rs#L82-L140)
counts characters and discards oversized attempts. The [driver](../../../baselines/python_history.py#L558-L580)
records each terminal input, final string and following integer separately.
The [law](../../../properties/public_history.py#L1671-L1773) captures one
original recording and reruns the same program. It verifies the complete
payload, including little-endian code points and the order of integer
choices, before scoring any replays.

## Boundary programs

* F404 fit. At seed six allow two characters for a literal a and a
  declared X. Choose 🙂 for zero or decomposed é for one. Three ones
  reject a case. The next attempt sequence is one, one, zero. The
  following integer is zero. Less leaves no room to finish. More and
  compose stop after the first completed text when the next integer
  encounters a template. Repair passes after a complete draw.
  Fit-transport reads the same tape without the grammar.
* F405 slots. At seed zero declare A and B with a literal colon between.
  Each generator prefixes its name to a digit. The unconditional failure
  saves A1:B6 and four. Repeat fails on four. Remove the second integer
  draw while retaining the same text. The next integer becomes six.
  Move the predicate to six to recover the failure.
* F406 order, wrapper and delimiter. Reverse mapping insertion order or
  introduce a forwarding rule. Both preserve the recorded template.
  Changing the separator stops before either terminal. Replacing X by Y
  in the fit recording likewise interrupts the grammar even though plain
  text replay completes.

See the [first](../../../properties/reports/public-grammar.json) and
[fresh](../../../properties/reports/public-grammar-fresh.json) reports.
Native Python errors while constructing the grammar. No grammar match
is inferred from successful transport. These checks exclude imports,
lexer ambiguity, and unconstrained recursion.
