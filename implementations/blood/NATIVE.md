# Blood implementation notes

**From scratch.** This port uses [Blood v0.0.19](https://github.com/anomalyco/blood/tree/2d107f137191b2c89b36998034017627a48fbf34), an early pre-alpha language. Its native compiler produces a standalone executable. There is no upstream Blood binding or libhegel dependency.

**Native entry point.** [`hegel.blood`](hegel.blood) implements the random stream, case-local distributions, bounded signed integer and Boolean draws, and span copying. See the [first local revision of this file](https://github.com/yrashk/aufheben/commit/336587b). [`main.blood`](main.blood) reads the shared JSON-lines protocol. [`shrink.blood`](shrink.blood) runs predicates, records callbacks and minimizes signed or affine integer failures. [`scalar_worker.blood`](scalar_worker.blood) translates scalar programs and results. [`replay.blood`](replay.blood) reads and writes scalar failure tapes with Blood's standard library. [`verify.blood`](verify.blood) independently checks frozen histories and saved failure blobs.

**Sequences.** [`series.blood`](series.blood) implements dependent draws, filter retries, length-dependent flags, lists, permutations, subsequences and Boolean-valued dictionaries. The generator preserves original population positions while its recorded choices index the remaining pool. It follows the [V generator](../v/hegel/series.v) for continuation probabilities and span copying. [`series_worker.blood`](series_worker.blood) projects these typed events into JSON, including sampled palette values and dictionary keys.

**List replay.** [`list_replay.blood`](list_replay.blood) validates tape structure before the callback, checks continuation markers and recomputes count-dependent bounds. It follows the [V replay rules](../v/hegel/list_replay.v) and shares scalar integer encoding with [`replay.blood`](replay.blood). [`list_worker.blood`](list_worker.blood) evaluates list sums and changed thresholds with Blood’s standard arbitrary-precision integer type.

**Bytes and Unicode.** [`sized.blood`](sized.blood) prepares scalar intervals, draws bytes and text, and validates typed tapes. [`sized_worker.blood`](sized_worker.blood) handles the portable protocol for these programs. The sampling order follows the [V implementation](../v/hegel/sized.v). [`constants.blood`](constants.blood) preserves Hegel’s ordered text examples under its MIT license.

**Attribution.** The stream arithmetic and span-copy schedule follow the Hegel behavior implemented by the [Zig port](../zig/src/stream.zig). The scalar reducer follows the pass ordering and signed distance search of the [V port](../v/hegel/shrink.v). See [LICENSE.hegel](LICENSE.hegel) and the [SunPro notice](LICENSE.expm1) for the positive-tail numerical reduction. No other port runs alongside this one.

**Scope.** See the [local guide](README.md) for build instructions, coverage and limits.
