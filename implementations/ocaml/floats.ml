(* Keep the raw binary64 choice until after validation and tape recording. *)
let bits = Int64.bits_of_float
let real = Int64.float_of_bits
let mask = 0xfffffffffffffL
let max32 = Int32.float_of_bits 0x7f7fffffl
let pow k = Float.ldexp 1. k

type domain = {
  lo : float; hi : float; snm : float; allow_nan : bool; allow_infinity : bool;
  narrow : bool; e : int; m : int; largest : float; normal : float; tiny : float
}

let create ?min_value ?max_value ?(width=64) ?(exclude_min=false) ?(exclude_max=false)
    ?allow_nan ?allow_infinity () =
  let e,m,largest = match width with
    | 32 -> 127,23,max32
    | 64 -> 1023,52,Float.max_float
    | _ -> invalid_arg "float width" in
  let normal = pow (1-e) and tiny = pow (1-e-m) in
  let allow_nan = Option.value allow_nan ~default:(min_value=None && max_value=None)
  and allow_infinity = Option.value allow_infinity ~default:(min_value=None || max_value=None) in
  let lo = Option.value min_value ~default:neg_infinity
  and hi = Option.value max_value ~default:infinity in
  if allow_nan && (lo<>neg_infinity || hi<>infinity) then
    invalid_arg "Cannot have allow_nan=true with min_value or max_value";
  if allow_infinity && lo<>neg_infinity && hi<>infinity then
    invalid_arg "Cannot have allow_infinity=true with both min_value and max_value";
  if lo>hi then invalid_arg "must be <= max_value";
  let exact x = Int32.float_of_bits (Int32.bits_of_float x)=x in
  if width=32 && not (exact lo && exact hi) then invalid_arg "inexact binary32 bounds";
  if (exclude_min && lo=infinity) || (exclude_max && hi=neg_infinity) then
    invalid_arg "empty float interval";
  (* An open zero bound excludes both signed zeros. *)
  let next x = if x=0. then tiny
    else if width=64 then Float.succ x
    else Int32.float_of_bits ((if x<0. then Int32.pred else Int32.succ) (Int32.bits_of_float x)) in
  let lo = if exclude_min then next lo else lo
  and hi = if exclude_max then -.next (-.hi) else hi in
  if Float.is_nan lo || Float.is_nan hi || lo>hi || (bits lo=0L && bits hi=Int64.min_int)
     || (lo=hi && not allow_infinity && not (Float.is_finite lo))
  then invalid_arg "empty float interval";
  let snm = if lo<normal && hi > -.normal then tiny else normal in
  {lo;hi;snm;allow_nan;allow_infinity;narrow=width=32;e;m;largest;normal;tiny}

let valid d x =
  if Float.is_nan x then d.allow_nan
  else (Float.is_finite x || d.allow_infinity) && d.lo<=x && x<=d.hi &&
       (if x=0. then (if Float.sign_bit x then bits d.lo<>0L else bits d.hi<>Int64.min_int)
        else abs_float x>=d.snm)

let simplest d =
  let positive a b =
    if ceil a <= b then ceil a else
    (* Prefer trailing zeros without changing the exponent. *)
    let rec clear h =
      let smaller = Int64.logand h (Int64.pred h) in
      if Int64.logand h mask=0L || smaller<bits a then real h else clear smaller in
    clear (bits b) in
  if d.lo>0. then positive (max d.lo d.snm) d.hi
  else if d.hi<0. then -.positive (max (-.d.hi) d.snm) (-.d.lo)
  else if d.hi=0. then d.hi else 0.

let project d x =
  if not d.narrow || not (Float.is_finite x) then x else
  let round y = Int32.float_of_bits (Int32.bits_of_float y) in
  let y = round x in
  if Float.is_finite y then y else
  let a = max d.lo (-.max32) and b = min d.hi max32 in
  round (a +. (b-.a) *. (Int64.to_float (Int64.logand (bits x) mask) /. Int64.to_float mask))

