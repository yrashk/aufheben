import aufheben.*

fun main() {
    val trial: Trial.() -> Boolean = { integer(1, 31) < 10 }
    val day = checkNotNull(forAll(42u, property = trial))
    check(day.draws == listOf(10L))
    check(replay(day.blob, trial) == day)
    check(replay(day.blob) { integer(1, 31) <= 10 } == null)
    val price = checkNotNull(forAll(42u) { integer(5, 50) > 5 })
    check(price.blob == "AAEAAAAACgEAAAAF")
    check(replay(price.blob) { integer(5, 50) >= 5 } == null)
    check(runCatching { replay(price.blob) { integer(6, 50) > 5 } }.isFailure)
    check(runCatching { replay(price.blob) { boolean() } }.isFailure)
    val pair = checkNotNull(forAll(7u) {
        val size = integer(1, 12)
        val index = integer(0, size - 1)
        size - index in 0 until size
    })
    check(pair.draws == listOf(1L, 0L))
    check(replay(pair.blob) { integer(1, 12) == 0L }?.draws == listOf(1L))
    val packet = checkNotNull(forAll(275u, cases = 1, shrink = false) {
        val n = integer(0, 10)
        List(n.toInt()) { integer(0, 10) }.isEmpty()
    })
    check(packet.draws == listOf(3L, 7L, 3L, 3L))
    val limits = listOf(Long.MIN_VALUE, Long.MAX_VALUE, true, false, 128L, -129L)
    check(Recording.decode(Recording.encode(limits)) == limits)
    check(Recording.decode("AXicY2IAAi5GIMEIpQABDgAb") == listOf(1L, 1L))
    check(forAll(ULong.MAX_VALUE, cases = 256) {
        val a = integer(Long.MIN_VALUE, Long.MAX_VALUE)
        val b = integer(Long.MIN_VALUE, Long.MAX_VALUE)
        integer(minOf(a, b), maxOf(a, b)) in minOf(a, b)..maxOf(a, b)
    } == null)
    println("Kotlin checks passed")
}
