import aufheben.*

fun main() {
    for (width in listOf(32,64)) for (ceiling in listOf(0.0,-0.0)) {
        val probes = mutableListOf<Long>()
        val negative: Trial.() -> Boolean = {
            val x = floating(width, -0.75, ceiling)
            probes.add(x.toRawBits())
            x >= 0.0
        }
        val failure = checkNotNull(forAll(0u, cases = 2, property = negative))
        check(failure == Failure(listOf(-0.5), "AAEAAAACAAAAAAAA4L8="))
        val expected = listOf(ceiling,-0.5) +
            (if (ceiling.toRawBits() == 0L) listOf(-0.0) else emptyList()) +
            listOf(-0.75,-0.625)
        // Two generation calls and five confirmations precede the attempts.
        check(probes.drop(7).dropLast(1) == expected.map { it.toRawBits() })
        check(replay(failure.blob, negative) == failure)
        check(replay(failure.blob) { floating(width,-0.75,ceiling) > -0.625 } == null)
    }
    val midpointPredicate: Trial.() -> Boolean = {
        floating(32, 16777218.0, 16777220.0) != 16777220.0
    }
    val midpoint = checkNotNull(forAll(0u, cases = 8, property = midpointPredicate))
    check(midpoint.draws == listOf(16777219.0))
    check(replay(midpoint.blob, midpointPredicate) == midpoint)
    check(replay(midpoint.blob) { floating(64, 16777218.0, 16777220.0) != 16777220.0 } == null)
    check(runCatching { forAll(0u, cases = 2) { floating(64, 1e20, 2e20) < 0.0 } }
          .exceptionOrNull() is IllegalArgumentException)

    check(forAll(1593101u, cases = 128, shrink = false) {
        val lo = integer(-100, 100).toDouble()
        val hi = lo + integer(1, 100)
        floating(32, lo, hi) in lo..hi && floating(64, lo, hi) in lo..hi
    } == null)
    val upper = 1.0 + Math.scalb(1.0, -23)
    val copies = mutableListOf<String>()
    check(forAll(0u, cases = 12, shrink = false) {
        val x = floating(32, 1.0, upper)
        val y = floating(32, 1.0, upper)
        val tail = boolean()
        copies.add(Recording.encode(choices.map { it.value }))
        copies.size < 10 || (x == 1.0 && y == 1.0 && !tail)
    } == null)
    check(copies.takeLast(3).distinct().size == 3)
    check(copies[10] == "AAMAAAAC2hwtCgAA8D8C2hwtCgAA8D8BAA==")
    check(copies[11] == "AAMAAAACjToEAQAA8D8CjToEAQAA8D8BAA==")
    val wider: Trial.() -> Boolean = {
        val x = floating(64, 1.0, upper)
        val y = floating(64, 1.0, upper)
        val tail = boolean()
        x != y || tail || x < 1.00000001
    }
    check(replay(copies[10], wider)?.blob == copies[10])
    check(replay(copies[11], wider) == null)
    check(replay(copies[10]) { !wider() } == null)
    val generated = checkNotNull(forAll(42u, cases = 1, shrink = false) { floating(32, 1.0, upper) < 1.0 })
    check(replay(generated.blob) { floating(32, 1.0, upper) < 1.0 } == generated)
    check(replay(generated.blob) { floating(32, 1.0, upper) >= 1.0 } == null)

    val half = Float.MAX_VALUE.toDouble() / 2
    val tape = "AAEAAAACVVVVVVVV9Uc="
    val cancellation = checkNotNull(replay(tape) { replayFloat(32, lo = -half) < 0 })
    check(cancellation.blob == tape)
    check(cancellation.draws == listOf(Double.fromBits(0x47f5555555555555L)))
    check(replay(tape) { replayFloat(32, lo = -half).toRawBits() == 0L } == null)
    check(replay(tape) { replayFloat(32, lo = -half, loOpen = true) > 0 } == null)
    check(replay(tape) { replayFloat() > Float.MAX_VALUE } == null)
    check(runCatching { replay(tape) { replayFloat(32, hi = 1.0) > 0 } }.isFailure)
    check(runCatching { replay(tape) { replayFloat(32, lo = 0.1) > 0 } }.isFailure)
    check(runCatching { replay(tape) { boolean() } }.isFailure)
    check(runCatching { replay("AAEAAAAACgEAAAAF") { replayFloat() == 5.0 } }.isFailure)
    for ((blob, units) in listOf("AAEAAAACVlVVVVVV9Uc=" to 5, "AAEAAAACq6qqqqqq+sc=" to 4)) {
        val value = Math.scalb(units.toDouble(), 74)
        check(replay(blob) {
            (if (units == 5) replayFloat(32, lo = -half) else replayFloat(32, hi = half)) == value
        } == null)
    }
    val origin = java.math.BigInteger.ONE shl 191
    val end = origin + 65537.toBigInteger()
    val limit = origin + 100.toBigInteger()
    val wide: Trial.() -> Boolean = { integer(origin, end) < limit }
    val first = checkNotNull(forAll(42u, cases = 1, shrink = false, property = wide))
    check(first.draws == listOf(origin + 350.toBigInteger()))
    val reduced = checkNotNull(forAll(42u, cases = 1, property = wide))
    check(reduced.draws == listOf(limit))
    check(replay(reduced.blob, wide) == reduced)
    check(replay(reduced.blob) { integer(origin, end) <= limit } == null)
    check(runCatching { replay(reduced.blob) { integer(Long.MIN_VALUE, Long.MAX_VALUE) < 0 } }
        .exceptionOrNull() is IllegalArgumentException)
    check(replay("AAEAAAAACgEAAAAF") { integer(-origin, end) == 5.toBigInteger() } == null)
    check(forAll(42u, cases = 128) {
        val a = integer(-origin, end)
        val b = integer(-origin, end)
        integer(minOf(a, b), maxOf(a, b)) in minOf(a, b)..maxOf(a, b)
    } == null)

    val boundary = java.math.BigInteger.ONE shl 127
    val interval: Trial.() -> Boolean = {
        val a = integer(boundary - 256.toBigInteger(), boundary + java.math.BigInteger.ONE)
        val b = integer(boundary - 256.toBigInteger(), boundary + java.math.BigInteger.ONE)
        integer(minOf(a,b), maxOf(a,b)) < boundary - 234.toBigInteger()
    }
    val witness = checkNotNull(forAll(2u, cases = 1, shrink = false, property = interval))
    check(witness.draws == listOf(74,252,234).map { boundary - it.toBigInteger() })
    check(replay(witness.blob, interval) == witness)
    check(replay(witness.blob) { !interval() } == null)
    val tail = checkNotNull(forAll(15483723u, cases = 1, shrink = false) {
        integer(-140737488420352L, -140737488354817L)
        false
    })
    check(tail.draws == listOf(-140737488371052L))
    check(replay(tail.blob) {
        integer(-140737488420352L, -140737488354817L) == -140737488371052L
    } == null)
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
    check(forAll(72u, cases=150) {
        val rows = list(2,4) { list(1,3) { integer(-128,128) } }
        rows.size in 2..4 && rows.all { it.size in 1..3 && it.all { x -> x in -128..128 } }
    } == null)
    fun nested(limit: Long): Trial.() -> Boolean = {
        val rows = list(2,2) { list(1,2) { integer(-3,3) } }
        val tail = integer(101,119)
        check(rows == listOf(listOf(-1L,3L),listOf(3L)) && tail == 119L)
        rows.first().sum() < limit
    }
    val replaced = Recording.encode(listOf(false,-1L,true,3L,-1L,true,3L,false,119L))
    val normalized = checkNotNull(replay(replaced, nested(2)))
    check(normalized.blob == "AXic42RgYGBkZOBiBNL/YQxmRgYkJoRRDgAkoAG6")
    check(replay(normalized.blob, nested(3)) == null)
    fun row(tape: List<Any>) = replay(Recording.encode(tape)) {
        list(1,2) { integer(-3,3) }.sum() < 2
    }
    check(row(listOf(true,-1L,true,3L))?.draws == listOf(true,-1L,true,3L,false))
    check(runCatching { row(listOf(true,3L)) }.isFailure)
    check(runCatching { row(listOf(true,3L,0L)) }.isFailure)
    check(runCatching { forAll(0u) { list(3,2) { boolean() }.isEmpty() } }.isFailure)
    val small = checkNotNull(forAll(42u) { list(1,4) { integer(1,8) }.sum() < 1 })
    check(small.draws == listOf(true,1L,false))
    check(replay(small.blob) { list(1,4) { integer(1,8) }.sum() < 2 } == null)
    check(Trial(null, proposal=listOf(0L)).boolean())
    check(Trial(null, proposal=listOf(0L)).integer(1, 2) == 2L)
    check(Trial(null, proposal=listOf(0L)).integer(-2, -1) == -2L)
    check(Trial(null, proposal=listOf(0L)).integer(Long.MAX_VALUE, Long.MAX_VALUE) == Long.MAX_VALUE)
    val forcedReplay: Trial.() -> Boolean = {
        val flag = boolean(1.0)
        val x = integer(1, 9)
        !(flag && x == 6L)
    }
    val edited = Recording.encode(listOf(5L, 6L))
    check(checkNotNull(replay(edited, forcedReplay)).draws == listOf(true, 6L))
    check(replay(edited) { boolean(1.0) && integer(1, 9) == 6L } == null)
    check(runCatching { replay(Recording.encode(listOf(5L)), forcedReplay) }.isFailure)
    check(checkNotNull(replay(Recording.encode(listOf(5L))) {
        integer(1, 9)
        boolean(0.0)
    }).draws == listOf(5L, false))
    val copied = Schedule(1u, 11)
    repeat(11) { index ->
        val tc = copied.next()
        fun pair(lo: Long, hi: Long) = tc.span("pair") {
            tc.integer(0, 1) to tc.integer(lo, hi)
        }
        val blocks = pair(0, 0) to pair(1, 2)
        if (index == 10) check(blocks == ((0L to 0L) to (0L to 2L)))
        copied.finish(tc, true, index + 1)
    }
    check(runCatching { replay(Recording.encode(listOf(0L))) { boolean() } }.isFailure)
    // A negative start must be allowed to cross zero even on a tie.
    val start = Trial(null, listOf(-36L))
    start.integer(-50,60)
    val probes = mutableListOf<Long>()
    val minimum = IntegerSearch(start.choices.single()) { x, _ ->
        probes.add(x)
        (x+4)%8 == 0L
    }.run()
    check(minimum == 4L && probes.take(2) == listOf(0L,36L))
    check(-4L in probes && probes.distinct() == probes)
    val tie = checkNotNull(forAll(3u, cases=10) { (integer(-50,60)+4)%8 != 0L })
    check(tie.draws == listOf(4L))
    check(replay(tie.blob) { integer(-50,60) > 0 } == null)
    val edge = Trial(null, listOf(Long.MIN_VALUE))
    edge.integer(Long.MIN_VALUE, Long.MAX_VALUE)
    check(IntegerSearch(edge.choices.single()) { x, _ -> x % 2 == 0L }.run() == 0L)
    // Transfer the excess to the right, even when the tape has markers.
    for (maximum in 2..5) {
        fun total(limit: Long): Trial.() -> Boolean = {
            list(2,maximum) { integer(0,7) }.sum() !in limit..12L
        }
        val failure = checkNotNull(forAll(1u, cases=16, property=total(9)))
        val tape = if (maximum == 2) listOf(2L,7L) else listOf(true,2L,true,7L,false)
        check(failure.draws == tape)
        check(replay(failure.blob, total(9)) == failure)
        check(replay(failure.blob, total(10)) == null)
    }
    // An exhausted shrink prefix cannot synthesize the forced stop that
    // explicit replay supplies at the upper bound.
    fun signedPair(target: Long): Trial.() -> Boolean = {
        list(2,2) { integer(-9,9) }.sum() != target
    }
    val signed = checkNotNull(forAll(0u, cases=7, property=signedPair(-6)))
    check(signed.draws == listOf(0L,-6L))
    check(replay(signed.blob, signedPair(-6)) == signed)
    check(replay(signed.blob, signedPair(-4)) == null)
    val prefix = listOf(true,1L,true,0L)
    val partial = Trial(null, prefix, shrinking=true)
    check(runCatching { partial.list(0,2) { integer(0,3) } }.exceptionOrNull() is MissingChoice)
    check(partial.choices.map { it.value } == prefix)
    val shortBlob = Recording.encode(prefix)
    val completed = replay(shortBlob) { list(0,2) { integer(0,3) }.sum() < 1 }
    check(completed?.draws == prefix + false)
    check(replay(shortBlob) { list(0,2) { integer(0,3) }.sum() < 2 } == null)
    var emptyCalls = 0
    check(forAll(0u, cases=10) {
        emptyCalls++
        list(0,0) { integer(1,2) }.isEmpty()
    } == null && emptyCalls == 1)
    println("Kotlin checks passed")
}
