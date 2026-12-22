# Native Java subset

The engine runs on Java 21 using the JDK alone. It implements Boolean
and weighted Boolean draws, integers(), longs(), bigIntegers(), deterministic case streams, filters, mapping,
basic settings, rejection, first-failure reports and mixed integer/Boolean tape replay.
The [original Java baseline](../../baselines/reports/java.json) runs in
a separate process with the original Rust-backed JNA binding.

```java
import dev.hegel.*;
import static dev.hegel.Generators.*;

class Example {
    public static void main(String[] args) {
        Hegel.test(tc -> {
            boolean b = tc.draw(booleans());
            if (tc.draw(weightedBooleans(b ? 1 : 0)) != b) throw new AssertionError();
        }, new Settings().seed(42).testCases(100));
    }
}
```

## Reproduce

Run `./test.sh` here. It verifies the hashes of the Eclipse compiler
3.40.0, JUnit Console 1.11.4 and Gson 2.13.2 from Maven Central.
Set `JAVA_DEPS` to an absolute directory containing these jars to
reuse a cache. Only test code uses Gson. The application classes
compile separately into `build/main`. Run `./worker.sh` for the
JSON-lines protocol. With the oracle environment active in `properties/`

```sh
python recheck.py reports/java-booleans.json reports/cpp-booleans.json --worker ../implementations/java/worker.sh
python recheck.py reports/java-integers*.json reports/java-bigint.json --worker ../implementations/java/worker.sh
```

OpenJDK 21.0.13 passed 261 frozen runs and 8,118 callbacks. The verifier
explicitly skips 478 inputs outside the current subset. Four original
label tests and five native tests passed. The native suite generates
probability pairs with Java itself, replays two Rust Boolean failures,
tests invalid probabilities, conflicting forced values, malformed and
non-reproducing tapes, and checks the rejection health check.

Java matched 2,621 programs from 22 versioned reports, including the
[384 fresh cases](../../properties/reports/java-booleans.json).
Java also matched 5,676 generated and nine reduced integer cases, including
128 arbitrary-width programs. It replayed 126 frozen scalar failures.
Another 403 Boolean inputs from six early reports without version
metadata matched when regenerated with libhegel 0.53.8.

## Attribution and limits

The source is based on the [MIT Java frontend at d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/java/shared/src).
See [LICENSE.hegel](LICENSE.hegel). The generator interfaces, classes
under `generators/`, reports, failure and exception classes, label
constants and `LabelTest` derive from that source. Label hashing and
the filter attempt limit are local. The case stream, runner, tape
codec and test adapter are implemented in Java here.

The public API is partial. There is no JUnit extension yet. Pretty
printing, generator spans and settings are limited. Failures stop at
the first example without general shrinking or mutation. Replay keeps
the incoming blob. New compressed failures can differ in bytes from
Rust ([F40](../../FINDINGS.md#f40-java-recompression-changes-a-boolean-blob)).
The remaining 72 mapped and list failure replays, other generator families,
database, targeting, stateful testing and observation APIs are open.
