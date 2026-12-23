# Dart implementation notes

**From scratch.** [lib/hegel.dart](lib/hegel.dart) implements the runner,
SplitMix64, xoshiro256++, per-case parameter draws and bounded sampling
on the Dart VM. The worker uses the SDK JSON codec. There is no upstream
binding, native extension or external runtime engine.
