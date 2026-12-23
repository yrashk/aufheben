import Std

/- A single RFC 1951 dynamic block for short tapes. Match miniz_oxide
   0.8.9 lazy parsing and equal-weight ordering. See LICENSE.miniz. -/
namespace Hegel.Internal.ShortDeflate

private def lengths := #[3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163]
private def distances := #[1,2,3,4,5,7,9,13,17,25,33,49,65,97,129]
private def order := #[16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]

private def longest (src : ByteArray) (i : Nat) : Nat × Nat := Id.run do
  let mut best := (2,0)
  for d in [1:i] do
    let mut n := 0
    for k in [i:src.size] do
      if src[k]! != src[k-d]! then break
      n := n+1
    if n > best.1 then best := (n,d)
  return best

private def indexOfBase (xs : Array Nat) (v : Nat) := (xs.filter (· <= v)).size - 1

private def tokens (data : ByteArray) : Array (Nat × Nat × Nat) := Id.run do
  let mut out := #[]
  let mut i := 0
  for _ in [:data.size] do
    if i >= data.size then break
    let (n,d) := longest data i
    if d == 0 || (longest data (i+1)).1 > n then
      out := out.push (data[i]!.toNat,0,0)
      i := i+1
    else
      out := out.push (257+indexOfBase lengths n,n,d)
      i := i+n
  return out.push (256,0,0)

private def widths (symbols : Array Nat) (minimum : Nat) : Array Nat := Id.run do
  let count := symbols.foldl (fun k i => max k (i+1)) minimum
  let mut freq := Array.replicate count 0
  for i in symbols do freq := freq.modify i (· + 1)
  let mut out := Array.replicate count 0
  let mut heap : List (Nat × Nat × List Nat) := []
  for i in [:count] do
    if freq[i]! > 0 then heap := (freq[i]!,i,[i]) :: heap
  if let [(_,i,_)] := heap then return out.set! i 1
  for serial in [count:2*count] do
    let (a,_,left) :: (b,_,right) :: rest := heap.mergeSort
      (fun x y => x.1 < y.1 || (x.1 == y.1 && x.2.1 <= y.2.1)) | break
    for i in left ++ right do out := out.modify i (· + 1)
    heap := (a+b,serial,left ++ right) :: rest
  return out

private def codes (ws : Array Nat) : Array Nat := Id.run do
  let mut out := Array.replicate ws.size 0
  let mut code := 0
  for n in [1:ws.foldl max 0 + 1] do
    code := code*2
    for i in [:ws.size] do
      if ws[i]! != n then continue
      let mut rev := 0
      for j in [:n] do rev := rev*2 + (code >>> j)%2
      out := out.set! i rev
      code := code+1
  return out

private def runs (ws : Array Nat) : Array (Nat × Nat × Nat) := Id.run do
  let mut out := #[]
  let mut i := 0
  for _ in [:ws.size] do
    if i == ws.size then break
    let start := i
    let w := ws[i]!
    for j in [i:ws.size] do
      if ws[j]! != w then break
      i := i+1
    let mut n := i-start
    if w > 0 then
      out := out.push (w,0,0)
      n := n-1
    for _ in [:n/3] do
      if n < 3 then break
      let k := min n (if w == 0 then 138 else 6)
      out := out.push (if w != 0 then (16,k-3,2) else if k <= 10 then (17,k-3,3) else (18,k-11,7))
      n := n-k
    for _ in [:n] do out := out.push (w,0,0)
  return out

private structure Bits where
  value : Nat := 0
  size : Nat := 0

private def Bits.emit (b : Bits) (x n : Nat) : Bits :=
  ⟨b.value + (x <<< b.size), b.size+n⟩

def compress (data : ByteArray) : Option ByteArray := do
  guard (48 <= data.size && data.size <= 147)
  let items := tokens data
  let lit := widths (items.map Prod.fst) 257
  let dist := widths (items.filterMap fun (_,_,d) =>
    if d > 0 then some (indexOfBase distances d) else none) 1
  let packed := runs (lit ++ dist)
  let tree := widths (packed.map Prod.fst) 19
  guard (tree.all (· <= 7))
  let table := codes tree
  let mut count := 4
  for i in [:order.size] do
    if tree[order[i]!]! != 0 then count := max count (i+1)
  let mut b := (((Bits.mk 5 3).emit (lit.size-257) 5).emit (dist.size-1) 5).emit (count-4) 4
  for i in [:count] do b := b.emit tree[order[i]!]! 3
  for (v,x,n) in packed do b := (b.emit table[v]! tree[v]!).emit x n
  let literals := codes lit
  let offsets := codes dist
  for (v,n,d) in items do
    b := b.emit literals[v]! lit[v]!
    if d != 0 then
      let k := v-257
      let j := indexOfBase distances d
      b := b.emit (n-lengths[k]!) (k/4-1)
      b := b.emit offsets[j]! dist[j]!
      b := b.emit (d-distances[j]!) (j/2-1)
  let mut out := ByteArray.mk #[0x78,0x9c]
  for i in [:(b.size+7)/8] do out := out.push (b.value >>> (8*i)).toUInt8
  let mut low := 1
  let mut high := 0
  for x in data.data do
    low := (low+x.toNat)%65521
    high := (high+low)%65521
  for v in [high,low] do out := (out.push (v/256).toUInt8).push v.toUInt8
  return out

end Hegel.Internal.ShortDeflate
