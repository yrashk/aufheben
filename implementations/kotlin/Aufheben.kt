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
        // Preserve the float parameter draws even for integer-only properties.
        repeat(9) { gamma(0.25) }
        repeat(5) { gamma(0.125) }
        repeat(2) { gamma(0.25) }
        gamma(4.0)
    }

    private fun pick(values: List<Long>): Long {
        fun product() = (word() ushr 32) * values.size
        val bits = product()
        val low = bits and 0xffffffffL
        val extra = if (low > 0x100000000L - values.size)
            (low + (product() ushr 32)) ushr 32 else 0
        return values[((bits ushr 32) + extra).toInt()]
    }

    private fun uniform(a: Long, b: Long): Long {
        val size = b.toBigInteger() - a.toBigInteger() + BigInteger.ONE
        fun sample(): BigInteger {
            val low = word().toULong().toString().toBigInteger()
            return ((word().toULong().toString().toBigInteger() shl 64) + low) * size
        }
        val bits = sample()
        val scale = BigInteger.ONE shl 128
        val low = bits.mod(scale)
        val carry = if (low > scale - size && low + (sample() shr 128) >= scale) 1 else 0
        return (a.toBigInteger() + (bits shr 128)).toLong() + carry
    }

    fun integer(a: Long, b: Long): Long {
        if (a == b) return a
        val u = unit()
        if ((b - a).toULong() < 256uL) {
            val pool = (listOf(a, b) + special.filter { it in a..b } +
                diffuse.filter { it in a..b }).distinct().sorted()
            if (u < min(0.5, 0.01 * pool.size)) return pick(pool)
        } else {
            var cut = weights[0]
            if (u < cut) return pick(listOf(a, b, a + 1, b - 1))
            for ((i, pool) in listOf(special, diffuse).withIndex()) {
                cut += weights[i + 1]
                if (u < cut) {
                    val choices = pool.filter { it in a..b }
                    if (choices.isNotEmpty()) return pick(choices)
                }
            }
        }
        val left = cdf(a - 0.5)
        val width = cdf(b + 0.5) - left
        if (width < 1e-13) return uniform(a, b)
        val x = inverse(left + width * unit())
        return (if (x < 0) ceil(x - 0.5) else floor(x + 0.5)).toLong().coerceIn(a, b)
    }

    companion object {
        private val special = buildList {
            addAll(-8L..8L)
            for (k in 4..13) {
                val x = 1L shl k
                addAll(listOf(-x, 1 - x, x - 1, x))
            }
            for (k in listOf(15, 31, 63)) addAll(listOf(-(1L shl k), (1L shl k) - 1))
        }.sorted()
        private val diffuse = buildSet {
            fun near(x: Long) {
                for (v in x - 1..x + 1) { add(v); add(-v) }
            }
            listOf(510510L, 6469693230L, 304250263527210L).forEach(::near)
            for (k in 16..62) near(1L shl k)
            var f = 40320L
            for (k in 9..20) { f *= k; near(f) }
            var ten = 10000L
            repeat(14) { ten *= 10; near(ten) }
            addAll(listOf(Long.MIN_VALUE, Long.MIN_VALUE + 1, Long.MAX_VALUE))
        }.sorted()
        private fun outer(x: Double): Double {
            val z = log2(1 + abs(x)) / 13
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

internal data class Choice(val type: String, val value: Any, val constraints: Map<String, Any?>, val forced: Boolean = false)

class Trial internal constructor(private val stream: Stream?, private val saved: List<Any>? = null) {
    internal val choices = mutableListOf<Choice>()
    private fun next(): Any? = saved?.let {
        if (choices.size >= it.size) throw InvalidChoice("missing choice")
        it[choices.size]
    }

    fun integer(lo: Long, hi: Long): Long {
        require(lo <= hi) { "empty interval" }
        val x = next() ?: stream?.integer(lo, hi) ?: 0L.coerceIn(lo, hi)
        if (x !is Long || x !in lo..hi) throw InvalidChoice("incompatible integer")
        choices += Choice("integer", x, mapOf("min_value" to lo, "max_value" to hi,
            "shrink_towards" to 0, "weights" to null))
        return x
    }

    fun boolean(p: Double = 0.5): Boolean {
        require(p in 0.0..1.0)
        val forced = p == 0.0 || p == 1.0
        val x = next() ?: if (forced) p == 1.0 else stream?.boolean(p) ?: false
        if (x !is Boolean || (forced && x != (p == 1.0))) throw InvalidChoice("incompatible boolean")
        choices += Choice("boolean", x, mapOf("p" to p), forced)
        return x
    }
}

internal object Recording {
    fun encode(values: List<Any>): String {
        val raw = ByteArrayOutputStream()
        fun size(n: Int) = repeat(4) { raw.write(n ushr (8 * it)) }
        size(values.size)
        for (v in values) when (v) {
            is Long -> {
                raw.write(0)
                raw.write(10)
                val bytes = v.toBigInteger().toByteArray().reversedArray()
                size(bytes.size)
                raw.write(bytes)
            }
            is Boolean -> { raw.write(1); raw.write(if (v) 1 else 0) }
            else -> error("unsupported choice")
        }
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
                            if (x.bitLength() <= 63) x.toLong() else Unit
                        }
                    }
                    1 -> buf.get().toInt() != 0
                    2 -> { buf.long; Unit }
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

// A smaller count can shorten a dependent suffix. Always rerun the real callback.
private fun reduce(start: Trial, property: Trial.() -> Boolean): Failure {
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
            if (x is Long) {
                val target = 0L.coerceIn(node.constraints["min_value"] as Long, node.constraints["max_value"] as Long)
                if (x != target && !tryValue(i, target)) {
                    var fail: Long = x
                    var pass = target
                    while (true) {
                        val mid = (pass and fail) + ((pass xor fail) shr 1)
                        if (mid == pass || mid == fail) break
                        if (tryValue(i, mid)) fail = mid else pass = mid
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

private class InvalidChoice(reason: String) : IllegalArgumentException(reason)

/** Return the first failure, optionally reduced. A true result accepts a trial. */
fun forAll(seed: ULong, cases: Int = 100, shrink: Boolean = true, property: Trial.() -> Boolean): Failure? {
    require(cases > 0)
    val parent = Stream(seed)
    repeat(cases) {
        val trial = Trial(if (it == 0 && cases > 1) null else parent.trial())
        if (!trial.property()) return if (shrink) reduce(trial, property) else trial.failure()
    }
    return null
}
