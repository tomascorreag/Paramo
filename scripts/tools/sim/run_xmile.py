# /// script
# requires-python = "==3.13.*"
# dependencies = ["pysd==3.14.0"]
# ///
"""Run design/paramo_sim.xmile with PySD, per seed against balance_sim.

    uv run scripts/tools/sim/run_xmile.py                         # default inputs (seed 1000), daily table
    uv run scripts/tools/sim/run_xmile.py --set player_douse_per_day=20
    uv run scripts/tools/sim/run_xmile.py --sim sim_out/xm_fit    # score per seed
    uv run scripts/tools/sim/run_xmile.py --sim sim_out/xm_fit --holdout sim_out/xm_hold \
        --grid spread_locality=0.9,1,1.1 --grid flaming_seconds=10,14

--sim DIR reads DIR/trace.csv and DIR/days.csv (balance_sim --per-day --trace 4)
and sim_out/xm_terrain.csv (measure_xmile_params.gd). For every seed it drives
the model with that seed's own rain series and terrain constants, then compares
end-of-day values with that seed's days.csv. Weather and terrain are inputs; the
score measures only the model's structure.

--grid fits constants by full grid search on --sim's seeds and reports the
score on --holdout's seeds, which the fit never saw. --metrics limits scoring
to some metrics (a no_fire run has no fire to score).
"""
from __future__ import annotations

import argparse
import csv
import itertools
import math
import shutil
import statistics
import sys
import tempfile
from pathlib import Path

import pandas as pd
import pysd

ROOT = Path(__file__).resolve().parents[3]
MODEL = ROOT / "design" / "paramo_sim.xmile"
TERRAIN = ROOT / "sim_out" / "xm_terrain.csv"
DT = 1 / 240
STAMPS = [round(i * DT, 9) for i in range(0, 24 * 240 + 1)]
STOCKS = ["Dryness", "Burning", "Charred", "bare_cells", "Deficit", "Tokens", "Water",
          "grass_frac", "appeal", "visitors_per_day",
          "grass_loss", "flora_loss", "water_loss", "fertile_loss", "loss_index"]
FLOWS = ["ignition", "spread", "burnout", "rain_out"]
# (model column, days.csv column, label, target). A target is the most the
# model may miss by: absolute RMSE over seed-days for levels, relative error
# of the run total for counts.
METRICS = [
    ("grass_frac", "grass_frac", "grass fraction", ("rmse", 0.05)),
    ("bare_cells", "charred", "bare cells", ("rmse", 60)),
    ("Dryness", "dryness", "dryness", ("rmse", 0.05)),
    ("Tokens", "tokens", "tokens", ("end_rel", 0.03)),
    ("Water", "water", "water", ("end_rel", 0.03)),
    ("ignitions", "ignitions", "ignitions / day", ("total_rel", 0.10)),
    ("burned_out", "burned_out", "burnouts / day", ("total_rel", 0.10)),
]
SEASON_TARGET = 0.15


def load_model():
    # PySD writes its translated .py next to the model file; translate a temp
    # copy so nothing generated lands in design/.
    tmp = Path(tempfile.mkdtemp(prefix="paramo_xmile_"))
    shutil.copy(MODEL, tmp / MODEL.name)
    return pysd.read_xmile(str(tmp / MODEL.name))


def seed_inputs(trace: pd.DataFrame, terrain: dict) -> dict:
    """PySD params for one seed: rain and day_rain as time series, terrain."""
    t = trace.sort_values("t")
    rain = pd.Series([0.0] + t.rain.tolist(), index=[0.0] + t.t.tolist())
    day = (t.t - 1e-9).floordiv(1).astype(int)
    means = t.groupby(day).rain.mean()
    def steps(lag: int) -> pd.Series:
        idx, val = [], []
        for d in range(24):
            m = float(means.get(d - lag, 0.0))
            idx += [d, d + 1 - 1e-6]
            val += [m, m]
        return pd.Series(val, index=idx)
    return {"rain": rain, "day_rain": steps(0), "prev_day_rain": steps(1),
            "grass_cells": terrain["grass_cells"], "grid_cells": terrain["grid_cells"],
            "ignition_share": terrain["ignition_share"],
            "spread_neighbours": terrain["spread_neighbours"],
            **{f"flora_start_{s}": terrain[s] for s in FLORA if s in terrain}}


