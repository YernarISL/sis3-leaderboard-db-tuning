#!/usr/bin/env python3
"""Charts for the report (matplotlib). Usage: charts.py <results_dir>"""
import csv, json, os, sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

R = sys.argv[1] if len(sys.argv) > 1 else "results"
OUT = os.path.join(R, "charts"); os.makedirs(OUT, exist_ok=True)
BLUE, ORANGE, INK, INK2, GRID = "#257de0", "#f47230", "#191919", "#666666", "#e6e6e6"
plt.rcParams.update({"axes.axisbelow": True, "font.size": 10, "axes.edgecolor": INK2, "axes.labelcolor": INK,
                     "xtick.color": INK2, "ytick.color": INK2, "axes.spines.top": False,
                     "axes.spines.right": False})
cases = {c["case"]: c for c in json.load(open(os.path.join(R, "bench", "summary.json")))}

# p95 before vs after (log scale)
q = ["r_top100", "r_player", "r_rank", "r_neighbors", "r_history", "w_match"]
b = [cases["A1_mixed_before"]["per_script"][x]["p95"] for x in q]
a = [cases["A2_mixed_after"]["per_script"][x]["p95"] for x in q]
fig, ax = plt.subplots(figsize=(8, 4.2))
y = range(len(q))
ax.barh([i + 0.2 for i in y], b, height=0.38, color=ORANGE, label="BEFORE")
ax.barh([i - 0.2 for i in y], a, height=0.38, color=BLUE, label="AFTER")
for i in y:
    ax.text(b[i] * 1.1, i + 0.2, f"{b[i]:.0f} ms", va="center", fontsize=8, color=INK)
    ax.text(a[i] * 1.1, i - 0.2, f"{a[i]:.1f} ms", va="center", fontsize=8, color=INK)
ax.set_yticks(list(y), q); ax.invert_yaxis(); ax.set_xscale("log")
ax.set_xlabel("p95 latency, ms (log scale)"); ax.grid(axis="x", color=GRID)
ax.set_title("Mixed API workload, 8 clients: p95 per query", loc="left", color=INK)
ax.legend(frameon=False, loc="lower right"); fig.tight_layout()
fig.savefig(os.path.join(OUT, "p95_before_after.png"), dpi=150)

# rank query time vs rank
rows = list(csv.DictReader(open(os.path.join(R, "rank_scaling.csv"))))
xs = [int(r["rank"]) for r in rows]; ys = [float(r["ms_parallel_off"]) for r in rows]
fig, ax = plt.subplots(figsize=(7, 3.6))
ax.plot(xs, ys, color=BLUE, lw=2, marker="o", ms=8)
for x_, y_ in zip(xs, ys):
    if x_ >= 10000:
        ax.annotate(f"{y_:.1f} ms", (x_, y_), textcoords="offset points", xytext=(-10, 8), fontsize=8, color=INK)
ax.set_xlabel("player's rank"); ax.set_ylabel("COUNT(*) rank query, ms")
ax.grid(color=GRID); ax.set_title("Rank query time vs rank", loc="left", color=INK)
fig.tight_layout(); fig.savefig(os.path.join(OUT, "rank_scaling.png"), dpi=150)

# connection pooling
names = [("B1_direct_newconn", "direct,\nnew conn each req"), ("B3_bouncer_newconn", "PgBouncer,\nnew conn each req"),
         ("B2_direct_persistent", "direct,\npersistent"), ("B4_bouncer_persistent", "PgBouncer,\npersistent"),
         ("B6_bouncer_300", "PgBouncer,\n300 clients")]
tps = [cases[n]["per_script"]["r_player"]["tps"] for n, _ in names]
p99 = [cases[n]["per_script"]["r_player"]["p99"] for n, _ in names]
fig, ax = plt.subplots(figsize=(8, 3.8))
ax.bar(range(len(names)), tps, color=BLUE, width=0.6)
for i, (t, p) in enumerate(zip(tps, p99)):
    ax.text(i, t + 400, f"{t:,.0f} TPS\np99 {p:.1f} ms", ha="center", fontsize=8, color=INK)
ax.set_xticks(range(len(names)), [l for _, l in names], fontsize=8)
ax.set_ylabel("transactions / s"); ax.grid(axis="y", color=GRID); ax.set_ylim(0, max(tps) * 1.25)
ax.set_title("Connection pooling, PK lookup (32 clients, last bar 300)", loc="left", color=INK)
fig.tight_layout(); fig.savefig(os.path.join(OUT, "pooling.png"), dpi=150)
print("charts ->", OUT)
