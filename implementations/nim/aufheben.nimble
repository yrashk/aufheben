version = "0.1.0"
author = "Aufheben contributors"
description = "Native Nim implementation of the Hegel property-testing protocol"
license = "MIT"
srcDir = "src"
installExt = @["nim", "json"]
requires "nim >= 2.2.0", "bigints == 1.1.0"

task test, "Run native tests":
  exec "nim c -r --path:src -o:build/check tests/check.nim"
