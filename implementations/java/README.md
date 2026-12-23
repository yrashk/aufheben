# Java

<!-- manual:2 -->

A booking system stores minutes as a `Duration`. Check that conversion to a duration and back preserves even the last minute of the day.

## Set up

Install JDK 21. These examples only use the JDK and the local Java library. Start at the repository root.

```sh
cd implementations/java
mkdir -p build/classes
find src/main/java -name '*.java' > build/sources.txt
javac --release 21 -d build/classes @build/sources.txt
```

## Write a property

Create `Booking.java`.

```java
import dev.hegel.Hegel;
import dev.hegel.Settings;
import java.time.Duration;
import static dev.hegel.Generators.integers;

class Booking {
    public static void main(String[] args) {
        Hegel.test(tc -> {
            // The inclusive endpoint also tests a complete day.
            int minutes = tc.draw(integers().min(0).max(1440));
            Duration stay = Duration.ofMinutes(minutes);
            if (stay.toMinutes() != minutes)
                throw new AssertionError("Lost minutes at " + minutes);
        }, new Settings().seed(42).testCases(100));
        System.out.println("Booking passed");
    }
}
```

The generator includes both zero and a full day. `Hegel.test` supplies a fresh case for each draw. An explicit `AssertionError` works without the JVM’s `-ea` flag.

## Run it

```sh
java -cp build/classes Booking.java
```

The Java source launcher prints `Booking passed`.

## See it fail

Replace `stay.toMinutes()` with `stay.toHours() * 60`. A one-minute booking now comes back as zero. Change it back to preserve partial hours.

## Try it yourself

Draw a second duration and check that adding both durations gives the sum of their minutes.

## Test a function

Create `Overlap.java` to test whether two bookings can use the same room back to back.

```java
import dev.hegel.Hegel;
import dev.hegel.Settings;
import static dev.hegel.Generators.integers;

class Overlap {
    static boolean overlaps(int a, int b, int c, int d) {
        return a < d && c < b;
    }

    public static void main(String[] args) {
        Hegel.test(tc -> {
            // Leave room for a full hour before midnight.
            int start = tc.draw(integers().min(0).max(1380));
            int change = start + 30;
            if (overlaps(start, change, change, change + 30))
                throw new AssertionError("Collision at " + change);
        }, new Settings().seed(42).testCases(100));
        System.out.println("Handover passed");
    }
}
```

```sh
java -cp build/classes Overlap.java
```

`Handover passed` means the end of one interval can equal the start of the next. Change `c < b` to `c <= b`. The intervals `[0, 30)` and `[30, 60)` now collide at minute 30.

## What could still pass?

Returning false for every pair passes the back-to-back case. Move the second booking one minute earlier and require a collision. Swapping the bookings should preserve that result.

## Repeat a failure

Rerun the same command with seed `42` and 100 cases. To keep a single counterexample, capture `Hegel.run` in `run` and read `run.failures().getFirst().reproduceBlob()`. If the optional string is present, pass it to `new Settings().reproduceFailure(blob)` with the original callback. Replay requires compatible draws.
