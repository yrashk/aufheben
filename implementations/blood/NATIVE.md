# Blood implementation notes

**From scratch.** This port uses [Blood v0.0.19](https://github.com/anomalyco/blood/tree/2d107f137191b2c89b36998034017627a48fbf34), an early pre-alpha language. Its native compiler produces a standalone executable. There is no upstream Blood binding or libhegel dependency.

**Native entry point.** [`hegel.blood`](hegel.blood) implements the random stream, case-local distributions, bounded signed integer and Boolean draws, and span copying. See the [first local revision of this file](https://github.com/yrashk/aufheben/commit/336587b). [`main.blood`](main.blood) reads the shared JSON-lines protocol. [`replay.blood`](replay.blood) reads and writes scalar failure tapes with Blood's standard library. [`verify.blood`](verify.blood) independently checks frozen histories and saved failure blobs.

**Attribution.** The stream arithmetic and span-copy schedule follow the Hegel behavior implemented by the [Zig port](../zig/src/stream.zig). See [LICENSE.hegel](LICENSE.hegel) and the [SunPro notice](LICENSE.expm1) for the positive-tail numerical reduction. No other port runs alongside this one.

**Scope.** See the [local guide](README.md) for build instructions, coverage and limits.
