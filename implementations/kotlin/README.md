# Kotlin

<!-- manual:2 -->

Can the day of a month survive conversion to text and back? Losing a digit
turns the tenth into the first, even though both are valid days.

## Set up

Use Kotlin/JVM 2.1 and a JDK. These examples use JDK 21. Start at the
repository root and keep the same shell for both examples.

```sh
cd implementations/kotlin
mkdir -p build
```

## Write a property

Open [examples/Days.kt](examples/Days.kt). Copy it before experimenting.

```kotlin
import aufheben.*

fun main() {
    val failure = forAll(seed = 42u) {
        // Include both single-digit and double-digit days.
        val day = integer(1, 31)
        day.toString().toLong() == day
    }
    println(failure ?: "Passed")
}
```

The receiver of the block is a fresh trial. The draw includes both endpoints.
Returning `true` accepts the day. Returning `false` asks the runner to find
a simpler failing input.

## Run it

```sh
kotlinc Aufheben.kt examples/Days.kt -include-runtime -d build/days.jar
java -jar build/days.jar
```

The program prints `Passed` after 100 trials. A day can appear more than once.

## See it fail

Replace `day.toString().toLong()` with
`day.toString().first().digitToInt().toLong()` and repeat both commands.
Expect `Failure(draws=[10], blob=AAEAAAAACgEAAAAK)`. The parser kept
only the first digit. Restore the original expression.

## Try it yourself

Change the range to `1, 9`. Would the broken parser still fail?
What happens if you allow a single two-digit value as well?

To check several days together, use `list(1, 4) { integer(1, 31) }`
inside the trial. It draws one to four days. The element block can draw
another list, so two rows can have different lengths. Use equal bounds
for a fixed length. If the entire trial makes no choices, one successful
call ends the run.

## Test a function

Open [examples/Delivery.kt](examples/Delivery.kt). An order of five items qualifies for free
delivery. Check the entire qualifying interval up to the shop's order limit.

```kotlin
import aufheben.*

fun delivery(items: Long) = if (items >= 5) 0L else 3L

fun main() {
    val discount: Trial.() -> Boolean = {
        // Draw only orders that qualify for the discount, including exactly five.
        val count = integer(5, 50)
        delivery(count) == 0L
    }
    val failure = forAll(seed = 42u, property = discount)
    println(failure ?: "Passed")
}
```

```sh
kotlinc Aufheben.kt examples/Delivery.kt -include-runtime -d build/delivery.jar
java -jar build/delivery.jar
```

Expect `Passed`. Change `items >= 5` to `items > 5` and repeat both commands.
Five items now cost three extra. The runner prints
`Failure(draws=[5], blob=AAEAAAAACgEAAAAF)`.

## What could still pass?

A shop that waives every delivery fee passes. Draw from one through four
as well and require the quoted fee of three for those orders.

## Repeat a failure

Save the blob printed with the failing draw. In `examples/Delivery.kt` replace
`forAll(seed = 42u, property = discount)` with
`replay("AAEAAAAACgEAAAAF", discount)`. Compile and run as above.
The replay checks only the order of five items. A normal run stops at
the first failure and tries smaller choices. Keep the block deterministic
because it runs again during reduction.

Restore `items >= 5` and repeat both commands. The saved case now prints
`Passed`. Restore `forAll` to resume sampling.
