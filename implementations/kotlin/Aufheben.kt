package aufheben

import java.io.ByteArrayOutputStream
import java.math.BigInteger
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Base64
import java.util.zip.DeflaterOutputStream
import java.util.zip.InflaterInputStream
import kotlin.math.*

// SplitMix64 seeds the parent. A separate xoshiro256++ stream owns each trial.
internal class Stream(private val state: LongArray) {
    constructor(seed: ULong) : this(LongArray(4) {
        var z = seed + (it + 1).toULong() * 0x9e3779b97f4a7c15uL
        z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9uL
        z = (z xor (z shr 27)) * 0x94d049bb133111ebuL
        (z xor (z shr 31)).toLong()
    })

    private fun word(): Long {
        val (a, b, c, d) = state
        state[0] = a xor b xor d
        state[1] = b xor c xor a
        state[2] = c xor a xor (b shl 17)
        state[3] = (d xor b).rotateLeft(45)
        return (a + d).rotateLeft(23) + a
    }

    private fun unit() = (word() ushr 11) / 9007199254740992.0
    fun boolean(p: Double) = word().toULong() < (p * 18446744073709551616.0).toULong()

    // Collection markers use a byte threshold, unlike explicit weighted booleans.
    fun continuation(p: Double): Boolean =
        (word() and 255L) >= (256 * (1-p)).toInt().coerceIn(1,255)

    private fun gamma(shape: Double): Double {
        if (shape < 1) return gamma(shape + 1) * unit().pow(1 / shape)
        val d = shape - 1.0 / 3
        val c = 1 / sqrt(9 * d)
        while (true) {
            val x = sqrt(-2 * ln(1 - unit())) * cos(2 * PI * unit())
            val t = 1 + c * x
            if (t <= 0) continue
            val v = t * t * t
            val u = unit()
            if (u < 1 - 0.0331 * x * x * x * x || ln(u) < x * x / 2 + d * (1 - v + ln(v)))
                return d * v
        }
    }

    private lateinit var weights: List<Double>
    fun trial(): Stream = Stream(LongArray(4) { word() }).apply {
        val raw = listOf(0.08, 0.8, 0.12, 2.2).map(::gamma)
        val total = raw.sum()
        weights = raw.map { it / total }
        floatWeights = DoubleArray(17) {
            gamma(when (it) {
                in 9..13 -> 0.125
                16 -> 4.0
                else -> 0.25
            })
        }
        val scale = floatWeights.sum()
        for (i in floatWeights.indices) floatWeights[i] /= scale
    }

    private lateinit var floatWeights: DoubleArray

    // The high half of an unsigned product maps a stream word to an inclusive
    // range. A borderline remainder can consume one extra word (rand 0.9).
    private fun between(a: Long, b: Long): Long {
        require(a in 0..b)
        val n = b - a + 1
        fun high(x: Long) = Math.multiplyHigh(x, n) + if (x < 0) n else 0L
        val x = word()
        val low = (x * n).toULong()
        val correction = low > (-n).toULong() && low + high(word()).toULong() < low
        return a + high(x) + if (correction) 1 else 0
    }

    fun floating(small: Boolean, lo: Double, hi: Double, minimum: Double,
                 allowNaN: Boolean, valid: (Double) -> Boolean): Double? {
        val e = if (small) 127 else 1023
        val m = if (small) 23 else 52
        val largest = if (small) Float.MAX_VALUE.toDouble() else Double.MAX_VALUE
        fun power(k: Int) = Math.scalb(1.0, k)
        val normal = power(1-e)
        val tiny = power(1-e-m)
        fun flip() = word() < 0
        fun pick(vararg candidates: Double): Double? {
            val pool = candidates.filter(valid).distinctBy { it.toRawBits() }
            return if (pool.isEmpty()) null else pool[index(pool.size)]
        }
        fun signed(sample: (Double,Double) -> Double?): Double? {
            val first = flip()
            for (negative in booleanArrayOf(first,!first)) {
                val lower = max(minimum, if (negative) -hi else lo)
                val upper = min(Double.MAX_VALUE, if (negative) -lo else hi)
                if (lower <= upper) {
                    val x = sample(lower,upper) ?: continue
                    return if (negative) -x else x
                }
            }
            return null
        }
        // Magnitudes are sampled in binary64 even when the callback is binary32.
        fun band(start: Double, end: Double) = signed { a,b ->
            val l = max(start,a).toRawBits()
            val h = min(end,b).toRawBits()
            if (l > h) return@signed null
            val base = between(l shr 52,h shr 52) shl 52
            Double.fromBits(between(max(l,base),min(h,base + (1L shl 52) - 1)))
        }
        fun integral(half: Boolean) = signed { a,b ->
            val shift = if (half) 0.5 else 0.0
            val l = max(if (half) 0.0 else 1.0,ceil(a-shift)).toLong()
            val h = min(if (half) power(m)-1 else power(m+1),floor(b-shift)).toLong()
            if (l > h) return@signed null
            val bits = 64 - l.countLeadingZeroBits()
            val k = bits + index(65 - h.countLeadingZeroBits() - bits)
            val top = 1L shl k
            between(max(l,top shr 1),min(h,top-1)) + shift
        }
        fun edge(nearOne: Boolean) = signed { a,b ->
            fun bits(x: Double) = if (small) x.toFloat().toRawBits().toLong() else x.toRawBits()
            fun value(x: Long) = if (small) Float.fromBits(x.toInt()).toDouble() else Double.fromBits(x)
            val l = bits(a)
            val h = bits(min(b,largest))
            if (nearOne) {
                val one = e.toLong() shl m
                val span = 1L shl (m-index(m)-1)
                val sides = listOf(one..one+span-1, one-2*span+1 until one)
                for (side in if (flip()) sides.reversed() else sides) {
                    val first = max(l,side.first)
                    val last = min(h,side.last)
                    if (first <= last) return@signed value(between(first,last))
                }
                return@signed null
            }
            val first = max(1L,(l+(1L shl m)-1) shr m)
            val last = h shr m
            if (first > last) return@signed null
            val x = between(first,last) shl m
            value(if (flip() && x > l) x-1 else x)
        }
        fun fraction(): Double? {
            fun odd() = 2*between(1,500)+1
            val decimal = flip()
            val q = if (decimal) 10.0.pow(index(8)+1).toLong() else odd()
            var n = between(1,if (decimal) 100*q else 300)
            if (n % (if (decimal) 5L else q) == 0L) n++
            val x = (if (flip()) -n else n).toDouble()/q
            if (valid(x)) return x
            if (valid(-x)) return -x
            if (!(hi-lo).isFinite()) return null
            val d = odd()
            return lo + (hi-lo)*(between(1,d-1).toDouble()/d)
        }
        fun successor(x: Double) = when {
            small -> x.toFloat().nextUp().toDouble()
            x.toRawBits() == Long.MIN_VALUE -> 0.0
            else -> x.nextUp()
        }
        val u = unit()
        var sum = 0.0
        for (i in 0 until 16) {
            sum += floatWeights[i]
            if (u >= sum) continue
            val x = when (i) {
                0 -> pick(lo,hi,successor(lo),lo+1,hi-1,-successor(-hi))
                1 -> band(normal,0.1.nextDown())
                2 -> band(tiny,normal-tiny)
                3 -> edge(true)
                4,5 -> integral(i == 5)
                6 -> band(power(e),largest)
                7 -> band(power((1+e)/2-1),power((1+e)/2+1).nextDown())
                8 -> band(power((1-e)/2-2),power((1-e)/2+1).nextDown())
                9 -> if (!allowNaN) null else {
                    val sign = if (flip()) Long.MIN_VALUE else 0L
                    val payload = if (flip()) 1L shl 51 else between(1,(1L shl 52)-1)
                    Double.fromBits(sign or 0x7ff0000000000000L or payload)
                }
                10 -> pick(Double.POSITIVE_INFINITY,Double.NEGATIVE_INFINITY)
                11 -> pick(largest,-largest)
                12 -> pick(power(m+1),-power(m+1))
                13 -> pick(0.0,-0.0)
                14 -> edge(false)
                else -> fraction()
            }
            if (x != null && valid(x)) return x
            break
        }
        if (flip()) band(minimum,Double.MAX_VALUE)?.let { return it }
        val t = unit()
        return (max(lo,-Double.MAX_VALUE)*(1-t) + min(hi,Double.MAX_VALUE)*t).takeIf(valid)
    }

    private fun pick(values: List<BigInteger>): BigInteger = values[index(values.size)]

