module Settings = struct
  type t = { test_cases : int; seed : int64; suppress_filter : bool }

  let with_seed64 ?(test_cases=100) ?(suppress_filter=false) seed =
    if test_cases <= 0 then invalid_arg "nonpositive budget";
    {test_cases; seed; suppress_filter}

  let create ?test_cases ?seed () =
    let seed = match seed with
      | Some n -> Int64.of_int n
      | None -> Random.State.bits64 (Random.State.make_self_init ())
    in with_seed64 ?test_cases seed
end

type phase = Generate | Unreported | Shrink | Final
type choice = Continuation of float * bool * bool | Boolean of float * bool | Integer of Z.t * Z.t * Z.t
  | Clone of test_case
  | Float of float * float * float * bool * bool * float
  | Bytes of int * int * string
  | Text of int * int * (int * int) list * string
and test_case = {
  phase : phase;
  eligible : bool;
  rng : Stream.t option;
  mutable tape : Tape.value list option;
  mutable nodes : choice list;
  mutable spans : (string * int * int ref) list;
  mutable position : int;
  mutable counted : (int * bool) option;
  mutable collection : (int * int * float * bool) option;
  depth : int;
  closed : bool ref;
}
type printable
type ('a,'p) generator = test_case -> 'a
exception Unstable_failure
exception Usage_error of string
exception Interrupted
exception Reject
exception Unsatisfiable
exception Filter_too_much
exception Did_not_reproduce

let phase tc = tc.phase
let eligible tc = tc.eligible
let choices tc = List.rev tc.nodes
let rec values tc =
  List.rev_map (function
    | Continuation (_,v,_) | Boolean (_,v) -> Tape.Flag v
    | Clone child -> Tape.Clone (values child)
    | Float (_,_,_,_,_,x) -> Tape.Float (Int64.bits_of_float x)
    | Bytes (_,_,s) -> Tape.Bytes s
    | Text (_,_,_,s) -> Tape.Text s
    | Integer (_,_,v) -> Tape.Number v) tc.nodes
let failure_blob tc = Tape.encode (values tc)

let ensure_open tc = if !(tc.closed) then invalid_arg "closed test case"
let next tc =
  ensure_open tc;
  match tc.tape with
  | None -> None
  | Some [] when tc.phase = Generate -> None
  | Some [] -> raise Did_not_reproduce
  | Some (x::xs) -> tc.tape <- Some xs; Some x

let clone tc =
  if tc.depth >= 100 then raise (Usage_error "clone depth");
  let tape = match next tc with
    | None -> None
    | Some (Tape.Clone records) -> Some records
    | Some _ -> raise Did_not_reproduce in
  let child = {tc with depth=tc.depth+1; tape; rng=Option.map Stream.child tc.rng;
               nodes=[]; spans=[]; position=0; collection=None; counted=None} in
  tc.nodes <- Clone child :: tc.nodes;
  tc.position <- tc.position+1;
  child

let spans tc = List.rev_map (fun (label,a,b) -> label,a,!b) tc.spans

(* Keep generator and primitive spans in encounter order. Empty spans can
   be selected but cannot contribute a choice to a mutation. *)
let span tc label f =
  let stop = ref tc.position in
  tc.spans <- (label,tc.position,stop) :: tc.spans;
  Fun.protect ~finally:(fun () -> stop := tc.position) f

let mark ?(empty=false) tc label =
  let stop = if empty then tc.position else tc.position + 1 in
  tc.spans <- (label,tc.position,ref stop) :: tc.spans

let mutation_groups tc =
  let positions = Hashtbl.create 8 and labels = ref [] in
  List.iter (fun (label,i,stop) ->
    let previous = match Hashtbl.find_opt positions label with
      | Some xs -> xs
      | None -> labels := label :: !labels; []
    in
    Hashtbl.replace positions label ((i,!stop)::previous)
  ) (List.rev tc.spans);
  List.rev !labels |> List.filter_map (fun label ->
    match List.sort_uniq compare (Hashtbl.find positions label) with
    | _::_::_ as xs -> Some (Array.of_list xs)
    | _ -> None) |> Array.of_list

let compatible a b = match a,b with
  | Integer (lo,hi,_), Integer (l,h,_) -> Z.equal lo l && Z.equal hi h
  | (Boolean (p,_) | Continuation (p,_,_)),
    (Boolean (q,_) | Continuation (q,_,_)) -> p=q
  | _ -> false

