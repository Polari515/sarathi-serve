#!/bin/bash
set -eo pipefail
base="$HOME/ctl/QoServe_ORIN"
source "$HOME/miniconda3/etc/profile.d/conda.sh"
conda activate "$base/env"
cd "$base/source"
export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 WANDB_MODE=disabled QOSERVE_SKIP_PNG=1
dataset="$1"
qps="$2"
seed="$3"
requests="$4"
chunk="$5"
trace="$base/source/data/processed_traces/azure_${dataset}_context8192_week_2048.csv"
output="$base/sarathi_comparison/${dataset}/sarathi${chunk}_q${qps}_seed${seed}_n${requests}"
mkdir -p "$output"
timeout 1800 python -m sarathi.benchmark.main \
 --output_dir "$output" --scheduler_config_type SARATHI \
 --sarathi_scheduler_config_chunk_size "$chunk" \
 --interval_generator_config_type POISSON --poisson_request_interval_generator_config_qps "$qps" \
 --seed "$seed" --synthetic_request_generator_config_seed "$seed" \
 --poisson_request_interval_generator_config_seed "$seed" \
 --trace_request_length_generator_config_seed "$seed" \
 --synthetic_request_generator_config_num_requests "$requests" \
 --worker_config_attention_backend FLASHINFER --length_generator_config_type TRACE \
 --request_generator_config_type SYNTHETIC --trace_request_length_generator_config_trace_file "$trace" \
 --model_config_model "$HOME/ctl/offline_resources/LLM_models/Meta-Llama-3-8B-Instruct" \
 --model_config_load_format DUMMY --model_config_max_model_len 8192 --model_config_dtype float16 \
 --parallel_config_pipeline_parallel_size 1 --parallel_config_tensor_parallel_size 1 \
 --worker_config_gpu_memory_utilization 0.45 \
 --metrics_config_keep_individual_batch_metrics --no-metrics_config_enable_chrome_trace \
 > "$output/run.log" 2>&1
python "$base/verify_completed_run.py" "$output" "$requests" "$trace" "$base/sarathi_comparison.sh"