    fun index(size: Int): Int {
        fun product() = (word() ushr 32) * size
        val bits = product()
        val low = bits and 0xffffffffL
        val extra = if (low > 0x100000000L - size)
            (low + (product() ushr 32)) ushr 32 else 0
        return ((bits ushr 32) + extra).toInt()
    }

    private fun uniform(a: BigInteger, b: BigInteger): BigInteger {
        val size = b - a + BigInteger.ONE
        fun sample(): BigInteger {
            val low = word().toULong().toString().toBigInteger()
            return ((word().toULong().toString().toBigInteger() shl 64) + low) * size
        }
        val bits = sample()
        val scale = BigInteger.ONE shl 128
        val low = bits.mod(scale)
        val carry = if (low > scale - size && low + (sample() shr 128) >= scale) 1 else 0
        return a + (bits shr 128) + carry.toBigInteger()
    }

    fun integer(a: Long, b: Long): Long = integer(a.toBigInteger(), b.toBigInteger()).longValueExact()

    private fun rounded(x: Double) =
        java.math.BigDecimal(x).setScale(0, java.math.RoundingMode.HALF_UP).toBigIntegerExact()

    // Above i128, draw a magnitude width and then sample its trailing bits.
    // Each byte consumes a separate next_u32, including rejected attempts.
    private fun magnitude(span: BigInteger): BigInteger {
        val left = cdf(-0.5)
        val width = cdf(min(span.toDouble(), Double.MAX_VALUE) + 0.5) - left
        val x = inverse(left + unit() * width)
        val n = min(span.bitLength(), rounded(x).bitLength())
        if (n == 0) return zero
        val base = one shl (n - 1)
        val room = minOf(base - one, span - base)
        val bits = room.bitLength()
        if (bits == 0) return base
        val mask = (one shl bits) - one
        while (true) {
            val bytes = ByteArray((bits + 7) / 8) { (word() ushr 32).toByte() }
            val offset = BigInteger(1, bytes.reversedArray()).and(mask)
            if (offset <= room) return base + offset
        }
    }

    fun integer(a: BigInteger, b: BigInteger): BigInteger {
        if (a == b) return a
        val u = unit()
        val large = maxOf(a.bitLength(), b.bitLength()) > 127
        if (!large && (b - a).bitLength() <= 8) {
            val pool = (listOf(a, b) + special.filter { it in a..b } +
                diffuse.filter { it in a..b }).distinct().sorted()
            if (u < min(0.5, 0.01 * pool.size)) return pick(pool)
        } else {
            var cut = weights[0]
            if (u < cut) return pick(listOf(a, b, a + one, b - one).distinct())
            for (i in 0..1) {
                cut += weights[i + 1]
                if (u < cut) {
                    val pool = when {
                        i == 0 -> special
                        !large -> diffuse
                        else -> (1..min(128, (b-a).bitLength())).flatMap {
                            listOf(-(one shl it), one shl it)
                        }.sorted()
                    }
                    val choices = pool.filter { it in a..b }
                    if (choices.isNotEmpty()) return pick(choices)
                }
            }
        }
        if (large) {
            val center = zero.coerceIn(a, b)
            val below = center - a
            val above = b - center
            val m = magnitude(maxOf(below, above))
            return if (m <= below && (m > above || word() < 0L)) center - m else center + m
        }
        val left = cdf(a.toDouble() - 0.5)
        val width = cdf(b.toDouble() + 0.5) - left
        if (width < 1e-13) return uniform(a, b)
        val x = inverse(left + width * unit())
        return rounded(x).coerceIn(a, b)
    }

    companion object {
        private val special = buildList {
            addAll(-8L..8L)
            for (k in 4..13) {
                val x = 1L shl k
                addAll(listOf(-x, 1 - x, x - 1, x))
            }
            for (k in listOf(15, 31, 63)) addAll(listOf(-(1L shl k), (1L shl k) - 1))
        }.sorted().map { it.toBigInteger() }
        private val diffuse = buildSet {
            fun near(x: BigInteger) {
                for (v in listOf(x-one, x, x+one)) { add(v); add(-v) }
            }
            listOf("510510", "6469693230", "304250263527210", "32589158477190044730")
                .forEach { near(it.toBigInteger()) }
            for (k in 16..65) near(one shl k)
            var f = 40320L
            for (k in 9..20) { f *= k; near(f.toBigInteger()) }
            for (k in 5..19) near(BigInteger.TEN.pow(k))
        }.sorted()
        private fun outer(x: Double): Double {
            // Keep the exact binary exponent out of the logarithm.
            // ln(2^47 + delta) / ln(2) can move a CDF endpoint by an ulp.
            val magnitude = 1 + abs(x)
            val exponent = Math.getExponent(magnitude)
            val mantissa = Math.scalb(magnitude, -exponent)
            val z = (exponent + log2(mantissa)) / 13
            return 0.5 + 0.5 * sign(x) * z / sqrt(2 + z * z)
        }
        private val density = 0.35355339059327423 * (1 + (log2(257.0) / 13).pow(2) / 2).pow(-1.5) / (13 * 257 * ln(2.0))
        private val alpha = 1 / (512 * density + (1 - (outer(256.0) - outer(-256.0))))
        private val beta = alpha * density * 512
        private val edge = alpha * outer(-256.0)
        private fun cdf(x: Double) = when {
            x < -256 -> alpha * outer(x)
            x <= 256 -> edge + beta * ((x + 256) / 512)
            else -> edge + beta + alpha * (outer(x) - outer(256.0))
        }
        private fun inverse(u: Double): Double {
            if (u > edge && u < edge + beta) return -256 + 512 * ((u - edge) / beta)
            val p = if (u <= edge) u / alpha else outer(256.0) + (u - edge - beta) / alpha
            val y = 13 * ((2 * p - 1) / sqrt(2 * p * (1 - p)))
            return sign(y) * expm1(abs(y) * ln(2.0))
        }
    }
}

internal fun Any?.integerValue(): BigInteger = when (this) {
    is Long -> toBigInteger()
    is BigInteger -> this
    else -> throw InvalidChoice("expected integer")
}

internal data class Choice(val type: String, val value: Any, val constraints: Map<String, Any?>, val forced: Boolean = false)

internal data class Span(val start: Int, val end: Int)

