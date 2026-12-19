#!/bin/bash
# Single-GPU Orin experiment, using a filtered sample from the complete week.
set -eo pipefail
source "$HOME/miniconda3/etc/profile.d/conda.sh"
conda activate "$HOME/ctl/QoServe_ORIN/env"
cd "$HOME/ctl/QoServe_ORIN/source"
export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 WANDB_MODE=disabled QOSERVE_SKIP_PNG=1
dataset="$1"
policy="$2"
qps="$3"
seed="$4"
requests="${5:-128}"
case "$dataset" in code|conv) ;; *) echo 'invalid dataset' >&2; exit 2;; esac
case "$policy" in deadline|edf|fcfs|srpf) ;; *) echo 'invalid policy' >&2; exit 2;; esac
trace="${QOSERVE_TRACE_FILE:-$HOME/ctl/QoServe_ORIN/source/data/processed_traces/azure_${dataset}_context8192_week_2048.csv}"
test -s "$trace"
base="${QOSERVE_OUTPUT_BASE:-$HOME/ctl/QoServe_ORIN/week_experiments}"
output="$base/${dataset}/${policy}_q${qps}_seed${seed}_n${requests}"
mkdir -p "$output"
timeout 1800 python -m sarathi.benchmark.main \
 --output_dir "$output" --scheduler_config_type DEADLINE \
 --deadline_scheduler_config_scheduler_type "$policy" \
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
 --worker_config_gpu_memory_utilization 0.45 --deadline_scheduler_config_chunk_size 256 \
 --deadline_scheduler_config_execution_threshold 0.05 \
 --deadline_scheduler_config_execution_threshold_batched 0.4 \
 --metrics_config_keep_individual_batch_metrics --no-metrics_config_enable_chrome_trace \
 > "$output/run.log" 2>&1
