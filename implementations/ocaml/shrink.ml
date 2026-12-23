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
      let eligible = lower && mode <> Inspect in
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
    false, (fun () ->
      let before = !best in
      if not reflected then bisect zero !best;
      if equal before !best then ignore (replace Inspect (!best - of_int (sign !best))));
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
  let improvements = ref 0 in
  let best = ref initial and checkpoint = ref initial in
  let first = ref false and second = ref false in
  let seen = Hashtbl.create 64 in
  Hashtbl.add seen initial true;
  let attempt mode ((x,y) as candidate) =
    let a,b = !best in
    let better = lt x a || (equal x a && lt y b) in
    if !improvements >= 500 || sign x < 0 || sign y < 0 || gt x hi || gt y hi || (not better && mode = Reduce)
    then false else
    let eligible = better && mode <> Inspect in
    let failed = match Hashtbl.find_opt seen candidate with
      | Some result -> result
      | None ->
        let result = evaluate [x;y] eligible in
        Hashtbl.add seen candidate result; result
    in
    if eligible && failed then (
      incr improvements;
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
    if !improvements < 500 && not (Hashtbl.to_seq_keys seen |> Seq.exists (fun (x,_) -> equal x tail)) then (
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

(* Bounded nonnegative integer lists. Span operations see whole elements,
   whereas chunk deletion and zeroing operate on the alternating tape. *)
let list root minimum maximum q grouped hi initial evaluate =
  let open Tape in
  let tape xs = List.fold_right (fun x tail -> Flag true :: Number x :: tail)
    xs [Flag false] in
  let best = ref initial and checkpoint = ref initial and changed = ref [] in
  let seen = Hashtbl.create 64 in
  Hashtbl.add seen initial true;
  let size () = List.length !best and get i = List.nth !best i in
  let attempt ?(mode=Reduce) ?(extend=false) xs =
    let n = List.length xs in
    if n < minimum then false else
    let better = n < size () || (n = size () && List.compare Z.compare xs !best < 0) in
    if not better && mode = Reduce && not extend then false else
    let eligible = better && mode <> Inspect in
    let failed = match Hashtbl.find_opt seen xs with
      | Some result when not extend -> result
      | _ ->
        if mode = Probe then ignore (Stream.spawn root);
        let result = evaluate (tape xs) eligible in
        Hashtbl.replace seen xs result; result
    in
    if eligible && failed then (
      best := xs;
      if n <> List.length !checkpoint then changed := []
      else List.iteri (fun i x ->
        if not (Z.equal x (List.nth !checkpoint i)) && not (List.mem i !changed)
        then changed := i :: !changed) xs;
      true)
    else false
  in
  let try_list xs = ignore (attempt xs) in
  let set xs i x = List.mapi (fun j y -> if i=j then x else y) xs in
  let replace i mode x = Z.equal x (get i) ||
    (Z.sign x >= 0 && Z.leq x hi && attempt ~mode (set !best i x)) in
  let rec repeat f =
    let old = !best in f (); if old <> !best then repeat f
  in
  let offset () =
    let active = List.filter (fun i -> Z.sign (get i) > 0) !changed in
    if List.length active > 1 then (
      let base = !best in
      let bound = List.fold_left Z.min hi (List.map get active) in
      search (fun k -> Z.leq k bound && attempt (List.mapi (fun i x ->
        if List.mem i active then Z.sub x k else x) base));
      changed := []; checkpoint := !best)
  in
  let binary () =
    repeat (fun () ->
      for i = 0 to size () - 1 do
        let lower x =
          let ok = replace i Reduce x in
          if ok then offset (); ok
        in minimize (fun () -> get i) lower (replace i Reduce)
      done)
  in
  let cut xs i k = List.take i xs @ List.drop (i+k) xs in
  let partials = Hashtbl.create 16 in
  let interrupt prefix =
    let n = List.length prefix in
    let matches xs = List.take n (tape xs) = prefix in
    let longer path = List.length path > n && List.take n path = prefix in
    if not (Seq.exists matches (Hashtbl.to_seq_keys seen) ||
            Seq.exists longer (Hashtbl.to_seq_keys partials)) then (
      Hashtbl.replace partials prefix ();
      ignore (evaluate prefix false))
  in
  let delete () =
    let spans = if grouped then 2 else 1 in
    repeat (fun () ->
      let cursor = ref 0 and previous = ref (-1) in
      while !cursor < spans * size () do
        let i = !cursor / spans in
        let xs = cut !best i 1 in
        if size () > minimum then try_list xs
        else if !previous <> i then (
          previous := i;
          interrupt (set (tape xs) (2 * List.length xs) (Flag true)));
        incr cursor
      done)
  in
  let group indices =
    let lower x = Z.sign x >= 0 &&
      attempt (List.mapi (fun i v -> if List.mem i indices then x else v) !best) in
    ignore (lower Z.zero);
    let first () = get (List.hd indices) in
    let v = first () in
    search (fun k -> lower (Z.shift_right v (Z.to_int k)));
    List.iter (fun step -> search (fun k -> lower Z.(first () - k*step))) [Z.of_int 2;Z.one]
  in
  let duplicates () =
    if size () > 1 then (
      try_list [];
      repeat (fun () ->
        let old = !best in
        List.iteri (fun i v ->
          if Z.sign v > 0 && not (List.mem v (List.take i old)) then (
            let places = List.filter (fun j -> List.nth old j = v)
              (List.init (size ()) Fun.id) in
            let n = List.length places in
            if n > 1 then group places;
            if n >= 3 && n <= 8 then List.iter (fun skip ->
              if List.for_all (fun j -> get j = v) places then
                group (List.filter ((<>) skip) places)) places)) old))
  in
  let raw ts =
    let rec read acc rest = match rest with
      | x::_ when Z.equal x Z.zero && List.length acc >= minimum -> try_list (List.rev acc)
      | _::x::tail -> read (x::acc) tail
      | partial ->
        let prefix = List.take (List.length ts - List.length partial) (tape (List.rev acc))
          @ (if partial = [] then [] else [Flag true]) in
        interrupt prefix
    in read [] ts
  in
  let slots xs = List.map (function Flag true -> Z.one | Flag false -> Z.zero
    | Number x -> x | Clone _ | Float _ | Bytes _ | Text _ | Non_scalar_text _ -> invalid_arg "unexpected nonnumeric list choice") (tape xs) in
  (* Match adjacent occurrences by typed value first. A candidate cut
     also requires the forced markers to agree. Deduplicate intervals,
     since different intervals can yield identical interruptions. *)
  let repeat_cuts typed =
    let n = Array.length typed in
    let forced i = i mod 2 = 0 && (i/2 < minimum || i/2 = maximum) in
    let cuts = ref [] in
    for k = 4 downto 1 do
      let last = Hashtbl.create n in
      for i = 0 to n-k do
        let window = Array.sub typed i k in
        let previous = Hashtbl.find_opt last window in
        Hashtbl.replace last window i;
        match previous with
        | Some j when i-j >= 2 ->
          let rec same d = d = k ||
            (forced (i+d) = forced (j+d) && same (d+1)) in
          if same 0 then cuts := (j,i) :: !cuts
        | _ -> ()
      done
    done;
    List.sort_uniq (fun a b -> compare b a) !cuts |> List.iter (fun (j,i) ->
      let current = slots !best in
      if i <= List.length current then raw (cut current j (i-j)))
  in
  let chunks () =
    let typed = Array.of_list (tape !best) in
    let ts = slots !best in
    let n = List.length ts in
    for k = min 5 (n-1) downto 1 do
      for i = 0 to n-k do raw (cut ts i k) done
    done;
    for k = min 8 (n-1) downto 1 do
      for i = n-k-1 downto 0 do
        let xs = cut ts i k in
        raw xs;
        if i > 0 then (
          let x = List.nth ts (i-1) in
          if Z.sign x > 0 then raw (set xs (i-1) (Z.pred x)))
      done
    done;
    repeat_cuts typed;
    let ts = slots !best in
    let n = List.length ts in
    let rec clear k i =
      if k > 0 then
        if i+k > n then clear (k/2) 0
        else if Z.sign (List.nth ts i) = 0 then clear k (i+1)
        else (
          let forced = List.exists (fun j -> i <= 2*j && 2*j < i+k)
            (List.init minimum Fun.id) || (i+k = n && size () = maximum) in
          if not forced then
            raw (List.mapi (fun j x -> if i <= j && j < i+k then Z.zero else x) ts);
          clear k (i+k))
    in clear n 0
  in
  let rec bisect a b lower =
    if Z.gt (Z.sub b a) Z.one then
      let m = Z.shift_right (Z.add a b) 1 in
      if lower m then bisect a m lower else bisect m b lower
  in
  let two i x j y =
    Z.leq y hi && attempt (set (set !best i x) j y)
  in
  let targets x =
    if Z.gt x Z.one then [Z.zero;Z.pred x] else [Z.zero]
  in
  let partial xs =
    let n = List.length xs in
    if n < maximum then (
      let tape = set (slots xs) (2*n) Z.one in
      for _ = 1 to 3 do raw tape done)
  in
  let coordinated n =
    let exception Shortened in
    let truncate xs = if attempt xs && size () < n then raise Shortened in
    let lower i f = let x = get i in if Z.sign x > 0 then List.iter f (targets x) in
    try
      for i = 0 to n-1 do
        for j = i+1 to min (n-1) (i+3) do
          let a = get i and b = get j in
          search (fun k -> Z.leq k (Z.min a b) && two i (Z.sub a k) j (Z.sub b k))
        done
      done;
      if n < maximum then truncate (List.take (n-1) !best);
      for i = 0 to n-1 do
        truncate (List.take i !best);
        lower i (fun x ->
          ignore (replace i Reduce x);
          let prefix = List.take i !best @ [x] in
          truncate prefix;
          if i = n-1 then partial prefix)
      done;
      (* A continuation flag separates two consecutive integer choices. *)
      for i = 0 to n-2 do
        let b = get (i+1) in
        lower i (fun x ->
          let bump = two i x (i+1) in
          if not (List.exists (fun k -> bump (Z.add b (Z.of_int k))) [1;2;4]) then (
            let rec powers k =
              if Z.leq k (Z.min hi (Z.of_int 128)) then (
                ignore (bump (Z.pred k));
                ignore (bump k);
                powers (Z.add k k))
            in
            powers Z.one;
            ignore (bump hi)))
      done;
      for i = 0 to n-3 do
        lower i (fun x -> truncate (List.take i !best @ [x;get (i+1)]))
      done;
      if n < maximum then
        List.iter (fun x -> partial (set !best (n-2) x)) (targets (get (n-2)))
    with Shortened -> ()
  in
  let transfer_values () =
    let n = size () in
    repeat (fun () ->
      (* Exhaust wider gaps before revisiting adjacent values. *)
      for gap = 1 to min 7 (n-1) do
        for i = n-gap-1 downto 0 do
          let j = i+gap in
          let total = Z.add (get i) (get j) in
          let transfer x = two i x j (Z.sub total x) in
          if not (transfer Z.zero) then bisect Z.zero (get i) transfer
        done
      done)
  in
  let lower_together () =
    let n = size () in
    if n = 0 then ()
    else if n > 1 && Z.gt (List.fold_left Z.add Z.zero !best) hi then coordinated n
    else (
      if n > 1 && n < maximum then try_list (List.take (n-1) !best);
      for k = 1 to size () - 1 do try_list (List.take k !best) done;
      let last = size () - 1 in
      List.iter (fun x ->
        let lowered = set !best last x in
        try_list lowered;
        partial lowered) (targets (get last)))
  in
  let simplify () =
    if minimum > 0 then try_list (List.init minimum (fun _ -> Z.zero));
    repeat (fun () ->
      for i = 0 to size () - 1 do ignore (replace i Reduce Z.zero) done)
  in
  let reorder () = if size () > 1 then try_list (List.sort Z.compare !best) in
  let delete_blocks () = if size () > 1 then chunks () in
  let bisect_values () =
    repeat (fun () ->
      for i = 0 to size () - 1 do bisect Z.zero (get i) (replace i Reduce) done)
  in
  let probe () =
    for i = 0 to size () - 1 do
      ignore (replace i Probe (Z.succ (get i)));
      ignore (replace i Probe hi)
    done;
    if size () > 0 && size () < maximum then (
      let r = Stream.spawn root in
      let rec extend acc n =
        let acc = Stream.integer r Z.zero hi :: acc in
        if n+1 = maximum || not (Stream.coin r q) then
          ignore (attempt ~extend:true (List.rev acc))
        else if n+1 = size () + 8 then (
          let prefix = set (tape (List.rev acc)) (2*(n+1)) (Flag true) in
          ignore (evaluate prefix false))
        else extend acc (n+1)
      in extend (List.rev !best) (size ()));
    for i = 0 to size () - 1 do
      for d = 1 to 5 do
        ignore (replace i Inspect (Z.add (get i) (Z.of_int d)));
        ignore (replace i Inspect (Z.sub (get i) (Z.of_int d)))
      done
    done
  in
  (* Prioritize deletions, then value improvements, preserving the
     preceding sweep's order among passes with equal progress. *)
  let rec sweep passes =
    let original = !best in
    let scored = List.map (fun pass ->
      let old = !best in
      pass ();
      (if size () < List.length old then -1 else Bool.to_int (old = !best)), pass)
      passes in
    if original <> !best then
      sweep (List.map snd (List.stable_sort (fun (a,_) (b,_) -> compare a b) scored))
  in
  for i = 0 to size () - 1 do
    if Z.leq (get i) (Z.of_int 10) then ignore (replace i Inspect Z.zero)
  done;
  sweep [delete; duplicates; simplify; reorder; delete_blocks; binary;
         bisect_values; offset; transfer_values; lower_together; probe];
  tape !best
