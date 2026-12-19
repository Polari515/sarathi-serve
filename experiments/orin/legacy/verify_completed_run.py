"""Verify one completed run before transferring suite supervision."""
import csv
import hashlib
import sys
from pathlib import Path

run, count, trace, runner = Path(sys.argv[1]), int(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4])
sequences = list(run.glob('**/sequence_metrics.csv'))
tokens = list(run.glob('**/decode_token_execution_plus_preemption_time_list.csv'))
if len(sequences) != 1 or len(tokens) != 1:
    raise SystemExit('missing or ambiguous metrics')
with sequences[0].open(newline='') as f:
    rows = list(csv.DictReader(f))
if len(rows) != count or any(int(float(r.get('request_num_ignored') or 0)) for r in rows):
    raise SystemExit('incomplete or ignored requests')
with tokens[0].open(newline='') as f:
    token_count = sum(1 for _ in csv.DictReader(f))
expected = sum(int(float(r['request_num_decode_tokens'])) for r in rows)
if token_count != expected:
    raise SystemExit(f'incomplete tokens: {token_count}/{expected}')
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
(run / 'verified.done').write_text(f'requests={count} tokens={token_count}\ntrace_sha256={sha(trace)}\nrunner_sha256={sha(runner)}\n')
print(f'verified {len(rows)} requests and {token_count} token records')
