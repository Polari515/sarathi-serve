#!/bin/bash
set -eo pipefail
source_dir="$(cd "$(dirname "$0")/../.." && pwd)"
deployment="$(dirname "$source_dir")"
base="$HOME/ctl/QoServe_ORIN"
source "$HOME/miniconda3/etc/profile.d/conda.sh"
conda activate "$base/env"
cd "$source_dir"
export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 WANDB_MODE=disabled QOSERVE_SKIP_PNG=1
export PYTHONPATH="$source_dir:${PYTHONPATH:-}"
trace="$base/source/data/processed_traces/azure_code_context8192_week_2048.csv"
work="$deployment/chunk_relegation"
mkdir -p "$work/runs"
exec 9>"$work/matrix.lock"
flock -n 9
trap 'echo $? > "$work/matrix.exit"' EXIT
legacy="$source_dir/experiments/orin/legacy"
summary="$source_dir/experiments/orin/summarize_chunk_relegation.py"
test -s "$deployment/COMMIT"
test -s "$trace"
python -c 'import sarathi, sarathi.activation_ops; from pathlib import Path; root=Path.cwd(); assert root in Path(sarathi.__file__).absolute().parents; assert root in Path(sarathi.activation_ops.__file__).absolute().parents; print(sarathi.__file__, sarathi.activation_ops.__file__)'

run() {
    local name="$1" cap="$2" relegate="$3" wait="$4" count="$5"
    local dir="$work/runs/${name}_q1.5_seed${seed}_n${count}"
    [[ ! -f "$dir/paired.done" ]] || return 0
    mkdir -p "$dir"
    cp "$deployment/COMMIT" "$dir/COMMIT"
    printf 'cap=%s\nrelegate=%s\nwait_s=%s\nalpha=0.008\n' "$cap" "$relegate" "$wait" > "$dir/variant.txt"
    echo "$(date -Is) start seed=$seed $name n=$count"
    QOSERVE_DYNAMIC_CAP="$cap" QOSERVE_RELEGATE="$relegate" \
        QOSERVE_RELEGATION_WAIT_S="$wait" QOSERVE_SCHEDULE_TRACE="$dir/schedule.jsonl" \
        timeout 1800 python -m sarathi.benchmark.main \
        --output_dir "$dir" --scheduler_config_type DEADLINE \
        --deadline_scheduler_config_scheduler_type deadline \
        --deadline_scheduler_config_hybrid_prioritization_param 0.008 \
        --deadline_scheduler_config_chunk_size 256 \
        --deadline_scheduler_config_execution_threshold 0.05 \
        --deadline_scheduler_config_execution_threshold_batched 0.4 \
        --interval_generator_config_type POISSON --poisson_request_interval_generator_config_qps 1.5 \
        --seed "$seed" --synthetic_request_generator_config_seed "$seed" \
        --poisson_request_interval_generator_config_seed "$seed" \
        --trace_request_length_generator_config_seed "$seed" \
        --synthetic_request_generator_config_num_requests "$count" \
        --worker_config_attention_backend FLASHINFER --length_generator_config_type TRACE \
        --request_generator_config_type SYNTHETIC --trace_request_length_generator_config_trace_file "$trace" \
        --model_config_model "$HOME/ctl/offline_resources/LLM_models/Meta-Llama-3-8B-Instruct" \
        --model_config_load_format DUMMY --model_config_max_model_len 8192 --model_config_dtype float16 \
        --parallel_config_pipeline_parallel_size 1 --parallel_config_tensor_parallel_size 1 \
        --worker_config_gpu_memory_utilization 0.45 \
        --metrics_config_keep_individual_batch_metrics --no-metrics_config_enable_chrome_trace > "$dir/run.log" 2>&1
    python "$legacy/verify_completed_run.py" "$dir" "$count" "$trace" "$0"
    test -s "$dir/schedule.jsonl"
    if [[ "$count" == 128 ]]; then
        python "$legacy/sarathi_compare_validate.py" "$dir" "$base/week_experiments_8192/code/deadline_q1.5_seed${seed}_n128"
    fi
    python "$summary" --verify "$dir" "$wait" "$cap"
    touch "$dir/paired.done"
    python "$summary" "$work/runs" > "$work/analysis.tmp"
    mv "$work/analysis.tmp" "$work/analysis.json"
    echo "$(date -Is) complete seed=$seed $name n=$count"
}

seed=43
run smoke 1024 1 10 8
for seed in 43 42 44; do
    run full 2552 1 inf 128
    run cap1024 1024 1 inf 128
    run cap1024_age30 1024 1 30 128
    run age30 2552 1 30 128
    run cap1024_age10 1024 1 10 128
    run cap1024_no_relegate 1024 0 inf 128
done
