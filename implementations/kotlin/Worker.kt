package aufheben

import com.google.gson.*
import java.math.BigInteger
import java.math.BigDecimal

private fun JsonElement.number(): String {
    if (isJsonPrimitive) return asString
    require(asJsonArray.size() == 2 && asJsonArray[0].asString == "integer")
    return asJsonArray[1].asString
}

private fun JsonObject.long(name: String) = get(name).number().toLong()
private fun JsonObject.flag(name: String) = get(name)?.asBoolean == true
private fun JsonObject.kind() = get("kind").asString

private fun JsonObject.label(): String = when {
    kind() == "sequence" -> "sequence(" + getAsJsonObject("element").label() + ")"
    kind() == "weighted" -> "boolean"
    has("parts") -> getAsJsonArray("parts").joinToString(",", kind()+"(", ")") { it.asJsonObject.label() }
    else -> kind()
}

private fun Trial.draw(p: JsonObject): Any = span(p.label()) { generate(p) }

private fun Trial.generate(p: JsonObject): Any {
    fun number(mapped: Boolean): Number {
        val a = p["lo"].number().toBigInteger()
        val b = p["hi"].number().toBigInteger()
        if (maxOf(a.bitLength(), b.bitLength()) > 63)
            return if (mapped) integer(a, b) else primitive(a, b)
        return if (mapped) integer(a.toLong(), b.toLong()) else primitive(a.toLong(), b.toLong())
    }
    return when (p.kind()) {
        "float" -> floating(p["width"].asInt,
            p["lo"]?.asDouble ?: Double.NEGATIVE_INFINITY,
            p["hi"]?.asDouble ?: Double.POSITIVE_INFINITY,
            p.flag("lo_open"), p.flag("hi_open"))
        "integer" -> number(false)
        "boolean" -> primitiveBoolean(0.5)
        "weighted" -> primitiveBoolean(p["p"].asDouble)
        "affine" -> number(true).integerValue() * p["scale"].number().toBigInteger() +
            p["offset"].number().toBigInteger()
        "constant" -> p["value"]
        "sample", "branch" -> {
            val sample = p.kind() == "sample"
            val xs = p[if (sample) "values" else "parts"].asJsonArray
            val item = xs[primitive(0, xs.size() - 1L).toInt()]
            if (sample) item else draw(item.asJsonObject)
        }
        "sequence", "list" -> sequence(Math.toIntExact(p.long("minimum")), Math.toIntExact(p.long("maximum"))) {
            if (p.kind() == "list") integer(p.long("lo"), p.long("hi"))
            else draw(p["element"].asJsonObject)
        }
        "tuple" -> p["parts"].asJsonArray.map { draw(it.asJsonObject) }
        else -> error("unsupported generator")
    }
}

// Compare the displayed product in field order, then compare lengths.
private fun compareProduct(value: Any?, bound: JsonElement): Int? {
    if (value is List<*>) {
        val parts = bound.asJsonArray
        for (i in 0 until minOf(value.size, parts.size())) {
            val order = compareProduct(value[i], parts[i])
            if (order != 0) return order
        }
        return value.size.compareTo(parts.size())
    }
    if (value is Double) {
        if (value.isNaN()) return null
        val text = bound.number()
        val integer = text.toBigIntegerOrNull()
        if (integer != null) {
            if (value.isInfinite()) return value.compareTo(0.0)
            return BigDecimal(value).compareTo(BigDecimal(integer))
        }
        val limit = text.toDouble()
        return when {
            limit.isNaN() -> null
            value == limit -> 0
            else -> value.compareTo(limit)
        }
    }
    val actual = when (value) {
        is Boolean -> if (value) BigInteger.ONE else BigInteger.ZERO
        is BigInteger -> value
        else -> (value as Long).toBigInteger()
    }
    if (bound.isJsonPrimitive && bound.asJsonPrimitive.isBoolean)
        return actual.compareTo(if (bound.asBoolean) BigInteger.ONE else BigInteger.ZERO)
    val text = bound.number()
    text.toBigIntegerOrNull()?.let { return actual.compareTo(it) }
    // BigDecimal(Double) preserves the binary endpoint exactly. Its shortest
    // decimal spelling can lie on the other side of a neighboring integer.
    val limit = text.toDouble()
    if (limit.isNaN()) return null
    if (limit.isInfinite()) return 0.0.compareTo(limit)
    return BigDecimal(actual).compareTo(BigDecimal(limit))
}

