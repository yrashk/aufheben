# OCaml · printer-aware generators

<!-- manual:2 -->

Model a shop that sells boxes of six or twelve eggs. A generator can describe the two sizes directly and carry a printer for each choice.

## Set up

Use an active OCaml 5.3 opam switch with GMP and zlib headers. Start at the repository root. Create an example alongside the library so Dune can find both packages.

```sh
cd implementations/ocaml/adapted
opam install dune ipaddr zarith base64 camlzip yojson sexplib0
mkdir -p ../boxes
printf '%s\n' '(executable (name shop) (libraries hegel_adapted sexplib0))' > ../boxes/dune
```

## Write a property

Create `../boxes/shop.ml`.

```ocaml
open Hegel_adapted
open Hegel
open Generators

let size n = with_printer Sexplib0.Sexp_conv.sexp_of_int (just n)
let boxes = one_of [size 6; size 12]

let () =
  let settings = Settings.create ~seed:7 ~test_cases:30 () in
  run_hegel_test ~settings (fun tc ->
    (* Drawing the generator selects one of the two legal box sizes. *)
    let eggs = draw tc boxes in
    assert (eggs mod 6 = 0));
  print_endline "Box sizes passed"
```

`just` supplies a constant. `with_printer` attaches an integer renderer, and `one_of` selects a branch for each draw. The assertion asks whether a box always holds complete rows of six.

## Run it

```sh
dune exec ../boxes/shop.exe
```

Look for `Box sizes passed`.

## See it fail

Change `size 6` to `size 8`. Eight eggs leave a row of two, so the assertion fails. Restore `size 6`.

## Try it yourself

Add a third branch, `size 18`, and run the property again.

## Test a function

Replace `../boxes/shop.ml` with this packing check. Work out how many cartons are needed for an order of 25 eggs.

```ocaml
open Hegel_adapted
open Hegel
open Generators

let cartons eggs capacity = (eggs + capacity - 1) / capacity

let () =
  let size n = with_printer Sexplib0.Sexp_conv.sexp_of_int (just n) in
  let settings = Settings.create ~seed:7 ~test_cases:30 () in
  run_hegel_test ~settings (fun tc ->
    (* Keep the printer on each alternative so a failure can show its capacity. *)
    let capacity = draw tc (one_of [size 6; size 12]) in
    let n = cartons 25 capacity in
    assert (n * capacity >= 25 && (n - 1) * capacity < 25));
  print_endline "Packing passed"
```

```sh
dune exec ../boxes/shop.exe
```

`Packing passed` means every tested order fits and one fewer carton would be too small. Replace the function body with `eggs / capacity`. Two cartons of twelve leave one egg unpacked.

## What could still pass?

The number of cartons cannot tell you whether the warehouse lost an item. Once the function returns actual cartons, flatten them and compare with the original order, including duplicates.

## Repeat a failure

Keep seed `7`, 30 cases and the same branch order. Rerun with the failing edit in place. The printer describes the generated value but does not save it. To replay one input, capture `failure_blob tc` before raising, then pass `~failure_blobs:[saved]` to `run_hegel_test`.
