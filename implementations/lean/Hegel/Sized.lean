import Hegel.Gen

namespace Hegel.Gen
open Internal

private def sizedLength (lo hi : Nat) : Random Nat := do
  if lo == hi then return lo
  let u ← unitFloat
  if u == 0 then return hi
  let gap := min (max lo 5).toUInt64.toFloat ((hi-lo).toUInt64.toFloat/2)
  let p := 1 - 1/(2+gap)
  return min hi (lo + magnitude (u.log/p.log))

private def fromPool [Inhabited α] (pool : Array α) (fresh : Random α) : Random α := do
  if (← unitFloat) < min 0.5 (pool.size.toUInt64.toFloat * 0.01) then
    return pool[← index pool.size]!
  fresh

/-- Generate a single bounded byte choice. -/
def binary (lo hi : Nat) : Gen ByteArray := ofRun fun ref => do
  if lo > hi then throw (.error "Invalid byte bounds")
  let s ← ref.get
  let mut rng := s.rng
  let mut x := Array.replicate lo (0 : UInt8)
  if let some tape := s.available then
    match tape[s.nodes.size]? with
    | some (.bytes v) =>
      if lo <= v.size && v.size <= hi then x := v
      else if rng.isNone then throw .overrun
    | _ => if rng.isNone then throw .overrun
  else if let some stream := rng then
    let mut pool := #[x]
    if lo == 0 && hi > 0 then pool := pool.push #[0]
    if lo <= 1 && hi >= 1 then pool := pool.push #[255]
    let fresh : Random (Array UInt8) := do
      let mut out := #[]
      for _ in [:(← sizedLength lo hi)] do out := out.push ((← word) >>> 32).toUInt8
      return out
    let (v,r) := (fromPool pool fresh).run stream.root
    x := v
    rng := some {stream with root := r}
  ref.set {s with rng, nodes := s.nodes.push (.bytes x lo hi)}
  return ByteArray.mk x

private abbrev Ranges := Array (Nat × Nat)

private def mergeRanges (xs : Ranges) : Ranges := Id.run do
  let mut out : Ranges := #[]
  for (a,b) in xs.qsort (fun x y => x.1 < y.1) do
    if a > b then continue
    if let some (c,d) := out.back? then
      if a <= d+1 then
        out := out.pop.push (c,max d b)
        continue
    out := out.push (a,b)
  return out

private def containsScalar (xs : Ranges) (c : Char) : Bool :=
  xs.any fun (a,b) => a <= c.toNat && c.toNat <= b

private def below (xs : Ranges) (limit : Nat) : Nat :=
  xs.foldl (fun n (a,b) => n + (min limit (b+1) - a)) 0

private def scalarAt (xs : Ranges) (start stop i : Nat) : Char := Id.run do
  let mut j := if i < stop-start then i+start else if i < stop then stop-1-i else i
  for (a,b) in xs do
    if j <= b-a then return Char.ofNat (a+j)
    j := j-(b-a+1)
  panic! "Invalid scalar index"

-- GLOBAL_CONSTANTS_STRINGS in Hegel order (LICENSE.hegel).
private def constants : Array String := #[
  "undefined",
  "null",
  "NULL",
  "nil",
  "NIL",
  "true",
  "false",
  "True",
  "False",
  "TRUE",
  "FALSE",
  "None",
  "none",
  "if",
  "then",
  "else",
  "__dict__",
  "__proto__",
  "0",
  "1e100",
  "0..0",
  "0/0",
  "1/0",
  "+0.0",
  "Infinity",
  "-Infinity",
  "Inf",
  "INF",
  "NaN",
  "999999999999999999999999999999",
  ",./;'[]\\-=<>?:\"{}|_+!@#$%^&*()`~",
  "Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±",
  "Ⱥ",
  "Ⱦ",
  "æœÆŒﬀʤʨß",
  "(╯°□°）╯︵ ┻━┻)",
  "😍",
  "🇺🇸",
  "🏻",
  "👍🏻",
  "الكل في المجمو عة",
  "᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜",
  "กา",
  "ก ำกำ",
  "𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠",
  "𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌",
  "𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈",
  "𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰",
  "𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘",
  "ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥",
  "NUL",
  "COM1",
  "LPT1",
  "Scunthorpe",
  "Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣",
  "मनीष منش",
  "पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله",
  "lorem لا بسم الله ipsum 你好1234你好",
  "a\nb\rcd\u000be\x0cf g h\r\ni"]

