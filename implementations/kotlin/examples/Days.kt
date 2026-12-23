import aufheben.*

fun main() {
    val failure = forAll(seed = 42u) {
        // Include both single-digit and double-digit days.
        val day = integer(1, 31)
        day.toString().toLong() == day
    }
    println(failure ?: "Passed")
}