class Trial internal constructor(private val stream: Stream?, private val saved: List<Any>? = null,
                                 private val proposal: List<Any>? = null,
                                 private val shrinking: Boolean = false) {
    internal val choices = mutableListOf<Choice>()
    private val spans = linkedMapOf<String, MutableSet<Span>>()

    internal fun <T> span(label: String, draw: () -> T): T {
        if (saved != null || proposal != null) return draw()
        val group = spans.getOrPut(label) { mutableSetOf() }
        val start = choices.size
        val result = draw()
        group.add(Span(start, choices.size))
        return result
    }

    private fun next(): Any? = saved?.let {
        if (choices.size >= it.size) throw MissingChoice()
        it[choices.size]
    } ?: proposal?.getOrNull(choices.size)

    /** Read a raw binary64 replay slot and expose the requested callback precision.
     * Use floating for properties that also generate new cases. */
    fun replayFloat(width: Int = 64, lo: Double = Double.NEGATIVE_INFINITY,
                    hi: Double = Double.POSITIVE_INFINITY, loOpen: Boolean = false,
                    hiOpen: Boolean = false): Double {
        require(saved != null) { "float draws require replay" }
        return floating(width, lo, hi, loOpen, hiOpen)
    }

    /** Draw a binary64 choice, projecting to binary32 only after recording. */
    fun floating(width: Int = 64, lo: Double = Double.NEGATIVE_INFINITY,
                 hi: Double = Double.POSITIVE_INFINITY, loOpen: Boolean = false,
                 hiOpen: Boolean = false): Double = span("float") {
        floatChoice(width,lo,hi,loOpen,hiOpen)
    }

    private fun floatChoice(width: Int, lo: Double, hi: Double,
                            loOpen: Boolean, hiOpen: Boolean): Double {
        require(width == 32 || width == 64)
        val small = width == 32
        require(!lo.isNaN() && !hi.isNaN())
        require(!small || (lo.toFloat().toDouble() == lo && hi.toFloat().toDouble() == hi))
        fun up(x: Double) = if (small) x.toFloat().nextUp().toDouble() else x.nextUp()
        val lower = if (loOpen) up(lo) else lo
        val upper = if (hiOpen) -up(-hi) else hi
        // compareTo orders negative zero before positive zero on the JVM.
        require(lower.compareTo(upper) <= 0) { "empty float interval" }
        val normal = if (small) java.lang.Float.MIN_NORMAL.toDouble() else java.lang.Double.MIN_NORMAL
        val minimum = if (lower >= normal || upper <= -normal) normal
                      else if (small) Float.MIN_VALUE.toDouble() else Double.MIN_VALUE
        val allowNaN = lower == Double.NEGATIVE_INFINITY && upper == Double.POSITIVE_INFINITY
        fun valid(raw: Double) = if (raw.isNaN()) allowNaN else
            lower.compareTo(raw) <= 0 && raw.compareTo(upper) <= 0 &&
                (raw == 0.0 || abs(raw) >= minimum)
        fun simplest(): Double {
            if (lower <= 0 && upper >= 0) return if (upper == 0.0) upper else 0.0
            val negative = upper < 0
            val first = max(minimum, if (negative) -upper else lower)
            val last = if (negative) -lower else upper
            val x = simplestMagnitude(first,last)
            return if (negative) -x else x
        }
        val slot = next()
        val raw = when {
            slot == null -> stream?.floating(small,lower,upper,minimum,allowNaN,::valid) ?: simplest()
            slot is Double && valid(slot) -> slot
            proposal != null -> simplest()
            else -> throw InvalidChoice("incompatible float")
        }
        choices.add(Choice("float", raw, mapOf(
            "min_value" to lower, "max_value" to upper, "allow_nan" to allowNaN,
            "allow_infinity" to (lower.isInfinite() || upper.isInfinite()),
            "smallest_nonzero_magnitude" to minimum)))
        if (!small || !raw.isFinite()) return raw
        val narrowed = raw.toFloat()
        if (narrowed.isFinite()) return narrowed.toDouble()

        // Finite overflow uses the unsigned fraction in the clipped interval.
        // Round the product separately before adding the lower endpoint.
        val limit = Float.MAX_VALUE.toDouble()
        val a = max(lower, -limit)
        val b = min(upper, limit)
        val mask = (1L shl 52) - 1
        val fraction = (raw.toRawBits() and mask).toDouble() / mask
        var value = a + (b - a) * fraction
        if (value != 0.0 && abs(value) < minimum)
            value = if (minimum > b) -minimum else minimum
        if (value <= a) value = a
        if (value >= b) value = b
        return value.toFloat().toDouble()
    }

    fun integer(lo: BigInteger, hi: BigInteger): BigInteger = span("integer") { primitive(lo, hi) }

    internal fun primitive(lo: BigInteger, hi: BigInteger): BigInteger = span("primitive-integer") {
        require(lo <= hi) { "empty interval" }
        val center = zero.coerceIn(lo, hi)
        val raw = next() ?: stream?.integer(lo, hi) ?: center
        val value = when (raw) {
            is Long -> raw.toBigInteger()
            is BigInteger -> raw
            else -> null
        }
        val x = if (value != null && value in lo..hi) value else {
            if (proposal == null) throw InvalidChoice("incompatible integer")
            when {
                center < hi -> center + one
                center > lo -> center - one
                else -> center
            }
        }
        choices += Choice("integer", x, mapOf("min_value" to lo, "max_value" to hi,
            "shrink_towards" to 0, "weights" to null))
        x
    }

    fun integer(lo: Long, hi: Long): Long = span("integer") { primitive(lo, hi) }

    internal fun primitive(lo: Long, hi: Long): Long = span("primitive-integer") {
        require(lo <= hi) { "empty interval" }
        var x = next() ?: stream?.integer(lo, hi) ?: 0L.coerceIn(lo, hi)
        if (x !is Long || x !in lo..hi) {
            if (proposal == null) throw InvalidChoice("incompatible integer")
            // A copied block may have different interior bounds. A misfit
            // takes the first neighbor of the clamped target, if one exists.
            val center = 0L.coerceIn(lo, hi)
            x = when {
                center < hi -> center + 1
                center > lo -> center - 1
                else -> center
            }
        }
        choices += Choice("integer", x, mapOf("min_value" to lo, "max_value" to hi,
            "shrink_towards" to 0, "weights" to null))
        x
    }

    fun boolean(p: Double = 0.5): Boolean = span("boolean") { primitiveBoolean(p) }

    internal fun primitiveBoolean(p: Double): Boolean = span("primitive-boolean") {
        require(p in 0.0..1.0)
        val forced = p == 0.0 || p == 1.0
        // A copied branch can leave an integer at a Boolean position.
        // Forced replay replaces this position, even beyond the saved
        // prefix. Ordinary choices still use next() and require their slot.
        val x = when {
            forced && !shrinking -> p == 1.0
            proposal != null && choices.size < proposal.size -> proposal[choices.size] != false
            else -> next() ?: if (forced) p == 1.0 else stream?.boolean(p) ?: false
        }
        if (x !is Boolean || (forced && x != (p == 1.0))) throw InvalidChoice("incompatible boolean")
        choices += Choice("boolean", x, mapOf("p" to p), forced)
        x
    }

    internal var listShape: Pair<Int, Int>? = null
        private set
    private var listEnd = -1

    internal fun supportsListSearch(): Boolean {
        val (low, high) = listShape ?: return false
        if (choices.size != listEnd || (low == high && low != 2)) return false
        val elements = choices.filter { it.type == "integer" }
        if (elements.isEmpty() || elements.any { it.constraints != elements.first().constraints }) return false
        val bounds = elements.first().constraints
        if (bounds["min_value"] !is Long) return false
        if (low == high) return elements.size == 2 && choices.size == 2 &&
            (bounds["min_value"] as Long) <= 0L && (bounds["max_value"] as Long) >= 0L
        if (bounds["min_value"] != 0L) return false
        return choices.size == 2*elements.size+1 && choices.indices.all { i ->
            if (i%2 == 0) choices[i].value == (i != choices.lastIndex) else choices[i].type == "integer"
        }
    }

    /** Draw a list, invoking the element generator on this same trial. */
    fun <T> list(minimum: Int, maximum: Int, element: Trial.() -> T): List<T> =
        span("list:" + element.javaClass.name) { sequence(minimum, maximum, element) }

    internal fun <T> sequence(minimum: Int, maximum: Int, element: Trial.() -> T): List<T> {
        val first = choices.isEmpty()
        val result = drawList(minimum, maximum, element)
        if (first) {
            listShape = minimum to maximum
            listEnd = choices.size
        }
        return result
    }

    private fun <T> drawList(minimum: Int, maximum: Int, element: Trial.() -> T): List<T> {
        require(minimum >= 0 && maximum >= minimum) { "invalid list size" }
        if (minimum == maximum) return List(minimum) { element() }
        val p = 1.0 - 1.0 / (2 + min(max(minimum,5).toDouble(), (maximum-minimum)/2.0))
        val items = mutableListOf<T>()
        while (true) {
            val forced = items.size < minimum || items.size == maximum
            // Forced decisions consume a slot regardless of its saved type.
            // A forced terminal marker can also complete an exhausted tape.
            // Unlike blob replay, shrink attempts have a strict slot budget.
            if (forced && shrinking && choices.size == saved!!.size) throw MissingChoice()
            val more = if (forced) items.size < minimum else when (val x = next()) {
                null -> stream?.continuation(p) ?: false
                is Boolean -> x
                else -> if (proposal != null) true else throw InvalidChoice("incompatible marker")
            }
            choices += Choice("boolean", more, mapOf("p" to p), forced)
            if (!more) return items
            items.add(element())
        }
    }

    // Proposals are lazy. Running a fresh suffix consumes a child stream
    // before the parent chooses the next pair of spans.
    internal fun copies(parent: Stream): Sequence<List<Any>> = sequence {
        val groups = spans.values.filter { it.size > 1 }.map {
            it.sortedWith(compareBy(Span::start, Span::end))
        }
        if (groups.isEmpty()) return@sequence
        val tape = choices.map { it.value }
        repeat(5) {
            val group = groups[parent.index(groups.size)]
            val i = parent.index(group.size)
            val j = parent.index(group.size - 1).let { if (it >= i) it + 1 else it }
            val a = group[minOf(i,j)]
            val b = group[maxOf(i,j)]
            if (a.start == a.end || b.start == b.end) return@repeat
            val left = choices[a.start]
            val right = choices[b.start]
            if (left.type != right.type || left.constraints != right.constraints) return@repeat
            if (b.end <= a.end) {
                yield(tape.take(b.start) + tape.drop(a.start))
            } else {
                val donor = if (parent.boolean(0.5)) b else a
                val part = tape.subList(donor.start, donor.end)
                yield(tape.take(a.start) + part + tape.subList(a.end, b.start) + part + tape.drop(b.end))
            }
        }
    }
}

