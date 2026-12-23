import std/json
import hegel/[wire, generation]

proc replayResponse*(p: JsonNode, encoded: string): JsonNode =
  let tc = initCase(nil,choices(encoded),true)
  let kind = p["kind"].str
  case kind
  of "streams", "list", "integer", "affine", "counted":
    let e = tc.event(p,"final")
    # A changed threshold may turn a saved failure into a pass.
    # Keep the callback and validate the consumed prefix in both cases.
    let passingReplay = kind in ["list", "integer", "affine", "counted"] and p.hasKey("fail_at") and e["verdict"].str == "pass"
    if e["verdict"].str != "fail" and not passingReplay:
      raise newException(ValueError,"did not reproduce")
    result = %*{"event":e,"blob":tc.checkedTape}
  of "tuple", "tree", "ipv4", "ipv6", "uuid", "binary", "text", "characters", "float":
    let value = tc.draw(p)
    result = %*{"event":{"phase":"final","verdict":"fail","draws":[value],"choice_nodes":tc.nodes},
                "blob":tc.checkedTape}
  else: raise newException(ValueError,"unsupported replay")

when isMainModule:
  import hegel/stream
  for line in stdin.lines:
    try:
      let req = parseJson(line)
      let p = req["program"]
      case req{"op"}.getStr("run")
      of "run": echo generate(p, seeded(req["seed"].asSeed), req["budget"].asInt)
      of "replay": echo replayResponse(p,req["blob"].getStr)
      else: raise newException(ValueError,"unsupported operation")
    except CatchableError as exc:
      echo %*{"error": exc.msg}
    stdout.flushFile()
