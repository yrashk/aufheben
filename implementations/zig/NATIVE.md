# Zig implementation notes

**From scratch.** This frontend introduces a new Zig API. It uses Zig's standard library for JSON, base64, decompression and arithmetic. No other engine or language runtime is loaded.

**Native entry point.** [src/hegel.zig](src/hegel.zig) exposes `check`, `replay` and `replayBlob`. The [JSON-lines adapter](src/worker.zig) records the callback stream and can also compare frozen runs offline. Only verifier mode opens a fixture directory.

**Source evidence.** There is no earlier Zig frontend in the pinned upstream inventory. The [sampler](src/stream.zig) and [reducer](src/shrink.zig) implement the algorithms used in Hegel and the project's native Python and Elixir engines. See [Hegel attribution](LICENSE.hegel). The positive-tail exponential follows [SunPro](LICENSE.expm1). The [tape writer](src/tape.zig) handles single integer records with fixed Huffman codes and the short-match selection of [miniz_oxide](LICENSE.miniz).

**Scope.** Integer reduction and replay are restricted to one choice. Passing flat tuples and dependent programs exercise generation and mutation. The [guide](README.md) lists the checked surface and open work.

## Bounded sequence generation

The Zig stream samples continuations from the low byte of a random word.
The worker interleaves those choices with element nodes. List length is
part of the native mutation cache key. Lists and tuples share the 64-slot
event buffer. List shrinking and failure blob replay remain open.
