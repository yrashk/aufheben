# OCaml

<!-- manual:2 -->

A shopping cart can be empty. Exercise that case alongside ordinary quantities and check that adding an item and taking it back out leaves the original count.

## Set up

Use an active OCaml 5.3 opam switch with GMP and zlib headers. Start at the repository root. Create one Dune executable and reuse it for both examples.

```sh
cd implementations/ocaml
opam install dune ipaddr zarith base64 camlzip
mkdir -p cart
printf '%s\n' '(executable (name quantity) (libraries hegel))' > cart/dune
```

## Write a property

Create `cart/quantity.ml`.

```ocaml
open Hegel
open Generators

let () =
  let settings = Settings.create ~seed:7 ~test_cases:50 () in
  run_hegel_test ~settings (fun tc ->
    (* Draw the count once and derive the representation from it. *)
    let count = draw tc (integers ~min_value:0 ~max_value:99 ()) in
    let after_add = count + 1 in
    assert (after_add - 1 = count));
  print_endline "Quantity passed"
```

`draw` samples an inclusive range on each call. `run_hegel_test` invokes the property with a fresh test case and propagates a failing assertion.

## Run it

```sh
dune exec ./cart/quantity.exe
```

The program prints `Quantity passed`.

## See it fail

Replace `after_add - 1` with `after_add - 2`. An empty cart would end up with −1 items, so the assertion fails. Restore `- 1`.

## Try it yourself

Draw the number of items added from 1 through 5 and subtract that same number at checkout.

## Test a function

Replace `cart/quantity.ml` with this stock limit check. The limit should never increase a customer’s order.

```ocaml
open Hegel
open Generators

let reserve requested stock = min requested stock

let () =
  let settings = Settings.create ~seed:7 ~test_cases:50 () in
  run_hegel_test ~settings (fun tc ->
    (* Include zero to exercise a request for no items. *)
    let requested = draw tc (integers ~min_value:0 ~max_value:99 ()) in
    let held = reserve requested 12 in
    assert (held <= 12 && held <= requested);
    if requested <= 12 then assert (held = requested));
  print_endline "Reservation passed"
```

```sh
dune exec ./cart/quantity.exe
```

Expect `Reservation passed`. Replace `min` with `max` and an order of zero reserves 12 items, violating `held <= requested`.

## What could still pass?

Always reserving zero for orders greater than twelve passes both checks. Require the result to equal the available stock whenever the requested amount exceeds it.

## Repeat a failure

Repeat the command with seed `7` and 50 cases. The runner reruns a failing scalar check and raises its final exception. It does not automatically save a replay file. To keep an input, capture `failure_blob tc` before raising and supply that string in `~failure_blobs:[saved]` on the next call.
