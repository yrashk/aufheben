(* One count followed by that many bounded integers. Every proposed tape
   is evaluated by the property, including incomplete continuations. *)
let bound hi sized n = if sized then hi / max 1 n else hi
let zeros n = n :: List.init n (fun _ -> 0)
let set xs i v = List.mapi (fun j x -> if i=j then v else x) xs
let replace x y = List.map (fun v -> if v=x then y else v)

(* Groups are visited in first-occurrence order, including the count. *)
let duplicates xs =
  let rec loop seen = function
    | [] -> []
    | x :: rest when x=0 || List.mem x seen -> loop seen rest
    | x :: rest ->
      let tail = loop (x::seen) rest in
      if List.mem x rest then x::tail else tail
  in loop [] xs

let reduce root hi sized initial evaluate =
  let n = List.hd initial in
  let limit = bound hi sized in
  let seen = Hashtbl.create 128 in
  Hashtbl.add seen initial ();
  let probe ?(extra=0) ?(eligible=false) prefix =
    let xs = if extra=0 then prefix else
      (* A continuation takes a new child even for a complete prefix. *)
      let child = Stream.spawn root in
      let count = List.hd prefix in
      let upper = Z.of_int (limit count) in
      let need = count + 1 - List.length prefix in
      prefix @ List.init (min extra need)
        (fun _ -> Z.to_int (Stream.integer child Z.zero upper))
    in
    Hashtbl.replace seen xs ();
    evaluate xs eligible
  in
  let inspect ?extra xs = ignore (probe ?extra xs) in
  let attempt ?(extra=0) ?(eligible=false) xs =
    if not (Hashtbl.mem seen xs) then (
      let failed = probe ~extra ~eligible xs in
      if eligible && not failed then invalid_arg "expected count-only predicate")
  in
  let empty () =
    if n > 10 then (
      (* Large counts miss the coarse zero pass. Probe small elements and
         reduce duplicate groups before replacing the count. *)
      List.iteri (fun i x ->
        if x > 0 && x <= 10 then inspect (set initial i 0)) initial;
      let rec lower best = function
        | x::rest when x<>n ->
          let next = replace x 0 best in
          attempt ~eligible:true next;
          lower next rest
        | _ -> ()
      in
      lower initial (duplicates initial);
      attempt ~eligible:true [0]);
    for _ = 1 to (if n>10 then 2 else 1) do
      if hi>0 then inspect ~extra:16 [1];
      if hi>1 then inspect ~extra:16 [hi];
      for _ = 1 to 6 do
        for k = 2 to min hi 6 - 1 do
          if k<>n then inspect [k]
        done
      done
    done;
    [0]
  in
  let many m upper best =
    let rec lower best =
      let next = List.fold_left (fun tape x ->
        if x=m then List.iter (fun k ->
          attempt (replace m k (List.take (k+1) tape))) [m/2;m-2;m-1];
        if List.mem x (duplicates (List.tl tape)) then (
          let reduced = m :: replace x 0 (List.tl tape) in
          attempt ~eligible:true reduced;
          reduced)
        else tape
      ) best (duplicates best) in
      if best=next then best else lower next
    in
    let current = ref (lower best) in
    for i=1 to m do
      current := set !current i 0;
      attempt ~eligible:true !current
    done;
    (* A longer tape with a known prefix predicts the overrun. *)
    for i=max 1 (m-8) to m-1 do
      let prefix = List.take (i+1) (zeros (m-1)) in
      if not (Hashtbl.to_seq_keys seen |> Seq.exists (fun xs -> List.take (i+1) xs = prefix))
      then attempt prefix
    done;
    let rec highest bit = if 2*bit>m then bit else highest (2*bit) in
    List.iter (fun k -> if k>0 then attempt (zeros k))
      [1;m-highest 1;m/2;m/3;m/5;m/7;m/10;m-2;m-1];
    (* Binary suffix deletion, then redistribute the count. *)
    for i=0 to min 8 m - 1 do
      let rec search k =
        if k<m then (
          if i=0 then attempt (zeros k)
          else if i<=k && m-k<=upper then attempt (set (zeros k) i (m-k));
          search (max (k+1) ((m+k)/2)))
      in search (m/2)
    done;
    for i=1 to min m 4 - 1 do
      List.iter (fun x -> if x<=upper then attempt (set (zeros (m-1)) i x))
        [2;4;3;7;8;upper]
    done
  in
  let sweep m upper changed base =
    let start = if base = [1;1] then 2 else 1 in
    for _ = 1 to (if changed then 2 else 1) do
      if m<hi then inspect ~extra:16 (set base 0 (m+1));
      if m+1<hi then inspect ~extra:16 (set base 0 hi);
      for i=1 to m do
        List.iter (fun x -> attempt ~extra:16 (set base i x)) [min start upper;upper]
      done;
      for _ = 1 to 6 do
        for d=1 to 5 do
          let k = m+d in
          if k<=hi then (
            if d<>1 && k<>hi && (k<>n || changed) then inspect (set base 0 k);
            if limit k<>upper then
              for _ = 1 to 5 do inspect ~extra:m [k] done);
          if m>=3 && m>d then attempt (zeros (m-d))
        done;
        for i=1 to m do
          for x=start to min (start+4) upper do attempt (set base i x) done
        done
      done
    done;
    base
  in
  if n=0 || n>10 || probe [0] then empty () else (
    if hi>10 then invalid_arg "unsupported positive count reduction";
    (* The first failing prefix determines the minimum. A shorter passing
       or rejected prefix gets three retries with independent suffixes. *)
    let rec find m =
      let best = m :: List.take m (List.tl initial) in
      if m=n || probe ~eligible:true best then m,best else (
        for _ = 1 to 3 do inspect ~extra:16 [m] done;
        find (m+1))
    in
    let m,best = find 1 in
    let upper = limit m in
    let base =
      match best with
      | [1;x] when x > 0 ->
          if probe [1;0] then zeros m else (
            if x <> n && x > 1 then (inspect [x]; inspect [x]);
            if x > 1 then attempt ~eligible:true [1;1];
            [1;1])
      | _ -> for i=1 to m do attempt (set best i 0) done; zeros m in
    (match best with
     | [2;a;b] ->
       if a=2 then attempt [1;1];
       if a<>0 && b<>0 then attempt ~eligible:true (zeros 2);
       List.iter (fun x -> if x<=upper then attempt [1;x]) [0;1;2;4;3;7;8;upper]
     | _ when m>=3 -> many m upper best
     | _ -> ());
    sweep m upper (base <> best) base)