private def scalarText (lo hi : Nat) (xs : Ranges) : Gen String := ofRun fun ref => do
  if lo > hi || (xs.isEmpty && lo > 0) then throw (.error "Invalid text bounds")
  if xs.isEmpty then return ""
  let size := below xs 0x110000
  let lookup := scalarAt xs (below xs 48) (min size (below xs 90 + 1))
  let copies := fun n => String.ofList (List.replicate n (lookup 0))
  let valid := fun (v : String) => lo <= v.length && v.length <= hi && v.toList.all (containsScalar xs)
  let s ← ref.get
  let mut rng := s.rng
  let mut x := copies lo
  if let some tape := s.available then
    match tape[s.nodes.size]? with
    | some (.text v) =>
      if valid v then x := v
      else if rng.isNone then throw .overrun
    | _ => if rng.isNone then throw .overrun
  else if let some stream := rng then
    let mut pool := #[x]
    if lo == 0 && hi > 0 then pool := pool.push ""
    for n in [1,2] do
      if lo <= n && n <= hi then pool := pool.push (copies n)
    pool := pool ++ constants.filter valid
    let fresh : Random String := do
      let mut subset : Array Char := #[]
      let k ← index (min 10 size)
      for _ in [:k+1] do
        let i ← if size <= 256 then index size else do
          if (← unitFloat) < 0.2 then pure (256 + (← index (size-256)))
          else index 256
        subset := subset.push (lookup i)
      let mut out := ""
      for _ in [:(← sizedLength lo hi)] do out := out.push subset[← index subset.size]!
      return out
    let (v,r) := (fromPool pool fresh).run stream.root
    x := v
    rng := some {stream with root := r}
  ref.set {s with rng, nodes := s.nodes.push (.text x lo hi xs)}
  return x

/-- Size counts Unicode scalar values. An excludedted alphabet admits all scalars. -/
def text (lo hi : Nat) (alphabet : Option String := none) : Gen String :=
  let xs := match alphabet with
    | none => #[(0,0xd7ff),(0xe000,0x10ffff)]
    | some a => mergeRanges (a.toList.toArray.map fun c => (c.toNat,c.toNat))
  scalarText lo hi xs

def character (lo hi : Nat) (codec : String := "utf-8") (extra excluded : String := "") : Gen Char := Id.run do
  let limit := match codec with
    | "ascii" => 127
    | "latin-1" | "iso-8859-1" => 255
    | "utf-8" => 0x10ffff
    | _ => 0
  if limit == 0 || lo > hi || hi > 0x10ffff ||
      extra.toList.any (fun c => c.toNat > limit || excluded.toList.contains c) then
    return invalid "Invalid character range"
  let last := min limit hi
  let mut xs := extra.toList.toArray.map fun c => (c.toNat,c.toNat)
  for (a,b) in [(lo,min last 0xd7ff),(max lo 0xe000,last)] do
    let mut x := a
    for c in excluded.toList.toArray.qsort (· < ·) do
      if x <= c.toNat && c.toNat <= b then
        if x < c.toNat then xs := xs.push (x,c.toNat-1)
        x := c.toNat+1
    xs := xs.push (x,b)
  return (fun s => s.toList.head!) <$> scalarText 1 1 (mergeRanges xs)

end Hegel.Gen
