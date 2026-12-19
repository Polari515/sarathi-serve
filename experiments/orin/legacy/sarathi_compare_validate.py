import csv
import json
import math
import statistics
import sys
from pathlib import Path

from analyze_week import analyze


def match(a, b):
    left = sorted(a["metadata"], key=lambda row: row[0])
    right = sorted(b["metadata"], key=lambda row: row[0])
    if len(left) != len(right):
        raise ValueError("request counts differ")
    for x, y in zip(left, right):
        if x[:4] != y[:4]:
            raise ValueError(f"request metadata mismatch: {x} {y}")
        if x[4] or y[4]:
            if not x[4] or not y[4] or not math.isclose(float(x[4]), float(y[4]), abs_tol=1e-6):
                raise ValueError(f"arrival gap mismatch: {x} {y}")


if sys.argv[1] != "--summary":
    match(analyze(Path(sys.argv[1])), analyze(Path(sys.argv[2])))
    print("paired workload verified")
    sys.exit()

root, baseline = map(Path, sys.argv[2:])
results = []
for dataset in ("code", "conv"):
    for qps in ("0.5", "1.5", "3.0"):
        baseline_qps = "3" if qps == "3.0" else qps
        runs = {policy: [] for policy in ("sarathi256", "deadline", "edf", "fcfs")}
        for seed in (42, 43, 44):
            sarathi = analyze(root / dataset / f"sarathi256_q{qps}_seed{seed}_n128")
            runs["sarathi256"].append(sarathi)
            for policy in ("deadline", "edf", "fcfs"):
                other = analyze(baseline / dataset / f"{policy}_q{baseline_qps}_seed{seed}_n128")
                match(sarathi, other)
                runs[policy].append(other)
        for policy, rows in runs.items():
            med = statistics.median
            results.append({
                "dataset": dataset, "qps": qps, "policy": policy,
                "runs": len(rows),
                "pass_rate": med(row["slo_passed"] / row["requests"] for row in rows),
                "passed_per_s": med(row["slo_passed_per_elapsed_s"] for row in rows),
                "strict_ttft_p50_s": med(row["tier"]["0"]["p50_slo_latency_s"] for row in rows),
                "strict_ttft_p95_s": med(row["tier"]["0"]["p95_slo_latency_s"] for row in rows),
            })
path = root / "comparison_summary.csv"
with path.open("w", newline="", encoding="utf-8") as stream:
    writer = csv.DictWriter(stream, fieldnames=list(results[0]))
    writer.writeheader()
    writer.writerows(results)
(root / "comparison_summary.json").write_text(json.dumps(results, indent=2))
print(f"wrote {path}")
