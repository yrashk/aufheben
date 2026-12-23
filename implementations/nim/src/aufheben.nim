## Typed generators and deterministic single-case draws.
import std/[json,base64,strutils]
import hegel/[generation, stream, wire, callback_reduction]
import bigints
export bigints

type
  PropertyFailure* = object of CatchableError
    blob*: string
  Generator*[T] = proc(tc: TestCase): T {.closure.}
  Property*[T] = proc(value: T): bool {.closure.}

proc integers*(lo = low(int), hi = high(int)): Generator[int] =
  if lo > hi: raise newException(ValueError, "empty integer range")
  let p = %*{"kind":"integer","lo":number(lo),"hi":number(hi)}
  result = proc(tc: TestCase): int = tc.draw(p).asInt

proc bigIntegers*(lo,hi: BigInt): Generator[BigInt] =
  if lo > hi: raise newException(ValueError,"empty integer range")
  let p = %*{"kind":"integer","lo":number(lo),"hi":number(hi)}
  result = proc(tc:TestCase): BigInt = tc.draw(p).asBig

proc pairs*[A,B](left:Generator[A],right:Generator[B]):Generator[(A,B)] =
  result = proc(tc:TestCase):(A,B) = (left(tc),right(tc))

proc booleans*(p = 0.5): Generator[bool] =
  if not (p >= 0 and p <= 1): raise newException(ValueError,"invalid probability")
  let spec = %*{"kind":"weighted","p":p}
  result = proc(tc: TestCase): bool = tc.draw(spec).getBool

proc map*[T,U](g:Generator[T], f:proc(x:T):U):Generator[U] =
  result = proc(tc:TestCase):U = f(g(tc))

proc flatMap*[A, B](g: Generator[A], f: proc(x: A): Generator[B]): Generator[B] =
  ## Select the next generator using a draw from this same case.
  result = proc(tc: TestCase): B =
    let next = f(g(tc))
    next(tc)

proc repeated*[T](g: Generator[T], count: int): Generator[seq[T]] =
  ## Draw exactly count values. A preceding flatMap can choose the count.
  if count < 0: raise newException(ValueError, "negative repetition count")
  result = proc(tc: TestCase): seq[T] =
    for i in 0..<count: result.add(g(tc))

proc sample*[T](g:Generator[T], seed:uint64):T =
  g(initCase(seeded(seed).spawn))

proc check*[T](g: Generator[T], property: Property[T], seed = 0'u64, cases = 100,
               shrink = true) =
  ## Report the first failure. Reduce its underlying choices unless disabled.
  if cases < 1: raise newException(ValueError,"invalid case count")
  let rng = seeded(seed)
  for i in 0..<cases:
    let tc = initCase(if i == 0 and cases > 1: nil else: rng.spawn)
    let value = g(tc)
    if not property(value):
      var witness = value
      var tape = tc.tape
      if shrink:
        proc fails(draws: seq[JsonNode], repair: bool): TestCase =
          let trial = initCase(nil, draws)
          var candidate: T
          try:
            candidate = g(trial)
            if repair: discard trial.checkedTape
          except ValueError:
            # A changed prefix can invalidate a previously legal suffix.
            # Retry without it. A generator error on fresh draws propagates.
            if repair: return nil
            raise
          if not property(candidate): return trial
        tape = reduceCallback(tc, fails)
        let finalCase = initCase(nil, tape, true)
        witness = g(finalCase)
        if finalCase.tape != tape or property(witness):
          raise newException(ValueError, "unstable callback failure")
      let failure = newException(PropertyFailure,"seed " & $seed & ", case " & $i & ", value " & $witness)
      failure.blob = blob(tape)
      raise failure

proc reproduce*[T](g: Generator[T], property: Property[T], encoded:string) =
  ## Re-execute one failing draw. Reject a changed tape or a passing result.
  let tc = initCase(nil, choices(encoded),true)
  let value = g(tc)
  let consumed = tc.checkedTape
  if property(value): raise newException(ValueError,"failure did not reproduce")
  let failure = newException(PropertyFailure,"reproduced failure, value " & $value)
  failure.blob = consumed
  raise failure

proc text*(minimum=0, maximum=64):Generator[string] =
  if minimum < 0 or maximum < minimum: raise newException(ValueError,"invalid size range")
  let spec = %*{"kind":"text","minimum":minimum,"maximum":maximum}
  result = proc(tc:TestCase):string = tc.draw(spec).str

proc binary*(minimum=0, maximum=64):Generator[seq[byte]] =
  if minimum < 0 or maximum < minimum: raise newException(ValueError,"invalid size range")
  let spec = %*{"kind":"binary","minimum":minimum,"maximum":maximum}
  result = proc(tc:TestCase):seq[byte] =
    for c in decode(tc.draw(spec)[1].str): result.add(byte(c))

proc floats*(lo = -Inf, hi = Inf, width = 64):Generator[float] =
  ## A width of 32 returns a binary32 value promoted to binary64.
  if width notin [32,64] or not (lo <= hi) or lo == Inf or hi == -Inf:
    raise newException(ValueError,"invalid bounds or float width")
  let spec = %*{"kind":"float","width":width}
  if lo != -Inf: spec["lo"] = %lo
  if hi != Inf: spec["hi"] = %hi
  result = proc(tc:TestCase):float =
    cast[float](fromHex[uint64](tc.draw(spec)[1].str))

proc unsignedIntegers*(lo = 0'u64, hi = high(uint64)):Generator[uint64] =
  if lo > hi: raise newException(ValueError,"empty unsigned range")
  let p = %*{"kind":"integer","lo":unsigned(lo),"hi":unsigned(hi)}
  result = proc(tc:TestCase):uint64 = tc.draw(p).asSeed

proc characters*(codec="utf-8", minCodepoint=0, maxCodepoint=0x10ffff,
                 includeCharacters="", excludeCharacters=""):Generator[string] =
  ## Generate one Unicode scalar encoded as a UTF-8 string.
  if minCodepoint < 0 or maxCodepoint > 0x10ffff or minCodepoint > maxCodepoint:
    raise newException(ValueError,"invalid scalar bounds")
  let spec = %*{"kind":"characters","codec":codec,"min_codepoint":minCodepoint,
                "max_codepoint":maxCodepoint,"include_characters":includeCharacters,
                "exclude_characters":excludeCharacters}
  result = proc(tc:TestCase):string = tc.draw(spec).str

proc cloned*[T](g: Generator[T]): Generator[T] =
  ## Run this generator on a new child and preserve its nested choices.
  result = proc(tc: TestCase): T = g(tc.child)