FLORA = ["espeletia", "calamagrostis", "chusquea", "cortaderia", "hypericum", "arcytophyllum"]


def run(model, params: dict) -> dict[int, dict[str, float]]:
    """End-of-day stock values and per-day flow totals, days 1..24."""
    # run(params=...) sets components on the model and they stay set for the
    # next run; reload() restores the translated defaults first.
    model.reload()
    res = model.run(params=params, return_columns=STOCKS + FLOWS, return_timestamps=STAMPS)
    res.index = [round(i, 6) for i in res.index]
    out = {}
    for d in range(1, 25):
        # Flows at t, integrated over (d-1, d] the way Euler steps them.
        w = res.loc[(res.index >= d - 1) & (res.index < d - 1e-9)]
        row = res.loc[float(d)]
        out[d] = {c: float(row[c]) for c in STOCKS}
        out[d]["ignitions"] = float((w.ignition + w.spread).sum() * DT)
        out[d]["burned_out"] = float(w.burnout.sum() * DT)
        out[d]["rain_out"] = float(w.rain_out.sum() * DT)
    return out


REF_COLS = ["grass_frac", "charred", "dryness", "tokens", "water", "ignitions", "burned_out",
            "appeal"]


def load_sim(sim_dirs: list[Path]):
    """Seeds, per-seed inputs, and the reference: the per-(seed, day) mean over
    every directory. Directories are fire-luck replicates (balance_sim
    --fire-salt): same weather, terrain and crowd, so the mean estimates the
    seed's expected run, which is what a mean-field model predicts."""
    terrain = {int(r["seed"]): {k: float(v) for k, v in r.items()}
               for r in csv.DictReader(open(TERRAIN, newline=""))}
    trace = pd.read_csv(sim_dirs[0] / "trace.csv")
    reps = [pd.read_csv(d / "days.csv") for d in sim_dirs]
    seeds = sorted(reps[0].run_seed.unique())
    inputs = {s: seed_inputs(trace[trace.run_seed == s], terrain[s]) for s in seeds}
    per = [{s: {int(r.day): {c: float(getattr(r, c)) for c in REF_COLS}
                for r in d[d.run_seed == s].itertuples()} for s in seeds} for d in reps]
    ref = {s: {day: {c: statistics.mean(p[s][day][c] for p in per) for c in REF_COLS}
               for day in per[0][s]} for s in seeds}
    ref["_reps"] = per
    return seeds, inputs, ref


def noise_floor(ref, seeds, scol) -> float | None:
    """Spread of one run around its seed's expectation: RMSE of each
    replicate from the replicate mean, scaled by sqrt(K / (K - 1))."""
    per = ref["_reps"]
    k = len(per)
    if k < 2:
        return None
    sq = [(p[s][d][scol] - ref[s][d][scol]) ** 2 for p in per for s in seeds for d in ref[s]]
    return math.sqrt(statistics.mean(sq) * k / (k - 1))


def score(model, seeds, inputs, ref, params: dict, verbose: bool = False, metrics=None):
    runs = {s: run(model, {**inputs[s], **params}) for s in seeds}
    rows, fails = [], 0
    for mcol, scol, lab, (kind, target) in METRICS:
        if metrics and lab not in metrics:
            continue
        pairs = [(runs[s][d][mcol], ref[s][d][scol]) for s in seeds for d in range(1, 25) if d in ref[s]]
        rmse = math.sqrt(statistics.mean((m - r) ** 2 for m, r in pairs))
        if kind == "rmse":
            err = rmse
        elif kind == "end_rel":
            m = statistics.mean(runs[s][24][mcol] for s in seeds)
            r = statistics.mean(ref[s][24][scol] for s in seeds)
            err = (m - r) / r
        else:
            m = sum(p[0] for p in pairs)
            r = sum(p[1] for p in pairs)
            err = (m - r) / r
        ok = abs(err) <= target
        fails += not ok
        rows.append((lab, kind, err, target, ok, rmse, noise_floor(ref, seeds, scol)))
    # Season shares of fire: does the model put fire in the right seasons?
    seasons = []
    for k in range(6) if not metrics or "ignitions / day" in metrics else ():
        ds = range(4 * k + 1, 4 * k + 5)
        m = sum(runs[s][d]["ignitions"] for s in seeds for d in ds)
        r = sum(ref[s][d]["ignitions"] for s in seeds for d in ds)
        seasons.append((k, m, r))
        ok = abs(m - r) / max(r, 1) <= SEASON_TARGET
        fails += not ok
    if verbose:
        print(f"  {'metric':<16} {'kind':<9} {'error':>8} {'target':>7}  pass  daily RMSE"
              "  one run's own spread")
        for lab, kind, err, target, ok, rmse, nf in rows:
            e = f"{err:+.1%}" if kind != "rmse" else f"{err:.3f}"
            t = f"{target:.0%}" if kind != "rmse" else f"{target:g}"
            n = f"{nf:.3f}" if nf is not None else "-"
            print(f"  {lab:<16} {kind:<9} {e:>8} {t:>7}  {'yes' if ok else 'NO ':<4}  {rmse:>10.3f}  {n:>10}")
        print("  ignitions by season (model / sim):  "
              + "  ".join(f"S{k} {m:.0f}/{r:.0f} ({(m - r) / max(r, 1):+.0%})" for k, m, r in seasons))
        print(f"  targets missed: {fails}")
    return fails, rows, seasons, runs


