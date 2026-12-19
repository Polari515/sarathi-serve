#!/bin/bash
set -eo pipefail
base="$HOME/ctl/QoServe_ORIN"
work="$base/code_lowload_ablation"
mkdir -p "$work/runs"
cd "$work"
exec 9>matrix.lock
flock -n 9
trap 'echo $? > "$work/matrix.exit"' EXIT
runner="$work/run_one.sh"
if [[ ! -f "$runner" ]]; then
    cp -a --reflink=auto "$base/source" "$work/source"
    (cd "$work/source"; python3 "$work/prepare.py")
    sed -e 's|cd "$HOME/ctl/QoServe_ORIN/source"|cd "$HOME/ctl/QoServe_ORIN/code_lowload_ablation/source"|' \
        -e 's/deadline|edf|fcfs|srpf/deadline|deadline_no_dynamic_chunking|edf/' \
        -e 's|/\${policy}_q|/\${QOSERVE_VARIANT}_q|' \
        -e '/--deadline_scheduler_config_scheduler_type/a\ --deadline_scheduler_config_hybrid_prioritization_param "$QOSERVE_ALPHA" \\' \
        "$base/run_week_benchmark_8192.sh" > "$runner"
fi
export QOSERVE_OUTPUT_BASE="$work/runs"
export QOSERVE_TRACE_FILE="$base/source/data/processed_traces/azure_code_context8192_week_2048.csv"
run() {
    local name="$1" policy="$2" alpha="$3" relegate="$4" cap="$5"
    local dir="$QOSERVE_OUTPUT_BASE/code/${name}_q0.5_seed${seed}_n${requests}"
    [[ ! -f "$dir/ok" ]] || return 0
    mkdir -p "$dir"
    echo "$(date -Is) start $seed $name n=$requests"
    QOSERVE_VARIANT="$name" QOSERVE_ALPHA="$alpha" QOSERVE_RELEGATE="$relegate" \
        QOSERVE_DYNAMIC_CAP="$cap" QOSERVE_SCHEDULE_TRACE="$dir/schedule.jsonl" \
        bash "$runner" code "$policy" 0.5 "$seed" "$requests"
    test -s "$dir/schedule.jsonl"
    [[ $(find "$dir" -name sequence_metrics.csv | wc -l) == 1 ]]
    touch "$dir/ok"
    echo "$(date -Is) complete $seed $name n=$requests"
}
seed=42 requests=8
run smoke deadline 0.008 1 2552
requests=128
for seed in 42 43 44; do
    if [[ $seed == 43 ]]; then
        run edf edf 0 0 2552
        run full deadline 0.008 1 2552
    else
        run full deadline 0.008 1 2552
        run edf edf 0 0 2552
    fi
    run fixed deadline_no_dynamic_chunking 0.008 1 2552
    run alpha0 deadline 0 1 2552
    run no_relegate deadline 0.008 0 2552
    run cap256 deadline 0.008 1 256
done
