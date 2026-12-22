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
from prepare import CORES, DEFAULT, PINS, verify, version
from conformance import difference, request

PEERS = {"erlang": "odin", "nassersala": "lean"}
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
            return dict(trace=[dict(event, phase="unreported", choice_nodes=None)],
                        result=dict(status="fail", draws=draws, blob=None))
        return decode(dict(trace=[event], status="fail"))
    if full:
        return {k: run[k] for k in ("trace", "result")}
    events = [dict(draws=e["draws"], verdict=e["verdict"]) for e in run["trace"]]
    return decode(dict(trace=events, status=run["result"]["status"]))


def command(name, cache):
    if name == "python":
        return [sys.executable, "-I", "-B", HERE / "workers/python.py"]
    if name in ("rust", "odin", "lean", "semantical", "nassersala"):
        return [cache / f"{name}-baseline"]
    source = cache / f"{name}-{PINS[name]}"
    if name == "clojure":
        os.environ["HEGEL_LIBHEGEL_PATH"] = str(source / "libhegel.so")
        return ["java", "--enable-native-access=ALL-UNNAMED", "-cp", f"{source}/src:{source}/*",
                "clojure.main", HERE / "workers/clojure.clj"]
    if name == "elixir":
        return ["elixir", "--erl", "+S 2 +sss 8192 +sssdcpu 8192", "-pa", source / "hegel/ebin",
                HERE / "workers/elixir.exs"]
    if name == "erlang":
        os.environ["HEGEL_NIF_PATH"] = str(source / "libhegel_nif")
        return ["erl", "+S", "2", "+sss", "8192", "+sssdcpu", "8192", "-noshell",
                "-pa", source, "-eval", "baseline:main(), halt()."]
    filename, _, sha = CORES[version(name)]
    core = cache / filename
    verify(core, sha)
    os.environ["HEGEL_LIBRARY_PATH" if name == "hiasinho" else "HEGEL_LIBHEGEL_PATH"] = str(core)
    if name in ("csharp", "fsharp"):
        return ["dotnet", source / "Baseline.dll", name]
    if name == "java":
        return ["java", "-cp", f"{source}:{source}/*", "Baseline"]
    if name in ("go", "cpp"):
        return [cache / f"{name}-baseline"]
    if name == "typescript":
        return ["node", HERE / "workers/typescript.mjs", source]
    if name in ("meganemura", "hiasinho"):
        return ["ruby", "-I" + str(source / "lib"), HERE / "workers/ruby.rb", name]
    raise ValueError(name)


def final_replay(name, mode, target, actual):
    permitted = (name in ("go", "hiasinho") and mode == "run") or (name in ("elixir", "semantical") and mode == "replay")
    if not permitted or target["status"] != "fail":
        return False
    trace = target["trace"]
    return bool(trace and trace[-1]["verdict"] == "fail" and
                difference(dict(target, trace=trace + trace[-1:]), actual) is None)


