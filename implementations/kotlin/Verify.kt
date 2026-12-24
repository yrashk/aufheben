package aufheben

import com.google.gson.*
import java.io.File

// Compare numeric spellings as well as values. Gson's default numeric equality
// can silently round a 64-bit choice through double precision.
private fun exact(a: JsonElement, b: JsonElement): Boolean = when {
    a.isJsonObject && b.isJsonObject -> {
        val x = a.asJsonObject
        val y = b.asJsonObject
        x.keySet() == y.keySet() && x.keySet().all { exact(x[it], y[it]) }
    }
    a.isJsonArray && b.isJsonArray -> {
        val x = a.asJsonArray
        val y = b.asJsonArray
        x.size() == y.size() && (0 until x.size()).all { exact(x[it], y[it]) }
    }
    else -> a.toString() == b.toString()
}

fun main(args: Array<String>) {
    val gson = GsonBuilder().serializeNulls().create()
    fun run(req: JsonObject) = gson.toJsonTree(wire(respond(req))).asJsonObject
    // One raw choice crosses the wire threshold after mapping.
    val wide = JsonParser.parseString("""
        {"op":"replay","blob":"AAEAAAAACgEAAAAB","program":{"kind":"tuple",
         "parts":[{"kind":"affine","lo":1,"hi":1,"scale":9223372036854775807,"offset":1}],
         "fail_at":[["integer","9223372036854775808"]]}}
    """).asJsonObject
    val mapped = run(wide)["event"].asJsonObject
    check(mapped["verdict"].asString == "fail")
    check(exact(mapped["draws"].asJsonArray[0], wide["program"].asJsonObject["fail_at"]))
    wide["program"].asJsonObject.add("fail_at", JsonParser.parseString("""[["integer","9223372036854775809"]]"""))
    check(run(wide)["event"].asJsonObject["verdict"].asString == "pass")

    fun checkPair(seed: Long, budget: Int, bound: Int, d: Int, low: Int, high: Int,
                  index: Int, expected: String) {
        val request = JsonParser.parseString("""
            {"seed":$seed,"budget":$budget,"program":{"kind":"list","minimum":2,"maximum":2,
            "lo":-$bound,"hi":$bound,"multiple_of":$d,"fail_at":$low,"fail_through":$high,
            "suppress_filter":true}}
        """).asJsonObject
        check(run(request)["trace"].asJsonArray[index].asJsonObject["draws"].toString() == expected)
    }
    checkPair(3355328039777939958,1,10,2,1,4,13,"[[0,2]]")
    checkPair(5868043997076835851,8,147,7,23,65,119,"[[-62,91]]")
    var generated = 0
    var replayed = 0
    var skipped = 0
    for (file in args) {
        val corpus = File(file).reader().use { JsonParser.parseReader(it).asJsonObject }
        for (row in corpus["runs"].asJsonArray) {
            val item = row.asJsonObject
            val p = item["program"].asJsonObject
            val kind = p["kind"].asString
            val result = item["result"].asJsonObject
            val request = JsonObject().apply { add("program", p) }
            if (kind !in setOf("integer", "boolean", "dependent", "list")) {
                skipped++
                continue
            }
            request.add("seed", item["seed"])
            request.add("budget", corpus["settings"].asJsonObject["test_cases"])
            val actual = run(request)
            check(exact(item["trace"], actual["trace"])) { "Trace mismatch for $request" }
            check(exact(result, actual["result"]))
            generated++
            if (kind in setOf("integer", "list") && p.has("fail_at") && result["status"].asString == "fail") {
                request.addProperty("op", "replay")
                request.add("blob", result["blob"])
                val replay = run(request)
                check(exact(item["trace"].asJsonArray.last(), replay["event"]))
                check(exact(result["blob"], replay["blob"]))
                val changed = p.deepCopy()
                val draw = result["draws"].asJsonArray[0]
                val total = if (kind == "list") draw.asJsonArray.sumOf { it.asLong } else draw.asLong
                changed.addProperty("fail_at", total + 1)
                request.add("program", changed)
                check(run(request)["event"].asJsonObject["verdict"].asString == "pass")
                changed.addProperty("hi", (if (kind == "list") draw.asJsonArray[0].asLong else total) - 1)
                check(runCatching { run(request) }.isFailure)
                replayed++
            }
        }
    }
    check(generated > 0 && replayed > 0)
    println("$generated full traces, $replayed final replays with controls, $skipped skipped")
}
