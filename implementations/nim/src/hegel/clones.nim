# A child owns a separate tape. Its slot on the parent is reserved at
# creation, even when another sibling draws first.
proc child*(tc:TestCase):TestCase =
  if tc.depth >= 100: raise newException(Interrupted,"clone depth")
  let slot = tc.nodes.len
  var prefix:seq[JsonNode]
  if slot < tc.prefix.len:
    let record = tc.prefix[slot]
    if record.kind != JObject or not record.hasKey("clone") or record["clone"].kind != JArray: raise newException(Interrupted,"expected clone")
    prefix = record["clone"].elems
  elif tc.strict: raise newException(Interrupted,"missing clone")
  result = initCase(tc.rng.childStream,prefix,tc.strict)
  result.depth = tc.depth+1
  result.spans = newJArray()
  tc.children.add((slot,result))
  tc.nodes.add(%*{"type":"clone","value":[],"was_forced":false,
                  "constraints":{"spans":result.spans}})

proc syncChildren(tc:TestCase) =
  for (slot,c) in tc.children:
    c.syncChildren()
    tc.nodes[slot]["value"] = %c.nodes

proc primitive(tc:TestCase,kind:string) =
  let start = tc.nodes.len
  let missing = tc.strict and start >= tc.prefix.len
  if tc.depth > 0:
    let labels = if kind == "integer": ["12151622342271564127","4292566895643532246"]
                 else: ["11831254163728645249","14264759746430117512"]
    for label in labels:
      tc.spans.add(%*[label,start,start+ord(not missing),false])
  if missing: raise newException(Interrupted,"missing primitive")

proc values(nodes:seq[JsonNode]):seq[JsonNode] =
  for node in nodes:
    if node["type"].str == "clone":
      result.add(%*{"clone":values(node["value"].elems)})
    else: result.add(node["value"])

proc validPrefix(used,source:seq[JsonNode]):bool =
  if used.len > source.len: return false
  for i,x in used:
    if x.kind == JObject and x.hasKey("clone"):
      if source[i].kind != JObject or not source[i].hasKey("clone") or
          not validPrefix(x["clone"].elems,source[i]["clone"].elems): return false
    elif x.kind != source[i].kind or x != source[i]: return false
  true
