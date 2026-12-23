# SWI-Prolog implementation notes

**From scratch.** The public [aufheben.pl](aufheben.pl) predicates use
explicit stream terms and DCGs in [sampler.pl](sampler.pl). There is no
pinned upstream Prolog binding. The generator algorithms follow the local
[Python sampler](../python/hegel/randomness.py) and the pinned Hegel
engine. See the [Hegel license](LICENSE.hegel) and the [SunPro
notice](LICENSE.expm1) for the inverse tail. Runtime dependencies are
SWI-Prolog and its standard packages. The [worker](protocol.pl) uses
SWI's JSON library. Only the separate verifier reads fixtures.
