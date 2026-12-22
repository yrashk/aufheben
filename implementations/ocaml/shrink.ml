(* Search successive distances, then bisect the last successful interval. *)
let search attempt =
  let open Z in
  let rec bisect a b =
    if gt (b-a) one then
      let m = a + shift_right (b-a) 1 in
      if attempt m then bisect m b else bisect a m
  in
  let rec grow k =
    if attempt k then grow (if lt k ~$5 then succ k else k+k)
    else if gt k ~$5 then bisect (shift_right k 1) k
  in grow one

let until_stable current step =
  let rec loop () =
    let old = current () in
    step ();
    if not (Z.equal old (current ())) then loop ()
  in loop ()

let minimize current magnitude prefix =
  let abs () = Z.abs (current ()) in
  let try_mag x = ignore (magnitude x) in
  try_mag Z.zero;
  try_mag Z.one;
  let x = abs () in
  let bits = Z.numbits x in
  search (fun k -> Z.lt k (Z.of_int bits) && magnitude (Z.extract x 0 (bits - Z.to_int k)));
  let x = abs () in
  if Z.numbits x > 8 then (
    try_mag (Z.shift_right x (Z.numbits x - 8));
    try_mag (Z.extract x 0 8));
  until_stable abs (fun () ->
    let x = abs () in
    if Z.sign x <> 0 then (
      search (fun k -> Z.lt k (Z.of_int 128) && magnitude (Z.shift_right x (Z.to_int k)));
      List.iter (fun n ->
        let d = Z.of_int n in
        if Z.geq (abs ()) d then try_mag (Z.div (abs ()) d)) [3;5;7;10];
      let rec factor n d =
        if d > 1000 || Z.gt (Z.of_int (d*d)) n then (
          if Z.gt n (Z.of_int 7) then try_mag (Z.div (abs ()) n))
        else
          let divisor = Z.of_int d in
          let q, count = Z.remove n divisor in
          if count > 0 && d > 7 then try_mag (Z.div (abs ()) divisor);
          factor q (d+1)
      in factor (abs ()) 2;
      List.iter (fun radix ->
        let n = abs () in
        if Z.sign n > 0 then (
          let _, count = Z.remove n radix in
          let power = Z.pow radix count in
          if count > 0 && Z.lt power n then try_mag power))
        [Z.of_int 10; Z.of_int 2];
      List.iter (fun step ->
        let base = abs () in
        search (fun k ->
          let delta = Z.mul step k in
          Z.leq delta base && magnitude (Z.sub base delta)))
        [Z.of_int 2; Z.one]));
  let x = abs () in
  let width = Z.numbits x in
  let rec probe keep step =
    if keep < width then
      let value = Z.shift_right x (width-keep) in
      if not (prefix (if Z.sign (current ()) < 0 then Z.neg value else value)) then
        let step = if keep >= 8 && keep land (keep-1) = 0 then keep/2 else step in
        probe (keep+step) step
  in if width > 8 then probe 2 1

type mode = Reduce | Probe

(* Normalize to signed distance from the simplest permitted integer. *)
let integer lo hi initial evaluate =
  let open Z in
  let origin = max lo (min zero hi) in
  let reflected = sign hi < 0 in
  let reflect x = if reflected then neg x else x in
  let decode x = origin + reflect x in
  let low, high = if reflected then zero, hi-lo else lo-origin, hi-origin in
  let best = ref (reflect (initial-origin)) in
  let current () = !best in
  let seen = Hashtbl.create 64 in
  Hashtbl.add seen !best true;
  let rank x = abs x * ~$2 - (if sign x > 0 then one else zero) in
  let replace mode x =
    if equal !best x then true
    else if lt x low || gt x high then false
    else
      let lower = lt (rank x) (rank !best) in
      if not lower && mode = Reduce then false else
      let eligible = lower in
      let fails = match Hashtbl.find_opt seen x with
        | Some result -> result
        | None ->
          let result = evaluate (decode x) eligible in
          Hashtbl.add seen x result; result
      in
      if eligible && fails then (best := x; true) else false
  in
  let magnitude x = replace Reduce x || (sign x > 0 && replace Reduce (neg x)) in
  let paired = min (neg low) high in
  let by_index anchor delta =
    let distance = abs anchor in
    let j = (if leq distance paired then rank anchor else distance+paired) + delta in
    if sign j >= 0 && leq j (high-low) then
      let x = if leq j (paired+paired) then
          if is_odd j then succ (shift_right j 1) else neg (shift_right j 1)
        else if gt high (neg low) then j-paired else paired-j
      in ignore (replace Probe x)
  in
  let rec bisect a b =
    if gt (b-a) one then
      let m = a + shift_right (b-a) 1 in
      if replace Reduce m then bisect a m else bisect m b
  in
  let mutation () =
    (* Generate all neighbors from the same snapshot, even after a win. *)
    let anchor = !best in
    for i = 1 to 5 do
      by_index anchor (of_int i);
      by_index anchor (neg (of_int i))
    done
  in
  let passes = [
    false, (fun () -> ignore (replace Reduce zero));
    false, (fun () -> if sign !best < 0 then ignore (replace Reduce (neg !best)));
    false, (fun () -> minimize current magnitude (replace Reduce));
    false, (fun () -> if not reflected then bisect zero !best);
    (* Bind deletion and individual minimization independently bisect.
       The cache hides the second pass until scheduling separates them. *)
    false, (fun () -> if not reflected then bisect zero !best);
    false, (fun () -> by_index !best one;
      ignore (replace Probe (if gt high (neg low) then high else low)));
    true, mutation
  ] in
  (* Successful passes run first next round. A stochastic pass yields
     after its first successful sweep. Cached repeats cannot add calls. *)
  let rec schedule passes =
    let improved, idle = List.partition (fun (stochastic, step) ->
      let before = !best in
      if stochastic then step () else until_stable current step;
      not (equal before !best)) passes in
    if improved <> [] then schedule (improved @ idle)
  in
  schedule passes;
  decode !best
