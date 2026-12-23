# Smalltalk implementation notes

**From scratch.** [Aufheben.st](Aufheben.st) defines a Pharo stream and
a block-based property runner. Its generator algorithms follow the
project's [Python sampler](../python/hegel/randomness.py) and Hegel's
distribution. See the [Hegel license](LICENSE.hegel) and the [SunPro
notice](LICENSE.expm1) for the inverse tail. No upstream Smalltalk
binding was present in the pinned inventory. The worker uses Pharo's
STONJSON and standard streams. It runs entirely in the image, without
FFI or a reference engine. Only the verifier opens fixture files.

## Large integer span regression

[Tests.st](Tests.st) includes a counterexample reduced by the Prolog
campaign. For seed 3569362060064302749 and budget one, the interval
[0, 2¹⁰²⁴] produces 52233097932781. The first Pharo worker rejected the
request during conversion of the span. It now caps the distribution
argument at the largest finite binary64 and samples the magnitude with
integer arithmetic.
