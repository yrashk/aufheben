"""Optional oracle-side comparison. The Kotlin engine does not import Python."""
import subprocess

import conformance
import oracle
import reference


def programs():
    for lo, hi in [(-100, 100), (-2**63, 2**63 - 1), (-1000, 5000), (7, 7),
                   (10**15, 10**15 + 4)]:
        yield dict(kind="integer", lo=lo, hi=hi)
    yield dict(kind="boolean")
    yield dict(kind="integer", lo=-10, hi=20, even_only=True)
    yield dict(kind="dependent", lo=-100, hi=100)
    yield dict(kind="counted", lo=0, hi=10, sized=True)
    yield dict(kind="tuple", parts=[dict(kind="boolean"), dict(kind="integer", lo=-99, hi=99)])


def main():
    count = 0
    with subprocess.Popen(["./worker.sh"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True) as proc:
        for program in programs():
            for seed in (0, 1, 7, 275, 2**64 - 1):
                for budget in (1, 3, 10):
                    req = reference.encode(dict(program=program, seed=seed, budget=budget))
                    actual = conformance.request(proc, req)
                    expected = reference.encode(oracle.record(program, seed, budget))
                    mismatch = conformance.compare(expected, actual)
                    if mismatch:
                        raise ValueError(req, mismatch)
                    count += 1
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError("worker exited unsuccessfully")
    print(count, "exact traces")


if __name__ == "__main__":
    main()
