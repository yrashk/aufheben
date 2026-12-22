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

type mode = Reduce | Probe | Inspect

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

(* Fixed pairs carry no list continuation bits. Work on the two raw
   integer choices, including truncated attempts that interrupt the draw. *)
let pair hi initial evaluate =
  let open Z in
  let best = ref initial and checkpoint = ref initial in
  let first = ref false and second = ref false in
  let seen = Hashtbl.create 64 in
  Hashtbl.add seen initial true;
  let attempt mode ((x,y) as candidate) =
    let a,b = !best in
    let better = lt x a || (equal x a && lt y b) in
    if sign x < 0 || sign y < 0 || gt x hi || gt y hi || (not better && mode = Reduce)
    then false else
    let eligible = better && mode <> Inspect in
    let failed = match Hashtbl.find_opt seen candidate with
      | Some result -> result
      | None ->
        let result = evaluate [x;y] eligible in
        Hashtbl.add seen candidate result; result
    in
    if eligible && failed then (
      best := candidate;
      first := !first || not (equal x (fst !checkpoint));
      second := !second || not (equal y (snd !checkpoint));
      true)
    else false
  in
  let get i = if i = 0 then fst !best else snd !best in
  let replace i mode n =
    equal n (get i) ||
    attempt mode (if i = 0 then n,snd !best else fst !best,n)
  in
  let lower () =
    let a,b = !best in
    search (fun k -> leq k (min a b) && attempt Reduce (a-k,b-k))
  in
  let offset () =
    if !first && !second && sign (get 0)>0 && sign (get 1)>0 then (
      lower (); first := false; second := false; checkpoint := !best)
  in
  let rec repeat f =
    let old = !best in
    f ();
    if old <> !best then repeat f
  in
  let duplicates () =
    let a,b = !best in
    if equal a b && sign a > 0 then (
      ignore (attempt Reduce (zero,zero));
      search (fun k ->
        let v = shift_right a (to_int k) in attempt Reduce (v,v));
      List.iter (fun step ->
        search (fun k ->
          let v = get 0 - step*k in attempt Reduce (v,v))) [~$2;one])
  in
  let binary () =
    repeat (fun () ->
      for i = 0 to 1 do
        let magnitude x =
          let ok = replace i Reduce x in
          if ok then offset ();
          ok
        in
        minimize (fun () -> get i) magnitude (replace i Reduce)
      done)
  in
  let rec bisect left right test =
    if gt (right-left) one then
      let mid = shift_right (left+right) 1 in
      if test mid then bisect left mid test else bisect mid right test
  in
  let redistribute () =
    repeat (fun () ->
      let a,b = !best in
      if not (attempt Reduce (zero,a+b)) then
        bisect zero a (fun m -> attempt Reduce (m,b+a-m)));
    lower ();
    let a,b = !best in
    if sign a > 0 then
      List.iter (fun v ->
        ignore (attempt Reduce (v,b));
        if not (List.exists (fun k -> attempt Reduce (v,b+k)) [one;~$2;~$4]) then (
          let rec bump k =
            if leq k (min hi ~$128) then (
              ignore (attempt Reduce (v,pred k));
              ignore (attempt Reduce (v,k));
              bump (k+k))
          in bump one;
          ignore (attempt Reduce (v,hi)))) [zero;pred a]
  in
  for i = 0 to 1 do
    if leq (get i) ~$10 then ignore (replace i Inspect zero)
  done;
  ignore (attempt Reduce (zero,zero));
  let rec sweep early =
    let original = !best in
    if early then binary ();
    repeat duplicates;
    let zeros () = for i = 0 to 1 do ignore (replace i Reduce zero) done in
    zeros ();
    let a,b = !best in
    if attempt Reduce (b,a) then zeros ();
    let tail = get 1 in
    if not (Hashtbl.to_seq_keys seen |> Seq.exists (fun (x,_) -> equal x tail)) then (
      for _ = 1 to 2 do ignore (evaluate [tail] false) done);
    let before = !best in
    if not early then binary ();
    let promote = before <> !best in
    for i = 0 to 1 do bisect zero (get i) (replace i Reduce) done;
    offset ();
    redistribute ();
    for i = 0 to 1 do
      ignore (replace i Probe (succ (get i)));
      ignore (replace i Probe hi)
    done;
    for i = 0 to 1 do
      let anchor = get i in
      for d = 1 to 5 do
        ignore (replace i Probe (anchor + of_int d));
        ignore (replace i Probe (anchor - of_int d))
      done
    done;
    if original <> !best then sweep promote
  in
  sweep false;
  !best
