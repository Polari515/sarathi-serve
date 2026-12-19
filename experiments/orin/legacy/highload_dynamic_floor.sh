#!/bin/bash
set -eo pipefail
base="$HOME/ctl/QoServe_ORIN"
work="$base/highload_ablation"
exec 9>"$work/matrix.lock"
flock 9
trap 'echo $? > "$work/floor.exit"' EXIT
floor_source="$work/floor_source"
runner="$work/run_floor.sh"
if [[ ! -e "$runner" ]]; then
    cp -a --reflink=auto "$base/code_lowload_ablation/source" "$floor_source"
    python3 - "$floor_source/sarathi/core/scheduler/deadline_scheduler.py" <<'PYCODE'
import sys
from pathlib import Path
path = Path(sys.argv[1])
source = path.read_text()
old = "        # Binary search through the predefined token space\n"
assert source.count(old) == 1
new = """        # Experiment: raise the minimum total-token candidate without changing the predictor.
        floor = int(os.environ.get("QOSERVE_DYNAMIC_FLOOR", "128"))
        token_search_space = [n for n in token_search_space if n >= floor] or token_search_space[-1:]

"""
source = source.replace(old, new + old)
compile(source, str(path), "exec")
path.write_text(source)
PYCODE
    sed 's|/code_lowload_ablation/source"|/highload_ablation/floor_source"|' "$base/code_lowload_ablation/run_one.sh" > "$runner"
    grep -Fq 'highload_ablation/floor_source' "$runner"
    bash -n "$runner"
fi
export QOSERVE_OUTPUT_BASE="$work/runs"
export QOSERVE_TRACE_FILE="$base/source/data/processed_traces/azure_code_context8192_week_2048.csv"
for seed in 43 42 44; do
    for floor in 256 512; do
        name="floor${floor}"
        dir="$QOSERVE_OUTPUT_BASE/code/${name}_q1.5_seed${seed}_n128"
        [[ ! -f "$dir/paired.done" ]] || continue
        mkdir -p "$dir"
        echo "$(date -Is) start seed=$seed $name"
        QOSERVE_VARIANT="$name" QOSERVE_ALPHA=0.008 QOSERVE_RELEGATE=1 \
            QOSERVE_DYNAMIC_CAP=2552 QOSERVE_DYNAMIC_FLOOR="$floor" \
            QOSERVE_SCHEDULE_TRACE="$dir/schedule.jsonl" \
            bash "$runner" code deadline 1.5 "$seed" 128
        test -s "$dir/schedule.jsonl"
        python3 "$base/sarathi_compare_validate.py" "$dir" "$base/week_experiments_8192/code/deadline_q1.5_seed${seed}_n128"
        touch "$dir/paired.done"
        python3 "$base/highload_tail_comparison.py" "$base" --adjusted > "$work/analysis.tmp"
        mv "$work/analysis.tmp" "$work/analysis.json"
        echo "$(date -Is) complete seed=$seed $name"
    done
done
