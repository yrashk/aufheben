# SWI-Prolog implementation notes

**From scratch.** The public [aufheben.pl](aufheben.pl) predicates use
explicit stream terms and DCGs in [sampler.pl](sampler.pl). There is no
pinned upstream Prolog binding. The generator algorithms follow the local
[Python sampler](../python/hegel/randomness.py) and the pinned Hegel
engine. See the [Hegel license](LICENSE.hegel) and the [SunPro
notice](LICENSE.expm1) for the inverse tail. Runtime dependencies are
SWI-Prolog and its standard packages. The [worker](protocol.pl) uses
SWI's JSON library. Only the separate verifier reads fixtures.

## Large integer span regression

With seed 3569362060064302749 and a budget of one, drawing in
[0, 2¹⁰²⁴] must yield 52233097932781. The original sampler raised an
arithmetic exception when it converted the span to binary64. The
[regression checks](tests.pl) exercise this seed and 3569362060064302750,
which yields 659. The sampler now caps only the argument of the
distribution function at the largest finite binary64 and keeps the
integer bounds exact. The same fix covers the Logtalk client.

## Product generation

[products.pl](products.pl) compiles a generator tree to typed choices,
groups compatible spans in traversal order and projects the resulting
values back to nested lists. The copy scheduler follows the local
[Python runner](../python/hegel/engine.py). It draws proposals lazily
so a successful copy advances the parent stream before the next proposal.
Integer and Boolean constraints, including forced endpoints, are applied
at each destination. The public runner and the protocol share this path.