internal class Schedule(seed: ULong, private val budget: Int) {
    val parent = Stream(seed)
    // Double.equals merges different NaN payloads. Keep their raw tape identity.
    private data class FloatWord(val bits: Long)
    private fun key(values: List<Any>) = values.map {
        if (it is Double) FloatWord(it.toRawBits()) else it
    }
    private val seen = mutableSetOf<List<Any>>()
    private var copies = emptySequence<List<Any>>().iterator()
    private var initial = budget > 1
    private var copying = false

    fun next(): Trial {
        if (initial) {
            initial = false
            return Trial(null)
        }
        while (copies.hasNext()) {
            val prefix = copies.next()
            if (key(prefix) !in seen) {
                copying = true
                return Trial(parent.trial(), proposal = prefix)
            }
        }
        copying = false
        return Trial(parent.trial())
    }

    fun finish(trial: Trial, passed: Boolean, valid: Int) {
        seen.add(key(trial.choices.map { it.value }))
        if (!copying && passed && valid in 10 until budget)
            copies = trial.copies(parent).iterator()
    }
}

internal object Recording {
    fun encode(values: List<Any>): String {
        val raw = ByteArrayOutputStream()
        fun size(n: Int) = repeat(4) { raw.write(n ushr (8 * it)) }
        size(values.size)
        for (v in values) when (v) {
            is Long, is BigInteger -> {
                raw.write(0)
                raw.write(10)
                val bytes = v.integerValue().toByteArray().reversedArray()
                size(bytes.size)
                raw.write(bytes)
            }
            is Double -> {
                raw.write(2)
                val bits = v.toRawBits()
                repeat(8) { raw.write((bits ushr (8 * it)).toInt()) }
            }
            is Boolean -> { raw.write(1); raw.write(if (v) 1 else 0) }
            else -> error("unsupported choice")
        }
        if (raw.size() <= 8192) return Base64.getEncoder().encodeToString(ShortDeflate().encode(raw.toByteArray()))
        val packed = ByteArrayOutputStream()
        DeflaterOutputStream(packed).use { raw.writeTo(it) }
        val payload = if (packed.size() < raw.size()) byteArrayOf(1) + packed.toByteArray()
                      else byteArrayOf(0) + raw.toByteArray()
        return Base64.getEncoder().encodeToString(payload)
    }

    fun decode(blob: String): List<Any> {
        val bytes = Base64.getDecoder().decode(blob)
        val limit = 64 * 1024 * 1024
        val payload = when (bytes.first().toInt()) {
            0 -> bytes.copyOfRange(1, bytes.size)
            1 -> InflaterInputStream(bytes.inputStream(1, bytes.size - 1)).use { it.readNBytes(limit + 1) }
            else -> error("unknown envelope")
        }
        require(payload.size <= limit)
        val buf = ByteBuffer.wrap(payload).order(ByteOrder.LITTLE_ENDIAN)
        // Validate every declared record, even when the callback stops early.
        // Unit preserves the slot of an unsupported draw so it cannot shift later values.
        val values = mutableListOf<Any>()
        fun readList(depth: Int) {
            require(depth <= 100)
            val count = buf.int
            require(count in 0..buf.remaining() / 2)
            if (depth == 0) require(count <= 1_000_000)
            repeat(count) {
                val value: Any = when (val tag = buf.get().toInt()) {
                    0 -> {
                        val code = buf.get().toInt()
                        require(code in 0..10)
                        val size = if (code == 10) buf.int else 1 shl (code % 5)
                        require(size in 0..buf.remaining())
                        if (depth > 0) {
                            buf.position(buf.position() + size)
                            Unit
                        } else {
                            val bytesLE = ByteArray(size).also { buf.get(it) }
                            bytesLE.reverse()
                            val x = when {
                                size == 0 -> BigInteger.ZERO
                                code in 5..9 -> BigInteger(1, bytesLE)
                                else -> BigInteger(bytesLE)
                            }
                            if (x.bitLength() <= 63) x.toLong() else x
                        }
                    }
                    1 -> buf.get().toInt() != 0
                    2 -> Double.fromBits(buf.long)
                    3, 4 -> {
                        val length = buf.int
                        val stride = if (tag == 4) 4 else 1
                        require(length in 0..buf.remaining() / stride)
                        buf.position(buf.position() + length * stride)
                        Unit
                    }
                    5 -> readList(depth + 1)
                    else -> error("unknown type")
                }
                if (depth == 0) values.add(value)
            }
        }
        readList(0)
        return values
    }
}

data class Failure(val draws: List<Any>, val blob: String)

private fun Trial.failure(): Failure {
    val draws = choices.map { it.value }
    return Failure(draws, Recording.encode(draws))
}

/** Replay just one case. Malformed or incompatible choices throw. */
fun replay(blob: String, property: Trial.() -> Boolean): Failure? {
    val trial = Trial(null, Recording.decode(blob))
    return if (trial.property()) null else trial.failure()
}

private val zero = BigInteger.ZERO
private val one = BigInteger.ONE
private val two = BigInteger.TWO

private fun search(attempt: (BigInteger) -> Boolean) {
    var k = one
    while (attempt(k)) k = if (k < 5.toBigInteger()) k+one else k*two
    if (k <= 5.toBigInteger()) return
    var a = k/two
    while (k-a > one) {
        val mid = (a+k)/two
        if (attempt(mid)) a = mid else k = mid
    }
}

private fun minimizeDistance(current: () -> BigInteger, lower: (BigInteger) -> Boolean,
                             tryPrefix: (BigInteger) -> Boolean) {
    lower(zero)
    lower(one)
    val base = current()
    val size = base.bitLength()
    search { k -> k < size.toBigInteger() && lower(base.mod(one.shiftLeft(size-k.toInt()))) }
    val top = current()
    if (top.bitLength() > 8) {
        lower(top.shiftRight(top.bitLength()-8))
        lower(top.and(255.toBigInteger()))
    }
    while (current() != zero) {
        val before = current()
        search { lower(before.shiftRight(it.toInt())) }
        for (d in listOf(3,5,7,10).map { it.toBigInteger() }) {
            if (current() >= d) lower(current()/d)
        }
        var n = current()
        for (i in 2..1000) {
            val d = i.toBigInteger()
            if (d*d > n) break
            if (n%d != zero) continue
            if (i > 7) lower(current()/d)
            do { n /= d } while (n%d == zero)
        }
        if (n > 7.toBigInteger()) lower(current()/n)
        for (radix in listOf(BigInteger.TEN, two)) {
            n = current()
            var power = radix
            while (power < n && n%power == zero) {
                val next = power*radix
                if (n%next != zero) {
                    lower(power)
                    break
                }
                power = next
            }
        }
        for (step in listOf(two, one)) {
            val distance = current()
            search { step*it <= distance && lower(distance-step*it) }
        }
        if (before == current()) break
    }
    val bits = current().bitLength()
    var keep = 2
    var step = 1
    while (bits > 8 && keep < bits) {
        val prefix = current().shiftRight(bits-keep)
        if (tryPrefix(prefix)) break
        if (keep >= 8 && keep.countOneBits() == 1) step = keep/2
        keep += step
    }
}

private fun rank(x: BigInteger) = x.abs()*two - if (x > zero) one else zero

// Alternate signs until one side of the interval runs out.
private class IntegerOrder(lo: BigInteger, hi: BigInteger) {
    private val paired = minOf(-lo, hi)
    private val positiveTail = hi > -lo
    val limit = hi-lo
    fun index(x: BigInteger) = if (x.abs() <= paired) rank(x) else x.abs()+paired
    fun value(index: BigInteger) = when {
        index > paired*two -> if (positiveTail) index-paired else paired-index
        index.testBit(0) -> (index+one)/two
        else -> -index/two
    }
}

