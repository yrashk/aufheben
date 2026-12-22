import std/json
import hegel/[stream, wire, generation]
for line in stdin.lines:
  try:
    let req = parseJson(line)
    echo generate(req["program"], seeded(req["seed"].asSeed), req["budget"].asInt)
  except CatchableError as exc:
    echo %*{"error": exc.msg}
  stdout.flushFile()
