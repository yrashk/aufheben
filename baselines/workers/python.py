"""Run the installed, unmodified PyO3 wheel in an isolated interpreter."""
import importlib.metadata
import importlib.machinery
import json
from pathlib import Path
import sys

if not sys.flags.isolated:
    raise RuntimeError("use python -I")
sys.path.append(str(Path(__file__).resolve().parents[2] / "properties"))
import oracle
from reference import h, encode, record

wheel = importlib.metadata.distribution("hegeltest")
if (wheel.version != "0.6.1" or h._native.version() != "0.53.8"
        or not isinstance(h._native.__loader__, importlib.machinery.ExtensionFileLoader)
        or Path(h.__file__).resolve() != wheel.locate_file("hegel/__init__.py").resolve()):
    raise RuntimeError("expected installed hegeltest 0.6.1 with PyO3 libhegel 0.53.8")

print(json.dumps(dict(binding=wheel.version, core=h._native.version(), runtime=sys.version.split()[0])), flush=True)
for line in sys.stdin:
    case = json.loads(line)
    try:
        if "blob" in case:
            run = record(case["program"], 0, case["blob"])
        else:
            run = oracle.record(case["program"], case["seed"], case["budget"])
        result = encode(dict(trace=run["trace"], result=run["result"]))
    except Exception as exc:
        result = dict(error=repr(exc))
    print(json.dumps(result, allow_nan=False), flush=True)
