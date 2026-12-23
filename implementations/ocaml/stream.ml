(* SplitMix64 initializes xoshiro256++. Children take four consecutive words. *)
type t = { state : int64 array; weights : float array; float_weights : float array }

let create seed =
  let next = ref seed in
  let mix _ =
    let open Int64 in
    next := add !next 0x9e3779b97f4a7c15L;
    let step x shift k = mul (logxor x (shift_right_logical x shift)) k in
    let z = step !next 30 0xbf58476d1ce4e5b9L in
    let z = step z 27 0x94d049bb133111ebL in
    logxor z (shift_right_logical z 31)
  in
  { state = Array.init 4 mix; weights = [||]; float_weights = [||] }

let word r =
  let open Int64 in
  let rot x n = logor (shift_left x n) (shift_right_logical x (64-n)) in
  let s = r.state in
  let a = s.(0) and b = s.(1) in
  let answer = add a (rot (add a s.(3)) 23) in
  let c = logxor s.(2) a and d = logxor s.(3) b in
  s.(0) <- logxor a d;
  s.(1) <- logxor b c;
  s.(2) <- logxor c (shift_left b 17);
  s.(3) <- rot d 45;
  answer

let unit_float r =
  Int64.to_float (Int64.shift_right_logical (word r) 11) /. 0x1p53

let rec gamma r shape =
  if shape < 1. then
    let g = gamma r (shape +. 1.) in
    g *. unit_float r ** (1. /. shape)
  else
    let d = shape -. 1. /. 3. in
    let c = 1. /. sqrt (9. *. d) in
    let rec sample () =
      let radius = sqrt (-2. *. log (1. -. unit_float r)) in
      let x = radius *. cos (2. *. Float.pi *. unit_float r) in
      let t = 1. +. c *. x in
      if t <= 0. then sample () else
      let v = t *. t *. t in
      let u = unit_float r in
      if u < 1. -. 0.0331 *. x *. x *. x *. x ||
         log u < 0.5 *. x *. x +. d *. (1. -. v +. log v)
      then d *. v else sample ()
    in sample ()

(* Child cases inherit both mixtures. Only a fresh root case draws weights. *)
let child parent = {parent with state = Array.init 4 (fun _ -> word parent)}

let spawn parent =
  let r = { state = Array.init 4 (fun _ -> word parent); weights = [||]; float_weights = [||] } in
  let draws = Array.map (gamma r) [|0.08; 0.8; 0.12; 2.2|] in
  let total = Array.fold_left (+.) 0. draws in
  (* Float mixture initialization advances the stream for all programs. *)
  let mixture = Array.init 17 (fun i ->
    gamma r (if i = 16 then 4. else if i >= 9 && i <= 13 then 0.125 else 0.25)) in
  let sum = Array.fold_left (+.) 0. mixture in
  { r with weights = Array.map (fun x -> x /. total) draws;
           float_weights = Array.map (fun x -> x /. sum) mixture }

let boolean r p =
  let threshold = Z.of_float (p *. 0x1p64) in
  Z.lt (Z.of_int64_unsigned (word r)) threshold

let pools =
  let a = ref (List.init 17 (fun i -> Z.of_int (i-8))) and b = ref [] in
  for k = 4 to 13 do
    let x = Z.shift_left Z.one k in
    a := Z.neg x :: Z.sub Z.one x :: Z.pred x :: x :: !a
  done;
  List.iter (fun k ->
    let x = Z.shift_left Z.one k in
    a := Z.neg x :: Z.pred x :: !a) [15;31;63];
  let add x = List.iter (fun v -> b := v :: Z.neg v :: !b) [Z.pred x;x;Z.succ x] in
  for k = 16 to 65 do add (Z.shift_left Z.one k) done;
  for k = 5 to 19 do add (Z.pow (Z.of_int 10) k) done;
  for k = 9 to 20 do add (Z.fac k) done;
  List.iter (fun n -> add (Z.of_string n))
    ["510510";"6469693230";"304250263527210";"32589158477190044730"];
  List.sort_uniq Z.compare !a, List.sort_uniq Z.compare !b

let index r bits n =
  let product () =
    let x = if bits = 64 then Z.of_int64_unsigned (word r)
      else if bits = 32 then Z.of_int64 (Int64.shift_right_logical (word r) 32)
      else
        let low = Z.of_int64_unsigned (word r) in
        Z.logor low (Z.shift_left (Z.of_int64_unsigned (word r)) 64)
    in Z.mul n x
  in
  let x = product () in
  let low = Z.extract x 0 bits and high = Z.shift_right x bits in
  let modulus = Z.shift_left Z.one bits in
  if Z.gt low (Z.sub modulus n) &&
     Z.geq (Z.add low (Z.shift_right (product ()) bits)) modulus
  then Z.succ high else high

let edge = 0.4544300216602538
let alpha = 1.5128493557095921
let beta = 0.09113995667949251
let right = 0.6996197804195076

