module Settings : sig
  type t
  val create : ?test_cases:int -> ?seed:int -> unit -> t
  val with_seed64 : ?test_cases:int -> ?suppress_filter:bool -> int64 -> t
end

type test_case
type printable
type ('a, 'p) generator
type choice = Continuation of float * bool * bool | Boolean of float * bool | Integer of Z.t * Z.t * Z.t
  | Clone of test_case
  | Float of float * float * float * bool * bool * float
  | Bytes of int * int * string
  | Text of int * int * (int * int) list * string
type phase = Generate | Unreported | Shrink | Final
exception Unstable_failure
exception Usage_error of string
exception Unsatisfiable
exception Filter_too_much
exception Did_not_reproduce
exception Interrupted
val span : test_case -> string -> (unit -> 'a) -> 'a

module Generators : sig
  val dependent_integer : test_case -> lo:Z.t -> hi:Z.t -> Z.t
  val index : test_case -> int -> int
  val filtered : test_case -> ('a -> bool) -> (unit -> 'a) -> 'a
  val select_map : test_case -> size:int -> min_size:int -> max_size:int -> (int -> 'a) -> 'a list
  val just : 'a -> ('a, printable) generator
  val map : ('a -> 'b) -> ('a, 'p) generator -> ('b, printable) generator
  val one_of : ('a, printable) generator list -> ('a, printable) generator
  val flat_map : ('a -> ('b, 'q) generator) -> ('a, 'p) generator -> ('b, 'q) generator
  val sample_index : int -> (int, printable) generator
  val sampled_from : 'a list -> ('a, printable) generator
  val composite : (test_case -> 'a) -> ('a, printable) generator
  val binary_tree : max_depth:int -> max_leaves:int -> leaf:('a, 'p) generator ->
    branch:('a -> 'a -> 'a) -> ('a, printable) generator
  val ip_addresses : ?version:[ `V4 | `V6 ] -> unit -> (Ipaddr.t, printable) generator
  val ipv4_network : Ipaddr.V4.Prefix.t -> (Ipaddr.t, printable) generator
  val floats : ?min_value:float -> ?max_value:float -> ?width:int -> ?exclude_min:bool ->
    ?exclude_max:bool -> ?allow_nan:bool -> ?allow_infinity:bool -> unit -> (float, printable) generator
  val binary : ?min_size:int -> ?max_size:int -> unit -> (bytes, printable) generator
  val text : ?alphabet:string -> ?min_size:int -> ?max_size:int -> unit -> (string, printable) generator
  val characters : ?codec:string -> ?min_codepoint:int -> ?max_codepoint:int ->
    ?include_characters:string -> ?exclude_characters:string -> unit -> (Uchar.t, printable) generator
  val uuids : ?version:int -> ?allow_nil:bool -> unit -> (string, printable) generator
  val booleans : ?p:float -> unit -> (bool, printable) generator
  val integers : ?min_value:int -> ?max_value:int -> unit -> (int, printable) generator
  (* A single count followed by that many integers. Shrinking requires
     a count-only predicate. With sizing, divide the bound by the count. *)
  val counted : ?sized:bool -> maximum:int -> unit -> (int list, printable) generator
  val lists : ('a, printable) generator -> ?min_size:int -> ?max_size:int ->
    ?group_elements:bool -> ?unique:bool -> unit -> ('a list, printable) generator
  val wide_integers : lo:Z.t -> hi:Z.t -> (Z.t, printable) generator
end

val draw : ?label:string -> ?loc:Lexing.position -> test_case -> ('a, printable) generator -> 'a
val draw_silent : test_case -> ('a, 'p) generator -> 'a
val assume : test_case -> bool -> unit
(* Reserve a nested tape slot. The child and its parent share a callback lifetime. *)
val clone : test_case -> test_case
val spans : test_case -> (string * int * int) list
val choices : test_case -> choice list
val failure_blob : test_case -> string
val run_hegel_test : ?shrink_counted:bool -> ?shrink_clones:bool -> ?settings:Settings.t -> ?failure_blobs:string list -> (test_case -> unit) -> unit
val phase : test_case -> phase
val eligible : test_case -> bool
