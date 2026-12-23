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
