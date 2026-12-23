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
    fun packets(seed: ULong, hi: Long): List<List<Long>> {
        val seen = mutableListOf<List<Long>>()
        check(forAll(seed, cases = 12) {
            val n = integer(0, hi)
            seen.add(listOf(n) + List(n.toInt()) { integer(0, hi) })
            true
        } == null)
        return seen
    }
    check(packets(0u, 3).drop(9) == listOf(listOf(2L,1L,3L), listOf(3L,1L,3L,2L), listOf(1L,1L)))
    check(packets(397u, 3).drop(9) == listOf(listOf(2L,0L,1L), listOf(1L,0L), listOf(2L,0L,0L)))
    fun smallPacket(limit: Long): Trial.() -> Boolean = {
        val n = integer(0,8)
        List(n.toInt()) { integer(0,8) }.sum() != limit
    }
    val extended = checkNotNull(forAll(898u, cases=11, shrink=false, property=smallPacket(30)))
    check(extended.draws == listOf(7L,7L,7L,4L,0L,3L,6L,3L))
    check(extended.blob == "AXicbcrBCQAACALAoqho/4ET9JkPD8ExZB3VH0l0CVJaBxDrAIY=")
    check(replay(extended.blob, smallPacket(30)) == extended)
    check(replay(extended.blob, smallPacket(31)) == null)
    val stale = Recording.encode(listOf(1L,0L,1L))
    check(replay(stale, smallPacket(0))?.blob == Recording.encode(listOf(1L,0L)))
    check(runCatching { replay(Recording.encode(listOf(3L,1L,3L)), smallPacket(4)) }.isFailure)
    println("Kotlin checks passed")
}
