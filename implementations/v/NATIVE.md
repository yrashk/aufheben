# V implementation notes

**From scratch.** The entry point is [hegel/engine.v](hegel/engine.v).
There is no upstream V frontend to patch. The V API exposes generators,
verdict callbacks, checks and replay. The engine has no Rust dependency.
The worker and verifier are V programs built with the same compiler.

The integer distribution and shrink passes follow the observable
behavior of Hegel and algorithms in the independent Aufheben Zig port.
See [Hegel attribution](LICENSE.hegel) and the [SunPro notice](LICENSE.expm1)
for the exponential tail calculation in [hegel/stream.v](hegel/stream.v).
The V standard library supplies math, JSON, base64 and zlib support.

The [protocol entry point](main.v) projects typed values onto the
portable wire format. The [verifier](verify.v) reads the corpus only
when given a directory argument. No fixture is loaded in worker mode.

See [the guide](README.md) for supported generators, compiler revision,
measured results and remaining gaps.
