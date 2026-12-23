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
