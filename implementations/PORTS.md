# Native port inventory

Every native implementation targets the [shared conformance checks](../CONFORMANCE.md)
against libhegel 0.53.8. Preserve the API of each linked source revision
and record version conflicts separately. The [implementation list](../README.md#native-implementations)
links each port's progress and test results. Test paths below are relative
to the linked frontend or repository.

## Official projects

Pinned to [hegeldev/hegel d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends)
at the Python 0.6.1 tag. MIT, copyright 2026 Antithesis, LLC
(Go notice names Antithesis). Retain the applicable frontend license
and [engine notice](racket/LICENSE.hegel) for adapted code.

| Project | API examples | Reference dependency | Toolchain and upstream tests |
| --- | --- | --- | --- |
| [Rust][rust] | `#[hegel::test]`, generators, test cases | hegeltest-c crate 0.53.8 | Cargo, macros, src and tests/. [Native scalar and bounded-vector subset](rust/README.md) and [adapted frontend](rust/adapted/README.md) |
| [Python][python] | `@hegel.test`, run, tc.draw, observe, stateful | PyO3 hegel._native | Python, pytest tests/, maturin for upstream |
| [Go][go] | hegel.Test, Draw, Lists, stateful | internal/libhegel, purego and cgo | [Native subset](go/README.md), Go 1.26.12, go test ./... |
| [C++][cpp] | HEGEL_TEST, tc.draw, gs::vectors | linked C ABI | [Native subset](cpp/README.md), CMake, tests/ |
| [C++ adapted](cpp/adapted/README.md) | upstream Generator, compose and filter | linked C ABI | [Native adaptation](cpp/NATIVE.md#cpp-adapted) |
| [TypeScript][typescript] | hegel.test, tc.draw | native library or Wasm | [Native subset](typescript/README.md), npm, TypeScript, Vitest tests/ |
| [Java][java] | @HegelTest, dev.hegel.lowlevel.Libhegel | native backend providers including JNA | [Native subset](java/README.md), Java 21, Maven, JUnit, hegel/src/test/ and shared/ |
| [OCaml][ocaml] | draw, integers, PPX | libhegel shared library | [Native scalars, collections and binary trees](ocaml/README.md) and [adapted frontend](ocaml/adapted/README.md), OCaml 5.3.0, dune runtest. Upstream test/ and ppx/ |
| [C#][csharp] | HegelTest, TestCase.Draw, Generators | NativeMethods and LibraryLoader | [Native subset](csharp/README.md), .NET 8+, xUnit tests/Hegel.Tests/ |
| [F#][csharp] | Hegel.test, Hegel.run, Gen, gen builder | Hegel.FSharp via C# TestCase | [Native subset](fsharp/README.md), .NET 8, tests/Hegel.FSharp.Tests/ |

## Community projects

Attribution follows the source notice or package author. Preserve all
applicable notices when adapting files. Use independent implementations
for APIs where source reuse would impose incompatible terms.

| Project | Attribution and license | API examples | Reference dependency | Toolchain and upstream tests |
| --- | --- | --- | --- | --- |
| [Clojure][aphyr] | Kyle Kingsbury, EPL-2.0 or GPL-2.0-or-later with Classpath exception | hegel-clj.core/test!, let, generator | dev.hegel/hegel 0.11.1 on JVM | [From scratch](clojure/README.md) and [native adaptation](clojure/adapted/README.md), three selected generator tests. Upstream Leiningen, test/ |
| [Elixir][mvkvc] | Marko Vukovic, MIT | Hegel.test!, TestCase.draw!, Generators | Rustler NIF | [From scratch](elixir/README.md) and [adapted generators](elixir/adapted/README.md), Mix, 26 selected upstream ExUnit tests |
| [Erlang][ghuntley] | Hegel contributors, MIT | hegel:check, hegel.hrl macros, BEAM facades | native/hegel_nif | [Native scalar subset](erlang/README.md), OTP 28, six upstream EUnit tests |
| [Haskell][MercuryTechnologies] | jkachmar, MPL-2.0 | Hegel.Gen, monadic draws, rules | C FFI via pkg-config hegel | [Native scalars, collections and binary trees](haskell/README.md), GHC 9.12, Cabal, upstream BasicProperties |
| [Lean][alok] | Alok Singh, MIT | @[hegel_test], Property, generators | C bridge, engine-lock 0.43.1 | [Native scalar subset](lean/README.md), Lean 4.37.1, Lake Tests/ |
| [Odin][deepankarsharma] | deepankarsharma/hegel-odin, Apache-2.0 | hegel.test, Test_Case | static libhegel 0.43.7 | [Native generators and shrinking](odin/README.md), dev-2026-08, upstream tests/ and integration_test/ |
| [Ruby, meganemura][meganemura] | meganemura, MIT and NOTICE-libhegel.txt | Hegel.test, tc.draw, RSpec, Minitest, stateful | packaged native engine | [From scratch](ruby/README.md) and [adapted generators](ruby/meganemura-adapted/README.md), Ruby 3.4+, Bundler, Rake test/, sig/ |
| [Ruby, hiasinho][hiasinho] | Hegel Ruby contributors, MIT | Hegel.test, arrays, assumptions, Minitest | ffi, libhegel 0.44.0 | [Native subset](ruby/README.md), CRuby, Bundler, Rake test/ |
| [Swift, nassersala][nassersala] | Nasser Ali Alzahrani, MIT | forAll, tc.draw, .propertyTesting | CHegel.xcframework 0.43.1 | [Native Gen with collections and binary trees](swift/README.md), SwiftPM 6.0, Tests/ and Conformance/ |
| [Swift, Semantical][Semantical] | Semantical, MIT | @Test(.hegel), draw, state-machine macros | CHegel 0.53.3 artifact bundle | [Native Generator with collections and binary trees](swift/README.md), SwiftPM 6.4, Tests/ |

The [retirement notice](https://github.com/hiasinho/hegel-ruby/tree/bce8097b26631d4f063ab22f6c45d5f8d3c1577d)
replaces the hiasinho sources at HEAD. The table links the last implementation
before retirement. Keep the two Ruby and two Swift API targets distinct.

## New packages

| Language | Intended toolchain | Status |
| --- | --- | --- |
| Ada | GNAT 14.2 | [Property callbacks](ada/README.md) and dependent integer draws |
| C | C11 with 128-bit integers, zlib | [Borrowed cases and caller-owned context](c/README.md), json-c worker |
| Kotlin | Kotlin/JVM 2.1, JDK 21 | [Property callbacks](kotlin/README.md), Gson worker |
| Lua | Lua 5.4 with 64-bit integers | [Case methods and replay](lua/README.md), dkjson worker |
| Dart | Dart VM 3.14.5 | [Boolean and integer draws](dart/README.md) |
| Fortran | GNU Fortran 14.2 | [Property callbacks](fortran/README.md) and bounded generation |
| Free Pascal | FPC 3.2.2 | [Object Pascal callbacks](pascal/README.md) and dependent draws |
| Smalltalk | Pharo 13.1 | [Generator and property blocks](smalltalk/README.md) and verifier |
| Lira | Fiat 399b140, x86-64 Linux | [Boolean properties](lira/README.md) with native math devices |
| Logtalk | Logtalk 3.104.0 on SWI | [Property objects](logtalk/README.md) on the shared SWI engine |
| SWI-Prolog | SWI-Prolog 9.2.9 | [Predicate runner](prolog/README.md) and shared verifier |
| Blood | [Blood 0.0.19](https://github.com/anomalyco/blood), Clang 21 | [Native subset](blood/README.md) and portable worker |
| Clever | [Clever 0.4.0](https://cleverlang.org/) on Linux x86-64 | [Native subset](clever/README.md) and portable worker |
| COBOL | GnuCOBOL 3.2.0 | [Property copybooks](cobol/README.md) and bounded generation |
| Common Lisp (SBCL) | SBCL 2.5.2 | [Native subset](sbcl/README.md), portable worker and verifier |
| Julia | Project.toml, Test, Julia 1.11.9 | [Native subset](julia/README.md), portable worker, raw replay and verifier |
| Nim | Nimble, Nim 2.2.4 | [Native subset](nim/README.md), typed generators, portable worker, raw replay and verifier |
| Racket | Racket 8.16 CS | [Native subset](racket/README.md), portable worker, replay and verifier |
| Rattle | [3237c149](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56), Bazel 9.3.1, Linux x86-64 AVX2 | [Experimental worker and verifier](rattle/README.md), checked local contracts and [native catalog runs](../properties/README.md#rattle-catalog-recheck) |
| V | [V 0.5.3](https://vlang.io/) at `c5e0272` | [Native subset](v/README.md) and portable worker |
| Zig | Zig 0.14.1 | [Native subset](zig/README.md), portable worker and verifier |

## Promotion criteria

For each package, record API coverage and upstream tests, dependencies,
compiler versions and licensing. Run the [shared protocol](../properties/README.md),
a standalone native verifier with blob replay, self-hosted properties,
negative controls, historical inputs and fresh generated programs. Retain
minimized disagreements. Document missing behavior alongside test counts.
Racket is the [first tested baseline](../CONFORMANCE.md).

[rust]: https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust
[python]: https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python
[go]: https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/go
[cpp]: https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/cpp
[typescript]: https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/typescript
[java]: https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/java
[ocaml]: https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/ocaml
[csharp]: https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/csharp
[aphyr]: https://github.com/aphyr/hegel-clj/tree/6da98b8c715140eab3d84114f5d5fed25f62abc5
[mvkvc]: https://github.com/mvkvc/hegel-elixir/tree/82706da487e508097b87bebd283b0daf02149ecb
[ghuntley]: https://github.com/ghuntley/hegel-erlang/tree/44b4c8e109313f14733b06f2025e64f3c65a0bc9
[MercuryTechnologies]: https://github.com/MercuryTechnologies/zizek/tree/603eec1c70f4f6e1e445cdf0847c6723fd63997e
[alok]: https://github.com/alok/hegel-lean/tree/541e32b510be1ac99050ac752e857ca4d4d4c59b
[deepankarsharma]: https://github.com/deepankarsharma/hegel-odin/tree/19fa871022c614961d6f68794f0a13675f6a5086
[meganemura]: https://github.com/meganemura/hegel-ruby/tree/cdf4dccd8ffa33e53d7c1241d9fe64cd36c9cd0c
[hiasinho]: https://github.com/hiasinho/hegel-ruby/tree/35927a2f4bde5af2de485ad9b4495ba6da108e6d
[nassersala]: https://github.com/nassersala/hegel-swift/tree/4aa279f81b67a4905a75ab9f6ebad1b86577b302
[Semantical]: https://github.com/Semantical/hegel-swift/tree/5ae3a97bbaa1829662be08beed6f4b5761a20b3f

## Comparing source files

Run `python3 implementations/provenance.py python --diff` from the repository
root. Substitute a language directory or omit it for every upstream project.
The optional `--cache DIR` uses the same SHA-256 checked archives as
[the baseline tools](../baselines/prepare.py). Use `--offline` after download.
The comparison reads archive members without executing or installing them.

The report compares tracked source files with the same relative path or
an explicit layout mapping. **Identical** means byte equality. **Different**
can mean a small edit or a complete replacement. **Unmapped** means the tool
has no corresponding path. The report omits upstream-only files, generated
build output and shared engines outside the Ruby and Swift frontend directories.
A path match alone cannot establish ancestry. Read each port's NATIVE.md
for the adaptation history, including reuse of tests separately from APIs.
