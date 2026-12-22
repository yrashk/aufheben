"""Compare original bindings against frozen oracles without importing any port."""

import argparse
from contextlib import ExitStack
from collections import Counter
import hashlib
import json
import os
import re
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "properties"))
from prepare import CORES, DEFAULT, PINS, SHARED_CORE, verify, version
from conformance import difference, request

PEERS = {"ocaml": "rust", "erlang": "odin", "nassersala": "lean"}
BASIC = {"integer", "affine", "boolean", "weighted", "dependent", "list"}


def decode(x):
    if isinstance(x, list):
        if len(x) == 2 and x[0] == "integer" and isinstance(x[1], str):
            n = int(x[1])
            if abs(n) < 2**63 or str(n) != x[1]:
                raise ValueError("noncanonical integer")
            return n
        return list(map(decode, x))
    if isinstance(x, dict):
        return {k: decode(v) for k, v in x.items()}
    return x


def expected(run, full, replay):
    if replay:
        draws = run["result"]["draws"]
        event = dict(draws=draws, verdict="fail")
        if full:
            return dict(
                trace=[dict(event, phase="unreported", choice_nodes=None)],
                result=dict(status="fail", draws=draws, blob=None),
            )
        return decode(dict(trace=[event], status="fail"))
    if full:
        return {k: run[k] for k in ("trace", "result")}
    events = [dict(draws=e["draws"], verdict=e["verdict"]) for e in run["trace"]]
    return decode(dict(trace=events, status=run["result"]["status"]))


def fits_i64_stream(p):
    """The adapter draws signed i64s and sums them in callback order."""
    low = high = 0
    for op, _, *bounds in p["steps"]:
        if op == "clone":
            continue
        if op == "boolean":
            lo, hi = 0, 1
        elif op == "int":
            lo, hi = bounds or (p["lo"], p["hi"])
        else:
            raise ValueError(op)
        low += lo
        high += hi
        if min(low, lo) < -(2**63) or max(high, hi) >= 2**63:
            return False
    return all(-2**63 <= p.get(k, 0) < 2**63 for k in ("fail_at", "fail_through"))


def fits_stream(p):
    """Each integer draw must fit a single Rust primitive generator."""
    for op, _, *bounds in p["steps"]:
        if op in ("clone", "boolean"):
            continue
        if op != "int":
            raise ValueError(op)
        lo, hi = bounds or (p["lo"], p["hi"])
        if not (-2**127 <= lo <= hi < 2**127 or 0 <= lo <= hi < 2**128):
            return False
    return True


def command(name, cache):
    if name == "python":
        return [sys.executable, "-I", "-B", HERE / "workers/python.py"]
    if name in ("rust", "odin", "lean", "semantical", "nassersala"):
        return [cache / f"{name}-baseline"]
    source = cache / f"{name}-{PINS[name]}"
    if name == "clojure":
        os.environ["HEGEL_LIBHEGEL_PATH"] = str(source / "libhegel.so")
        return [
            "java",
            "--enable-native-access=ALL-UNNAMED",
            "-cp",
            f"{source}/src:{source}/*",
            "clojure.main",
            HERE / "workers/clojure.clj",
        ]
    if name == "elixir":
        return [
            "elixir",
            "--erl",
            "+S 2 +sss 8192 +sssdcpu 8192",
            "-pa",
            source / "hegel/ebin",
            HERE / "workers/elixir.exs",
        ]
    if name == "erlang":
        os.environ["HEGEL_NIF_PATH"] = str(source / "libhegel_nif")
        return [
            "erl",
            "+S",
            "2",
            "+sss",
            "8192",
            "+sssdcpu",
            "8192",
            "-noshell",
            "-pa",
            source,
            "-eval",
            "baseline:main(), halt().",
        ]
    filename, _, sha = CORES[version(name)]
    core = cache / filename
    verify(core, sha)
    os.environ["HEGEL_LIBRARY_PATH" if name == "hiasinho" else "HEGEL_LIBHEGEL_PATH"] = str(core)
    if name in ("csharp", "fsharp"):
        return ["dotnet", source / "Baseline.dll", name]
    if name == "java":
        return ["java", "-cp", f"{source}:{source}/*", "Baseline"]
    if name == "haskell":
        libs = cache / "haskell-libs"
        for link in ("libhegel.so", "libhegel_c.so"):
            verify(libs / link, sha)
        os.environ["LD_LIBRARY_PATH"] = str(libs) + os.pathsep + os.environ.get("LD_LIBRARY_PATH", "")
    if name in ("go", "cpp", "haskell", "ocaml"):
        return [cache / f"{name}-baseline"]
    if name == "typescript":
        return ["node", HERE / "workers/typescript.mjs", source]
    if name in ("meganemura", "hiasinho"):
        return ["ruby", "-I" + str(source / "lib"), HERE / "workers/ruby.rb", name]
    raise ValueError(name)


