(* Single-block V1 bodies following miniz_oxide 0.8.9 and RFC 1951.
   See LICENSE.miniz. *)
let lengths = [|3;4;5;6;7;8;9;10;11;13;15;17;19;23;27;31;35;43;51;59;67;83;99;115;131;163;195;227;258|]
let distances = [|1;2;3;4;5;7;9;13;17;25;33;49;65;97;129;193;257;385;513;769;1025;1537;2049;3073;4097;6145|]
let order = [|16;17;18;0;8;7;9;6;10;5;11;4;12;3;13;2;14;1;15|]
let slot a x =
  let rec loop i = if a.(i) <= x then i else loop (i-1) in
  loop (Array.length a - 1)

let widths ?(limit=15) minimum symbols =
  let size = max minimum (1 + List.fold_left max 0 symbols) in
  let counts = Array.make size 0 and sizes = Array.make size 0 in
  List.iter (fun i -> counts.(i) <- counts.(i)+1) symbols;
  let queue = ref [] in
  Array.iteri (fun i n -> if n>0 then queue := (n,i,[i]) :: !queue) counts;
  let rec merge serial q =
    match List.sort compare q with
    | [_,_,[i]] -> sizes.(i) <- 1
    | (a,_,x)::(b,_,y)::rest ->
      let leaves = x@y in
      List.iter (fun i -> sizes.(i) <- sizes.(i)+1) leaves;
      merge (serial+1) ((a+b,serial,leaves)::rest)
    | _ -> ()
  in
  merge size !queue;
  if Array.exists (fun w -> w > limit) sizes then begin
    (* At depth limit a split preserves occupied space. Dropping one
       deepest code per split restores the budget without losing a leaf. *)
    let bins = Array.make (limit+1) 0 and occupied = ref 0 in
    Array.iter (fun w -> if w > 0 then begin
      let k = min limit w in
      bins.(k) <- bins.(k)+1;
      occupied := !occupied + (1 lsl (limit-k))
    end) sizes;
    for _ = 1 to !occupied - (1 lsl limit) do
      let k = ref (limit-1) in
      while bins.(!k)=0 do decr k done;
      bins.(limit) <- bins.(limit)-1;
      bins.(!k) <- bins.(!k)-1;
      bins.(!k+1) <- bins.(!k+1)+2
    done;
    let w = ref limit in
    List.iter (fun (_,i,_) ->
      while bins.(!w)=0 do decr w done;
      sizes.(i) <- !w;
      bins.(!w) <- bins.(!w)-1
    ) (List.sort compare !queue)
  end;
  sizes

let codes sizes =
  let next = ref 0 and table = Array.make (Array.length sizes) 0 in
  for width = 1 to Array.fold_left max 0 sizes do
    next := !next lsl 1;
    Array.iteri (fun i w ->
      if w=width then (
        for j=0 to w-1 do
          table.(i) <- 2*table.(i) + ((!next lsr j) land 1)
        done;
        incr next)) sizes
  done;
  table

let runs sizes =
  let rec copies w n =
    if n<3 then List.init n (fun _ -> w,0,0)
    else if w>0 then let k=min 6 n in (16,k-3,2) :: copies w (n-k)
    else if n<=10 then [17,n-3,3]
    else let k=min 138 n in (18,k-11,7) :: copies w (n-k)
  in
  let rec loop i =
    if i=Array.length sizes then [] else
    let w=sizes.(i) and j=ref (i+1) in
    while !j<Array.length sizes && sizes.(!j)=w do incr j done;
    let group = if w=0 then copies w (!j-i) else (w,0,0)::copies w (!j-i-1) in
    group @ loop !j
  in loop 0

let tokens data =
  let size = String.length data in
  let prior = Array.make size 0 and heads = Hashtbl.create size in
  let byte i = Char.code data.[i] in
  for i=1 to size-3 do
    let key = ((byte i lsl 10) lxor (byte (i+1) lsl 5) lxor byte (i+2)) land 32767 in
    prior.(i) <- Option.value (Hashtbl.find_opt heads key) ~default:0;
    Hashtbl.replace heads key i
  done;
  let longest i minimum =
    let limit = min 258 (size-i) in
    (* A suffix hit consumes the rest of the three-probe group. *)
    let rec search groups probes j best dist =
      if best >= limit || groups = 0 then best,dist else
      let j = prior.(j) in
      if j=0 then best,dist
      else if data.[i+best-1]=data.[j+best-1] && data.[i+best]=data.[j+best] then (
        let n = ref 0 in
        while !n<limit && data.[i+ !n]=data.[j+ !n] do incr n done;
        if !n>best then search (groups-1) 3 j !n (i-j)
        else search (groups-1) 3 j best dist)
      else if probes=1 then search (groups-1) 3 j best dist
      else search groups (probes-1) j best dist
    in search (if minimum<32 then 43 else 11) 3 i minimum 0
  in
  let rec loop i =
    if i=size then [256,0,0] else emit i (longest i 2)
  and emit i (n,d) =
    if d=0 then (byte i,0,0)::loop (i+1) else
    let next = if n<128 then longest (i+1) n else n,0 in
    if snd next>0 then (byte i,0,0)::emit (i+1) next
    else (257+slot lengths n,n,d)::loop (i+n)
  in loop 0

let pack data =
  if String.length data>8192 then None else
  begin
    let out=Buffer.create 128 and pending=ref 0 and used=ref 0 in
    Buffer.add_string out "\x78\x9c";
    let emit x w =
      pending := !pending lor (x lsl !used);
      used := !used+w;
      while !used>=8 do
        Buffer.add_uint8 out (!pending land 255);
        pending := !pending lsr 8;
        used := !used-8
      done
    in
    let items=tokens data in
    let symbols xs = List.map (fun (v,_,_) -> v) xs in
    let lit,dist =
      if String.length data<48 then (
        emit 3 3;
        Array.init 288 (fun i -> if i<144 then 8 else if i<256 then 9 else if i<280 then 7 else 8),
        Array.make 32 5)
      else (
        let l=widths 257 (symbols items) in
        let d=widths 1 (List.filter_map (fun (_,_,x) -> if x=0 then None else Some (slot distances x)) items) in
        let packed=runs (Array.append l d) in
        let sizes=widths ~limit:7 19 (symbols packed) in
        let table=codes sizes and count=ref 4 in
        Array.iteri (fun i v -> if sizes.(v)>0 then count:=max !count (i+1)) order;
        emit 5 3;
        emit (Array.length l-257) 5;
        emit (Array.length d-1) 5;
        emit (!count-4) 4;
        for i=0 to !count-1 do emit sizes.(order.(i)) 3 done;
        List.iter (fun (v,x,w) -> emit table.(v) sizes.(v); emit x w) packed;
        l,d)
    in
    let lc=codes lit and dc=codes dist in
    List.iter (fun (v,n,d) ->
      emit lc.(v) lit.(v);
      if d>0 then (
        let i=v-257 and j=slot distances d in
        emit (n-lengths.(i)) (if i=28 then 0 else max 0 (i/4-1));
        emit dc.(j) dist.(j);
        emit (d-distances.(j)) (max 0 (j/2-1)))) items;
    if !used>0 then Buffer.add_uint8 out !pending;
    let a=ref 1 and b=ref 0 in
    String.iter (fun x -> a:=(!a+Char.code x) mod 65521; b:=(!b+ !a) mod 65521) data;
    Buffer.add_uint16_be out !b;
    Buffer.add_uint16_be out !a;
    Some (Buffer.contents out)
  end
