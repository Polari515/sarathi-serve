from pathlib import Path


def change(source, old, new):
    if source.count(old) != 1:
        raise ValueError(f"Expected exactly one occurrence: {old}")
    return source.replace(old, new)


path = Path("sarathi/core/scheduler/deadline_scheduler.py")
source = path.read_text()
source = change(source, "import time\n", "import time\nimport json\nimport os\n")
source = change(
    source, "        self.pred_thres = 1.2\n",
    """        self.pred_thres = 1.2
        self.ablation_relegate = os.environ.get("QOSERVE_RELEGATE", "1") == "1"
        self.ablation_cap = int(os.environ.get("QOSERVE_DYNAMIC_CAP", "2552"))
        trace = os.environ.get("QOSERVE_SCHEDULE_TRACE")
        self.ablation_trace = open(trace, "w", buffering=1024 * 1024) if trace else None
""",
)
source = change(
    source, "        while self._prefill_queue:\n            seq = heapq.heappop(self._prefill_queue)\n",
    """        self.prefill_token_limit = min(
            self.prefill_token_limit, max(0, self.ablation_cap - batch_num_decode_tokens)
        )
        relegated_ids = []
        while self._prefill_queue:
            seq = heapq.heappop(self._prefill_queue)
""",
)
source = change(
    source, "            if self.scheduler_type == 'deadline' or self.scheduler_type == 'deadline_no_dynamic_chunking':",
    """            if self.ablation_relegate and self.scheduler_type in (
                "deadline", "deadline_no_dynamic_chunking"
            ):""",
)
source = change(source, "                    seq.drop += 1\n",
                "                    seq.drop += 1\n                    relegated_ids.append(seq.seq_id)\n")
source = change(
    source, "        return SchedulerOutputs(\n",
    """        if self.ablation_trace and (
            scheduled_decode_seq_list or scheduled_prefill_seq_list or relegated_ids
        ):
            self.ablation_trace.write(json.dumps({
                "batch": self._iteration_id,
                "time": now,
                "decode_slack": min_slack if scheduled_decode_seq_list else None,
                "prefill_budget": self.prefill_token_limit,
                "dynamic_estimate_s": estimated_chunk_latency,
                "decode": [seq.seq_id for seq in scheduled_decode_seq_list],
                "prefill": [[seq.seq_id, size] for seq, size in scheduled_prefill_seq_list],
                "relegated": relegated_ids,
            }, separators=(",", ":")) + "\\n")
        return SchedulerOutputs(
""",
)
compile(source, str(path), "exec")
path.write_text(source)