def final_replay(name, mode, target, actual):
    permitted = (name in ("go", "hiasinho") and mode == "run") or (
        name in ("elixir", "semantical") and mode == "replay"
    )
    if not permitted or target["status"] != "fail":
        return False
    trace = target["trace"]
    return bool(
        trace
        and trace[-1]["verdict"] == "fail"
        and difference(dict(target, trace=trace + trace[-1:]), actual) is None
    )


def unsupported(name, p):
    if name == "python":
        return None
    kind = p["kind"]
    if name == "java" and kind in {"ipv4", "ipv6", "uuid"}:
        if "base" in p or p.get("allow_nil"):
            return "network" if "base" in p else "nil_uuid"
        return None
    if name == "java" and kind in {
        "filter", "flatmap", "permutation", "subsequence", "dict", "set", "unique",
        "sequence", "tuple", "branch", "sample", "constant", "tree", "binary", "text", "float",
    }:
        return None
    if name == "rust" and kind == "tree":
        return None if -(1 << 63) <= p["lo"] <= p["hi"] < 1 << 63 else "outside_i64"
    if name == "typescript" and kind in {"binary", "text", "float"}:
        return None
    if kind not in BASIC or (name == "elixir" and kind == "weighted"):
        return kind
    if name == "hiasinho" and kind not in {"integer", "list", "dependent"}:
        return kind
    if name in {"hiasinho", "erlang", "nassersala"} and p.get("suppress_filter"):
        return "suppression"
    if "lo" not in p:
        return None
    if name == "ocaml" and not -(1 << 62) <= p["lo"] <= p["hi"] < 1 << 62:
        return "outside_ocaml_int"
    if -(1 << 63) <= p["lo"] <= p["hi"] < 1 << 63:
        return None
    if name in {"hiasinho", "erlang", "clojure", "odin", "semantical", "nassersala", "haskell"}:
        return "outside_i64"
    if name in {"cpp", "go", "rust"}:
        if kind != "integer" or set(p) != {"kind", "lo", "hi"} or not 0 <= p["lo"] <= p["hi"] < 1 << 64:
            return "outside_i64"
    return None


def peer_case(name, case):
    # OCaml passes signed machine ints to UInt64.of_int. Rust expects the
    # identical bit pattern encoded as a JSON unsigned integer.
    if name == "ocaml":
        return dict(case, seed=case["seed"] % (1 << 64))
    return case


def read_identity(name, worker):
    identity = json.loads(worker.stdout.readline())
    if "core" not in identity and name not in {"go", "ocaml"}:
        raise ValueError("missing engine identity")
    if identity.get("core", version(name)) != version(name):
        raise ValueError(identity)
    if name in SHARED_CORE:
        identity.update(core_binary_sha256=CORES[version(name)][2], core=version(name))
    return identity


