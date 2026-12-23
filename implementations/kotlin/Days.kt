import aufheben.*

fun main() {
    val failure = forAll(seed = 42u) {
        val day = integer(1, 31)
        day.toString().toLong() == day
    }
    println(failure ?: "Passed")
}
