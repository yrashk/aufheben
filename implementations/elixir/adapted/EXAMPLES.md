# More examples

## Binary trees

The local `Generators.tree/2` extension delegates to the same BEAM
engine as the independent Elixir frontend. See the [generator example
and comparisons](../MAINTENANCE.md#binary-trees). The shared tests
include failure replay and rejection of malformed tree tapes.

### Counted integer draws

Try the [receipt example](../EXAMPLES.md#sum-the-two-prices) to replay a sum check.

The adaptation runs the shared [counted draw helper](../MAINTENANCE.md#counted-integer-draws)
through this project's own `Hegel.Generators.integer/1`. The count and
each element are separate calls. The shared reducer reruns the property
for shorter sequences, generated continuations and changes to duplicate
elements. See the linked guide for supported predicates and test commands.

The adapted frontend also exposes the [local IP and UUID generators](../MAINTENANCE.md#ip-addresses-and-uuids)
through Hegel.Generators. It loads the shared native code with its
own generator struct and runs the same three address tests.