def run_all(name, worker, peer=None):
    full = name == "python"
    identity = read_identity(name, worker)
    if peer:
        peer_id = json.loads(peer.stdout.readline())
        if peer_id["core"] != identity["core"]:
            raise ValueError("expected the same core")
        identity["compared_to"] = dict(project=PEERS[name], revision=PINS[PEERS[name]], identity=peer_id)
    counts = Counter(runs=0, run_matches=0, replays=0, replay_matches=0)
    skipped, issues, examples = Counter(), Counter(), {}
    transcript = hashlib.sha256()
    known = Counter()
    digest = hashlib.sha256()
    for path in sorted((ROOT / "fixtures").rglob("*.json")):
        data = path.read_bytes()
        digest.update(data)
        corpus = json.loads(data)
        if corpus["schema"] not in (2, "oracle-values-1") or not corpus["runs"]:
            raise ValueError(path)
        for index, run in enumerate(corpus["runs"]):
            p = decode(run["program"])
            reason = unsupported(name, p)
            if reason:
                skipped[reason] += 1
                continue
            case = dict(
                program=p,
                seed=decode(run["seed"]),
                budget=run.get("budget", corpus["settings"]["test_cases"]),
            )
            for replay in [False, True] if "blob" in run["result"] else [False]:
                mode = "replay" if replay else "run"
                if replay:
                    case = dict(case, blob=run["result"]["blob"])
                if name == "ocaml":
                    seed = case["seed"]
                    if seed >= 1 << 63:
                        seed -= 1 << 64
                    if not -(1 << 62) <= seed < 1 << 62:
                        if not replay:
                            skipped["outside_ocaml_seed"] += 1
                            continue
                        seed = 0
                    case = dict(case, seed=seed)
                counts[mode + "s"] += 1
                actual = request(worker, case)
                target = request(peer, peer_case(name, case)) if peer else expected(run, full, replay)
                if peer and (not target.get("trace") or "error" in target):
                    raise ValueError((case, target))
                payload = json.dumps(
                    [case, actual], allow_nan=False, sort_keys=True, separators=(",", ":")
                )
                transcript.update(payload.encode() + b"\n")
                diff = difference(target, actual)
                if diff is None:
                    counts[mode + "_matches"] += 1
                    continue
                field, a, b = diff
                if final_replay(name, mode, target, actual):
                    key = "final_replay/" + p["kind"]
                    known[key] += 1
                else:
                    key = "/".join((mode, p["kind"], re.sub(r"\[\d+\]", "[]", field)))
                    issues[key] += 1
                if key not in examples:
                    examples[key] = dict(
                        file=str(path.relative_to(ROOT)),
                        index=index,
                        request=case,
                        field=field,
                        expected=a,
                        actual=b,
                    )
    if not counts["runs"]:
        raise ValueError("empty comparison")
    return dict(
        project=name,
        revision=PINS[name],
        identity=identity,
        comparison="full" if full else "callback draws, verdicts, run status",
        corpus_sha256=digest.hexdigest(),
        transcript_sha256=transcript.hexdigest(),
        counts=counts,
        skipped=skipped,
        frontend_differences=known,
        differences=issues,
        witnesses=examples,
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("name", choices=sorted(PINS))
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--control", action="store_true", help="isolated Clojure or TypeScript probes")
    parser.add_argument(
        "--peer", action="store_true", help="compare with another original on the same core"
    )
    args = parser.parse_args()
    if args.peer and args.name not in PEERS:
        parser.error("--peer requires one of " + ", ".join(sorted(PEERS)))
    cache = args.cache.resolve()
    if args.control and args.name not in {"clojure", "typescript"}:
        parser.error("--control requires clojure or typescript")
    cmd = command(args.name, cache)
    if args.control and args.name == "typescript":
        probe = [cmd[0], HERE / "workers/typescript-control.mjs", cmd[-1]]
        return subprocess.run(probe, cwd=cache).returncode
    if args.control:
        return subprocess.run([*cmd[:-1], HERE / "workers/replay.clj"], cwd=cache).returncode
    with ExitStack() as stack:

        def start(argv):
            return stack.enter_context(
                subprocess.Popen(
                    argv, stdin=-1, stdout=-1, text=True, cwd=cache if args.name != "python" else HERE
                )
            )

        worker = start(cmd)
        peer = start(command(PEERS[args.name], cache)) if args.peer else None
        report = run_all(args.name, worker, peer)
        for process in [worker, peer] if peer else [worker]:
            process.stdin.close()
            if process.wait(timeout=30):
                raise RuntimeError("worker failed")
    suffix = "-vs-" + PEERS[args.name] if args.peer else ""
    output = args.out or HERE / "reports" / (args.name + suffix + ".json")
    output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print(args.name, report["counts"], report["frontend_differences"], report["differences"])
    return int(bool(report["differences"] or args.strict and report["frontend_differences"]))


if __name__ == "__main__":
    raise SystemExit(main())
