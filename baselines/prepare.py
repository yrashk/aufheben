"""Prepare original Rust-backed consumers in a dedicated external cache."""

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
DEFAULT = Path.home() / ".cache/aufheben/baselines"
PIN = "d5c3c7388768de8c039a46bc09edb44344ec438f"
PINS = dict(
    python="hegeltest==0.6.1",
    ocaml=PIN,
    cpp=PIN,
    csharp=PIN,
    fsharp=PIN,
    go=PIN,
    java=PIN,
    rust=PIN,
    typescript=PIN,
    haskell="603eec1c70f4f6e1e445cdf0847c6723fd63997e",
    nassersala="4aa279f81b67a4905a75ab9f6ebad1b86577b302",
    semantical="5ae3a97bbaa1829662be08beed6f4b5761a20b3f",
    lean="541e32b510be1ac99050ac752e857ca4d4d4c59b",
    odin="19fa871022c614961d6f68794f0a13675f6a5086",
    clojure="6da98b8c715140eab3d84114f5d5fed25f62abc5",
    elixir="82706da487e508097b87bebd283b0daf02149ecb",
    erlang="44b4c8e109313f14733b06f2025e64f3c65a0bc9",
    meganemura="cdf4dccd8ffa33e53d7c1241d9fe64cd36c9cd0c",
    hiasinho="35927a2f4bde5af2de485ad9b4495ba6da108e6d",
)
ARCHIVES = {
    PINS["haskell"]: (
        "MercuryTechnologies/zizek",
        "b29da3e72219e5940d04e2ce3f81287fabed191fb01feca4f07bc1931a6a7ef6",
    ),
    PINS["nassersala"]: (
        "nassersala/hegel-swift",
        "1a4c9208e3e528640ef6d3d0dc8e2fbf007cd58ff7f0b47e1fa6499a310c984f",
    ),
    PINS["semantical"]: (
        "Semantical/hegel-swift",
        "6026117b427eeea6c0fa36219b266187eab270813f7893cfd3c0fcde3bbd0ec3",
    ),
    PINS["lean"]: (
        "alok/hegel-lean",
        "37e8d6241b47447732bd65e235f39b365d288788b5610e5ab9303e88bd4c59d8",
    ),
    PINS["odin"]: (
        "deepankarsharma/hegel-odin",
        "243619ff28d63d0cb3963105f2c3c518c893d9c40b448c19a692b61002f07c91",
    ),
    PINS["clojure"]: (
        "aphyr/hegel-clj",
        "4b6205c488712e7a5d44d7d9a6ef4bcd8b524277fcffa1c112224d8efc1cced6",
    ),
    PINS["elixir"]: (
        "mvkvc/hegel-elixir",
        "b12f0cbeeb9cc81bc2c62e352245bd99c0a4e16efbcc1fbf71d7cff6cdb66db7",
    ),
    PINS["erlang"]: (
        "ghuntley/hegel-erlang",
        "8f0d4aae19b4cfca43345ca4dfc8c2bc933d335af7b7ec107e2f4ce1963ebfd3",
    ),
    PIN: ("hegeldev/hegel", "7fa7998e0a14a48aea3d64718867d4e00b389a0aec775b4be06f0c2048c27ceb"),
    PINS["meganemura"]: (
        "meganemura/hegel-ruby",
        "29c052bd4cbb5c9061acdf0aada9568e40238a90f2d488e23ac8d453dd867eea",
    ),
    PINS["hiasinho"]: (
        "hiasinho/hegel-ruby",
        "2439c5fd00630d4c51e395c62a51113f186c5433a08f7aad1ae725d32f03477d",
    ),
}
CORES = {
    "0.48.0": (
        "hs.so",
        "hegel/releases/download/libhegel/0.48.0",
        "7662636b658065f08962ead44d0cd4e5d1e93dde09bc4117f7cee0320f42561e",
    ),
    "0.53.8": (
        "core.so",
        "hegel/releases/download/libhegel/0.53.8",
        "148139caa60916fc1106f206e385f06b6823b039167d5db3aef144ab8f7164c5",
    ),
    "0.44.0": (
        "old.so",
        "hegel-rust/releases/download/libhegel-v0.44.0",
        "c2baf69815c3cb7ebbcc690f6d721e21056ce278651d26e9e8c5ba795e2ce48c",
    ),
}