// One homogeneous nonnegative list or a signed fixed pair. Adapted from the Java port's
// ListShrink. A candidate is ranked by length and then lexicographically.
internal class ListSearch(
    choices: List<Choice>, private val minimum: Int, private val maximum: Int,
    private val parent: Stream, private val evaluate: (List<Any>, Boolean) -> Boolean
) {
    private val fixed = minimum == maximum
    private val probability = if (fixed) 0.0 else choices.first().constraints["p"] as Double
    private val elements = choices.filter { it.type == "integer" }
    private val hi = (elements.first().constraints["max_value"] as Long).toBigInteger()
    private val lo = (elements.first().constraints["min_value"] as Long).toBigInteger()
    private val signed = lo < zero
    private val order = IntegerOrder(lo, hi)
    private var best = elements.map { (it.value as Long).toBigInteger() }
    private var checkpoint = best
    private val changed = mutableSetOf<Int>()
    private val seen = mutableMapOf(best to true)
    private val partials = mutableSetOf<List<Any>>()
    private var improvements = 0
    private enum class Mode { REDUCE, INSPECT, PROBE, CONTINUATION }

    private fun tape(xs: List<BigInteger>): List<Any> = buildList {
        for (x in xs) {
            if (!fixed) add(true)
            add(x.longValueExact())
        }
        if (!fixed) add(false)
    }

    private fun attempt(xs: List<BigInteger>, mode: Mode = Mode.REDUCE): Boolean {
        if (improvements >= 500 || xs.size < minimum || signed && xs.any { it !in lo..hi }) return false
        val better = if (xs.size != best.size) xs.size < best.size else
            xs.indices.firstOrNull { xs[it] != best[it] }?.let { rank(xs[it]) < rank(best[it]) } ?: false
        if (!better && mode == Mode.REDUCE) return false
        val eligible = better && mode != Mode.INSPECT
        val key = xs.toList()
        if (key !in seen || mode == Mode.CONTINUATION) {
            if (mode == Mode.PROBE) parent.trial()
            seen[key] = evaluate(tape(key), eligible)
        }
        if (!eligible || seen[key] != true) return false
        improvements++
        best = key
        if (best.size != checkpoint.size) changed.clear()
        else best.indices.filterTo(changed) { best[it] != checkpoint[it] }
        return true
    }

    private fun replace(i: Int, x: BigInteger, mode: Mode = Mode.REDUCE): Boolean {
        if (x == best[i]) return true
        return x in lo..hi && attempt(best.toMutableList().apply { set(i, x) }, mode)
    }

    private fun offset() {
        val base = best
        val active = changed.filter { base[it] != zero }
        if (active.size < 2) return
        val limit = active.minOf { base[it].abs() }
        for (mirror in if (signed) listOf(one,-one) else listOf(one)) search { k ->
            k <= limit && attempt(base.mapIndexed { i, x ->
                if (i !in active) x else mirror * (if (x < zero) x+k else x-k)
            })
        }
        changed.clear()
        checkpoint = best
    }

    private fun repeatPass(pass: () -> Unit) {
        do {
            val previous = best
            pass()
        } while (previous != best)
    }

    private fun binary() = repeatPass {
        for (i in best.indices) {
            minimizeDistance({ best[i].abs() }, { x ->
                (replace(i, x) || signed && x > zero && replace(i, -x)).also { if (it) offset() }
            }, { replace(i, if (best[i] < zero) -it else it) })
        }
    }

    private fun group(indices: List<Int>) {
        fun lower(x: BigInteger) = x >= lo && attempt(best.mapIndexed { i, v ->
            if (i in indices) x else v
        })
        lower(zero)
        val i = indices.first()
        val base = best[i]
        val direction = if (base < zero) -one else one
        search { lower(direction*base.abs().shiftRight(it.intValueExact())) }
        for (step in listOf(two, one)) search { lower(best[i]-direction*step*it) }
    }

    private fun duplicates() {
        if (best.size < 2) return
        attempt(emptyList())
        repeatPass {
            val old = best
            for (x in old.distinct()) {
                if (x == zero) continue
                val indices = old.indices.filter { old[it] == x }
                if (indices.size < 2) continue
                group(indices)
                if (indices.size in 3..8) for (skip in indices) {
                    if (indices.any { best[it] != x }) break
                    group(indices - skip)
                }
            }
        }
    }

    private fun deleteSpans() = repeatPass {
        var k = 0
        var last = -1
        while (k < 2*best.size) {
            val index = k++ / 2
            val xs = best.toMutableList().apply { removeAt(index) }
            if (xs.size >= minimum) attempt(xs)
            else if (last != index) {
                last = index
                raw(tape(xs))
            }
        }
    }

    private fun numeric(x: Any) = when (x) {
        is Long -> x.toBigInteger()
        true -> one
        else -> zero
    }

    // Cuts can shift a marker into a value slot. Completed paths suppress
    // known prefixes, but two equally short interruptions are both observed.
    private fun raw(slots: List<Any>) {
        val xs = mutableListOf<BigInteger>()
        for ((i, slot) in slots.withIndex()) {
            val x = numeric(slot)
            if (i%2 == 1) xs.add(x)
            else if (xs.size >= minimum && x == zero) {
                attempt(xs)
                return
            }
        }
        val more = slots.size%2 == 1
        if (seen.keys.any { it.take(xs.size) == xs && (!more || it.size > xs.size) }) return
        val prefix = tape(xs).dropLast(1).toMutableList()
        if (more) prefix.add(true)
        if (partials.any { it.size > prefix.size && it.take(prefix.size) == prefix }) return
        partials.add(prefix)
        evaluate(prefix, false)
    }

    private fun cut(slots: List<Any>, i: Int, k: Int) =
        slots.toMutableList().apply { subList(i, i+k).clear() }.also { raw(it) }

    private fun forced(i: Int) = i%2 == 0 && (i/2 < minimum || i/2 == maximum)

    private fun repeatCuts(slots: List<Any>) {
        val cuts = sortedSetOf(compareByDescending<Pair<Int,Int>> { it.first }.thenByDescending { it.second })
        for (width in 4 downTo 1) {
            val last = mutableMapOf<List<Any>,Int>()
            for (i in 0..slots.size-width) {
                val prev = last.put(slots.subList(i, i+width), i) ?: continue
                if (i-prev >= 2 && (0 until width).all { forced(prev+it) == forced(i+it) })
                    cuts.add(prev to i)
            }
        }
        for ((i, end) in cuts) {
            val current = tape(best)
            if (end <= current.size) cut(current, i, end-i)
        }
    }

    private fun chunks() {
        val slots = tape(best)
        val n = slots.size
        for (k in minOf(5, n-1) downTo 1) for (i in 0..n-k) cut(slots, i, k)
        for (k in minOf(8, n-1) downTo 1) for (i in n-k-1 downTo 0) {
            val shorter = cut(slots, i, k)
            if (i > 0 && numeric(slots[i-1]) > zero) {
                shorter[i-1] = (numeric(slots[i-1])-one).longValueExact()
                raw(shorter)
            }
        }
        repeatCuts(slots)
        val current = tape(best)
        var k = current.size
        while (k > 0) {
            var i = 0
            while (i+k <= current.size) {
                if (numeric(current[i]) == zero) {
                    i++
                    continue
                }
                if (!(i+k == current.size && best.size == maximum) &&
                    (0 until minimum).none { 2*it in i until i+k }) {
                    raw(current.toMutableList().apply { subList(i, i+k).fill(0L) })
                }
                i += k
            }
            k /= 2
        }
    }

    private fun pair(i: Int, a: BigInteger, j: Int, b: BigInteger) =
        attempt(best.toMutableList().apply { set(i, a); set(j, b) })

    private fun extend(xs: List<BigInteger>) {
        val prefix = tape(xs).dropLast(1) + true
        repeat(3) { raw(prefix) }
    }

    private fun balance(i: Int, j: Int) {
        val total = best[i]+best[j]
        var left = zero
        val direction = if (best[i] < zero) -one else one
        var right = best[i].abs()
        if (total <= hi && pair(i, zero, j, total)) return
        while (right-left > one) {
            val mid = (left+right)/two
            val other = total-direction*mid
            if (other <= hi && pair(i, direction*mid, j, other)) right = mid else left = mid
        }
    }

    private fun transfer() = repeatPass {
        for (gap in 1 until minOf(best.size, 8))
            for (i in best.size-gap-1 downTo 0) balance(i, i+gap)
    }

    private fun bump(i: Int, v: BigInteger, next: BigInteger) {
        for (k in listOf(1,2,4)) {
            val y = next+k.toBigInteger()
            if (y <= hi && pair(i, v, i+1, y)) return
        }
        var k = one
        while (k <= hi && k <= 128.toBigInteger()) {
            pair(i, v, i+1, k-one)
            pair(i, v, i+1, k)
            k *= two
        }
        pair(i, v, i+1, hi)
    }

    private fun targets(x: BigInteger) = setOf(zero, x-one)

    private fun coordinated() {
        val n = best.size
        for (i in 0 until n) for (j in i+1 until minOf(n, i+4)) {
            val x = best[i]
            val y = best[j]
            search { k -> k <= minOf(x,y) && pair(i, x-k, j, y-k) }
        }
        if (fixed) {
            val next = best[1]
            if (best.first() > zero) for (v in targets(best.first())) {
                pair(0, v, 1, next)
                bump(0, v, next)
            }
            return
        }
        if (n < maximum && attempt(best.dropLast(1))) return
        for (i in 0 until n) {
            if (attempt(best.take(i))) return
            if (best[i] == zero) continue
            for (v in targets(best[i])) {
                val xs = best.toMutableList().apply { set(i, v) }
                attempt(xs)
                if (attempt(xs.take(i+1)) && best.size < n) return
                if (i == n-1 && n < maximum) extend(xs)
            }
        }
        for (i in 0 until n-1) {
            if (best[i] == zero) continue
            val next = best[i+1]
            for (v in targets(best[i])) bump(i, v, next)
        }
        for (i in 0 until n-1) {
            if (best[i] == zero && i+2 < n) continue
            for (v in targets(best[i])) {
                if (v < zero) continue
                val xs = best.take(i+2).toMutableList().apply { set(i, v) }
                if (i+2 < n) {
                    if (attempt(xs)) return
                } else if (n < maximum) extend(xs)
            }
        }
    }

    private fun lowerTogether() {
        if (best.isEmpty()) return
        if (best.size > 1) {
            if (fixed || best.fold(zero, BigInteger::add) > hi) {
                coordinated()
                return
            }
            if (best.size < maximum) attempt(best.dropLast(1))
        }
        var k = 1
        while (k < best.size) attempt(best.take(k++))
        if (best.isEmpty()) return
        for (v in targets(best.last())) {
            if (v < zero) continue
            val xs = best.dropLast(1) + v
            attempt(xs)
            if (best.size < maximum) extend(xs)
        }
    }

    private fun bisect(inspect: Boolean = false) = repeatPass {
        for (i in best.indices) {
            val original = best[i]
            var a = zero
            if (signed) replace(i, zero)
            var b = best[i]
            while (b-a > one) {
                val mid = (a+b)/two
                if (replace(i, mid)) b = mid else a = mid
            }
            if (inspect && original != zero && best[i] == original) {
                replace(i, original-original.signum().toBigInteger(), Mode.INSPECT)
            }
        }
    }

    private fun probe() {
        for (i in best.indices) {
            replace(i, best[i]+one, Mode.PROBE)
            replace(i, hi, Mode.PROBE)
        }
        if (best.isNotEmpty() && best.size < maximum) {
            val child = parent.trial()
            val xs = best.toMutableList()
            while (true) {
                xs.add(child.integer(0, hi.longValueExact()).toBigInteger())
                if (xs.size == maximum || !child.continuation(probability)) {
                    attempt(xs, Mode.CONTINUATION)
                    break
                }
                if (xs.size == best.size+8) {
                    evaluate(tape(xs).dropLast(1) + true, false)
                    break
                }
            }
        }
        for (i in best.indices) for (d in 1..5) {
            replace(i, best[i]+d.toBigInteger(), Mode.INSPECT)
            replace(i, best[i]-d.toBigInteger(), Mode.INSPECT)
        }
    }

    private fun simplify() {
        if (minimum > 0) attempt(List(minimum) { zero })
        do {
            val old = best
            for (i in best.indices) replace(i, zero)
        } while (!fixed && old != best)
    }

    private fun deleteSlots() {
        if (fixed) {
            for (i in 0..1) replace(i, zero)
            val tail = best.last()
            if (improvements < 500 && seen.keys.none { it.first() == tail })
                repeat(2) { evaluate(listOf(tail.longValueExact()), false) }
        } else if (best.size > 1) chunks()
    }

    // Signed pairs share the primitive passes with lists. The later
    // passes exchange distances and probe neighbors in choice order.
    private fun together() {
        val (x, y) = best
        search { k ->
            val d = if (x < zero) k else -k
            k <= x.abs() && attempt(listOf(x+d, y+d))
        }
    }

    private fun scale() = repeatPass {
        val (x,y) = best
        if (x == zero || y == zero || x < zero && attempt(listOf(-x,-y))) return@repeatPass
        for (target in listOf(if (y > zero) hi else lo, y*two, y*BigInteger.TEN)) {
            if (target !in lo..hi || target.abs() <= y.abs()) continue
            val q = (x*y).abs()/target.abs()
            for (i in listOf(q,q+one))
                if (i < x.abs() && attempt(listOf(if (x < zero) -i else i,target))) return@repeatPass
        }
    }

    private fun bumpSigned() {
        val (x,y) = best
        if (x == zero) return
        if (x < zero) attempt(listOf(-x,-y))
        for (a in setOf(zero, order.value(order.index(x)-one))) {
            fun probe(j: BigInteger) = j <= order.limit && attempt(listOf(a, order.value(j)))
            attempt(listOf(a,y))
            attempt(listOf(a,zero))
            if (listOf(1,2,4).any { probe(order.index(y)+it.toBigInteger()) }) continue
            var k = one
            while (k <= order.limit && k <= 128.toBigInteger()) {
                probe(k-one)
                probe(k)
                k *= two
            }
            probe(order.limit)
        }
    }

    private fun signedProbes() {
        fun probe(i: Int, j: BigInteger) {
            if (j in zero..order.limit) replace(i, order.value(j), Mode.PROBE)
        }
        for (i in best.indices) {
            probe(i, order.index(best[i])+one)
            probe(i, order.limit)
        }
        for ((i,x) in best.withIndex()) for (d in 1..5) {
            probe(i, order.index(x)+d.toBigInteger())
            probe(i, order.index(x)-d.toBigInteger())
        }
    }

    fun run(): List<Any> {
        if (!signed) for (i in best.indices) if (best[i] <= BigInteger.TEN) replace(i, zero, Mode.INSPECT)
        if (fixed) attempt(listOf(zero, zero))
        var passes = buildList<() -> Unit> {
            if (!fixed) add(::deleteSpans)
            add(::duplicates)
            if (signed) add { repeatPass { simplify() } } else add(::simplify)
            add { if (best.size > 1) attempt(best.sortedBy(::rank)) }
            add(::deleteSlots)
            if (signed) add {
                for (i in best.indices) {
                    replace(i, zero)
                    if (best[i] < zero && replace(i, -best[i])) offset()
                }
            }
            add(::binary)
            add { bisect() }
            if (signed) add { bisect(inspect = true) }
            add(::offset)
            add(::transfer)
            if (signed) {
                add(::together)
                add { attempt(best.reversed()) }
                add(::scale)
                add(::bumpSigned)
                add(::signedProbes)
            } else {
                add(::lowerTogether)
                add(::probe)
            }
        }
        // Stable priority for passes that first shortened, then simplified.
        while (true) {
            val groups = passes.groupBy { pass ->
                val before = best
                pass()
                when {
                    best.size < before.size -> 0
                    best != before -> 1
                    else -> 2
                }
            }
            if (groups.size == 1 && 2 in groups) return tape(best)
            passes = (0..2).flatMap { groups[it].orEmpty() }
        }
    }
}

