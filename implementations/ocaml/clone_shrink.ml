(* Each scope has a separate sequence of choices. Cache completed leaf trials,
   but replay interrupted structural probes even when they repeat. *)
open Z

type mode = Reduce | Probe | Inspect | Continue

let center lo hi = max lo (min zero hi)
let rank x = abs x * ~$2 - if sign x > 0 then one else zero
let direction x = of_int (sign x)
let rec nest depth items =
  if depth=0 then items else nest (Int.pred depth) [Tape.Clone items]

let leaf stream ~depth ~sibling data probe =
  let a,b,_ = data.(0) in
  let pair = Array.length data = 2 in
  let origin = center a b and reflected = sign b < 0 in
  let reflect x = if reflected then neg x else x in
  let restore x = Tape.Number (origin + reflect x) in
  let distance x = reflect (x - origin) in
  let lo,hi = if reflected then zero,distance a else distance a,distance b in
  let upper = Array.map (fun (l,h,_) ->
    if (l,h)=(a,b) then hi
    else if equal a zero && equal l zero then h
    else invalid_arg "incompatible clone pair bounds") data in
  let best = ref (Array.map (fun (_,_,x) -> distance x) data) in
  let checkpoint = ref !best and changed = Array.make (Array.length data) false in
  let seen = Hashtbl.create 64 in
  Hashtbl.add seen !best true;
  let encode xs = List.map restore (Array.to_list xs) in
  let attempt ?(mode=Reduce) xs =
    let valid = Array.for_all2 (fun x top -> geq x lo && leq x top) xs upper in
    let lower = List.compare (fun x y -> compare (rank x) (rank y))
        (Array.to_list xs) (Array.to_list !best) < 0 in
    if not valid || (not lower && mode=Reduce) then false else
    let eligible = lower && mode<>Inspect in
    let fails = match Hashtbl.find_opt seen xs with
      | Some outcome when mode<>Continue -> outcome
      | _ ->
        if mode=Probe then ignore (Stream.spawn stream);
        let failed = probe (encode xs) depth eligible in
        Hashtbl.replace seen xs failed;
        failed in
    if eligible && fails then (
      best := xs;
      Array.iteri (fun i x -> if not (equal x !checkpoint.(i)) then changed.(i) <- true) xs;
      true)
    else false in
  let replace ?(mode=Reduce) i x =
    equal !best.(i) x ||
    let xs = Array.copy !best in
    xs.(i) <- x; attempt ~mode xs in
  let set i x = ignore (replace i x) in
  let paired = min (neg lo) hi in
  let position x = if leq (abs x) paired then rank x else abs x + paired in
  let at j =
    if leq j (paired+paired) then
      if is_odd j then succ (shift_right j 1) else neg (shift_right j 1)
    else if gt hi (neg lo) || equal lo zero then j-paired else paired-j in
  let neighbor i delta anchor =
    let j = position anchor + delta in
    if geq j zero && leq j (upper.(i)-lo) then ignore (replace ~mode:Probe i (at j)) in

  (* A pass sees a stable snapshot of its input. Successful passes run
     first on the next round, preserving their relative order. *)
  let rec stable f =
    let prior = !best in
    f ();
    if prior <> !best then stable f in
  let rec schedule passes =
    let improved,idle = List.partition (fun step ->
      let before = !best in
      step ();
      before <> !best) passes in
    if improved <> [] then schedule (improved @ idle) in
  let offset () =
    if pair && changed.(0) && changed.(1) && not (Array.exists (equal zero) !best) then (
      let base = !best in
      let limit = min (abs base.(0)) (abs base.(1)) in
      let test factor =
        Shrink.search (fun k -> leq k limit &&
          attempt (Array.map (fun x -> factor * (x - direction x * k)) base)) in
      test one;
      if sign lo < 0 then test minus_one;
      Array.fill changed 0 2 false;
      checkpoint := !best) in
  let binary () = stable (fun () ->
    Array.iteri (fun i _ ->
      let lower v =
        let improved = replace i v || (sign v > 0 && replace i (neg v)) in
        if improved then offset ();
        improved in
      Shrink.minimize (fun () -> !best.(i)) lower (replace i)) data) in
  let bisect () = stable (fun () ->
    Array.iteri (fun i _ ->
      let rec between left right =
        if gt (right-left) one then
          let mid = left + shift_right (right-left) 1 in
          if replace i mid then between left mid else between mid right in
      if not reflected then between zero !best.(i)) data) in
  let shorten () =
    Array.iteri (fun i top ->
      neighbor i one !best.(i);
      ignore (replace ~mode:Probe i (at (top-lo)))) upper in
  let mutate () =
    Array.iteri (fun i x ->
      for k=1 to 5 do
        neighbor i (of_int k) x;
        neighbor i (neg (of_int k)) x
      done) !best in
  let remove level () =
    (* Delete the singleton, then try each of the eight chunk widths. *)
    if level>0 then for _=1 to 9 do ignore (probe [] level false) done in
  let scalar () =
    let positive () = if sign !best.(0)<0 then set 0 (neg !best.(0)) in
    let individual () =
      bisect ();
      let x = !best.(0) in
      if sign x<>0 then ignore (replace ~mode:Inspect 0 (x - direction x)) in
    schedule [(fun () -> set 0 zero); remove depth; positive; binary; bisect;
              individual; shorten; mutate] in

  let paired_passes () =
    let try_pair x y = attempt [|x;y|] in
    let test x y = ignore (try_pair x y) in
    let second = upper.(1) in
    let groups () = stable (fun () ->
      if equal !best.(0) !best.(1) && sign !best.(0)<>0 then (
        let group v = try_pair v v in
        ignore (group zero);
        let x = !best.(0) in
        let d = if sign x < 0 then minus_one else one in
        Shrink.search (fun k -> group (d * shift_right (abs x) (to_int k)));
        List.iter (fun step ->
          if sign !best.(0)<>0 then Shrink.search (fun k -> group (!best.(0)-d*k*step)))
          [~$2;one])) in
    let trivial () = stable (fun () -> set 0 zero; set 1 zero) in
    let reorder () =
      let x = !best.(0) and y = !best.(1) in
      if lt (rank y) (rank x) then (
        if leq x second then test y x else
        let continuation () = attempt ~mode:Continue [|y;min one second|] in
        if not (continuation ()) then ignore (continuation ())) in
    let deletions () =
      let cut xs =
        let align x = restore (if gt x hi then min one hi else x) in
        ignore (probe (List.map align xs) depth false) in
      cut []; cut [!best.(1)]; cut [!best.(0)];
      for width=8 downto 1 do cut (if width=1 then [!best.(1)] else []) done in
    let signs () =
      for i=0 to 1 do
        set i zero;
        if sign !best.(i) < 0 then set i (neg !best.(i))
      done in
    let transfer () = stable (fun () ->
      let x = !best.(0) and y = !best.(1) in
      if sign x<>0 && not (try_pair zero (x+y)) then (
        let rec between left right =
          if gt (right-left) one then
            let mid = left + shift_right (right-left) 1 in
            let v = mid * direction x in
            if try_pair v (x+y-v) then between left mid else between mid right in
        between zero (abs x))) in
    let together () =
      let x = !best.(0) and y = !best.(1) in
      Shrink.search (fun k -> leq k (abs x) &&
        try_pair (x - direction x * k) (y - direction x * k)) in
    let bump () =
      let x = !best.(0) and y = !best.(1) in
      let j = position x and limit = second-lo in
      if sign j <> 0 then (
        if sign x < 0 then test (neg x) (neg y);
        let trial v =
          test v y; test v zero;
          if not (List.exists (fun delta ->
            let k = position y + of_int delta in
            leq k limit && try_pair v (at k)) [1;2;4]) then (
            List.iter (fun n ->
              let k = of_int n in
              if leq k limit then (test v (at (pred k)); test v (at k)))
              [1;2;4;8;16;32;64;128];
            test v (at limit)) in
        trial zero;
        if gt j one then trial (at (pred j))) in
    let zeros () = test zero zero; trivial () in
    schedule [groups;trivial;reorder;deletions;zeros;signs;binary;bisect;
              offset;transfer;together;bump;shorten;mutate] in
  let rec visit level =
    if level=depth then (if pair then paired_passes () else scalar ())
    else
      let child = Int.succ level in
      let empty () = ignore (probe [] child false) in
      let descend () = stable (fun () -> visit child) in
      schedule [remove level;empty;descend] in
  visit (if sibling then depth else 0);
  encode !best