SHARED_CORE = {
    "go",
    "cpp",
    "java",
    "typescript",
    "csharp",
    "fsharp",
    "meganemura",
    "hiasinho",
    "ocaml",
    "haskell",
}
VERSIONS = {
    "nassersala": "0.43.1",
    "lean": "0.43.1",
    "odin": "0.43.7",
    "erlang": "0.43.7",
    "hiasinho": "0.44.0",
    "elixir": "0.44.1",
    "haskell": "0.48.0",
    "clojure": "0.51.0",
    "semantical": "0.53.3",
}


def version(name):
    return VERSIONS.get(name, "0.53.8")


def verify(path, digest):
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"unexpected checksum for {path}")


def fetch(path, url, digest):
    if not path.exists():
        with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
            dest = Path(tmp) / "download"
            subprocess.run(["curl", "-fsSL", "--retry", "3", url, "-o", dest], check=True)
            verify(dest, digest)
            dest.replace(path)
    verify(path, digest)


CLOJURE_JARS = {
    "dev/hegel/hegel/0.11.1/hegel-0.11.1": "979dcbb2b20e1dfd8ac4da7212cc592a4e70348efb753dd28a4b0ba95ca8ace2",
    "dev/hegel/hegel-lowlevel/0.11.1/hegel-lowlevel-0.11.1": "ee6343ef833a44d0c49bb506a6262f5b360e656f4f319dd09ccc8432844186cf",
    "org/clojure/clojure/1.12.6/clojure-1.12.6": "21b578db389a8e74b286ce79c4a7f86ec641e26d88b12f18d69030916b0e18ca",
    "org/clojure/tools.logging/1.3.1/tools.logging-1.3.1": "13fb97ea2472056ea0660d4f8e88b4f66486c2cfff380b82859ab3cd33592935",
    "org/clojure/spec.alpha/0.5.238/spec.alpha-0.5.238": "94cd99b6ea639641f37af4860a643b6ed399ee5a8be5d717cff0b663c8d75077",
    "org/clojure/core.specs.alpha/0.4.74/core.specs.alpha-0.4.74": "eb73ac08cf49ba840c88ba67beef11336ca554333d9408808d78946e0feb9ddb",
    "org/clojure/data.json/2.5.1/data.json-2.5.1": "6da57351e334173c85dea1696c7d4847a4f3e11dbaeb397da65e7a26849e94b3",
    "org/opentest4j/opentest4j/1.3.0/opentest4j-1.3.0": "48e2df636cab6563ced64dcdff8abb2355627cb236ef0bf37598682ddf742f1b",
}

JARS = {
    "org/eclipse/jdt/ecj/3.40.0/ecj-3.40.0": "05cc22a24e7982970f63a405fc6c820bc80b806f27f3c5a6236fc475f8f7152b",
    "com/google/code/gson/gson/2.13.2/gson-2.13.2": "dd0ce1b55a3ed2080cb70f9c655850cda86c206862310009dcb5e5c95265a5e0",
    "net/java/dev/jna/jna/5.17.0/jna-5.17.0": "b3a9408e7c51e08ef0e3bfcc08f443f6ec0f6191ba8cd7c18d53d2b22e5bdbc0",
    "org/junit/platform/junit-platform-console-standalone/1.11.4/junit-platform-console-standalone-1.11.4": "b016ef6b1c3454d6d7c2c88ce081dabf289699686af6622d6e4e2e1b54b4a2fc",
}


def build_java(source, work, cache):
    for artifact, digest in JARS.items():
        jar = cache / (Path(artifact).name + ".jar")
        fetch(jar, f"https://repo.maven.apache.org/maven2/{artifact}.jar", digest)
        work.mkdir(exist_ok=True)
        shutil.copy(jar, work)
    generated = work.parent / "generated"
    subprocess.run(
        [sys.executable, source / "scripts/engine.py", "build-info", "--out", generated], check=True
    )
    files = [HERE / "workers/Baseline.java", *generated.rglob("*.java")]
    for module in ("shared", "hegel-lowlevel", "hegel-jna"):
        files.extend((source / module / "src/main/java").rglob("*.java"))
    compiler, *deps = sorted(work.glob("*.jar"))
    subprocess.run(
        [
            "java",
            "-jar",
            compiler,
            "-21",
            "-proc:none",
            "-nowarn",
            "-cp",
            ":".join(map(str, deps)),
            "-d",
            work,
            *files,
        ],
        check=True,
    )
    shutil.copytree(source / "hegel-jna/src/main/resources", work, dirs_exist_ok=True)