OUTCOMES = [  # (label, function of one run's day table)
    ("grass mean", lambda r: statistics.mean(r[d]["grass_frac"] for d in r)),
    ("grass d24", lambda r: r[24]["grass_frac"]),
    ("burnt cells", lambda r: sum(r[d]["burned_out"] for d in r)),
    ("tokens d24", lambda r: r[24]["Tokens"]),
    ("water d24", lambda r: r[24]["Water"]),
    ("appeal min", lambda r: min(r[d]["appeal"] for d in r)),
    # The run's outcome (paramo_sim.xmile, "Outcome: loss"), averaged over the run.
    *[(f"{k} mean", (lambda k: lambda r: statistics.mean(r[d][k] for d in r))(k))
      for k in ("loss_index", "grass_loss", "flora_loss", "water_loss", "fertile_loss")],
]


def ensemble(model, seeds, inputs, params) -> dict[str, float]:
    """Outcomes averaged over every seed's weather and terrain."""
    runs = [run(model, {**inputs[s], **params}) for s in seeds]
    return {lab: statistics.mean(f(r) for r in runs) for lab, f in OUTCOMES}


def designer_constants() -> dict[str, float]:
    """Scalar constants in the 'Designer levers' group, from the file."""
    import xml.etree.ElementTree as ET
    ns = {"x": "http://docs.oasis-open.org/xmile/ns/XMILE/v1.0"}
    root = ET.parse(MODEL).getroot()
    var = root.find("x:model/x:variables", ns)
    group = next(g for g in var.findall("x:group", ns) if g.get("name") == "Designer levers")
    names = [e.get("name") for e in group.findall("x:entity", ns)]
    out = {}
    # days_per_season would move season boundaries under weather that is an
    # input with its seasons already baked in.
    names = [n for n in names if n != "days_per_season"]
    for el in var:
        if el.get("name") in names and el.find("x:gf", ns) is None:
            try:
                out[el.get("name")] = float(el.findtext("x:eqn", "", ns))
            except ValueError:
                pass
    return out