let chain stream depth data evaluate =
  let probe items level = evaluate (nest level items) in
  nest depth (leaf stream ~depth ~sibling:false data probe)

let siblings stream data evaluate =
  let best = Array.map (fun (_,_,x) -> Tape.Number x) data in
  let outcomes = Hashtbl.create 64 in
  Hashtbl.add outcomes (Array.copy best) true;
  let child x = Tape.Clone [x] and empty = Tape.Clone [] in
  let records xs = [child xs.(0);child xs.(1)] in
  let structural first =
    let a,b = best.(0),best.(1) in
    let donor = match b with
      | Tape.Number y when first ->
        let lo,hi,_ = data.(0) and l,h,_ = data.(1) in
        if geq y lo && leq y hi then b else
        let d = center lo hi in
        Tape.Number (if equal y (center l h) then d
          else if lt d hi then succ d else max lo (pred d))
      | _ -> b in
    let known = Hashtbl.fold (fun xs _ acc -> acc || xs.(0)=donor) outcomes false in
    let interrupt xs = ignore (evaluate xs false) in
    if not known then for _=1 to 2 do interrupt [child b] done;
    if a=b then interrupt [empty;empty];
    interrupt [empty;empty]; interrupt [empty;child b]; interrupt [child a;empty] in
  let descend () =
    Array.iteri (fun i (lo,hi,_) ->
      let probe items _ eligible =
        let xs = Array.copy best in
        match items with
        | [] ->
          let pair = Array.map child xs in
          pair.(i) <- empty;
          evaluate (Array.to_list pair) false
        | [x] ->
          xs.(i) <- x;
          (match Hashtbl.find_opt outcomes xs with
           | Some result -> result
           | None ->
             let result = evaluate (records xs) eligible in
             Hashtbl.add outcomes xs result;
             result)
        | _ -> assert false in
      let x = match best.(i) with Tape.Number v -> v | _ -> assert false in
      best.(i) <- List.hd (leaf stream ~depth:1 ~sibling:true [|lo,hi,x|] probe)) data in
  structural true;
  let initial = Array.copy best in
  let rec repeat () =
    let previous = Array.copy best in
    descend ();
    if previous<>best then repeat () in
  repeat ();
  if initial<>best then (descend (); structural false);
  records best