module Generators = struct
  let composite draw tc = ensure_open tc; draw tc
  (* A forced choice owns its position even if replay has no value
     there. The decision is supplied by the generator. *)
  let consume_forced tc =
    ensure_open tc;
    match tc.tape with Some (_::xs) -> tc.tape <- Some xs | _ -> ()

  let flag ?(labeled=false) p =
    fun tc ->
      if not (p >= 0. && p <= 1.) then raise (Usage_error "requires a probability in [0.0, 1.0]");
      if tc.depth > 0 && tc.tape = Some [] && tc.phase <> Generate then (
        if labeled then mark ~empty:true tc "boolean";
        mark ~empty:true tc "bool");
      let v = if not labeled && p = 0. then (consume_forced tc; false) else match next tc with
        | Some (Tape.Flag b) when (p > 0. && p < 1.) || b = (p = 1.) -> b
        | Some _ when tc.phase = Generate -> p > 0.
        | Some _ -> raise Did_not_reproduce
        | None -> p = 1. || (p > 0. && Option.fold ~none:false ~some:(fun r -> Stream.boolean r p) tc.rng)
      in
      if labeled then mark tc "boolean";
      mark tc "bool";
      tc.position <- tc.position + 1;
      tc.nodes <- Boolean (p,v) :: tc.nodes; v

  let booleans ?(p=0.5) () = flag ~labeled:true p

  (* The target is uniformly sampled with a 64-bit word. Ordinary integer
     generators use edge-biased sampling and have an extra generator span. *)
  let tree_target tc limit =
    let lo = Z.of_int 2 and hi = Z.of_int limit in
    let x = match next tc with
      | Some (Tape.Number x) when Z.leq lo x && Z.leq x hi -> x
      | Some _ when tc.phase = Generate -> Z.min hi (Z.of_int 3)
      | Some _ -> raise Did_not_reproduce
      | None -> match tc.rng with
        | None -> lo
        | Some rng -> Z.add lo (Stream.index rng 64 (Z.pred hi))
    in
    mark tc "int";
    tc.position <- tc.position + 1;
    tc.nodes <- Integer (lo,hi,x) :: tc.nodes;
    Z.to_int x

  (* A completed attempt ends with a recorded decision, without a new
     random draw. A replayed flag takes precedence over recomputation. *)
  let tree_retry tc forced proposed =
    let x = if forced then (consume_forced tc; false) else match next tc with
      | Some (Tape.Flag b) -> b
      | Some _ when tc.phase = Generate -> not forced
      | Some _ -> raise Did_not_reproduce
      | None -> not forced && Option.is_some tc.rng && proposed
    in
    mark tc "bool";
    tc.position <- tc.position + 1;
    tc.nodes <- Continuation (0.5,x,forced) :: tc.nodes;
    x

  let binary_tree ~max_depth ~max_leaves ~leaf ~branch =
    if max_depth < 0 || max_leaves < 1 then raise (Usage_error "invalid tree budget");
    (* Keep the target and all attempts in one root span. Only child
       draws open nested tree spans, including on abandoned branches. *)
    fun tc -> span tc "tree" (fun () ->
      let exception Overflow in
      let target = if max_leaves >= 2 && flag 0.75 tc then tree_target tc max_leaves else 1 in
      let rec attempt i reprices =
        if i >= 9 then raise Interrupted;
        let goal = float_of_int (max 1 (target lsr i)) in
        let tail = 1. /. float_of_int (3 + 2*i) in
        (* For a pair, one additional level gives (1-p) + p*2*leaves.
           Interpolate the last level to reach the requested expectation. *)
        let grow = 0.95 in
        let rec profile n low =
          let high = (1. -. grow) +. grow *. 2. *. low in
          if high < goal && n < max_depth then profile (n+1) high
          else if high <= goal then n,grow
          else if low >= goal then n,tail
          else n,tail +. (grow -. tail) *. ((goal -. low) /. (high -. low))
        in
        let boundary,middle = profile 0 ((1. -. tail) /. (1. -. tail *. 2.)) in
        let rec reachable remaining x =
          if remaining = 0 || x >= goal then x
          else reachable (remaining-1) ((1. -. grow) +. grow *. 2. *. x)
        in
        let leaves = ref 0 in
        let rec subtree depth =
          let p = if depth >= max_depth then 0.
            else if depth < boundary then grow else if depth = boundary then middle else tail in
          if flag p tc then span tc "tree-pair" (fun () ->
            let child () = span tc "tree" (fun () -> subtree (depth+1)) in
            let left = child () in
            let right = child () in
            branch left right)
          else (
            if !leaves >= max_leaves then raise Overflow;
            incr leaves;
            leaf tc)
        in
        match subtree 0 with
        | exception Overflow -> attempt (i+1) reprices
        | value ->
          let retry = 2. *. float_of_int !leaves < goal &&
            goal <= 2. *. reachable (if max_depth=0 then 0 else min max_depth 4096 + 1) 1. in
          if tree_retry tc (reprices>=2) retry then attempt (i+1) (reprices+1)
          else value
      in attempt 0 0)

  let number ?(dependent=false) ?(primitive=true) ~label ~lo ~hi =
    fun tc ->
      if Z.gt lo hi then raise (Usage_error "generate_integer requires min_value <= max_value");
      if tc.depth > 0 && tc.tape = Some [] && tc.phase <> Generate then (
        if label <> "" then mark ~empty:true tc label;
        if primitive then mark ~empty:true tc "int");
      let v = match next tc with
        | Some (Tape.Number x) when Z.leq lo x && Z.leq x hi -> x
        (* Only generated prefixes may change later bounds. *)
        | Some _ when tc.phase = Generate ->
          let center = Z.max lo (Z.min Z.zero hi) in
          if dependent then center else
          if Z.lt center hi then Z.succ center else Z.max lo (Z.pred center)
        | Some _ -> raise Did_not_reproduce
        | None -> match tc.rng with
          | None -> Z.max lo (Z.min Z.zero hi)
          | Some r -> Stream.integer r lo hi
      in
      if label <> "" then mark tc label;
      if primitive then mark tc "int";
      tc.position <- tc.position + 1;
      tc.nodes <- Integer (lo,hi,v) :: tc.nodes; v

  let wide_integers = number ~dependent:false ~primitive:true ~label:"integer"
  let dependent_integer tc ~lo ~hi = number ~dependent:true ~label:"integer" ~lo ~hi tc
  let index tc n = Z.to_int (number ~label:"" ~lo:Z.zero ~hi:(Z.of_int (n-1)) tc)
  let one_of generators =
    let n = List.length generators in
    if n = 0 then raise (Usage_error "one_of requires at least one generator");
    fun tc -> List.nth generators (index tc n) tc
  let address_integer tc lo hi = number ~primitive:false ~label:"" ~lo ~hi tc
  let ip_addresses ?version () =
    let v4 tc = Addresses.ipv4 (address_integer tc)
    and v6 tc = Addresses.ipv6 (address_integer tc) in
    match version with
    | Some `V4 -> v4
    | Some `V6 -> v6
    | None -> one_of [v4;v6]

  let ipv4_network prefix tc = Addresses.ipv4_network (address_integer tc) prefix

  let sizes a b =
    if a<0 || b<a || b>1 lsl 22 then raise (Usage_error "invalid size bounds")

  let floats ?min_value ?max_value ?width ?exclude_min ?exclude_max ?allow_nan ?allow_infinity () =
    let domain = lazy (try Floats.create ?min_value ?max_value ?width ?exclude_min ?exclude_max
        ?allow_nan ?allow_infinity () with Invalid_argument msg -> raise (Usage_error msg)) in
    fun tc ->
      let d = Lazy.force domain in
      let x = match next tc with
        | None -> (match tc.rng with None -> Floats.simplest d | Some r -> Floats.sample d r)
        | Some (Tape.Float raw) when Floats.valid d (Int64.float_of_bits raw) -> Int64.float_of_bits raw
        | Some _ when tc.phase=Generate -> Floats.simplest d
        | Some _ -> raise Did_not_reproduce in
      tc.nodes <- Float (d.lo,d.hi,d.snm,d.allow_nan,d.allow_infinity,x) :: tc.nodes;
      tc.position <- tc.position+1;
      Floats.project d x

  let binary ?(min_size=0) ?(max_size=if min_size>100 then min_size+100 else 100) () =
    sizes min_size max_size;
    let sample = Sized.binary min_size max_size in
    fun tc ->
      let s = match next tc with
        | None -> sample tc.rng
        | Some (Tape.Bytes s) when min_size<=String.length s && String.length s<=max_size -> s
        | Some _ when tc.phase=Generate -> sample None
        | Some _ -> raise Did_not_reproduce
      in
      tc.nodes <- Bytes (min_size,max_size,s) :: tc.nodes;
      tc.position <- tc.position+1;
      Bytes.of_string s

  let strings ranges a b =
    sizes a b;
    if ranges=[] then (
      if a>0 then raise (Usage_error "empty alphabet");
      fun tc -> ensure_open tc; "")
    else
      let sample = Sized.text ranges a b in
      fun tc ->
        let valid s =
          let xs = Sized.scalars s in
          let n = List.length xs in
          a<=n && n<=b && List.for_all (Sized.contains ranges) xs
        in
        let s = match next tc with
          | None -> sample tc.rng
          | Some (Tape.Text s) when valid s -> s
          | Some _ when tc.phase=Generate -> sample None
          | Some _ -> raise Did_not_reproduce
        in
        tc.nodes <- Text (a,b,ranges,s) :: tc.nodes;
        tc.position <- tc.position+1;
        s

  let text ?alphabet ?(min_size=0) ?(max_size=if min_size>100 then min_size+100 else 100) () =
    let ranges = Option.fold ~none:Sized.all ~some:Sized.alphabet alphabet in
    strings ranges min_size max_size

  let characters ?(codec="utf-8") ?(min_codepoint=0) ?(max_codepoint=0x10ffff)
      ?(include_characters="") ?(exclude_characters="") () =
    let ranges = Sized.filtered codec min_codepoint max_codepoint include_characters exclude_characters in
    let gen = strings ranges 1 1 in
    fun tc -> Uchar.utf_decode_uchar (String.get_utf_8_uchar (gen tc) 0)

  let uuids ?version ?(allow_nil=false) () =
    if Option.fold ~none:false ~some:(fun v -> v<1 || v>5) version then
      raise (Usage_error "UUID version must be in 1..5");
    if allow_nil && Option.is_some version then
      raise (Usage_error "nil UUID has no version");
    fun tc ->
      let nil = allow_nil && flag 0.1 tc in
      Addresses.uuid version nil (address_integer tc)

  let flat_map f gen tc = f (gen tc) tc
  let sample_index n tc =
    Z.to_int (number ~label:"sample" ~lo:Z.zero ~hi:(Z.of_int (n-1)) tc)
  let just x tc = mark ~empty:true tc "constant"; x
  let map f gen tc = span tc "mapped" (fun () -> f (gen tc))
  let sampled_from xs =
    if xs = [] then raise (Usage_error "sampled_from requires at least one element");
    fun tc -> List.nth xs (sample_index (List.length xs) tc)

  let integers ?(min_value=min_int) ?(max_value=max_int) () =
    let gen = wide_integers ~lo:(Z.of_int min_value) ~hi:(Z.of_int max_value) in
    fun tc -> Z.to_int (gen tc)

  let counted ?(sized=false) ~maximum () =
    if maximum < 0 then raise (Usage_error "negative count bound");
    fun tc ->
      if tc.position <> 0 then raise (Usage_error "expected an initial counted draw");
      if tc.phase <> Final && maximum > 65 then
        raise (Usage_error "generated count must be bounded by 0..65");
      tc.counted <- Some (maximum,sized);
      let n = integers ~min_value:0 ~max_value:maximum () tc in
      (match tc.phase, tc.tape with
       | Final, Some rest when List.compare_length_with rest n < 0 -> raise Did_not_reproduce
       | _ -> ());
      let element = integers ~min_value:0 ~max_value:(Counted.bound maximum sized n) () in
      List.init n (fun _ -> element tc)

  let filtered tc accept draw =
    let rec attempt n =
      if n = 0 then raise Interrupted;
      let x = span tc "attempt" draw in
      if accept x then x else attempt (n-1)
    in attempt 3

  let continuation tc min_size limit =
    if min_size < 0 || limit < min_size then raise (Usage_error "requires bounded sizes");
    let gap = min (float (max min_size 5)) (float (limit-min_size) /. 2.) in
    let p = 1. -. 1. /. (2. +. gap) in
    let more i stop =
      if stop && i < min_size then raise Interrupted;
      if min_size = limit then i < limit else
      let forced = i < min_size || stop || i >= limit in
      let v = if forced && tc.phase = Final then (consume_forced tc; i < min_size)
      else match next tc with
        | Some (Tape.Flag b) when not forced || b = (i < min_size) -> b
        | Some _ when tc.phase = Generate -> not forced || i < min_size
        | Some _ -> raise Did_not_reproduce
        | None -> if forced then i < min_size else
            Option.fold ~none:false ~some:(fun r -> Stream.coin r p) tc.rng
      in
      tc.position <- tc.position + 1;
      tc.nodes <- Continuation (p,v,forced) :: tc.nodes; v
    in p,more

  let select_map tc ~size ~min_size ~max_size f =
    let _,more = continuation tc min_size (min size max_size) in
    let rec loop i left acc =
      if i = size || not (more i false) then List.rev acc else
      let k = index tc (size-i) in
      let x = List.nth left k in
      let rest = List.take k left @ List.drop (k+1) left in
      loop (i+1) rest (f x :: acc)
    in loop 0 (List.init size Fun.id) []

  let lists gen ?(min_size=0) ?max_size ?(group_elements=false) ?(unique=false) () tc =
    let limit = Option.value max_size ~default:(-1) in
    let outer = tc.nodes = [] in
    let p,more = continuation tc min_size limit in
    let seen = Hashtbl.create 8 in
    let rec loop i retries acc =
      if not (more i (retries > max 3 (2*i))) then List.rev acc else
      let x = gen tc in
      if unique && Hashtbl.mem seen x then loop i (retries+1) acc else (
        if unique then Hashtbl.add seen x ();
        loop (i+1) retries (x::acc))
    in
    let result = loop 0 0 [] in
    if outer then tc.collection <- (if unique then None else Some (min_size,limit,p,group_elements));
    result
