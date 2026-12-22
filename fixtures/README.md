# Portable fixtures

Every implementation receives the same inputs. The harness keeps the
expected trace and result separate from the worker request. See the
[worker protocol](../properties/README.md) for generated runs and replay.

## JSON contract v2

All integers with magnitude at least 2^63, including seeds, use the core's
tagged pair `["integer","9223372036854775809"]`. Smaller integers are JSON
numbers. Parse these exactly too, since even untagged values can exceed 2^53.
Version 1 used decimal seed
strings and did not record choices.

Each run has a program, seed, trace and result. Use the top-level settings.
In the original integer and list corpora, only generation and shrinking are enabled, with the database off and a
32-case budget. Other corpora can override the budget per run. Rejections do not consume a valid case. Programs cover
booleans, singleton and bounded integers including the full signed 64-bit
range, dependent integers and lists. The dependent program draws a and b,
then draws between them inclusively. List lengths and element bounds are
inclusive. With even_only, odd values are rejected first. With fail_at,
an integer or list sum at or above the threshold fails.

Each trace entry records phase, completed top-level draws, verdict and
choice_nodes. Fixed-length lists draw integers directly. An empty fixed list uses no choices.
Variable-length list tapes alternate continuation booleans and integers and
end with false. Interrupted attempts can have a partial tape with no completed
draw. Shrink callbacks also supply accepted. The reference performs five
unreported confirmations per failure. These have null choice_nodes because
no callback fires. An empty array would indicate an observed empty tape.
The final failure includes its minimized draws and base64 reproduction blob.
