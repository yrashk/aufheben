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

type choice = Boolean of float * bool | Integer of Z.t * Z.t * Z.t
type phase = Generate | Unreported | Shrink | Final
type test_case = {
  phase : phase;
  eligible : bool;
  rng : Stream.t option;
  mutable tape : Tape.value list option;
  mutable nodes : choice list;
  mutable closed : bool;
}
type printable
type ('a,'p) generator = test_case -> 'a
exception Unstable_failure
exception Usage_error of string
exception Reject
exception Unsatisfiable
exception Filter_too_much
exception Did_not_reproduce

let phase tc = tc.phase
let eligible tc = tc.eligible
let choices tc = List.rev tc.nodes
let failure_blob tc =
  Tape.encode (List.rev_map (function
    | Boolean (_,v) -> Tape.Flag v
    | Integer (_,_,v) -> Tape.Number v) tc.nodes)

let ensure_open tc = if tc.closed then invalid_arg "closed test case"
let next tc =
  ensure_open tc;
  match tc.tape with
  | None -> None
  | Some [] -> raise Did_not_reproduce
  | Some (x::xs) -> tc.tape <- Some xs; Some x

module Generators = struct
  let booleans ?(p=0.5) () =
    fun tc ->
      if not (p >= 0. && p <= 1.) then raise (Usage_error "requires a probability in [0.0, 1.0]");
      let v = match next tc with
        | Some (Tape.Flag b) when (p > 0. && p < 1.) || b = (p = 1.) -> b
        | Some _ -> raise Did_not_reproduce
        | None -> p = 1. || (p > 0. && Option.fold ~none:false ~some:(fun r -> Stream.boolean r p) tc.rng)
      in
      tc.nodes <- Boolean (p,v) :: tc.nodes; v

  let wide_integers ~lo ~hi =
    fun tc ->
      if Z.gt lo hi then raise (Usage_error "generate_integer requires min_value <= max_value");
      let v = match next tc with
        | Some (Tape.Number x) when Z.leq lo x && Z.leq x hi -> x
        | Some _ -> raise Did_not_reproduce
        | None -> match tc.rng with
          | None -> Z.max lo (Z.min Z.zero hi)
          | Some r -> Stream.integer r lo hi
      in
      tc.nodes <- Integer (lo,hi,v) :: tc.nodes; v

  let integers ?(min_value=min_int) ?(max_value=max_int) () =
    let gen = wide_integers ~lo:(Z.of_int min_value) ~hi:(Z.of_int max_value) in
    fun tc -> Z.to_int (gen tc)
end

let draw ?label:(_ : string option) ?loc:(_ : Lexing.position option) tc gen =
  ensure_open tc; gen tc
let draw_silent tc gen = draw tc gen
let assume tc ok = ensure_open tc; if not ok then raise Reject

let run_hegel_test ?(settings=Settings.create ()) ?(failure_blobs=[]) body =
  let make ?(eligible=false) phase rng tape =
    { rng; tape; nodes=[]; closed=false; phase; eligible }
  in
  let invoke tc =
    Fun.protect ~finally:(fun () -> tc.closed <- true) (fun () -> body tc)
  in
  let minimize lo hi initial =
    let replay phase value eligible =
      let tc = make ~eligible phase None (Some [Tape.Number value]) in
      match invoke tc with
      | () -> None
      | exception (Reject | Did_not_reproduce) -> None
      | exception (Out_of_memory | Stack_overflow | Sys.Break as exn) -> raise exn
      | exception exn ->
        if tc.tape = Some [] then Some (exn, Printexc.get_raw_backtrace ()) else None
    in
    let confirm phase x = match replay phase x false with
      | None -> raise Unstable_failure
      | Some failure -> failure
    in
    for _ = 1 to 5 do ignore (confirm Unreported initial) done;
    let best = Shrink.integer lo hi initial (fun x eligible ->
      Option.is_some (replay Shrink x eligible)) in
    let error, trace = confirm Final best in
    Printexc.raise_with_backtrace error trace
  in
  match failure_blobs with
  | [blob] ->
    let tape = try Tape.decode blob with _ -> raise Did_not_reproduce in
    (try invoke (make Final None (Some tape)) with Reject -> raise Did_not_reproduce);
    raise Did_not_reproduce
  | _::_ -> invalid_arg "multiple blobs unsupported"
  | [] ->
    let root = Stream.create settings.seed in
    let rec loop valid rejected =
      if valid < settings.test_cases then
        let rng = if valid+rejected = 0 && settings.test_cases > 1 then None
          else Some (Stream.spawn root) in
        let tc = make Generate rng None in
        match invoke tc with
        | () -> if tc.nodes <> [] then loop (valid+1) rejected
        | exception Reject ->
          let rejected = rejected+1 in
          if not settings.suppress_filter && valid < 10 && rejected >= 50 then
            raise Filter_too_much;
          if rejected > 458 + 100*valid then (if valid = 0 then raise Unsatisfiable)
          else loop valid rejected
        | exception (Usage_error _ | Out_of_memory | Stack_overflow | Sys.Break as exn) -> raise exn
        | exception exn ->
          match tc.nodes with
          | [Integer (lo,hi,x)] -> minimize lo hi x
          | _ -> raise exn
    in loop 0 0
