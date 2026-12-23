## Local reduction for typed callbacks. Every proposal is checked by running
## the original generator on its choices, so map, pairs and clones keep their
## own interpretation of a draw.
import std/[json, unicode, base64, math]
import bigints
import ./wire

type Proposal = proc(x: JsonNode): bool {.closure.}

proc reduceInteger(node: JsonNode, propose: Proposal) =
  let bounds = node["constraints"]
  var target = clamp(initBigInt(0), bounds["min_value"].asBig, bounds["max_value"].asBig)
  var witness = node["value"].asBig
  if witness == target or propose(number(target)): return
  while true:
    let step = abs(witness - target) shr 1
    if step == initBigInt(0): break
    let middle = if witness < target: target - step else: target + step
    if propose(number(middle)): witness = middle
    else: target = middle

proc reduceFloat(node: JsonNode, propose: Proposal) =
  let bounds = node["constraints"]
  let lo = cast[float](bounds["min_value"].floatBits)
  let hi = cast[float](bounds["max_value"].floatBits)
  let tiny = bounds["smallest_nonzero_magnitude"].getFloat
  let target = if hi <= 0.0: min(hi, if hi == 0.0: hi else: -tiny)
               elif lo > 0.0: max(lo, tiny)
               else: 0.0
  let bits = node["value"].floatBits
  if bits == cast[uint64](target) or propose(floatNode(cast[uint64](target))): return
  if cast[float](bits).isNaN: return
  # Magnitudes are monotone in the bits of nonnegative IEEE values.
  let sign = bits and (1'u64 shl 63)
  var left = cast[uint64](abs(target))
  var right = bits xor sign
  while left + 1 < right:
    let middle = left + (right - left) div 2
    if cast[float](middle) >= tiny and propose(floatNode(sign or middle)): right = middle
    else: left = middle

proc reduceSequence(node: JsonNode, propose: Proposal) =
  let binary = node["type"].str == "bytes"
  let minimum = node["constraints"]["min_size"].asInt
  var items: seq[Rune]
  if binary:
    for c in decode(node["value"][1].str): items.add(Rune(ord(c)))
  else:
    items = node["value"].str.toRunes
  proc attempt(xs: seq[Rune]): bool =
    if not binary: return propose(%($xs))
    var bytes = newString(xs.len)
    for i, x in xs: bytes[i] = char(x)
    propose(%*["bytes", encode(bytes)])
  # Remove contiguous chunks, then simplify individual code points or bytes.
  var width = items.len - minimum
  while width > 0:
    var start = 0
    while items.len - width >= minimum and start + width <= items.len:
      let trial = items[0..<start] & items[start+width..^1]
      if attempt(trial): items = trial
      else: start += width
    width = width div 2
  var simple = Rune(0)
  if not binary:
    let intervals = node["constraints"]["intervals"]
    simple = Rune(intervals[0][0].asInt)
    for span in intervals:
      if ord('0') in span[0].asInt..span[1].asInt:
        simple = Rune(ord('0'))
        break
  for i in 0..<items.len:
    if items[i] == simple: continue
    let original = items[i]
    items[i] = simple
    if not attempt(items): items[i] = original

proc reduceCallback*(nodes: seq[JsonNode], tape: seq[JsonNode],
                     fails: proc(draws: seq[JsonNode]): bool {.closure.}): seq[JsonNode] =
  let tree = (%tape).copy
  proc visit(group, slots: JsonNode) =
    for i in 0..<group.len:
      let node = group[i]
      if node["was_forced"].getBool: continue
      proc propose(x: JsonNode): bool =
        let saved = slots[i]
        slots.elems[i] = x
        result = fails(tree.elems)
        if not result: slots.elems[i] = saved
      case node["type"].str
      of "boolean":
        if node["value"].getBool: discard propose(%false)
      of "integer": reduceInteger(node, propose)
      of "float": reduceFloat(node, propose)
      of "bytes", "string": reduceSequence(node, propose)
      of "clone": visit(node["value"], slots[i]["clone"])
      else: discard
  visit(%nodes, tree)
  tree.elems