let sample d r =
  let flip () = Stream.word r < 0L in
  let index n = Z.to_int (Stream.index r 32 (Z.of_int n)) in
  let between l h =
    let n = Int64.succ (Int64.sub h l) in
    Int64.add l (Z.to_int64 (Stream.index r 64 (Z.of_int64 n))) in
  let range l h = Int64.to_int (between (Int64.of_int l) (Int64.of_int h)) in
  let pick xs =
    let add acc x =
      if valid d x && not (List.exists (fun y -> bits x=bits y) acc) then x::acc else acc in
    match List.rev (List.fold_left add [] xs) with
    | [] -> None
    | pool -> Some (List.nth pool (index (List.length pool))) in
  let signed f =
    let sign = flip () in
    List.find_map (fun neg ->
      let a = max d.snm (if neg then -.d.hi else d.lo)
      and b = min Float.max_float (if neg then -.d.lo else d.hi) in
      if a>b then None else Option.map (fun x -> if neg then -.x else x) (f a b))
      [sign;not sign] in
  let band start stop = signed (fun a b ->
    let l = bits (max start a) and h = bits (min stop b) in
    if l>h then None else
    let exp n = Int64.shift_right_logical n 52 in
    let base = Int64.shift_left (between (exp l) (exp h)) 52 in
    Some (real (between (max base l) (min (Int64.add base mask) h)))) in
  let integer half = signed (fun a b ->
    let shift = if half then 0.5 else 0. in
    let l = max (if half then 0. else 1.) (ceil (a-.shift))
    and h = min (if half then pow d.m -. 1. else pow (d.m+1)) (floor (b-.shift)) in
    if l>h then None else
    let len x = Z.numbits (Z.of_float x) in
    let k = len l + index (len h-len l+1) in
    Some (float (range (max (int_of_float l) ((1 lsl k) lsr 1))
                       (min (int_of_float h) ((1 lsl k)-1))) +. shift)) in
  let pack x = if d.narrow then Int64.of_int32 (Int32.bits_of_float x) else bits x in
  let unpack n = if d.narrow then Int32.float_of_bits (Int64.to_int32 n) else real n in
  let edge near_one = signed (fun a b ->
    let l = pack a and h = pack (min b d.largest) in
    if near_one then (
      let one = pack 1. and span = Int64.shift_left 1L (d.m-1-index d.m) in
      let sides = [one,Int64.pred (Int64.add one span);
                   Int64.succ (Int64.sub one (Int64.mul 2L span)),Int64.pred one] in
      List.find_map (fun (x,y) ->
        let x = max l x and y = min h y in
        if x<=y then Some (unpack (between x y)) else None)
        (if flip () then List.rev sides else sides))
    else
      let exp n = Int64.shift_right_logical n d.m in
      let first = max 1L (exp (Int64.add l (Int64.pred (Int64.shift_left 1L d.m))))
      and last = exp h in
      if first>last then None else
      let v = Int64.shift_left (between first last) d.m in
      Some (unpack (if flip () && v>l then Int64.pred v else v))) in
  let fraction () =
    let decimal = flip () in
    let q = if decimal then int_of_float (10. ** float (1+index 8)) else 2*range 1 500+1 in
    let n = range 1 (if decimal then 100*q else 300) in
    let n = if n mod (if decimal then 5 else q)=0 then n+1 else n in
    let x = float (if flip () then -n else n) /. float q in
    if valid d x then Some x else if valid d (-.x) then Some (-.x)
    else if Float.is_finite (d.hi-.d.lo) then
      let denom = 2*range 1 500+1 in
      Some (d.lo +. (d.hi-.d.lo) *. (float (range 1 (denom-1)) /. float denom))
    else None in
  let successor x =
    if not d.narrow && bits x=Int64.min_int then 0.
    else if x=0. then d.tiny else unpack ((if x<0. then Int64.pred else Int64.succ) (pack x)) in
  let category = function
    | 0 -> pick [d.lo;d.hi;successor d.lo;d.lo+.1.;d.hi-.1.;-.successor (-.d.hi)]
    | 1 -> band d.normal (Float.pred 0.1)
    | 2 -> band d.tiny (d.normal-.d.tiny)
    | 3 -> edge true
    | 4 -> integer false
    | 5 -> integer true
    | 6 -> band (pow d.e) d.largest
    | (7|8) as i ->
      let k = (if i=7 then 1+d.e else 1-d.e)/2 in
      band (pow (k-(if i=7 then 1 else 2))) (Float.pred (pow (k+1)))
    | 9 when d.allow_nan ->
      let sign = if flip () then Int64.min_int else 0L in
      let payload = if flip () then 0x8000000000000L else between 1L mask in
      Some (real (Int64.logor sign (Int64.logor 0x7ff0000000000000L payload)))
    | 10 -> pick [infinity;neg_infinity]
    | 11 -> pick [d.largest;-.d.largest]
    | 12 -> let limit = pow (d.m+1) in pick [limit;-.limit]
    | 13 -> pick [0.;-0.]
    | 14 -> edge false
    | 15 -> fraction ()
    | _ -> None in
  let u = Stream.unit_float r in
  let rec choose i acc =
    if i=Array.length r.float_weights then None else
    let acc = acc +. r.float_weights.(i) in
    if u<acc then category i else choose (i+1) acc in
  match choose 0 0. with
  | Some x when valid d x -> x
  | _ ->
    match (if flip () then band d.snm Float.max_float else None) with
    | Some x -> x
    | None ->
      let t = Stream.unit_float r in
      let x = max d.lo (-.Float.max_float) *. (1.-.t) +. min d.hi Float.max_float *. t in
      if valid d x then x else simplest d