// Scalar integer passes translated from this repository's Java IntegerShrink.
internal class IntegerSearch(initial: Choice, evaluate: (Long, Boolean) -> Boolean) {
    private val search = WideIntegerSearch(initial) { x, eligible -> evaluate(x.longValueExact(), eligible) }
    fun run() = search.run().longValueExact()
}

internal class WideIntegerSearch(initial: Choice, private val evaluate: (BigInteger, Boolean) -> Boolean) {
    private val minimum = initial.constraints["min_value"].integerValue()
    private val maximum = initial.constraints["max_value"].integerValue()
    private val origin = zero.coerceIn(minimum, maximum)
    private val reflected = maximum < zero
    private val lo = if (reflected) zero else minimum - origin
    private val hi = if (reflected) origin - minimum else maximum - origin
    private val start = initial.value.integerValue()
    private var best = if (reflected) origin - start else start - origin
    private val seen = mutableMapOf(best to true)

    private fun raw(x: BigInteger) = (if (reflected) origin - x else origin + x)
    private enum class Mode { REDUCE, PROBE, INSPECT }

    private fun replace(x: BigInteger, mode: Mode = Mode.REDUCE): Boolean {
        if (x == best) return true
        if (x !in lo..hi) return false
        val better = rank(x) < rank(best)
        if (!better && mode == Mode.REDUCE) return false
        val eligible = better && mode != Mode.INSPECT
        // A coarse zero probe may be reused later without another callback.
        val coarse = minimum == zero && start <= BigInteger.TEN && x == zero
        val fails = seen.getOrPut(x) { evaluate(raw(x), eligible && !coarse) }
        if (!eligible || !fails) return false
        best = x
        return true
    }

    private val order = IntegerOrder(lo, hi)
    private fun neighbor(delta: Int, anchor: BigInteger) {
        val index = order.index(anchor) + delta.toBigInteger()
        if (index in zero..order.limit) replace(order.value(index), Mode.PROBE)
    }

    private fun minimize() = minimizeDistance({ best.abs() }, { x ->
        replace(x) || (x > zero && replace(-x))
    }, { replace(if (best < zero) -it else it) })

