#!/bin/bash
set -eo pipefail
base="$HOME/ctl/QoServe_ORIN"
work="$base/highload_ablation"
mkdir -p "$work/runs"
exec 9>"$work/matrix.lock"
flock -n 9
trap 'echo $? > "$work/matrix.exit"' EXIT
export QOSERVE_OUTPUT_BASE="$work/runs"
export QOSERVE_TRACE_FILE="$base/source/data/processed_traces/azure_code_context8192_week_2048.csv"
runner="$base/code_lowload_ablation/run_one.sh"
run() {
    local name="$1" alpha="$2" relegate="$3" cap="$4"
    local dir="$QOSERVE_OUTPUT_BASE/code/${name}_q1.5_seed${seed}_n128"
    [[ ! -f "$dir/paired.done" ]] || return 0
    mkdir -p "$dir"
    echo "$(date -Is) start seed=$seed $name"
    QOSERVE_VARIANT="$name" QOSERVE_ALPHA="$alpha" QOSERVE_RELEGATE="$relegate" \
        QOSERVE_DYNAMIC_CAP="$cap" QOSERVE_SCHEDULE_TRACE="$dir/schedule.jsonl" \
        bash "$runner" code deadline 1.5 "$seed" 128
    test -s "$dir/schedule.jsonl"
    python3 "$base/sarathi_compare_validate.py" "$dir" "$base/week_experiments_8192/code/deadline_q1.5_seed${seed}_n128"
    touch "$dir/paired.done"
    python3 "$base/highload_tail_comparison.py" "$base" --adjusted > "$work/analysis.tmp"
    mv "$work/analysis.tmp" "$work/analysis.json"
    echo "$(date -Is) complete seed=$seed $name"
}
for seed in 43 42 44; do
    run full 0.008 1 2552
    run cap1024 0.008 1 1024
    run cap256 0.008 1 256
    run no_relegate 0.008 0 2552
    run alpha0 0 1 2552
done
