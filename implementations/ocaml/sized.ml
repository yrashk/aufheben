(* Keep interval and length arithmetic in scalar indices. OCaml strings
   contain UTF-8 bytes, so a supplementary character occupies four bytes. *)
let scalars s =
  let rec loop i acc =
    if i = String.length s then List.rev acc else
    let d = String.get_utf_8_uchar s i in
    if not (Uchar.utf_decode_is_valid d) then invalid_arg "invalid UTF-8";
    loop (i + Uchar.utf_decode_length d) (Uchar.to_int (Uchar.utf_decode_uchar d)::acc)
  in loop 0 []

let combine ranges =
  List.sort compare ranges |> List.fold_left (fun spans (a,b) ->
    match spans with
    | (l,h)::xs when a <= h+1 -> (l,max h b)::xs
    | _ -> (a,b)::spans) [] |> List.rev

let all = [0,0xd7ff;0xe000,0x10ffff]
let alphabet s = combine (List.map (fun n -> n,n) (scalars s))
let filtered codec lo hi include_chars exclude_chars =
  let limit = match codec with
    | "ascii" -> 127
    | "latin-1" | "iso-8859-1" -> 255
    | "utf-8" -> 0x10ffff
    | _ -> invalid_arg "unsupported codec"
  in
  if lo < 0 || hi > 0x10ffff || hi < lo then invalid_arg "invalid character bounds";
  let add = scalars include_chars and exclude = List.sort_uniq compare (scalars exclude_chars) in
  if List.exists (fun v -> v>limit || List.mem v exclude) add then invalid_arg "invalid inclusion";
  let rec split a b = function
    | _ when a>b -> []
    | [] -> [a,b]
    | x::xs when x<a -> split a b xs
    | x::_ when x>b -> [a,b]
    | x::xs when x=a -> split (x+1) b xs
    | x::xs -> (a,x-1)::split (x+1) b xs
  in
  combine (List.map (fun x -> x,x) add @
    List.concat_map (fun (a,b) -> split (max a lo) (min limit (min b hi)) exclude) all)

let length r a b =
  if a=b then a else
  let p = 1. -. 1. /. (2. +. min (float (max a 5)) (float (b-a) /. 2.)) in
  let u = Stream.unit_float r in
  if u=0. then b else min b (a + int_of_float (log u /. log p))

let index r n = Z.to_int (Stream.index r 32 (Z.of_int n))
let pick r xs = xs.(index r (Array.length xs))
let sample rng pool random =
  match rng with
  | None -> pool.(0)
  | Some r ->
    if Stream.unit_float r < min 0.5 (float (Array.length pool) *. 0.01)
    then pick r pool else random r

let binary a b =
  let pool = Array.of_list ([String.make a '\000'] @
    (if a=0 && b>0 then ["\000"] else []) @
    (if a<=1 && b>=1 then ["\255"] else [])) in
  fun rng -> sample rng pool (fun r ->
    String.init (length r a b) (fun _ ->
      Char.chr (Int64.to_int (Int64.shift_right_logical (Stream.word r) 32) land 255)))

let string_init n f =
  let buf = Buffer.create n in
  for _=1 to n do Buffer.add_utf_8_uchar buf (Uchar.of_int (f ())) done;
  Buffer.contents buf

let contains ranges x = List.exists (fun (a,b) -> a<=x && x<=b) ranges
let constants = List.map (fun s -> s,scalars s) String_pool.values

let text ranges a b =
  let below v = List.fold_left (fun n (lo,hi) -> n + max 0 (min v (hi+1) - lo)) 0 ranges in
  let n = below 0x110000 and start = below 48 in
  let stop = min n (below 90+1) in
  let rec at i = function
    | [] -> invalid_arg "invalid scalar index"
    | (lo,hi)::xs -> if i<=hi-lo then lo+i else at (i-(hi-lo+1)) xs
  in
  let rank i =
    let j = if i < stop-start then i+start else if i < stop then stop-1-i else i in
    at j ranges
  in
  let first = rank 0 in
  let repeated k = string_init k (fun () -> first) in
  let fits k = a<=k && k<=b in
  let pool = Array.of_list ([repeated a] @
    (if a=0 && b>0 then [""] else []) @
    List.map repeated (List.filter fits [1;2]) @
    List.filter_map (fun (s,xs) ->
      if fits (List.length xs) && List.for_all (contains ranges) xs then Some s else None) constants)
  in
  fun rng -> sample rng pool (fun r ->
    let subset = Array.init (1+index r (min 10 n)) (fun _ ->
      let i = if n <= 256 then index r n else
        if Stream.unit_float r < 0.2 then 256+index r (n-256) else index r 256
      in rank i) in
    string_init (length r a b) (fun () -> pick r subset))
