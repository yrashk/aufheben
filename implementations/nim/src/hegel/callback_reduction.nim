## Local reduction for typed callbacks. Every proposal is checked by running
## the original generator on its choices, so map, pairs and clones keep their
## own interpretation of a draw.
import std/[json, unicode, base64, math]
import bigints
import ./wire, ./generation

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
  let target = if hi == 0.0: hi
               elif hi < 0.0: min(hi, -tiny)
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

proc choiceCount(values: seq[JsonNode]): int =
  for item in values:
    inc result
    if item.kind == JObject and item.hasKey("clone"):
      result += choiceCount(item["clone"].elems)

proc reduceCallback*(initial: TestCase,
                     fails: proc(draws: seq[JsonNode], repair: bool): TestCase {.closure.}): seq[JsonNode] =
  var best = initial
  var tape = initial.tape
  var size = choiceCount(tape)

  proc accept(draws: seq[JsonNode], repair: bool): bool =
    let trial = fails(draws, repair)
    if trial.isNil: return false
    let used = trial.tape
    let count = choiceCount(used)
    if count > size: return false
    best = trial
    tape = used
    size = count
    true

  proc visit(path: seq[int]) =
    var i = 0
    while true:
      # Earlier proposals may change the number, type or bounds of later
      # draws. Always read the constraints from the last accepted run.
      var group = best.nodes
      for parent in path: group = group[parent]["value"].elems
      if i >= group.len: break
      let node = group[i]
      proc propose(x: JsonNode): bool =
        let tree = (%tape).copy
        var slots = tree
        var suffix = false
        for parent in path:
          if slots.len > parent + 1: suffix = true
          slots = slots[parent]["clone"]
        slots.elems[i] = x
        suffix = suffix or slots.len > i + 1
        if suffix and node["type"].str == "integer":
          # A length may introduce one draw per item and be followed by
          # unrelated choices. Keep those choices aligned after deletion.
          let old = node["value"].asBig
          let wanted = x.asBig
          let available = slots.len - i - 1
          if wanted >= initBigInt(0) and wanted < old and old < initBigInt(available):
            let original = slots.elems
            slots.elems = original[0..i+x.asInt] & original[i+1+node["value"].asInt..^1]
            if accept(tree.elems, true): return true
            slots.elems = original
        if accept(tree.elems, suffix): return true
        if suffix:
          # Rebuild the dependent suffix from its simplest legal draws
          # when the old choices conflict with the changed prefix.
          slots = tree
          for parent in path:
            slots.elems.setLen(parent + 1)
            slots = slots[parent]["clone"]
          slots.elems.setLen(i + 1)
          return accept(tree.elems, false)
      if not node["was_forced"].getBool:
        case node["type"].str
        of "boolean":
          if node["value"].getBool: discard propose(%false)
        of "integer": reduceInteger(node, propose)
        of "float": reduceFloat(node, propose)
        of "bytes", "string": reduceSequence(node, propose)
        of "clone": visit(path & i)
        else: discard
      inc i
  visit(@[])
  tape
