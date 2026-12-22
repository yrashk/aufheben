import std/json
import hegel/[stream, wire, generation]
for line in stdin.lines:
  try:
    let req = parseJson(line)
    let p = req["program"]
    case req{"op"}.getStr("run")
    of "run": echo generate(p, seeded(req["seed"].asSeed), req["budget"].asInt)
    of "replay":
      if p["kind"].str != "tuple": raise newException(ValueError,"expected tuple")
      let tc = initCase(nil,choices(req["blob"].getStr))
      let value = tc.draw(p)
      echo %*{"event":{"phase":"final","verdict":"fail","draws":[value],"choice_nodes":tc.nodes},
              "blob":tc.checkedTape}
    else: raise newException(ValueError,"unsupported operation")
  except CatchableError as exc:
    echo %*{"error": exc.msg}
  stdout.flushFile()
