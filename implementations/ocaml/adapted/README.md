# OCaml frontend adaptation

## Build a generator from two alternatives

Open the adapted module and combine two constant generators. Each draw chooses
a branch.

[Build and test](#build-and-test)

```ocaml
open Hegel_adapted
open Hegel
open Generators

let () =
  let branch n = with_printer Sexplib0.Sexp_conv.sexp_of_int (just n) in
  let gen = one_of [branch 1; branch 2] in
  run_hegel_test ~settings:(Settings.create ~seed:7 ~test_cases:30 ()) (fun tc ->
    let n = draw tc gen in
    assert (n = 1 || n = 2))
```

### What to expect

The generator can only produce 1 or 2. Replace the assertion with `n = 1` to
make every choice of the second branch fail.

---

**Native adaptation.** The [generator modules](lib/generators) preserve the
upstream typed generator representation, printer witnesses and selected
combinators. The [entry point](hegel_adapted.ml) connects them to the
[local OCaml engine](../hegel.ml). The worker builds from the same source
as the independent frontend, with `Hegel_adapted` opened at compile time.

## Build and test

From this directory with OCaml 5.3.0, run

```sh
opam install dune zarith base64 camlzip yojson sexplib0 ipaddr
cd ..
dune build check.exe adapted/check.exe
dune runtest --force
_build/default/adapted/check.exe ../../fixtures
```

The tests run eleven upstream primitive examples and the shared native
regressions through both frontends. The adaptation also runs six upstream
combinator examples and checks branch printers, mapping and dependent draws.
The frozen verifier matched 739 runs, 25,261 callbacks and 198 failure
replays with no skipped runs.

## Scope

The subset includes integers, booleans, floats, bounded lists, sampling, constants,
`map`, `flat_map` and `one_of`. Unprintable generators require `draw_silent`
or `with_printer`. Printer tests cover direct rendering only. The runner
ignores source locations and draw labels. Explicit spans guide mutation. PPX support, observation reporting,
general nested shrinking and full combinator trace coverage remain open.

## Bounded sequence coverage

The worker now checks boolean and sampled sequences through the
native list generator. A sampled element records its zero-based index.
See the [six-worker checks](../../../properties/README.md#bounded-lists-and-replay-on-the-beam).

The shared worker now also composes nested sequences, tuples and
alternatives. Branches use the adapted `one_of` constructor and dependent
Boolean lists use `flat_map`. Distinct lists retain the upstream printer
and pass `~unique:true` into the local engine. The worker's generic
`composite` wrapper uses an opaque placeholder printer. The JSON adapter
serializes those values directly. See the [shared campaign and limits](../README.md#structural-collections-and-retry-limits).

The adapted list generator also runs the shared required-length shrink
checks. Both workers matched the 139 programs in the
[saved and fresh checks](../../../properties/README.md#checking-the-saved-list-regressions),
including 139 independent replays and 139 changed thresholds each.

The local [binary tree extension](../README.md#binary-trees) accepts an
adapted leaf generator. The engine invokes its upstream-style draw
function on each leaf. The shared tests run through both frontends.

The [counted sequence extension](../README.md#counted-sequences) wraps
the shared engine in an adapted printable generator. The same tests
exercise the original local frontend and this adaptation separately.

The [long recording example](../README.md#can-a-long-recording-round-trip-unchanged)
also runs through this frontend. It checks every reading and all the
encoded bytes for a sequence of 1,024 readings.

The [address generators](../README.md#ip-addresses-and-uuids) use
ipaddr 5.6.2. The adapted `ip_addresses` keeps the upstream version
selector, mixed-family `one_of` and printer. `ipv4_network` and `uuids`
are local extensions with adapted printers.

The local [byte and text generators](../README.md#byte-strings-and-scalar-text)
retain printable generator records. The character printer labels a scalar
by its code point. Byte and text bounds have separate units.

## Floating point

`Generators.floats` wraps the shared OCaml sampler in a printable leaf.
The [shared verification commands](../README.md#floating-point) exercise
the adapted draw and standalone failure replay. Binary64 is the default.
The optional binary32 projection is a local extension.

## Why does sharing the limit change the result?

Run the [meter example](../README.md#why-does-sharing-the-limit-change-the-result)
with `../_build/default/adapted/check.exe` from here. With shrinking disabled,
the first failing packet keeps all three readings, 7, 3 and 3.
Enable shrinking with a zero lower threshold to see the
[empty packet](../README.md#when-does-an-empty-packet-fail).
Try the [positive threshold](../README.md#why-keep-one-reading) to see why
the same reducer sometimes keeps one reading.

## Does the count belong in the total?

Use `../_build/default/adapted/check.exe` from this directory for the
[replay example](../README.md#does-the-count-belong-in-the-total).
The `counted-sum` check adds the two readings 3 and 4. Both the length
and the unused final choice stay outside the total.
