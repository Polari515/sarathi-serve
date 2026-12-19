import csv
import json
import math
import statistics
import sys
from pathlib import Path

from analyze_week import analyze


def read_requests(run):
    path, = run.rglob("sequence_metrics.csv")
    with path.open(newline="") as stream:
        return {row["Request Id"]: row for row in csv.DictReader(stream)}


def latency(row):
    return {
        "ttft": float(row["prefill_e2e_time"]),
        "wait": float(row["request_scheduling_delay"]),
        "prefill_after_first_schedule": float(row["prefill_time_execution_plus_preemption"]),
        "input_tokens": int(row["request_num_prefill_tokens"]),
        "output_tokens": int(row["request_num_decode_tokens"]),
        "tier": int(row["request_tier"]),
    }


def summarize(base):
    report = []
    for dataset in ("code", "conv"):
        for qps, old in (("1.5", "1.5"), ("3.0", "3")):
            for seed in (42, 43, 44):
                qo_run = base / "week_experiments_8192" / dataset / f"deadline_q{old}_seed{seed}_n128"
                sarathi_run = base / "sarathi_comparison" / dataset / f"sarathi256_q{qps}_seed{seed}_n128"
                assert (sarathi_run / "paired.done").exists()
                qo, sarathi = map(read_requests, (qo_run, sarathi_run))
                strict = [key for key in qo if int(qo[key]["request_tier"]) == 0]
                tail = sorted(strict, key=lambda key: float(qo[key]["prefill_e2e_time"]), reverse=True)
                tail = tail[:math.ceil(0.05 * len(strict))]
                report.append({
                    "dataset": dataset, "qps": qps, "seed": seed, "strict_count": len(strict),
                    "tail": [{"id": key, "qoserve": latency(qo[key]), "sarathi": latency(sarathi[key])}
                             for key in tail],
                    "strict_input_median": statistics.median(int(qo[k]["request_num_prefill_tokens"]) for k in strict),
                })
    return report


def summarize_adjusted(base):
    result = []
    for marker in sorted((base / "highload_ablation/runs/code").glob("*/paired.done")):
        run = marker.parent
        metrics = analyze(run)
        requests = read_requests(run)
        strict = [key for key in requests if int(requests[key]["request_tier"]) == 0]
        tail = sorted(strict, key=lambda key: float(requests[key]["prefill_e2e_time"]), reverse=True)
        tail = tail[:math.ceil(0.05 * len(strict))]
        trace = [json.loads(line) for line in (run / "schedule.jsonl").read_text().splitlines()]
        relegation_ids = {f"0_{request}" for step in trace for request in step["relegated"]}
        result.append({
            "run": run.name, "seed": metrics["seed"], "passes": metrics["slo_passed"],
            "passed_per_s": metrics["slo_passed_per_elapsed_s"],
            "ttft_p50": metrics["tier"]["0"]["p50_slo_latency_s"],
            "ttft_p95": metrics["tier"]["0"]["p95_slo_latency_s"],
            "relegated_count": len(relegation_ids),
            "tail": [{"id": key, **latency(requests[key]), "relegated": key in relegation_ids} for key in tail],
        })
    return result


if __name__ == "__main__":
    base = Path(sys.argv[1])
    if len(sys.argv) > 2 and sys.argv[2] == "--adjusted":
        print(json.dumps(summarize_adjusted(base), indent=2))
    else:
        print(json.dumps(summarize(base), indent=2))
