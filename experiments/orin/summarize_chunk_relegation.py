import json
import math
import csv
import sys
from pathlib import Path
from statistics import median

sys.path.insert(0, str(Path(__file__).parent / "legacy"))
from analyze_week import analyze


def read_trace(run, wait, cap):
    relegated = {}
    protected = {}
    first_prefill = {}
    for line in (run / "schedule.jsonl").open():
        step = json.loads(line)
        now = step["time"]
        decode = len(step["decode"])
        prefill = sum(tokens for _, tokens in step["prefill"])
        assert prefill + decode <= cap, (run, step["batch"], cap)
        for request in step["relegated"]:
            assert request not in relegated
            relegated[request] = now
        for request in step["protected"]:
            assert request not in protected and request in relegated
            assert now - relegated[request] >= wait
            protected[request] = now
        for request, _ in step["prefill"]:
            first_prefill.setdefault(request, now)
    assert set(protected) <= set(first_prefill)
    if math.isinf(wait):
        assert not protected
    return {
        "relegated": len(relegated),
        "protected": len(protected),
        "protected_before_first_prefill": sum(
            protected[r] <= first_prefill[r] for r in protected
        ),
    }


def summarize(run):
    config = dict(line.split("=", 1) for line in (run / "variant.txt").read_text().splitlines())
    trace = read_trace(run, float(config["wait_s"]), int(config["cap"]))
    metrics = analyze(run)
    path, = run.rglob("sequence_metrics.csv")
    with path.open(newline="") as stream:
        strict = [row for row in csv.DictReader(stream) if int(row["request_tier"]) == 0]
    return {
        "run": run.name,
        "seed": metrics["seed"],
        "passes": metrics["slo_passed"],
        "passed_per_s": metrics["slo_passed_per_elapsed_s"],
        "strict_ttft_p50_s": metrics["tier"]["0"]["p50_slo_latency_s"],
        "strict_ttft_p95_s": metrics["tier"]["0"]["p95_slo_latency_s"],
        "strict_ttft_p99_s": metrics["tier"]["0"]["p99_slo_latency_s"],
        "strict_wait_median_s": median(float(r["request_scheduling_delay"]) for r in strict),
        "strict_ttft_misses": sum(float(r["prefill_e2e_time"]) > 6 for r in strict),
        "strict_slo_passes": metrics["tier"]["0"]["count"] - metrics["tier"]["0"]["failed"],
        "strict_gap_over_50ms": metrics["strict_gaps_above_50ms"],
        "strict_gap_count": metrics["strict_gap_count"],
        **trace,
    }


if __name__ == "__main__":
    if sys.argv[1] == "--verify":
        print(read_trace(Path(sys.argv[2]), float(sys.argv[3]), int(sys.argv[4])))
    else:
        rows = [summarize(marker.parent) for marker in sorted(Path(sys.argv[1]).glob("*_n128/paired.done"))]
        print(json.dumps(rows, indent=2))
