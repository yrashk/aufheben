import Lake
open System Lake DSL

package aufheben where
  moreLinkArgs := #["-lz"]
  version := v!"0.1.0"

target codec pkg : FilePath := do
  let src ← inputTextFile (pkg.dir / "codec.c")
  let obj ← buildO (pkg.buildDir / "codec.o") src
    #["-I", (← getLeanIncludeDir).toString] #["-std=c11", "-fPIC"]
  buildStaticLib (pkg.staticLibDir / nameToStaticLib "codec") #[obj]

lean_lib Hegel where
  moreLinkObjs := #[codec]
  moreLinkArgs := #["-lz"]

@[default_target]
lean_exe checker where
  root := `Main

@[test_driver]
lean_exe tests where
  root := `Tests

lean_lib Original where
  roots := #[`Tests.Replay, `Tests.Registered]
