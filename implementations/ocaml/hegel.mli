module Settings : sig
  type t
  val create : ?test_cases:int -> ?seed:int -> unit -> t
  val with_seed64 : ?test_cases:int -> ?suppress_filter:bool -> int64 -> t
end

type test_case
type printable
type ('a, 'p) generator
type choice = Continuation of float * bool * bool | Boolean of float * bool | Integer of Z.t * Z.t * Z.t
type phase = Generate | Unreported | Shrink | Final
exception Unstable_failure
exception Usage_error of string
exception Unsatisfiable
exception Filter_too_much
exception Did_not_reproduce

module Generators : sig
  val just : 'a -> ('a, printable) generator
  val map : ('a -> 'b) -> ('a, 'p) generator -> ('b, printable) generator
  val sample_index : int -> (int, printable) generator
  val sampled_from : 'a list -> ('a, printable) generator
  val composite : (test_case -> 'a) -> ('a, printable) generator
  val booleans : ?p:float -> unit -> (bool, printable) generator
  val integers : ?min_value:int -> ?max_value:int -> unit -> (int, printable) generator
  val lists : ('a, printable) generator -> ?min_size:int -> ?max_size:int ->
    ?group_elements:bool -> ?unique:bool -> unit -> ('a list, printable) generator
  val wide_integers : lo:Z.t -> hi:Z.t -> (Z.t, printable) generator
end

val draw : ?label:string -> ?loc:Lexing.position -> test_case -> ('a, printable) generator -> 'a
val draw_silent : test_case -> ('a, 'p) generator -> 'a
val assume : test_case -> bool -> unit
val choices : test_case -> choice list
val failure_blob : test_case -> string
val run_hegel_test : ?settings:Settings.t -> ?failure_blobs:string list -> (test_case -> unit) -> unit
val phase : test_case -> phase
val eligible : test_case -> bool