end

let draw ?label:(_ : string option) ?loc:(_ : Lexing.position option) tc gen =
  ensure_open tc; gen tc
let draw_silent tc gen = draw tc gen
let assume tc ok = ensure_open tc; if not ok then raise Reject

let clone_reducer stream tc evaluate =
  let rec descend depth tc = match choices tc with
    | [Clone child] -> descend (depth+1) child
    | [Integer (a,b,x)] when depth>0 ->
      Clone_shrink.chain stream depth [|a,b,x|] evaluate
    | [Integer (a,b,x);Integer (l,h,y)] when depth>0 &&
        ((a,b)=(l,h) || (Z.equal a Z.zero && Z.equal l Z.zero)) ->
      Clone_shrink.chain stream depth [|a,b,x;l,h,y|] evaluate
    | [Clone left;Clone right] when depth=0 ->
      (match choices left,choices right with
       | [Integer (a,b,x)],[Integer (l,h,y)] ->
         Clone_shrink.siblings stream [|a,b,x;l,h,y|] evaluate
       | _ -> values tc)
    | _ -> values tc in
  descend 0 tc

let run_hegel_test ?(shrink_counted=true) ?(shrink_clones=true) ?(settings=Settings.create ()) ?(failure_blobs=[]) body =
  let make ?(eligible=false) phase rng tape =
    { rng; tape; nodes=[]; spans=[]; position=0; collection=None; counted=None; depth=0; closed=ref false; phase; eligible }
  in
  let invoke tc =
    Fun.protect ~finally:(fun () -> tc.closed := true) (fun () -> body tc)
  in
  let numbers = List.map (fun x -> Tape.Number x) in
  (* Confirmation must consume the entire candidate at every depth.
     Explicit blob replay below may deliberately consume only a prefix. *)
  let rec consumed tc =
    tc.tape = Some [] &&
    List.for_all (function Clone child -> consumed child | _ -> true) tc.nodes in
  let minimize ?(checks=5) encode initial reduce =
    let replay phase values eligible =
      let tc = make ~eligible phase None (Some (encode values)) in
      match invoke tc with
      | () -> None
      | exception (Reject | Interrupted | Did_not_reproduce) -> None
      | exception (Out_of_memory | Stack_overflow | Sys.Break as exn) -> raise exn
      | exception exn ->
        if consumed tc then Some (exn, Printexc.get_raw_backtrace ()) else None
    in
    let confirm phase x = match replay phase x false with
      | None -> raise Unstable_failure
      | Some failure -> failure
    in
    for _ = 1 to checks do ignore (confirm Unreported initial) done;
    let best = reduce (fun x eligible ->
      Option.is_some (replay Shrink x eligible)) in
    let error, trace = confirm Final best in
    Printexc.raise_with_backtrace error trace
  in
  let pair_values tc =
    match choices tc with
    | [Integer (lo,hi,a);Integer (l,h,b)]
      when (match tc.collection with Some (2,2,_,_) -> true | _ -> false) && Z.equal lo Z.zero && Z.equal l lo && Z.equal h hi -> Some (hi,a,b)
    | _ -> None
  in
  match failure_blobs with
  | [blob] ->
    let tape = try Tape.decode blob with _ -> raise Did_not_reproduce in
    (try invoke (make Final None (Some tape)) with Reject | Interrupted -> raise Did_not_reproduce);
    raise Did_not_reproduce
  | _::_ -> invalid_arg "multiple blobs unsupported"
  | [] ->
    let root = Stream.create settings.seed in
    let seen = Hashtbl.create 64 and pending = ref None in
    (* Copy one randomly chosen element over another. The span group
       selection consumes a word even when there is only one group. *)
    let pick n = Z.to_int (Stream.index root 32 (Z.of_int n)) in
    let rec mutation () =
      match !pending with
      | Some (vs,nodes,groups,n) when n > 0 ->
        pending := Some (vs,nodes,groups,n-1);
        let indices = groups.(pick (Array.length groups)) in
        let size = Array.length indices in
        let i = pick size in
        let j = pick (size-1) in
        let j = if j >= i then j+1 else j in
        let a,b = indices.(min i j) and c,d = indices.(max i j) in
        if a=b || c=d || not (compatible nodes.(a) nodes.(c)) then mutation () else
        let slice i j = List.take (j-i) (List.drop i vs) in
        let candidate =
          if d <= b then List.take c vs @ List.drop a vs else
          let copy = if Stream.word root < 0L then slice a b else slice c d in
          List.take a vs @ copy @ slice b c @ copy @ List.drop d vs
        in
        if Hashtbl.mem seen candidate then mutation () else Some candidate
      | _ -> pending := None; None
    in
    let rec loop valid rejected =
      if valid < settings.test_cases then
        let prefix = mutation () in
        let rng = if valid+rejected = 0 && settings.test_cases > 1 then None
          else Some (Stream.spawn root) in
        let tc = make Generate rng prefix in
        match invoke tc with
        | () ->
          let vs = values tc in
          Hashtbl.replace seen vs ();
          if prefix = None && valid >= 9 then (
            let groups = mutation_groups tc in
            if Array.length groups > 0 then
              pending := Some (vs,Array.of_list (choices tc),groups,5));
          if tc.nodes <> [] then loop (valid+1) rejected
        | exception (Reject | Interrupted) ->
          Hashtbl.replace seen (values tc) ();
          let rejected = rejected+1 in
          if not settings.suppress_filter && valid < 10 && rejected >= 50 then
            raise Filter_too_much;
          if rejected > 458 + 100*valid then (if valid = 0 then raise Unsatisfiable)
          else loop valid rejected
        | exception (Usage_error _ | Out_of_memory | Stack_overflow | Sys.Break as exn) -> raise exn
        | exception exn ->
          if List.exists (function Clone _ -> true | _ -> false) tc.nodes then
            minimize ~checks:(if shrink_clones then 5 else 4) Fun.id (values tc)
              (if shrink_clones then clone_reducer root tc else fun _ -> values tc)
          else match tc.counted with
          | Some _ when not shrink_counted ->
            minimize ~checks:4 Fun.id (values tc) (fun _ -> values tc)
          | Some (maximum,sized) ->
            let initial = List.map (function
              | Integer (_,_,x) -> Z.to_int x
              | _ -> raise exn) (choices tc) in
            if List.length initial <> List.hd initial + 1 then raise exn;
            minimize (fun xs -> numbers (List.map Z.of_int xs)) initial
              (Counted.reduce root maximum sized initial)
          | None ->
          match tc.nodes, pair_values tc with
          | [Integer (lo,hi,x)], _ ->
            minimize numbers [x] (fun evaluate ->
              [Shrink.integer lo hi x (fun n eligible ->
                let coarse = Z.equal lo Z.zero && Z.leq x (Z.of_int 10) && Z.equal n Z.zero in
                evaluate [n] (eligible && not coarse))])
          | _, Some (hi,a,b) ->
            minimize numbers [a;b] (fun evaluate ->
              let x,y = Shrink.pair hi (a,b) evaluate in [x;y])
          | _, None ->
            match tc.collection, choices tc with
            | Some (minimum,limit,q,grouped), Continuation _ :: Integer (lo,hi,_) :: _
              when minimum < limit && Z.equal lo Z.zero ->
              (* Only a single list with matching primitive constraints has
                 the interleaved tape shape required by the list reducer. *)
              let rec elements = function
                | [Continuation (p,false,_)] when p = q -> []
                | Continuation (p,true,_) :: Integer (l,h,x) :: rest
                  when p = q && Z.equal lo l && Z.equal hi h -> x :: elements rest
                | _ -> raise exn
              in
              let xs = elements (choices tc) in
              minimize Fun.id (values tc) (Shrink.list root minimum limit q grouped hi xs)
            | _ -> raise exn
    in loop 0 0
