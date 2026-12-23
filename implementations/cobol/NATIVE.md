# COBOL implementation notes

**From scratch.** No COBOL binding appears in the pinned upstream inventory.
[Data declarations](aufheben-data.cpy) and [procedures](aufheben.cpy)
form a native copybook API. Include both in the caller. The
[worker](worker.cob) uses the same procedures as the
[public example](example.cob).

GnuCOBOL provides the XOR operation and mathematical intrinsics. Binary
words and decimal intermediates implement the 64-bit stream. The sampler
consumes both sets of gamma draws to keep the case cursor aligned.
Within the supported integer domain the central distribution is linear.
The implementation samples that interval directly and separately handles
the sorted landmark pool. Boundary rounding and the gamma rejection
decisions may vary with compiler arithmetic.

Ported independently following the [Python sampler](../python/hegel/randomness.py)
and Hegel's observable behavior. See [Hegel attribution](LICENSE.hegel).
No external sampling library, other language engine or Hegel runtime is
required. See the [guide](README.md) for tests and remaining limitations.

## Smallest positive binary64 probability

With seed 18296760638379153919, budget 10 and probability `5e-324`,
the first worker rounded the probability to zero in packed decimal
storage. The reference returned false with an **unforced** choice.
Both probabilities have a threshold of zero, but only exact zero skips
the random word. The worker now preserves the original probability for
observations and maps tiny positives to the least positive decimal in
the sampler. Its threshold is still zero and the word is consumed.
The [worker regression](Makefile) checks this distinction.
