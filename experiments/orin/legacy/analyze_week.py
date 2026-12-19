"""Analyze engine-side QoS and validate request/token coverage for each run."""
import csv
import json
import re
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def read_csv(path):
    with path.open(newline='', encoding='utf-8-sig') as f:
        return list(csv.DictReader(f))


def percentile(values, p):
    if not values:
        return None
    ordered = sorted(values)
    position = (len(ordered) - 1) * p
    lower = int(position)
    upper = min(lower + 1, len(ordered) - 1)
    return ordered[lower] + (ordered[upper] - ordered[lower]) * (position - lower)


def analyze(run):
    sequence = list(run.glob('**/sequence_metrics.csv'))
    tokens = list(run.glob('**/decode_token_execution_plus_preemption_time_list.csv'))
    match = re.search(r'_q([^_]+)_seed(\d+)_n(\d+)$', run.name)
    if len(sequence) != 1 or len(tokens) != 1 or not match:
        raise ValueError('expected one sequence CSV, one token CSV and named run')
    qps, seed, requested = match.groups()
    rows = read_csv(sequence[0])
    if len(rows) != int(requested):
        raise ValueError(f'incomplete requests: {len(rows)}/{requested}')
    all_tokens = defaultdict(dict)
    for token in read_csv(tokens[0]):
        key, number = token['Decode Token Id'].rsplit('_', 1)
        index = int(number)
        if index in all_tokens[key]:
            raise ValueError(f'duplicate token index for {key}')
        all_tokens[key][index] = float(token['decode_token_execution_plus_preemption_time_list'])
    results, metadata, strict_gaps = [], [], []
    for row in rows:
        seq = row['Request Id']
        if int(float(row.get('request_num_ignored') or 0)):
            raise ValueError(f'ignored request: {seq}')
        tier = int(float(row['request_tier']))
        count = int(float(row['request_num_decode_tokens']))
        parts = all_tokens[seq]
        if set(parts) != set(range(count)):
            raise ValueError(f'incomplete token coverage for {seq}: {len(parts)}/{count}')
        ttft = float(row['prefill_e2e_time'])
        ttlt = float(row['request_e2e_time'])
        if tier == 0:
            current = ttft
            passed = ttft <= 6.0
            for index in range(1, count):
                current += parts[index]
                strict_gaps.append(parts[index])
                passed &= current <= 6.0 + index * 0.05
        else:
            passed = ttlt <= {1: 600.0, 2: 1800.0}[tier]
        results.append({'tier': tier, 'passed': bool(passed), 'ttft': ttft, 'ttlt': ttlt,
                        'prefill_tokens': int(float(row['request_num_prefill_tokens']))})
        metadata.append([seq, row['request_num_prefill_tokens'], row['request_num_decode_tokens'],
                         row['request_tier'], row['request_inter_arrival_delay']])
    log = (run / 'run.log').read_text(encoding='utf-8', errors='replace')
    elapsed_match = re.search(r'Total time taken: ([\d.]+) seconds', log)
    if not elapsed_match:
        raise ValueError('missing total elapsed time')
    elapsed = float(elapsed_match.group(1))
    groups = {}
    for tier in (0, 1, 2):
        vals = [r for r in results if r['tier'] == tier]
        latencies = [r['ttft'] if tier == 0 else r['ttlt'] for r in vals]
        groups[str(tier)] = {'count': len(vals), 'failed': sum(not r['passed'] for r in vals),
                             'median_ttft_s': statistics.median(r['ttft'] for r in vals) if vals else None,
                             'median_ttlt_s': statistics.median(r['ttlt'] for r in vals) if vals else None,
                             'p50_slo_latency_s': percentile(latencies, .50),
                             'p95_slo_latency_s': percentile(latencies, .95),
                             'p99_slo_latency_s': percentile(latencies, .99)}
    long_threshold = percentile([r['prefill_tokens'] for r in results], .90)
    length_groups = {}
    for label, predicate in [('short', lambda n: n < long_threshold), ('long', lambda n: n >= long_threshold)]:
        vals = [r for r in results if predicate(r['prefill_tokens'])]
        length_groups[label] = {'count': len(vals), 'failed': sum(not r['passed'] for r in vals)}
    return {'run': run.name, 'qps': float(qps), 'seed': int(seed), 'requests': int(requested),
            'elapsed_s': elapsed, 'slo_passed': sum(r['passed'] for r in results),
            'slo_passed_per_elapsed_s': sum(r['passed'] for r in results) / elapsed,
            'tier': groups, 'length_groups': length_groups,
            'long_threshold_run_p90_tokens': long_threshold, 'strict_gap_count': len(strict_gaps),
            'strict_gaps_above_50ms': sum(gap > .05 for gap in strict_gaps),
            'metadata': metadata}


def main():
    root = Path(sys.argv[1])
    output = []
    invalid = 0
    for run in sorted(p for p in root.glob('*/*') if p.is_dir()):
        try:
            result = analyze(run)
            result['dataset'] = run.parent.name
            output.append(result)
            print(run.parent.name, run.name, 'passed', result['slo_passed'], '/', result['requests'])
        except (ValueError, KeyError) as exc:
            invalid += 1
            print('INVALID', run, exc)
    path = root.parent / (root.name + '_analysis.json')
    path.write_text(json.dumps(output, ensure_ascii=False, indent=2), encoding='utf-8')
    print('wrote', path)
    if invalid or not output:
        raise SystemExit(f'{invalid} invalid runs, {len(output)} valid runs')


if __name__ == '__main__':
    main()
