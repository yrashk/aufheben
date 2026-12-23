import Hegel.ShortDeflate
import Hegel.Stream

namespace Hegel.Internal

inductive Value where
  | floating (bits : UInt64)
  | bytes (x : Array UInt8)
  | text (x : String)
  | rawText (encoded : Array UInt8)
  | integer (x : Int)
  | boolean (x : Bool)
  | clone (encoded : Array UInt8)
  deriving BEq, Hashable, Repr, Inhabited

inductive Node where
  | clone (children : Array Node) (encoded : Array UInt8) (missing : Option String)
  | floating (bits : UInt64) (lo hi minimum : Float)
  | bytes (x : Array UInt8) (lo hi : Nat)
  | text (x : String) (lo hi : Nat) (intervals : Array (Nat × Nat))
  | integer (x lo hi : Int)
  | boolean (x : Bool) (p : Float)
  | continuation (x : Bool) (p : Float) (forced : Bool)
  deriving Repr, Inhabited

def Node.value : Node → Value
  | .clone _ encoded _ => .clone encoded
  | .floating x .. => .floating x
  | .bytes x .. => .bytes x
  | .text x .. => .text x
  | .integer x .. => .integer x
  | .boolean x .. => .boolean x
  | .continuation x .. => .boolean x

abbrev Tape := Array Value

@[extern "aufheben_zlib"]
private opaque zlib (src : @& ByteArray) (inflate : Bool) (limit : USize) : ByteArray

private def alphabet := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".toUTF8

def base64 (src : ByteArray) : String := Id.run do
  let mut out := ByteArray.empty
  for i in [0:src.size:3] do
    let a := src[i]!.toNat
    let b := if i+1 < src.size then src[i+1]!.toNat else 0
    let c := if i+2 < src.size then src[i+2]!.toNat else 0
    out := out.push alphabet[a/4]!
    out := out.push alphabet[a%4*16+b/16]!
    out := out.push (if i+1 < src.size then alphabet[b%16*4+c/64]! else 61)
    out := out.push (if i+2 < src.size then alphabet[c%64]! else 61)
  return String.fromUTF8! out

private def unbase64 (s : String) : Option ByteArray := do
  let data := s.toUTF8
  guard (data.size % 4 == 0 && data.size <= 2^25)
  let mut out := ByteArray.empty
  for i in [0:data.size:4] do
    let mut n := 0
    let mut pads := 0
    for k in [:4] do
      let b := data[i+k]!
      n := n*64
      if b == 61 then
        guard (k >= 2 && i+4 == data.size)
        pads := pads+1
      else
        let d := alphabet.data.idxOf b
        guard (pads == 0 && d < 64)
        n := n+d
    out := out.push (n >>> 16).toUInt8
    if pads < 2 then out := out.push (n >>> 8).toUInt8
    if pads == 0 then out := out.push n.toUInt8
  return out

private def put32 (data : ByteArray) (x : Nat) : ByteArray := Id.run do
  let mut out := data
  for k in [:4] do out := out.push (x >>> (8*k)).toUInt8
  return out

def encodeRecords (values : Tape) : ByteArray := Id.run do
  let mut raw := put32 .empty values.size
  for v in values do
    match v with
    | .floating x => raw := put32 (put32 (raw.push 2) x.toNat) (x.toNat >>> 32)
    | .bytes x => raw := put32 (raw.push 3) x.size ++ ByteArray.mk x
    | .text x =>
      raw := put32 (raw.push 4) x.length
      for c in x.toList do raw := put32 raw c.toNat
    | .rawText bytes => raw := put32 (raw.push 4) (bytes.size / 4) ++ ByteArray.mk bytes
    | .clone bytes => raw := raw.push 5 ++ ByteArray.mk bytes
    | .boolean b => raw := (raw.push 1).push (if b then 1 else 0)
    | .integer x =>
      let size := width (if x < 0 then (-x-1).toNat else x.toNat) / 8 + 1
      raw := put32 ((raw.push 0).push 10) size
      let mut n := x
      for _ in [:size] do
        raw := raw.push (n%256).toNat.toUInt8
        n := n / 256
  return raw

def encode (values : Tape) : String := Id.run do
  let raw := encodeRecords values
  let compressed := match ShortDeflate.compress raw with
    | some block => block
    | none => zlib raw false raw.size.toUSize
  if compressed.size > 0 && compressed.size < raw.size then
    return base64 (ByteArray.mk #[1] ++ compressed)
  return base64 (ByteArray.mk #[0] ++ raw)

private def number (data : ByteArray) (i len : Nat) : Nat := Id.run do
  let mut n := 0
  for j in [:len] do n := n*256 + data[i+len-1-j]!.toNat
  return n

private def unpack (data : ByteArray) : Option ByteArray := do
  guard (data.size >= 2)
  let src := data.extract 1 data.size
  if data[0]! == 0 then return src
  guard (data[0]! == 1)
  for i in [10:25] do
    let raw := zlib src true (2^i)
    if raw.size > 0 then return raw
  none

private def records (raw : ByteArray) (start : Nat) : Nat → Option (Tape × Nat)
  | 0 => none
  | fuel+1 => do
    guard (start+4 <= raw.size)
    let count := number raw start 4
    guard (count <= 2^20 && start+4+count*2 <= raw.size)
    let mut i := start+4
    let mut values := #[]
    for _ in [:count] do
      guard (i+2 <= raw.size)
      let kind := raw[i]!
      let tag := raw[i+1]!.toNat
      i := i+2
      if kind == 2 then
        guard (i+7 <= raw.size)
        values := values.push (.floating (number raw (i-1) 8).toUInt64)
        i := i+7
        continue
      if kind == 3 || kind == 4 then
        guard (i+3 <= raw.size)
        let n := number raw (i-1) 4
        i := i+3
        if kind == 3 then
          guard (i+n <= raw.size)
          values := values.push (.bytes (raw.extract i (i+n)).data)
          i := i+n
        else
          guard (i+4*n <= raw.size)
          -- A complete unused text choice may contain arbitrary u32
          -- words. Keep non-scalar records separate from drawable text.
          let start := i
          let stop := i + 4*n
          let mut s := ""
          for _ in [:n] do
            let c := number raw i 4
            if c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff) then break
            s := s.push (Char.ofNat c)
            i := i+4
          if i == stop then
            values := values.push (.text s)
          else
            values := values.push (.rawText (raw.extract start stop).data)
            i := stop
        continue
      if kind == 5 then
        let (_, stop) ← records raw (i-1) fuel
        values := values.push (.clone (raw.extract (i-1) stop).data)
        i := stop
        continue
      if kind == 1 then
        values := values.push (Value.boolean (tag != 0))
        continue
      guard (kind == 0 && tag <= 10)
      let mut len := 2^(tag%5)
      if tag == 10 then
        guard (i+4 <= raw.size)
        len := number raw i 4
        i := i+4
      guard (len <= 65536 && i+len <= raw.size)
      let x := Int.ofNat (number raw i len)
      let neg := (tag < 5 || tag == 10) && len > 0 && raw[i+len-1]! >= 128
      values := values.push (.integer (if neg then x - 256^len else x))
      i := i+len
    return (values,i)

def decodeRecords (raw : Array UInt8) : Option Tape := do
  let (xs,stop) ← records (ByteArray.mk raw) 0 101
  guard (stop == raw.size)
  return xs

def decode (blob : String) : Option Tape := do
  let raw ← unpack (← unbase64 blob)
  guard (raw.size >= 4 && raw.size <= 2^24)
  return (← records raw 0 101).1

end Hegel.Internal
