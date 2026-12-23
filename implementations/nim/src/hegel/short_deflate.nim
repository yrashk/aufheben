## Single-block DEFLATE for short V1 tapes, following miniz_oxide 0.8.9.
## See LICENSE.miniz and RFC 1951 section 3.2.
import std/[algorithm,tables]

const
  lengths = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258]
  distances = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145]
  order = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]

type
  Node = tuple[weight, serial: int, leaves: seq[int]]
  Triple = tuple[symbol, value, extra: int]
  Code = tuple[value, width: int]

proc widths(symbols: seq[int], minimum: int, limit = 15): seq[int] =
  var counts = newSeq[int](minimum)
  for v in symbols:
    if v >= counts.len: counts.setLen(v+1)
    inc counts[v]
  result = newSeq[int](counts.len)
  var queue: seq[Node]
  for i,w in counts:
    if w > 0: queue.add((w,i,@[i]))
  if queue.len == 1: result[queue[0].serial] = 1
  # Equal weights use symbol order, then creation order.
  var serial = counts.len
  while queue.len > 1:
    queue.sort(proc(a,b: Node): int = cmp((a.weight,a.serial),(b.weight,b.serial)))
    let group = queue[0].leaves & queue[1].leaves
    for i in group: inc result[i]
    queue[0] = (queue[0].weight+queue[1].weight,serial,group)
    queue.delete(1)
    inc serial
  if max(result) <= limit: return

  # Splitting a shorter code frees one excess deepest slot while
  # preserving the number of symbols after removing that extra leaf.
  var depths = newSeq[int](limit+1)
  var ranked: seq[tuple[weight, symbol: int]]
  var occupied = 0
  for i,width in result:
    if width == 0: continue
    let w = min(width,limit)
    inc depths[w]
    occupied += 1 shl (limit-w)
    ranked.add((counts[i],i))
  while occupied > (1 shl limit):
    dec depths[limit]
    var w = limit-1
    while depths[w] == 0: dec w
    dec depths[w]
    depths[w+1] += 2
    dec occupied
  ranked.sort()
  for w in 1..limit:
    for _ in 0..<depths[w]:
      result[ranked.pop().symbol] = w

proc codes(sizes: seq[int]): seq[Code] =
  result = newSeq[Code](sizes.len)
  var code = 0
  for width in 1..max(sizes):
    code = code shl 1
    for i,w in sizes:
      if w != width: continue
      var rev = 0
      for k in 0..<width:
        rev = (rev shl 1) or ((code shr k) and 1)
      result[i] = (rev,width)
      inc code

proc runs(sizes: seq[int]): seq[Triple] =
  var i = 0
  while i < sizes.len:
    let w = sizes[i]
    let start = i
    while i < sizes.len and sizes[i] == w: inc i
    var n = i-start
    if w > 0:
      result.add((w,0,0))
      dec n
    while n >= 3:
      let k = min(n, if w > 0: 6 else: 138)
      if w > 0: result.add((16,k-3,2))
      elif k <= 10: result.add((17,k-3,3))
      else: result.add((18,k-11,7))
      n -= k
    for _ in 0..<n: result.add((w,0,0))

proc longest(data: string, prior: seq[int], i: int, minimum = 2): (int,int) =
  result = (minimum,0)
  let limit = min(258,data.len-i)
  if limit <= minimum: return
  var j = i
  # A suffix hit consumes the rest of the three-probe group.
  for _ in 0..<(if minimum < 32: 43 else: 11):
    for _ in 0..<3:
      j = prior[j]
      if j == 0: return
      let k = result[0]
      if data[i+k-1] != data[j+k-1] or data[i+k] != data[j+k]: continue
      var n = 0
      while n < limit and data[i+n] == data[j+n]: inc n
      if n > k:
        result = (n,i-j)
        if n == limit: return
      break

proc shortDeflate*(data: string): string =
  var prior = newSeq[int](data.len)
  var heads: Table[int,int]
  for i in 1..data.len-3:
    let key = ((ord(data[i]) shl 10) xor (ord(data[i+1]) shl 5) xor ord(data[i+2])) and 32767
    prior[i] = heads.getOrDefault(key)
    heads[key] = i
  var items: seq[Triple]
  var i = 0
  while i < data.len:
    var (n,d) = longest(data,prior,i)
    while d > 0 and n < 128:
      let next = longest(data,prior,i+1,n)
      if next[1] == 0: break
      items.add((ord(data[i]),0,0))
      inc i
      (n,d) = next
    if d == 0:
      items.add((ord(data[i]),0,0))
      inc i
    else:
      items.add((256+upperBound(lengths,n),n,d))
      i += n
  items.add((256,0,0))
  var output = "\x78\x9c"
  var bits,used: int
  proc emit(v,w: int) =
    bits = bits or (v shl used)
    used += w
    while used >= 8:
      output.add(char(bits and 255))
      bits = bits shr 8
      used -= 8
  proc writeCode(c: Code) = emit(c.value,c.width)
  var lit,dist: seq[int]
  if data.len < 48:
    emit(3,3)
    for v in 0..287:
      lit.add(if v < 144: 8 elif v < 256: 9 elif v < 280: 7 else: 8)
    for _ in 1..32: dist.add(5)
  else:
    var symbols,offsets: seq[int]
    for (v,_,d) in items:
      symbols.add(v)
      if d > 0: offsets.add(upperBound(distances,d)-1)
    lit = widths(symbols,257)
    dist = widths(offsets,1)
    let packed = runs(lit & dist)
    symbols.setLen(0)
    for t in packed: symbols.add(t.symbol)
    let sizes = widths(symbols,19,7)
    let table = codes(sizes)
    var count = 4
    for j,v in order:
      if sizes[v] > 0: count = max(count,j+1)
    emit(5,3)
    emit(lit.len-257,5)
    emit(dist.len-1,5)
    emit(count-4,4)
    for j in 0..<count: emit(sizes[order[j]],3)
    for (v,x,w) in packed:
      writeCode(table[v])
      emit(x,w)
  let literals = codes(lit)
  let offsets = codes(dist)
  for (v,n,d) in items:
    writeCode(literals[v])
    if d > 0:
      var j = v-257
      emit(n-lengths[j],if j == 28: 0 else: max(0,j div 4-1))
      j = upperBound(distances,d)-1
      writeCode(offsets[j])
      emit(d-distances[j],max(0,j div 2-1))
  if used > 0: output.add(char(bits))
  var a = 1
  var b = 0
  for x in data:
    a = (a+ord(x)) mod 65521
    b = (b+a) mod 65521
  for v in [b shr 8,b and 255,a shr 8,a and 255]: output.add(char(v))
  output
