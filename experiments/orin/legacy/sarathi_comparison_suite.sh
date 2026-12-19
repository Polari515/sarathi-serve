#!/bin/bash
set -euo pipefail
base="$HOME/ctl/QoServe_ORIN"
out="$base/sarathi_comparison"
mkdir -p "$out"
exec 9>"$out/suite.lock"
flock -n 9
trap 'echo $? > "$out/suite.exit"' EXIT
for dataset in code conv; do
    for qps in 0.5 1.5 3.0; do
        baseline_qps="$qps"
        [[ "$qps" != "3.0" ]] || baseline_qps="3"
        for seed in 42 43 44; do
            run="$out/$dataset/sarathi256_q${qps}_seed${seed}_n128"
            if [[ -f "$run/paired.done" ]]; then
                continue
            fi
            if [[ -d "$run" && ! -f "$run/verified.done" ]]; then
                echo "Unverified existing run requires inspection: $run" >&2
                exit 1
            fi
            echo "$(date -Is) start $dataset $qps $seed"
            if [[ ! -f "$run/verified.done" ]]; then
                bash "$base/sarathi_comparison.sh" "$dataset" "$qps" "$seed" 128 256
            fi
            python "$base/sarathi_compare_validate.py" "$run" "$base/week_experiments_8192/$dataset/deadline_q${baseline_qps}_seed${seed}_n128"
            touch "$run/paired.done"
            echo "$(date -Is) complete $dataset $qps $seed"
        done
    done
done
python "$base/sarathi_compare_validate.py" --summary "$out" "$base/week_experiments_8192"
