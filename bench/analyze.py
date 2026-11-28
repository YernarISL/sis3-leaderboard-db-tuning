#!/usr/bin/env python3
"""Turn pgbench per-transaction logs into p50/p95/p99 tables.

pgbench --log line format:
  client_id  transaction_no  latency_us  script_no  epoch_s  epoch_us  [schedule_lag_us]
Usage: analyze.py <results_dir>    (expects <case>/meta.txt + <case>/log.*)
"""
import glob, json, math, os, sys

def pct(sorted_vals, p):
    # nearest-rank percentile
    if not sorted_vals:
        return float('nan')
    k = max(0, math.ceil(p / 100 * len(sorted_vals)) - 1)
    return sorted_vals[k]

def load_case(d):
    meta = dict(l.strip().split('=', 1) for l in open(os.path.join(d, 'meta.txt')) if '=' in l)
    scripts = meta['scripts'].split(',')
    lat = {s: [] for s in scripts}
    t0, t1, failed = None, None, 0
    for f in glob.glob(os.path.join(d, 'log*')):
        for line in open(f):
            parts = line.split()
            if len(parts) < 6:
                continue
            us = parts[2]
            if us == 'failed' or us == 'skipped':
                failed += 1
                continue
            ts = int(parts[4]) + int(parts[5]) / 1e6
            t0 = ts if t0 is None else min(t0, ts)
            t1 = ts if t1 is None else max(t1, ts)
            lat[scripts[int(parts[3])]].append(int(us) / 1000.0)
    dur = float(meta.get('duration', (t1 - t0) if t0 else 1))
    out = {'case': os.path.basename(d), 'meta': meta, 'failed': failed, 'per_script': {}}
    for s, v in lat.items():
        v.sort()
        out['per_script'][s] = {
            'n': len(v), 'tps': round(len(v) / dur, 1),
            'p50': pct(v, 50), 'p95': pct(v, 95), 'p99': pct(v, 99),
            'max': v[-1] if v else float('nan'),
        }
    return out

def fmt(x):
    if isinstance(x, float) and math.isnan(x):
        return '-'
    return f'{x:.2f}' if x < 100 else f'{x:.0f}'

if __name__ == '__main__':
    root = sys.argv[1] if len(sys.argv) > 1 else 'results/bench'
    cases = [load_case(d) for d in sorted(glob.glob(os.path.join(root, '*'))) if os.path.isfile(os.path.join(d, 'meta.txt'))]
    json.dump(cases, open(os.path.join(root, 'summary.json'), 'w'), indent=1)
    lines = []
    for c in cases:
        lines.append(f"\n### {c['case']}  —  {c['meta'].get('desc','')}\n")
        if c['failed']:
            lines.append(f"failed transactions: {c['failed']}\n")
        lines.append('| query | count | TPS | p50 ms | p95 ms | p99 ms | max ms |')
        lines.append('|---|---:|---:|---:|---:|---:|---:|')
        for s, r in c['per_script'].items():
            lines.append(f"| {s} | {r['n']} | {r['tps']} | {fmt(r['p50'])} | {fmt(r['p95'])} | {fmt(r['p99'])} | {fmt(r['max'])} |")
    open(os.path.join(root, 'summary.md'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