    private fun bisect() {
        var a = zero
        var b = if (reflected) zero else best
        while (b-a > one) {
            val mid = (a+b)/two
            if (replace(mid)) b = mid else a = mid
        }
    }

    fun run(): BigInteger {
        val mutate: () -> Unit = {
            val anchor = best
            for (d in 1..5) {
                neighbor(d, anchor)
                neighbor(-d, anchor)
            }
        }
        var passes = listOf<() -> Unit>(
            { replace(zero) },
            { if (best < zero) replace(-best) },
            ::minimize, ::bisect,
            {
                val previous = best
                bisect()
                if (best == previous) replace(best-best.signum().toBigInteger(), Mode.INSPECT)
            },
            {
                neighbor(1, best)
                replace(if (-lo >= hi) lo else hi, Mode.PROBE)
            },
            mutate
        )
        while (true) {
            val (improved, idle) = passes.partition { pass ->
                val before = best
                do {
                    val old = best
                    pass()
                } while (pass !== mutate && old != best)
                before != best
            }
            if (improved.isEmpty()) return raw(best)
            passes = improved + idle
        }
    }
}

private fun simplestMagnitude(first: Double, last: Double): Double {
    val whole = ceil(first)
    if (whole <= last) return whole
    var bits = last.toRawBits()
    while (bits and ((1L shl 52)-1) != 0L) {
        val shorter = bits and (bits-1)
        if (shorter < first.toRawBits()) break
        bits = shorter
    }
    return Double.fromBits(bits)
}

// Order the recorded magnitude first, then prefer a positive sign on ties.
// Fractional digits are ranked from the least significant bit upwards.
internal class FloatSearch(node: Choice, private val evaluate: (Double, Boolean) -> Boolean) {
    private var best = node.value as Double
    private val lo = node.constraints.getValue("min_value") as Double
    private val hi = node.constraints.getValue("max_value") as Double
    private val minimum = node.constraints.getValue("smallest_nonzero_magnitude") as Double
    private val seen = mutableSetOf(best.toRawBits())
    private val tag = 1uL shl 63
    private val mask = (1L shl 52)-1

    private fun permute(exponent: Int, mantissa: Long): Long {
        val n = min(52, 1075-exponent)
        if (n <= 0) return mantissa
        val whole = mantissa and (-1L shl n)
        return whole or (java.lang.Long.reverse(mantissa) ushr (64-n))
    }

    private fun index(x: Double): ULong {
        if (x < Math.scalb(1.0,56) && floor(x) == x) return x.toULong()
        val bits = x.toRawBits()
        val exponent = (bits ushr 52).toInt()
        val rank = if (exponent >= 1023) exponent-1023 else 2046-exponent
        return tag or (rank.toULong() shl 52) or permute(exponent,bits and mask).toULong()
    }

    private fun decode(i: ULong): Double {
        if (i < tag) return (i and ((1uL shl 56)-1uL)).toDouble()
        val rank = (i.toLong() ushr 52).toInt() and 2047
        val exponent = if (rank <= 1023) rank+1023 else 2046-rank
        return Double.fromBits((exponent.toLong() shl 52) or permute(exponent,i.toLong() and mask))
    }

    private fun simpler(x: Double, y: Double): Boolean {
        val a = index(abs(x))
        val b = index(abs(y))
        return a < b || (a == b && x.toRawBits() >= 0 && y.toRawBits() < 0)
    }

    private var improvements = 0

    private fun attempt(x: Double, mutation: Boolean = false): Boolean {
        if (improvements >= 500) return false
        if (!x.isFinite() || lo.compareTo(x) > 0 || hi.compareTo(x) < 0 ||
            (x != 0.0 && abs(x) < minimum)) return false
        if (x.toRawBits() == best.toRawBits()) return true
        val lower = simpler(x,best)
        if ((!lower && !mutation) || !seen.add(x.toRawBits())) return false
        val failed = evaluate(x,lower)
        if (failed && lower) {
            improvements++
            best = x
        }
        return failed && lower
    }

    private fun bisect(limit: ULong, probe: (ULong) -> Boolean) {
        if (limit == 0uL || probe(0uL)) return
        var low = 0uL
        var high = limit
        while (high-low > 1uL) {
            val mid = low + ((high-low) shr 1)
            if (probe(mid)) high = mid else low = mid
        }
    }

    private fun reduce(simple: Double, nonzero: Double?) {
        attempt(simple)
        if (best != 0.0) attempt(checkNotNull(nonzero))
        if (best.toRawBits() < 0) attempt(-best)
        if (best == 0.0) return
        val sign = sign(best)
        val start = abs(best)
        for (p in 10 downTo 0) {
            val scale = (1 shl p).toDouble()
            val scaled = start * scale
            for (rounded in doubleArrayOf(floor(scaled),ceil(scaled))) {
                val x = rounded / scale
                if (index(x) < index(start)) attempt(sign*x)
            }
        }
        bisect(index(abs(best))) { attempt(sign*decode(it)) }
        val whole = floor(abs(best))
        val rest = abs(best)-whole
        bisect(whole.toULong()) {
            val before = best.toRawBits()
            attempt(sign*(it.toDouble()+rest))
            before != best.toRawBits()
        }
    }

    fun run(): Double {
        require(abs(best) < Math.scalb(1.0,53)) { "large or nonfinite float shrink unsupported" }
        val positive = if (hi >= minimum) simplestMagnitude(max(lo,minimum),hi) else null
        val negative = if (-lo >= minimum) -simplestMagnitude(max(-hi,minimum),-lo) else null
        val nonzero = when {
            positive == null -> negative
            negative == null || simpler(positive,negative) -> positive
            else -> negative
        }
        val simple = if (lo <= 0 && hi >= 0) {
            if (hi == 0.0) hi else 0.0
        } else checkNotNull(nonzero)
        while (true) {
            val before = best.toRawBits()
            reduce(simple,nonzero)
            if (best.toRawBits() != before) continue
            // Signed neighbor ranks interleave +x and -x. A failing probe
            // above the current rank is observable but cannot improve it.
            val base = index(abs(best))
            val signBit = if (before < 0) 1 else 0
            for (d in 1..5) for (delta in intArrayOf(d,-d)) {
                val offset = (signBit+delta) shr 1
                val rank = base + offset.toULong()
                if ((offset < 0 && rank > base) || (rank >= (1uL shl 56) && rank < tag)) continue
                val x = decode(rank)
                val value = if ((signBit+delta) and 1 == 1) -x else x
                if (!simpler(value,simple)) attempt(value,mutation = true)
            }
            if (best.toRawBits() == before) return best
        }
    }
}

// A smaller count can shorten a dependent suffix. Always rerun the real callback.
private fun reduce(start: Trial, parent: Stream, property: Trial.() -> Boolean): Failure {
    if (start.supportsListSearch()) {
        val (low, high) = checkNotNull(start.listShape)
        val minimum = ListSearch(start.choices, low, high, parent) { tape, _ ->
            val trial = Trial(null, tape, shrinking = true)
            try { !trial.property() && trial.choices.map { it.value } == tape }
            catch (_: InvalidChoice) { false }
        }.run()
        return checkNotNull(replay(Recording.encode(minimum), property)) {
            "list failure did not reproduce"
        }
    }
    val single = start.choices.singleOrNull()
    if (single?.value is Double) {
        fun fails(value: Double): Boolean {
            val trial = Trial(null, listOf(value), shrinking = true)
            val failed = !trial.property()
            check(trial.choices.single().constraints == single.constraints) { "float domain changed" }
            return failed
        }
        repeat(5) { check(fails(single.value)) { "float failure did not reproduce" } }
        val minimum = FloatSearch(single) { value, _ -> fails(value) }.run()
        return checkNotNull(replay(Recording.encode(listOf(minimum)),property)) {
            "float minimum did not reproduce"
        }
    }
    if (single != null && (single.value is Long || single.value is BigInteger)) {
        val minimum = WideIntegerSearch(single) { value, _ ->
            val trial = Trial(null, listOf(if (single.value is Long) value.longValueExact() else value))
            try { !trial.property() } catch (_: InvalidChoice) { false }
        }.run()
        return checkNotNull(replay(Recording.encode(listOf(minimum)), property)) {
            "failure did not reproduce"
        }
    }
    var best = start
    fun tryValue(i: Int, value: Any): Boolean {
        val xs = best.choices.map { it.value }.toMutableList()
        xs[i] = value
        val trial = Trial(null, xs)
        val pass = try { trial.property() } catch (_: InvalidChoice) { return false }
        if (!pass) best = trial
        return !pass
    }
    do {
        val previous = best
        var i = 0
        while (i < best.choices.size) {
            val node = best.choices[i]
            val x = node.value
            if (x is Boolean && x && !node.forced) tryValue(i, false)
            if (x is Long || x is BigInteger) {
                val target = zero.coerceIn(node.constraints["min_value"].integerValue(),
                    node.constraints["max_value"].integerValue())
                fun probe(v: BigInteger) = tryValue(i, if (x is Long) v.longValueExact() else v)
                var fail = x.integerValue()
                if (fail != target && !probe(target)) {
                    var pass = target
                    while (true) {
                        val mid = (pass + fail) shr 1
                        if (mid == pass || mid == fail) break
                        if (probe(mid)) fail = mid else pass = mid
                    }
                }
            }
            i++
        }
    } while (previous !== best)
    val failure = best.failure()
    check(replay(failure.blob, property) == failure) { "failure did not reproduce" }
    return failure
}