private fun Trial.execute(p: JsonObject, final: Boolean): Map<String, Any> {
    fun int() = integer(p.long("lo"), p.long("hi"))
    val draws = when (p.kind()) {
        "dependent" -> {
            val lo = p["lo"].number().toBigInteger()
            val hi = p["hi"].number().toBigInteger()
            val a = integer(lo, hi)
            val b = integer(lo, hi)
            listOf(a, b, integer(minOf(a, b), maxOf(a, b)))
        }
        "counted", "counted-sum" -> {
            val n = int()
            require(n in 0..4096)
            val max = p.long("hi")
            val bound = if (p.flag("sized")) max / maxOf(1L, n) else max
            listOf(n) + List(n.toInt()) { integer(if (p.flag("sized")) 0L else p.long("lo"), bound) }
        }
        else -> listOf(draw(p))
    }
    val verdict = if ((final || p.has("fail_at")) && p.kind() in setOf("tuple", "float")) {
        val value = draws.single()
        if (!p.has("fail_at") || (compareProduct(value, p["fail_at"]) in 0..1 &&
                (!p.has("fail_through") || compareProduct(value, p["fail_through"]) in -1..0)))
            "fail" else "pass"
    }
    else if (p.has("fail_at") || p.has("multiple_of") || p.flag("even_only")) {
        fun number(key: String) = p[key].number().toBigInteger()
        val x = when (p.kind()) {
            "list" -> (draws.single() as List<*>).fold(BigInteger.ZERO) { sum, v -> sum + (v as Long).toBigInteger() }
            "affine" -> draws.single() as BigInteger
            "counted" -> (draws.first() as Long).toBigInteger()
            "counted-sum" -> draws.drop(1).fold(BigInteger.ZERO) { sum, v -> sum + (v as Long).toBigInteger() }
            else -> draws.last().integerValue()
        }
        when {
            p.flag("even_only") && x.testBit(0) -> "reject"
            p.has("multiple_of") && x % number("multiple_of") != BigInteger.ZERO -> "reject"
            p.has("fail_at") && x >= number("fail_at") &&
                (!p.has("fail_through") || x <= number("fail_through")) -> "fail"
            else -> "pass"
        }
    } else "pass"
    return mapOf("phase" to if (final) "final" else "generate",
        "draws" to draws.map(::callback), "verdict" to verdict,
        "choice_nodes" to nodes())
}

private fun Trial.nodes() = choices.map {
    mapOf("type" to it.type, "value" to it.value, "constraints" to it.constraints, "was_forced" to it.forced)
}