def prepare(name, cache):
    if name in SHARED_CORE:
        filename, release, sha = CORES[version(name)]
        fetch(cache / filename, f"https://github.com/hegeldev/{release}/libhegel-linux-amd64.so", sha)
    pin = PINS[name]
    repo, sha = ARCHIVES[pin]
    archive = cache / (("pinned" if pin == PIN else name) + ".tar.gz")
    fetch(archive, f"https://codeload.github.com/{repo}/tar.gz/{pin}", sha)
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        base = Path(tmp)
        with tarfile.open(archive) as tar:
            tar.extractall(base, filter="data")
        (source,) = base.iterdir()
        if name == "ocaml":
            project = base / "consumer"
            project.mkdir()
            (source / "frontends/ocaml").rename(project / "upstream")
            (project / "dune-workspace").write_text("(lang dune 3.18)\n")
            (project / "dune-project").write_text("(lang dune 3.18)\n(name baseline)\n")
            (project / "dune").write_text("(executable (name baseline) (libraries hegel yojson))\n")
            shutil.copy(HERE / "workers/baseline.ml", project)
            subprocess.run(
                ["dune", "build", "--profile", "release", "baseline.exe"], cwd=project, check=True
            )
            # Dune outputs are read-only. Replace the previous cache entry atomically.
            (project / "_build/default/baseline.exe").replace(cache / "ocaml-baseline")
            return
        if name == "haskell":
            source.rename(base / "zizek")
            files = HERE / "workers/haskell"
            shutil.copy(files / "cabal.project", base)
            shutil.copy(files / "cabal.project.freeze", base)
            adapter = base / "adapter"
            adapter.mkdir()
            for file in ("baseline.cabal", "Main.hs"):
                shutil.copy(files / file, adapter)
            fetch(
                cache / "hs.h",
                f"https://github.com/hegeldev/{release}/hegel.h",
                "d2cb105afe125c6648e28b4dff4f0dd949bca3b4cdbe10975d8a923fa4c21442",
            )
            libs = cache / "haskell-libs"
            libs.mkdir(exist_ok=True)
            shutil.copy(cache / "hs.h", libs / "hegel.h")
            for link in ("libhegel.so", "libhegel_c.so"):
                shutil.copy(cache / filename, libs / link)
            (libs / "hegel.pc").write_text(
                f"Name: hegel\nDescription: libhegel\nVersion: 0.48.0\nLibs: -L{libs} -lhegel\nCflags: -I{libs}\n"
            )
            env = dict(os.environ, PKG_CONFIG_PATH=str(libs))
            subprocess.run(["cabal", "build", "exe:baseline"], cwd=base, check=True, env=env)
            binary = subprocess.check_output(
                ["cabal", "list-bin", "exe:baseline"], cwd=base, env=env, text=True
            ).strip()
            shutil.copy(binary, cache / "haskell-baseline")
            return
        if name == "rust":
            adapter = base / "adapter"
            (adapter / "src").mkdir(parents=True)
            shutil.copy(HERE / "workers/rust.rs", adapter / "src/main.rs")
            shutil.copy(HERE / "workers/Cargo.lock", adapter)
            (adapter / "Cargo.toml").write_text(f"""[package]
name = "aufheben-baseline"
version = "0.1.0"
edition = "2024"

[dependencies]
hegel = {{ package = "hegeltest", path = "../{source.name}/frontends/rust" }}
serde_json = "1"
num-bigint = "0.4"
""")
            target = cache / "cargo-target"
            subprocess.run(
                ["cargo", "build", "--locked", "--target-dir", target], cwd=adapter, check=True
            )
            shutil.copy(target / "debug/aufheben-baseline", cache / "rust-baseline")
            return
        if name == "nassersala":
            lib = cache / "libhegel-0.43.1.a"
            fetch(
                lib,
                "https://github.com/hegeldev/hegel-rust/releases/download/libhegel-v0.43.1/"
                "libhegel-linux-amd64.a",
                "636277ef6c0a1520abeffc303f58fdf1683f0dba048afd76494a346bb366e2d8",
            )
            header = source / "Vendor/CHegel.xcframework/macos-arm64/CHegel.framework/Headers/hegel.h"
            verify(header, "39fe7b089ecb0aea5638bb28b50adfb59de4ecd86cc46fb9d71ced3428709add")
            shutil.copy(header, base)
            (base / "module.modulemap").write_text('module CHegel { header "hegel.h" export * }')
            (base / "Darwin.swift").write_text("@_exported import Glibc\n")
            subprocess.run(
                ["swiftc", "-emit-module", "-module-name", "Darwin", "Darwin.swift"],
                cwd=base,
                check=True,
            )
            opts = ["swiftc", "-parse-as-library", "-I", "."]
            subprocess.run(
                [
                    *opts,
                    "-package-name",
                    "hegel_swift",
                    "-swift-version",
                    "6",
                    "-module-name",
                    "Hegel",
                    "-emit-module",
                    "-emit-library",
                    "-static",
                    *sorted((source / "Sources/Hegel").glob("*.swift")),
                ],
                cwd=base,
                check=True,
            )
            subprocess.run(
                [
                    *opts,
                    HERE / "workers/Protocol.swift",
                    HERE / "workers/Nassersala.swift",
                    "libHegel.a",
                    lib,
                    "-o",
                    cache / "nassersala-baseline",
                ],
                cwd=base,
                check=True,
            )
            return
        if name == "semantical":
            bundle = cache / "ch.zip"
            fetch(
                bundle,
                "https://github.com/valwalt/hegel-swift/releases/download/artifacts-0.53.3/"
                "CHegel-0.53.3.artifactbundle.zip",
                "43f0a54c971fff90bfa4132e2c3300825b7aeae6fccf570eb4e9206a01ae943a",
            )
            with zipfile.ZipFile(bundle) as z:
                z.extractall(base)
            root = base / "CHegel.artifactbundle"
            opts = ["swiftc", "-parse-as-library", "-I", root / "include"]
            features = (
                "ExistentialAny",
                "InternalImportsByDefault",
                "MemberImportVisibility",
                "InferIsolatedConformances",
                "NonisolatedNonsendingByDefault",
                "ImmutableWeakCaptures",
            )
            flags = [arg for feature in features for arg in ("-enable-upcoming-feature", feature)]
            subprocess.run(
                [
                    *opts,
                    "-package-name",
                    "hegel_swift",
                    "-swift-version",
                    "6",
                    "-module-name",
                    "Hegel",
                    "-emit-module",
                    "-emit-library",
                    "-static",
                    *flags,
                    *sorted((source / "Sources/Hegel").glob("*.swift")),
                ],
                cwd=base,
                check=True,
            )
            subprocess.run(
                [
                    *opts,
                    "-I",
                    ".",
                    HERE / "workers/Protocol.swift",
                    HERE / "workers/Semantical.swift",
                    "libHegel.a",
                    root / "x86_64-unknown-linux-gnu/libhegel_c.a",
                    "-o",
                    cache / "semantical-baseline",
                ],
                cwd=base,
                check=True,
            )
            return
        if name == "lean":
            source.rename(base / "upstream")
            for file in ("lakefile.toml", "Main.lean"):
                shutil.copy(HERE / "workers" / file, base)
            shutil.copy(base / "upstream/lean-toolchain", base)
            subprocess.run(["lake", "build", "baseline"], cwd=base, check=True)
            shutil.copy(base / ".lake/build/bin/baseline", cache / "lean-baseline")
            return
        if name == "odin":
            core = cache / "odin-core.tar.gz"
            fetch(
                core,
                "https://codeload.github.com/hegeldev/hegel-rust/tar.gz/refs/tags/libhegel-v0.43.7",
                "9852ee6c87fc6df295f05626cf47a8211062f386ebf52b19f429267d00c065a9",
            )
            with tarfile.open(core) as tar:
                tar.extractall(base / "engine", filter="data")
            (engine,) = (base / "engine").iterdir()
            target = cache / "cargo-target"
            subprocess.run(
                ["cargo", "build", "--locked", "--release", "-p", "hegeltest-c", "--target-dir", target],
                cwd=engine,
                check=True,
            )
            lib = source / "hegel/libhegel/lib"
            lib.mkdir(exist_ok=True)
            shutil.copy(target / "release/libhegel_c.a", lib)
            subprocess.run(
                [
                    "odin",
                    "build",
                    HERE / "workers/odin.odin",
                    "-file",
                    f"-collection:baseline={source}",
                    "-build-mode:obj",
                    "-out:odin.o",
                ],
                cwd=base,
                check=True,
            )
            subprocess.run(
                [
                    "gcc",
                    "-no-pie",
                    *sorted(base.glob("*.o")),
                    lib / "libhegel_c.a",
                    "-ldl",
                    "-lpthread",
                    "-lm",
                    "-o",
                    cache / "odin-baseline",
                ],
                check=True,
            )
            return
        if name == "clojure":
            work = base / "clj"
            shutil.copytree(source / "src", work / "src")
            for artifact, digest in CLOJURE_JARS.items():
                jar = cache / (Path(artifact).name + ".jar")
                fetch(jar, f"https://repo.maven.apache.org/maven2/{artifact}.jar", digest)
                shutil.copy(jar, work)
            with zipfile.ZipFile(work / "hegel-0.11.1.jar") as jar:
                (work / "libhegel.so").write_bytes(jar.read("native/linux-amd64/libhegel.so"))
        elif name == "elixir":
            env = dict(os.environ, MIX_ENV="prod")
            env.pop("CARGO_TARGET_DIR", None)
            subprocess.run(
                ["mix", "deps.get", "--only", "prod", "--check-locked"], cwd=source, env=env, check=True
            )
            subprocess.run(["mix", "compile"], cwd=source, env=env, check=True)
            work = base / "app"
            shutil.copytree(source / "_build/prod/lib/hegel/ebin", work / "hegel/ebin")
            shutil.copytree(source / "priv", work / "hegel/priv")
        elif name == "erlang":
            work = base / "erl"
            work.mkdir()
            target = cache / "cargo-target"
            subprocess.run(
                ["cargo", "build", "--release", "--locked", "--target-dir", target],
                cwd=source / "native/hegel_nif",
                check=True,
            )
            shutil.copy(target / "release/libhegel_nif.so", work)
            subprocess.run(
                [
                    "erlc",
                    "-o",
                    work,
                    *sorted((source / "src").glob("*.erl")),
                    HERE / "workers/baseline.erl",
                ],
                check=True,
            )
        elif name in ("csharp", "fsharp"):
            pkg = "fsharp.core.8.0.403.nupkg"
            fetch(
                cache / pkg,
                f"https://api.nuget.org/v3-flatcontainer/fsharp.core/8.0.403/{pkg}",
                "dd7490a7b254394e53ea0bd241735f045e2de20697e09e31bac847f9c7ccf661",
            )
            adapter = base / "adapter"
            adapter.mkdir()
            for file in ("Baseline.fs", "Baseline.fsproj"):
                shutil.copy(HERE / "workers" / file, adapter)
            subprocess.run(
                [
                    "dotnet",
                    "publish",
                    "-o",
                    base / "out",
                    "--source",
                    cache,
                    "-p:NuGetAudit=false",
                    "-p:HegelNativesSource=skip",
                    f"-p:Frontend={source}/frontends/csharp/src",
                ],
                cwd=adapter,
                check=True,
            )
            work = base / "out"
        elif name == "cpp":
            fetch(
                cache / "json.hpp",
                "https://raw.githubusercontent.com/nlohmann/json/v3.12.0/single_include/nlohmann/json.hpp",
                "aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63",
            )
            cpp = source / "frontends/cpp"
            subprocess.run(
                [
                    "g++",
                    "-std=c++20",
                    "-pthread",
                    "-DHEGEL_HAS_REFLECTION=0",
                    "-DHEGEL_HAS_THROW_SITE=0",
                    "-I",
                    source / "libhegel/include",
                    "-I",
                    cpp / "include",
                    "-I",
                    cpp / "src",
                    "-iquote",
                    cache,
                    HERE / "workers/cpp.cpp",
                    *sorted((cpp / "src").glob("*.cpp")),
                    cache / filename,
                    "-o",
                    cache / "cpp-baseline",
                ],
                cwd=base,
                check=True,
            )
            return
        elif name == "go":
            work = base / "adapter"
            work.mkdir()
            module = source / "frontends/go"
            shutil.copy(module / "go.sum", work)
            shutil.copy(HERE / "workers/go.go", work / "main.go")
            (work / "go.mod").write_text(
                "module aufheben.local/baseline\ngo 1.26.12\nrequire hegel.dev/go/hegel v0.0.0\n"
                f"replace hegel.dev/go/hegel => ../{source.name}/frontends/go\n"
            )
            subprocess.run(
                ["go", "build", "-buildvcs=false", "-mod=mod", "-o", cache / "go-baseline", "."],
                cwd=work,
                check=True,
            )
            return
        elif name == "java":
            work = base / "java"
            build_java(source / "frontends/java", work, cache)
        elif name == "typescript":
            work = base / "ts"
            work.mkdir()
            upstream = source / "frontends/typescript"
            shutil.copytree(upstream / "src", work / "src")
            for file in ("tsconfig.json", "package.json", "package-lock.json"):
                shutil.copy(upstream / file, work)
            subprocess.run(
                ["npm", "ci", "--ignore-scripts", "--no-audit", "--no-fund"], cwd=work, check=True
            )
            subprocess.run(["node_modules/.bin/tsc"], cwd=work, check=True)
        else:
            work = source
        dest = cache / f"{name}-{pin}"
        if dest.exists():
            dest.rename(base / "previous")
        work.rename(dest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("names", choices=sorted(PINS.keys() - {"python"}), nargs="+")
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    for name in args.names:
        prepare(name, args.cache.resolve())
