"""Prepare original Rust-backed consumers in a dedicated external cache."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
DEFAULT = Path.home() / ".cache/aufheben/baselines"
PIN = "d5c3c7388768de8c039a46bc09edb44344ec438f"
PINS = dict(python="hegeltest==0.6.1", go=PIN, typescript=PIN,
            meganemura="cdf4dccd8ffa33e53d7c1241d9fe64cd36c9cd0c",
            hiasinho="35927a2f4bde5af2de485ad9b4495ba6da108e6d")
ARCHIVES = {
    PIN: ("hegeldev/hegel", "7fa7998e0a14a48aea3d64718867d4e00b389a0aec775b4be06f0c2048c27ceb"),
    PINS["meganemura"]: ("meganemura/hegel-ruby", "29c052bd4cbb5c9061acdf0aada9568e40238a90f2d488e23ac8d453dd867eea"),
    PINS["hiasinho"]: ("hiasinho/hegel-ruby", "2439c5fd00630d4c51e395c62a51113f186c5433a08f7aad1ae725d32f03477d"),
}
CORES = {
    "0.53.8": ("core.so", "hegel/releases/download/libhegel/0.53.8",
               "148139caa60916fc1106f206e385f06b6823b039167d5db3aef144ab8f7164c5"),
    "0.44.0": ("old.so", "hegel-rust/releases/download/libhegel-v0.44.0",
               "c2baf69815c3cb7ebbcc690f6d721e21056ce278651d26e9e8c5ba795e2ce48c"),
}


def version(name):
    return "0.44.0" if name == "hiasinho" else "0.53.8"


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


def prepare(name, cache):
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
        source, = base.iterdir()
        if name == "go":
            work = base / "adapter"
            work.mkdir()
            module = source / "frontends/go"
            shutil.copy(module / "go.sum", work)
            shutil.copy(HERE / "workers/go.go", work / "main.go")
            (work / "go.mod").write_text(
                "module aufheben.local/baseline\ngo 1.26.12\nrequire hegel.dev/go/hegel v0.0.0\n"
                f"replace hegel.dev/go/hegel => ../{source.name}/frontends/go\n")
            subprocess.run(["go", "build", "-buildvcs=false", "-mod=mod", "-o",
                            cache / "go-baseline", "."], cwd=work, check=True)
            return
        if name == "typescript":
            work = base / "ts"
            work.mkdir()
            upstream = source / "frontends/typescript"
            shutil.copytree(upstream / "src", work / "src")
            for file in ("tsconfig.json", "package.json", "package-lock.json"):
                shutil.copy(upstream / file, work)
            subprocess.run(["npm", "ci", "--ignore-scripts", "--no-audit", "--no-fund"],
                           cwd=work, check=True)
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