internal fun respond(request: JsonObject): Any {
    val p = request["program"].asJsonObject
    val op = request["op"]?.asString ?: "run"
    if (op == "replay") {
        require(p.has("fail_at") || p.kind() in setOf("tuple", "float"))
        val trial = Trial(null, Recording.decode(request["blob"].asString))
        val event = trial.execute(p, true)
        require(event["verdict"] != "reject" || request["observe_rejection"] == JsonPrimitive(true))
        return mapOf("event" to event, "blob" to Recording.encode(trial.choices.map { it.value }))
    }
    require(op == "run")
    val budget = request["budget"].asInt
    require(budget in 1..10000)
    val schedule = Schedule(request["seed"].number().toULong(), budget)
    val trace = mutableListOf<Map<String, Any?>>()
    var result = mapOf("status" to "pass")
    var passes = 0
    var rejects = 0
    while (passes < budget) {
        val trial = schedule.next()
        val event = trial.execute(p, false)
        trace += event
        when (event["verdict"]) {
            "pass" -> passes++
            "reject" -> {
                rejects++
                if (passes < 10 && rejects >= 50 && !p.flag("suppress_filter")) {
                    result = mapOf("status" to "health_check", "check" to "filter_too_much")
                    break
                }
                if (rejects > 458 + 100 * passes) {
                    if (passes == 0) result = mapOf("status" to "unsatisfiable")
                    break
                }
            }
            else -> {
                val listSearch = p.kind() == "list" && trial.supportsListSearch()
                val singleton = p.kind() == "list" && trial.listShape == (1 to 1)
                if ((singleton || listSearch || p.kind() in setOf("integer", "affine", "float")) &&
                    (!p.has("shrink") || p.flag("shrink"))) {
                    val original = Recording.encode(trial.choices.map { it.value })
                    repeat(5) {
                        val checkEvent = Trial(null, Recording.decode(original)).execute(p, true)
                        check(checkEvent["verdict"] == "fail")
                        trace += checkEvent + mapOf("phase" to "unreported", "choice_nodes" to null)
                    }
                    fun evaluate(tape: List<Any>, eligible: Boolean): Boolean {
                        val candidate = Trial(null, tape, shrinking = true)
                        val probe = try {
                            candidate.execute(p, false)
                        } catch (_: MissingChoice) {
                            mapOf("verdict" to "interrupted", "draws" to emptyList<Any>(),
                                  "choice_nodes" to candidate.nodes())
                        }
                        val failed = probe["verdict"] == "fail"
                        trace += probe + mapOf("phase" to "shrink", "accepted" to (eligible && failed))
                        return failed
                    }
                    val minimum = if (p.kind() == "float") {
                        listOf(FloatSearch(trial.choices.single()) { value, eligible ->
                            evaluate(listOf(value), eligible)
                        }.run())
                    } else if (listSearch) {
                        val (low, high) = checkNotNull(trial.listShape)
                        ListSearch(trial.choices, low, high, schedule.parent, ::evaluate).run()
                    } else listOf(WideIntegerSearch(trial.choices.single()) { value, eligible ->
                        evaluate(listOf(if (trial.choices.single().value is Long) value.longValueExact() else value), eligible)
                    }.run())
                    val blob = Recording.encode(minimum)
                    val last = Trial(null, Recording.decode(blob)).execute(p, true)
                    check(last["verdict"] == "fail")
                    trace += last
                    return mapOf("trace" to trace, "result" to mapOf("status" to "fail",
                        "draws" to last.getValue("draws"), "blob" to blob))
                }
                require(p.kind() == "counted-sum" && p.has("shrink") && !p.flag("shrink")) {
                    "worker shrink schedule unsupported"
                }
                val blob = Recording.encode(trial.choices.map { it.value })
                // Confirm by invoking the callback again on each decoded tape.
                repeat(5) { index ->
                    val replay = Trial(null, Recording.decode(blob))
                    val final = replay.execute(p, true)
                    check(final["verdict"] == "fail" && replay.choices == trial.choices)
                    trace += if (index == 4) final else mapOf("phase" to "unreported",
                        "draws" to final.getValue("draws"), "verdict" to "fail", "choice_nodes" to null)
                }
                return mapOf("trace" to trace, "result" to mapOf("status" to "fail",
                    "draws" to event.getValue("draws"), "blob" to blob))
            }
        }
        if (trial.choices.isEmpty()) break
        schedule.finish(trial, event["verdict"] == "pass", passes)
    }
    return mapOf("trace" to trace, "result" to result)
}

private fun callback(value: Any?): Any? = when (value) {
    is Double -> listOf("f64", value.toRawBits().toULong().toString(16).padStart(16, '0'))
    is List<*> -> value.map(::callback)
    else -> value
}

internal fun wire(x: Any?): Any? = when (x) {
    is Double -> if (!x.isFinite() || x.toRawBits() == Long.MIN_VALUE)
        listOf("float", wire(x.toRawBits().toULong().toString().toBigInteger())) else x
    is BigInteger -> if (x.abs().bitLength() > 63) listOf("integer", x.toString()) else x.toLong()
    Long.MIN_VALUE -> listOf("integer", x.toString())
    is List<*> -> x.map(::wire)
    is Map<*, *> -> x.mapValues { wire(it.value) }
    else -> x
}

fun main() {
    val gson = GsonBuilder().serializeNulls().create()
    for (line in System.`in`.bufferedReader().lineSequence()) {
        try {
            println(gson.toJson(wire(respond(JsonParser.parseString(line).asJsonObject))))
        } catch (e: Exception) {
            println(gson.toJson(mapOf("error" to (e.message ?: "invalid request"))))
        }
    }
}