def run_all(name, worker, peer=None):
    full = name == "python"
    identity = json.loads(worker.stdout.readline())
    if identity.get("core", version(name)) != version(name):
        raise ValueError(identity)
    if name not in ("python", "rust", "erlang", "elixir", "clojure", "odin", "lean", "semantical", "nassersala"):
        identity.update(core_binary_sha256=CORES[version(name)][2], core=version(name))
    if peer:
        peer_id = json.loads(peer.stdout.readline())
        if peer_id["core"] != identity["core"]:
            raise ValueError("expected the same core")
        identity["compared_to"] = dict(project=PEERS[name], revision=PINS[PEERS[name]], identity=peer_id)
    counts, skipped, issues, examples = Counter(), Counter(), Counter(), {}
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
            if not full and p["kind"] not in BASIC:
                skipped[p["kind"]] += 1
                continue
            if name == "hiasinho" and (p["kind"] not in {"integer", "list", "dependent"} or p.get("suppress_filter")):
                skipped["suppression" if p.get("suppress_filter") else p["kind"]] += 1
                continue
            outside = any(not -(1 << 63) <= p[k] < 1 << 63 for k in ("lo", "hi") if k in p)
            unsigned = (set(p) == {"kind", "lo", "hi"} and p["kind"] == "integer"
                        and 0 <= p["lo"] <= p["hi"] < 1 << 64)
            if name == "elixir" and p["kind"] == "weighted":
                skipped["weighted"] += 1
                continue
            if name in ("erlang", "nassersala") and p.get("suppress_filter"):
                skipped["suppression"] += 1
                continue
            if outside and (name in ("hiasinho", "erlang", "clojure", "odin", "semantical", "nassersala") or (name in ("cpp", "go", "rust") and not unsigned)):
                skipped["outside_i64"] += 1
                continue
            case = dict(program=p, seed=decode(run["seed"]),
                        budget=run.get("budget", corpus["settings"]["test_cases"]))
            for replay in ([False, True] if "blob" in run["result"] else [False]):
                mode = "replay" if replay else "run"
                if replay:
                    case = dict(case, blob=run["result"]["blob"])
                counts[mode+"s"] += 1
                actual = request(worker, case)
                target = request(peer, case) if peer else expected(run, full, replay)
                if peer and (not target.get("trace") or "error" in target):
                    raise ValueError((case, target))
                diff = difference(target, actual)
                if diff is None:
                    counts[mode+"_matches"] += 1
                    continue
                field, a, b = diff
                if final_replay(name, mode, target, actual):
                    key = "final_replay/" + p["kind"]
                    known[key] += 1
                else:
                    key = "/".join((mode, p["kind"], re.sub(r"\[\d+\]", "[]", field)))
                    issues[key] += 1
                if key not in examples:
                    examples[key] = dict(file=str(path.relative_to(ROOT)), index=index,
                                         request=case, field=field, expected=a, actual=b)
    if not counts["runs"]:
        raise ValueError("empty comparison")
    return dict(project=name, revision=PINS[name],
                identity=identity, comparison="full" if full else "callback draws, verdicts, run status",
                corpus_sha256=digest.hexdigest(), counts=counts, skipped=skipped,
                frontend_differences=known, differences=issues, witnesses=examples)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("name", choices=sorted(PINS))
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--control", action="store_true", help="Clojure vs its own Java backend")
    parser.add_argument("--peer", action="store_true", help="compare Erlang with Odin or nassersala with Lean")
    args = parser.parse_args()
    if args.peer and args.name not in PEERS:
        parser.error("--peer requires erlang or nassersala")
    cache = args.cache.resolve()
    if args.control and args.name != "clojure":
        parser.error("--control requires clojure")
    cmd = command(args.name, cache)
    if args.control:
        return subprocess.run([*cmd[:-1], HERE / "workers/replay.clj"], cwd=cache).returncode
    with ExitStack() as stack:
        def start(argv):
            return stack.enter_context(subprocess.Popen(
                argv, stdin=-1, stdout=-1, text=True, cwd=cache if args.name != "python" else HERE))
        worker = start(cmd)
        peer = start(command(PEERS[args.name], cache)) if args.peer else None
        report = run_all(args.name, worker, peer)
        for process in [worker, peer] if peer else [worker]:
            process.stdin.close()
            if process.wait(timeout=30):
                raise RuntimeError("worker failed")
    suffix = "-vs-" + PEERS[args.name] if args.peer else ""
    output = args.out or HERE / "reports" / (args.name + suffix + ".json")
    output.write_text(json.dumps(report, indent=2, sort_keys=True)+"\n")
    print(args.name, report["counts"], report["frontend_differences"], report["differences"])
    return int(bool(report["differences"] or args.strict and report["frontend_differences"]))


if __name__ == "__main__":
    raise SystemExit(main())