let cdf x =
  if abs_float x <= 256. then edge +. beta *. ((x +. 256.) /. 512.) else
  let z = Float.log2 (1. +. abs_float x) /. 13. in
  let y = 0.5 +. Float.copy_sign 0.5 x *. (z /. sqrt (2. +. z *. z)) in
  if x < 0. then alpha *. y else edge +. beta +. alpha *. (y -. right)

(* SunPro positive tail reduction. See LICENSE.expm1. *)
let tail_expm1 v =
  let k = Float.round (v *. 1.4426950408889634) in
  let hi = v -. k *. 0.6931471803691238 in
  let lo = k *. 1.9082149292705877e-10 in
  let x = hi -. lo in
  let c = hi -. x -. lo in
  let h = 0.5 *. x *. x in
  let poly = List.fold_left (fun p a -> a +. h *. p) 0.
    [-2.0109921818362437e-7; 4.008217827329362e-6; -7.936507578674879e-5;
     0.0015873015872548146; -0.03333333333333313; 1.] in
  let t = 3. -. poly *. 0.5 *. x in
  let e = x *. (h *. ((poly -. t) /. (6. -. x *. t)) -. c) -. c -. h in
  let scale = Float.ldexp 1. (int_of_float k) in
  if k > 56. then (x -. e +. 1.) *. scale -. 1.
  else if k < 20. then (x -. e +. (1. -. 1. /. scale)) *. scale
  else (x -. (e +. 1. /. scale) +. 1.) *. scale

let inverse u =
  if edge < u && u < edge +. beta then -256. +. 512. *. ((u -. edge) /. beta)
  else
    let p = if u <= edge then u /. alpha else right +. (u -. edge -. beta) /. alpha in
    let y = 13. *. ((2. *. p -. 1.) /. sqrt (2. *. p *. (1. -. p))) in
    Float.copy_sign (tail_expm1 (abs_float y *. Float.log 2.)) y

(* Outside the signed 128-bit interval, choose a magnitude by bit
   length. Each little-endian byte consumes its own next_u32. *)
let large_magnitude r lo hi =
  let center = Z.max lo (Z.min hi Z.zero) in
  let below = Z.sub center lo and above = Z.sub hi center in
  let span = Z.max below above in
  let a = cdf (-0.5) and b = cdf (min max_float (Z.to_float span) +. 0.5) in
  let sample = Float.round (inverse (a +. unit_float r *. (b -. a))) in
  let width = min (Z.numbits span) (Z.numbits (Z.of_float sample)) in
  let magnitude =
    if width = 0 then Z.zero else
    let floor = Z.shift_left Z.one (width-1) in
    let room = Z.min (Z.pred floor) (Z.sub span floor) in
    let bits = Z.numbits room in
    let rec draw_offset () =
      let bytes = String.init ((bits+7)/8) (fun _ ->
        Char.chr (Int64.to_int (Int64.shift_right_logical (word r) 32) land 255)) in
      let value = Z.extract (Z.of_bits bytes) 0 bits in
      if Z.gt value room then draw_offset () else value
    in
    if bits = 0 then floor else Z.add floor (draw_offset ())
  in
  if Z.leq magnitude below && (Z.gt magnitude above || Int64.compare (word r) 0L < 0)
  then Z.sub center magnitude else Z.add center magnitude

let integer r lo hi =
  if Z.equal lo hi then lo else
  let span = Z.sub hi lo in
  let edge = Z.shift_left Z.one 127 in
  let wide = Z.lt lo (Z.neg edge) || Z.geq hi edge in
  let u = unit_float r in
  let within = List.filter (fun x -> Z.leq lo x && Z.leq x hi) in
  let a,b = pools in
  let selected =
    if not wide && Z.lt span (Z.of_int 256) then
      let pool = List.sort_uniq Z.compare (lo :: hi :: within a @ within b) in
      if u < min 0.5 (0.01 *. float (List.length pool)) then pool else []
    else
      let w = r.weights in
      if u < w.(0) then
        (if Z.equal span Z.one then [lo;hi]
         else if Z.equal span (Z.of_int 2) then [lo;hi;Z.succ lo]
         else [lo;hi;Z.succ lo;Z.pred hi])
      else
      let cut = w.(0) +. w.(1) in
      let first = if u < cut then within a else [] in
      if first <> [] then first else if u >= cut +. w.(2) then [] else
      if not wide then within b else
      let powers = List.init (min 128 (Z.numbits span)) (fun i -> Z.shift_left Z.one (i+1)) in
      within (List.rev_map Z.neg powers @ powers)
  in
  match selected with
  | _::_ -> List.nth selected (Z.to_int (index r 32 (Z.of_int (List.length selected))))
  | [] when wide -> large_magnitude r lo hi
  | [] ->
    let a = cdf (Z.to_float lo -. 0.5) and b = cdf (Z.to_float hi +. 0.5) in
    if b -. a < 1e-13 then Z.add lo (index r 128 (Z.succ span))
    else Z.max lo (Z.min hi (Z.of_float (Float.round (inverse (a +. unit_float r *. (b -. a))))))

let coin r p =
  let cutoff = max 1 (min 255 (int_of_float (256. *. (1. -. p)))) in
  Int64.to_int (word r) land 255 >= cutoff
