# Maintaining Kotlin

Use Kotlin/JVM 2.1.21 and JDK 21. Only the worker and corpus verifier
need Gson 2.11.0. Run these commands in `implementations/kotlin`.

```sh
./test.sh
export GSON_JAR="$PWD/build/gson.jar"
curl -fsSL https://repo.maven.apache.org/maven2/com/google/code/gson/gson/2.11.0/gson-2.11.0.jar -o "$GSON_JAR"
kotlinc Aufheben.kt Worker.kt Verify.kt -cp "$GSON_JAR" -include-runtime -d build/worker.jar
java -cp "build/worker.jar:$GSON_JAR" aufheben.VerifyKt ../../fixtures/fixtures.json ../../fixtures/extra.json
```

The three example programs printed `Passed`. The changes in the manual
produced `[10]` and `[5]`. The changed mirror calculation produced
`[1, 0]`. Tests exercise replay, incompatible bounds and types, signed
limits, compressed input, the initial packet of seed 275 and an invariant
over 256 dependent trials. The standalone corpus verifier matched 232
complete generation traces, then replayed 116 scalar failures with a
changed threshold and incompatible bounds as controls. It skipped 174
other programs. Final replays do not establish agreement on shrink steps.

Run `./worker.sh` for JSON lines. For a separate fresh comparison, activate
the pinned [oracle](../../properties/README.md) environment and run

```sh
PYTHONPATH=../../properties python compare.py
```

The comparison matched 150 generation traces. Ten program shapes each
ran with five seeds at budgets 1, 3 and 10. These include signed bounds,
the maximum unsigned seed, Boolean and integer tuples, rejection,
dependent intervals and counted draws. This is a limited comparison.

## Known boundaries

The callback accepts a deterministic Boolean predicate and shrinks
individual choices toward zero by bisection. The callback is synchronous.
It propagates exceptions and does not coordinate suspension. Its reduction
order can differ from libhegel. Random suffix repair, removing interior
choices and joint reductions are open.

The worker explicitly rejects a discovered generation failure requiring
a shrink schedule and potentially mutating multi-choice runs past ten
accepted trials. Replay covers integer and Boolean choices with current
integer subtype 10, including compressed recordings. Other types and
legacy integer subtypes remain open. JVM zlib can produce different
compressed bytes. Signed integers use Long and seeds use ULong. Float
generation, larger integers, general sequences and stateful testing remain
outside the current API. No native rankings should be inferred from these
manual checks.

## Declared and unread records

From properties, run projection_replay.py with --tails --seed 1473413
and this worker. All ten histories passed, including the changed predicate
and truncated clone control. The two manual examples passed and both
documented mistakes failed. The verifier retained 232 generation traces,
116 final replays and 174 skips.

The decoder validates declared records through clone depth 100. It skips
bytes beyond the root count and canonicalizes consumed signed integers.
Unsupported choices retain their positions and cannot satisfy a draw.
Reading an unused clone does not provide a public clone generator.