internal class MissingChoice : InvalidChoice("missing choice")
internal open class InvalidChoice(reason: String) : IllegalArgumentException(reason)

/** Return the first failure, optionally reduced. A true result accepts a trial. */
fun forAll(seed: ULong, cases: Int = 100, shrink: Boolean = true, property: Trial.() -> Boolean): Failure? {
    require(cases > 0)
    val schedule = Schedule(seed, cases)
    repeat(cases) {
        val trial = schedule.next()
        if (!trial.property()) return if (shrink) reduce(trial, schedule.parent, property) else trial.failure()
        if (trial.choices.isEmpty()) return null
        schedule.finish(trial, true, it+1)
    }
    return null
}

// Single-block V1 encoder translated from Aufheben's Java ShortDeflate.
// Follow miniz_oxide 0.8.9 match ordering and Huffman ties (LICENSE.miniz).
private class ShortDeflate {
    private val lengths = intArrayOf(3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258)
    private val distances = intArrayOf(1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145)
    private val order = intArrayOf(16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15)
    private data class Token(val symbol: Int, val value: Int = 0, val extra: Int = 0)
    private class Tree(val weight: Int, val id: Int, val left: Tree? = null, val right: Tree? = null)
    private val out = ByteArrayOutputStream()
    private var pending = 0
    private var used = 0

    private fun emit(x: Int, width: Int) {
        pending = pending or (x shl used)
        used += width
        while (used >= 8) {
            out.write(pending)
            pending = pending ushr 8
            used -= 8
        }
    }

    private fun widths(counts: IntArray, minimum: Int, limit: Int): IntArray {
        val queue = java.util.PriorityQueue(compareBy(Tree::weight, Tree::id))
        val symbols = counts.indices.filter { counts[it] > 0 }
        for (i in symbols) queue.add(Tree(counts[i], i))
        var serial = counts.size
        while (queue.size > 1) {
            val a = queue.remove()
            val b = queue.remove()
            queue.add(Tree(a.weight+b.weight, serial++, a, b))
        }
        val sizes = IntArray(max(minimum, (symbols.lastOrNull() ?: -1)+1))
        fun visit(node: Tree, depth: Int) {
            if (node.left == null) sizes[node.id] = max(1, depth)
            else {
                visit(node.left, depth+1)
                visit(node.right!!, depth+1)
            }
        }
        if (queue.isNotEmpty()) visit(queue.remove(), 0)
        if (sizes.none { it > limit }) return sizes
        val histogram = IntArray(limit+1)
        var occupied = 0
        for (i in symbols) {
            val w = min(limit, sizes[i])
            histogram[w]++
            occupied += 1 shl (limit-w)
        }
        repeat(occupied - (1 shl limit)) {
            var w = limit-1
            while (histogram[w] == 0) w--
            histogram[limit]--
            histogram[w]--
            histogram[w+1] += 2
        }
        val sorted = symbols.sortedBy { counts[it] }.asReversed().iterator()
        for (w in 1..limit) repeat(histogram[w]) { sizes[sorted.next()] = w }
        return sizes
    }

    private fun codes(sizes: IntArray): IntArray {
        val result = IntArray(sizes.size)
        var next = 0
        for (w in 1..15) {
            next = next shl 1
            for (i in sizes.indices) if (sizes[i] == w)
                result[i] = Integer.reverse(next++) ushr (32-w)
        }
        return result
    }

    private fun header(lit: IntArray, dist: IntArray) {
        val both = lit + dist
        val runs = mutableListOf<Token>()
        var i = 0
        while (i < both.size) {
            val w = both[i]
            val start = i
            while (i < both.size && both[i] == w) i++
            var n = i-start
            if (w > 0) {
                runs.add(Token(w))
                n--
            }
            while (n >= 3) {
                val k = min(n, if (w > 0) 6 else 138)
                runs.add(when {
                    w > 0 -> Token(16,k-3,2)
                    k <= 10 -> Token(17,k-3,3)
                    else -> Token(18,k-11,7)
                })
                n -= k
            }
            repeat(n) { runs.add(Token(w)) }
        }
        val counts = IntArray(19)
        for (t in runs) counts[t.symbol]++
        val sizes = widths(counts,19,7)
        val table = codes(sizes)
        val n = max(4, order.indexOfLast { sizes[it] > 0 } + 1)
        emit(5,3)
        emit(lit.size-257,5)
        emit(dist.size-1,5)
        emit(n-4,4)
        repeat(n) { emit(sizes[order[it]],3) }
        for (t in runs) {
            emit(table[t.symbol],sizes[t.symbol])
            emit(t.value,t.extra)
        }
    }

    private fun slot(table: IntArray, x: Int) = table.indexOfLast { it <= x }

    private fun tokenize(raw: ByteArray): List<Token> {
        val prior = IntArray(raw.size)
        val heads = mutableMapOf<Int,Int>()
        // Position zero is the end-of-chain marker, never a match.
        fun byte(i: Int) = raw[i].toInt() and 255
        for (i in 1 until raw.size-2) {
            val key = ((byte(i) shl 10) xor (byte(i+1) shl 5) xor byte(i+2)) and 32767
            prior[i] = heads.put(key,i) ?: 0
        }
        fun match(i: Int, initial: Int): Pair<Int,Int> {
            val limit = min(258, raw.size-i)
            var length = initial
            var distance = 0
            var j = i
            repeat(if (length < 32) 43 else 11) {
                if (length >= limit) return length to distance
                for (probe in 1..3) {
                    j = prior[j]
                    if (j == 0) return length to distance
                    if (raw[i+length-1] != raw[j+length-1] || raw[i+length] != raw[j+length]) continue
                    var k = 0
                    while (k < limit && raw[i+k] == raw[j+k]) k++
                    if (k > length) {
                        length = k
                        distance = i-j
                    }
                    break
                }
            }
            return length to distance
        }
        val items = mutableListOf<Token>()
        var i = 0
        while (i < raw.size) {
            var best = match(i,2)
            while (best.second != 0 && best.first < 128) {
                val longer = match(i+1,best.first)
                if (longer.second == 0) break
                items.add(Token(byte(i++)))
                best = longer
            }
            if (best.second == 0) items.add(Token(byte(i++)))
            else {
                items.add(Token(257+slot(lengths,best.first),best.first,best.second))
                i += best.first
            }
        }
        items.add(Token(256))
        return items
    }

    fun encode(raw: ByteArray): ByteArray {
        val items = tokenize(raw)
        out.write(1)
        out.write(120)
        out.write(156)
        val lit: IntArray
        val dist: IntArray
        if (raw.size < 48) {
            emit(3,3)
            lit = IntArray(288) { if (it < 144) 8 else if (it < 256) 9 else if (it < 280) 7 else 8 }
            dist = IntArray(32) { 5 }
        } else {
            val symbols = IntArray(288)
            val offsets = IntArray(32)
            for (t in items) {
                symbols[t.symbol]++
                if (t.extra > 0) offsets[slot(distances,t.extra)]++
            }
            lit = widths(symbols,257,15)
            dist = widths(offsets,1,15)
            header(lit,dist)
        }
        val literals = codes(lit)
        val offsets = codes(dist)
        for (t in items) {
            emit(literals[t.symbol],lit[t.symbol])
            if (t.extra == 0) continue
            val j = t.symbol-257
            emit(t.value-lengths[j],if (j == 28) 0 else max(0,j/4-1))
            val k = slot(distances,t.extra)
            emit(offsets[k],dist[k])
            emit(t.extra-distances[k],max(0,k/2-1))
        }
        if (used > 0) out.write(pending)
        val checksum = java.util.zip.Adler32().apply { update(raw) }.value.toInt()
        for (shift in 24 downTo 0 step 8) out.write(checksum ushr shift)
        return if (out.size() <= raw.size) out.toByteArray() else byteArrayOf(0) + raw
    }
}
