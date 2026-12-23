# Dart implementation notes

**From scratch.** [lib/hegel.dart](lib/hegel.dart) implements the runner,
SplitMix64, xoshiro256++, per-case parameter draws and bounded sampling
on the Dart VM. The worker uses the SDK JSON codec. There is no upstream
binding, native extension or external runtime engine.

## Numbers and addresses

The sampler combines per-case gamma weights, landmarks and an inverse
distribution. It uses Dart `BigInt` for arithmetic on integer choices.
The worker tags magnitudes of at least 2⁶³ with their decimal strings.
The positive exponential reduction follows [SunPro](LICENSE.expm1).
The IPv4 and IPv6 tables retain Hegel's network order under
[its MIT license](LICENSE.hegel). A UUID wraps two draws in one generator.
Its fields do not participate in the copy schedule for independent tuple
elements. Address generation has no failure replay support yet.