def objective(rows, seasons) -> float:
    """Sum of each miss as a multiple of its target: what the fit minimises."""
    return sum(abs(err) / target for _, _, err, target, _, _, _ in rows) \
        + sum(abs(m - r) / max(r, 1) / SEASON_TARGET for _, m, r in seasons)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", action="append", default=[], metavar="NAME=VALUE")
    ap.add_argument("--sim", type=Path, nargs="+", metavar="DIR",
                    help="balance_sim output dir(s); several = fire-luck replicates, averaged")
    ap.add_argument("--holdout", type=Path, nargs="+", metavar="DIR")
    ap.add_argument("--grid", action="append", default=[], metavar="NAME=V1,V2,...",
                    help="fit by full grid search on --sim's seeds")
    ap.add_argument("--sweep", action="append", default=[], metavar="NAME=V1,V2,...",
                    help="dose-response of one constant or lever, over --sim's weather")
    ap.add_argument("--sensitivity", type=float, metavar="FRAC",
                    help="one-at-a-time +/-FRAC on every designer constant")
    ap.add_argument("--metrics", default=None,
                    help="comma list of metric labels to score (default all), e.g. for no_fire runs")
    a = ap.parse_args()
    if a.metrics:
        a.metrics = set(a.metrics.split(","))
    if (a.sweep or a.sensitivity) and not a.sim:
        ap.error("--sweep and --sensitivity need --sim for the weather ensemble")
    params = {k: float(v) for k, v in (s.split("=", 1) for s in a.set)}
    model = load_model()

    if a.sim and (a.sweep or a.sensitivity):
        seeds, inputs, _ = load_sim(a.sim)
        base = ensemble(model, seeds, inputs, params)
        head = "".join(f"{lab:>13}" for lab, _ in OUTCOMES)
        print(f"{len(seeds)} seeds' weather; base: "
              + ", ".join(f"{k} {v:.3f}" for k, v in base.items()))
        for spec in a.sweep:
            name, vals = spec.split("=", 1)
            print(f"\n{name:<28}{head}")
            for v in (float(x) for x in vals.split(",")):
                e = ensemble(model, seeds, inputs, {**params, name: v})
                print(f"{v:<28g}" + "".join(f"{e[lab]:>13.3f}" for lab, _ in OUTCOMES))
        if a.sensitivity:
            f = a.sensitivity
            print(f"\nchange in outcome for constant x(1 -/+ {f:g}), as (low, high):")
            print(f"{'constant':<28}" + "".join(f"{lab:>22}" for lab, _ in OUTCOMES))
            rows = []
            for name, v in designer_constants().items():
                lo = ensemble(model, seeds, inputs, {**params, name: v * (1 - f)})
                hi = ensemble(model, seeds, inputs, {**params, name: v * (1 + f)})
                swing = abs(hi["grass mean"] - lo["grass mean"])
                rows.append((swing, name, lo, hi))
            for _, name, lo, hi in sorted(rows, reverse=True):
                print(f"{name:<28}" + "".join(
                    f"{lo[lab] - base[lab]:>+11.3f}{hi[lab] - base[lab]:>+11.3f}" for lab, _ in OUTCOMES))
        return 0

    if a.sim:
        seeds, inputs, ref = load_sim(a.sim)
        if a.grid:
            # Full grid over every --grid NAME=v1,v2,... on --sim's seeds,
            # scored by objective(); the held-out seeds never enter it.
            names = [g.split("=", 1)[0] for g in a.grid]
            values = [[float(v) for v in g.split("=", 1)[1].split(",")] for g in a.grid]
            best = None
            for combo in itertools.product(*values):
                p = {**params, **dict(zip(names, combo))}
                _, rows, seasons, _ = score(model, seeds, inputs, ref, p, metrics=a.metrics)
                o = objective(rows, seasons)
                if best is None or o < best[0]:
                    best = (o, combo)
            params.update(dict(zip(names, best[1])))
            print("fit: " + ", ".join(f"{n} = {v:g}" for n, v in zip(names, best[1]))
                  + f"  (objective {best[0]:.2f})")
        print(f"{a.sim[0]}: {len(seeds)} seeds x {len(a.sim)} fire-luck runs")
        fails, *_ = score(model, seeds, inputs, ref, params, verbose=True, metrics=a.metrics)
        if a.holdout:
            hs, hi, hr = load_sim(a.holdout)
            print(f"{a.holdout[0]}: {len(hs)} held-out seeds x {len(a.holdout)} fire-luck runs")
            hf, *_ = score(model, hs, hi, hr, params, verbose=True, metrics=a.metrics)
            fails += hf
        return 1 if fails else 0

    days = run(model, params)
    print(f"{'day':>3} {'dry':>6} {'grass':>6} {'appeal':>6} {'tokens':>7} {'water':>6} {'ign':>6} {'burnt':>6} {'rained':>6}")
    tot = {"ignitions": 0.0, "burned_out": 0.0, "rain_out": 0.0}
    for d, r in days.items():
        for k in tot:
            tot[k] += r[k]
        print(f"{d:>3} {r['Dryness']:>6.3f} {r['grass_frac']:>6.3f} {r['appeal']:>6.3f} {r['Tokens']:>7.1f}"
              f" {r['Water']:>6.1f} {r['ignitions']:>6.1f} {r['burned_out']:>6.1f} {r['rain_out']:>6.1f}")
    print(f"run totals: ignitions {tot['ignitions']:.0f}, burned out {tot['burned_out']:.0f}, "
          f"rained out {tot['rain_out']:.0f}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
