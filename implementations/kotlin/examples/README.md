# More examples

## Where does the first item land after reversal?

<!-- example:dependent-index:2 -->

### Motivation

A reversed view of a collection maps a position in the view to a position
in the original collection. A mistake at either end can make a valid
position point past the last item.

### The property

Every valid index must map to another valid index. Draw the size first,
then use it to bound the second draw. This keeps even a one-item
collection in the sample without discarding any trials.

### Implementation

Open [examples/Positions.kt](Positions.kt) after completing setup in the manual.

```kotlin
import aufheben.*

fun main() {
    val failure = forAll(seed = 7u) {
        val size = integer(1, 12)
        // Draw inside this trial so a smaller size also constrains the index.
        val index = integer(0, size - 1)
        val mirror = size - 1 - index
        mirror in 0 until size
    }
    println(failure ?: "Passed")
}
```

### Run it

Compile and run from the same directory. Expect `Passed`.

```sh
kotlinc Aufheben.kt examples/Positions.kt -include-runtime -d build/positions.jar
java -jar build/positions.jar
```

### Break it

Replace `size - 1 - index` with `size - index` and repeat the two commands.
The recorded draws are `[1, 0]`.

### Understand the result

The only element of a one-item collection sits at zero. The changed
formula maps it to one. The first trial already exposes the mistake
because both draws start at the nearest legal value to zero. Restore
the subtraction of one.

### Explore further

A constant answer of zero also lies within every nonempty collection.
Check that applying the transformation twice returns the original index.
Would leaving every index unchanged still satisfy both properties?
