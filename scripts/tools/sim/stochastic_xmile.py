# /// script
# requires-python = "==3.13.*"
# dependencies = ["pysd==3.14.0", "sympy==1.13.3", "networkx==3.4.2", "matplotlib==3.9.2"]
# ///
"""Stochastic twin of design/paramo_sim.xmile: the same equations, with every
fire and scar flow drawn as a Poisson count each step (tau-leaping), so many
replicates of one seed's weather and terrain show how much a run is luck.

    uv run scripts/tools/sim/stochastic_xmile.py --sim sim_out/xm_hold --reps 64
    uv run scripts/tools/sim/stochastic_xmile.py --sim sim_out/xm_hold --set kindling_seconds=20

The mean-field model (run_xmile.py) gives the expected run; this gives the
spread around it. It is a twin, not the sim: it has demographic luck (whether
a spark catches, how many neighbours it lights) but not spatial luck (where a
spark lands relative to rivers and patch edges). Its spread is checked against
balance_sim --fire-salt replicates before it is used (dev-notes/sim-model.md).

Equations are read from the XMILE and compiled with sympy to numpy, vectorised
over replicates. Exogenous inputs (rain, day_rain, prev_day_rain) and terrain
constants come from run_xmile.load_sim, exactly as in the mean-field runs.
"""
from __future__ import annotations

import argparse
import math
import re
import statistics
import sys
from pathlib import Path

import numpy as np
import sympy as sp

sys.path.insert(0, str(Path(__file__).resolve().parent))
import render_xmile as rx  # noqa: E402  (parser and model loader)
import run_xmile as runx  # noqa: E402  (per-seed inputs)

from sympy.printing.numpy import NumPyPrinter  # noqa: E402


class _Printer(NumPyPrinter):
    """Max/Min as nested elementwise numpy.maximum/minimum: sympy's default
    stacks the arguments, which fails when a constant meets a replicate array."""

    def _nest(self, fn, args):
        out = self._print(args[0])
        for a in args[1:]:
            out = f"numpy.{fn}({out}, {self._print(a)})"
        return out

    def _print_Max(self, expr):
        return self._nest("maximum", expr.args)

    def _print_Min(self, expr):
        return self._nest("minimum", expr.args)


DT = 1 / 240
# Flows that move whole cells of fire or scar: drawn as Poisson counts.
STOCHASTIC = re.compile(r"^(ignition|catches|spread|dies_down|burnout|rain_out_\w+|douse_\w+|"
                        r"scar_age_\d+|repaint)$")


class Model:
    def __init__(self, path: Path):
        self.vars, _, _ = rx.load_model(path)
        funcs = dict(rx.FUNCS)
        funcs["int"] = sp.floor
        rx.FUNCS.clear()
        rx.FUNCS.update(funcs)          # INT is floor here, not the sign identity
        self.exprs, self.deps = {}, {}
        for n, v in self.vars.items():
            if v.kind == "stock":
                continue
            syms: dict[str, sp.Symbol] = {}
            self.exprs[n] = (rx.Parser(v.eqn, syms).parse(), syms)
            self.deps[n] = {s for s in syms if s in self.vars and self.vars[s].kind != "stock"}
        self.order = self._topo()
        self.compiled = {}
        self.stochastic = True

    def _topo(self):
        out, seen = [], set()

        def visit(n, stack=()):
            if n in seen:
                return
            if n in stack:
                raise ValueError(f"cycle through {n}")
            for d in self.deps.get(n, ()):
                visit(d, stack + (n,))
            seen.add(n)
            out.append(n)
        for n in self.exprs:
            visit(n)
        return out

    def compile(self, consts: set[str]):
        """numpy callables for everything not overridden by a constant."""
        for n in self.order:
            if n in consts or n in self.compiled:
                continue
            expr, syms = self.exprs[n]
            args = list(syms.values())
            f = sp.lambdify(args, expr, modules="numpy", printer=_Printer)
            self.compiled[n] = (f, list(syms.keys()))

    def run(self, params: dict, reps: int, rng: np.random.Generator):
        """params: name -> float, or name -> (times, values) series."""
        series = {k: v for k, v in params.items() if isinstance(v, tuple)}
        consts = {k: v for k, v in params.items() if not isinstance(v, tuple)}
        self.compile(set(consts))
        env: dict[str, np.ndarray | float] = {}
        # Stock initial values: their <eqn> evaluated once.
        stocks = [n for n, v in self.vars.items() if v.kind == "stock"]
        env["time"] = 0.0
        self._eval_all(env, consts, series, 0.0, reps, rng, initial=True)
        state = {}
        for s in stocks:
            expr, syms = (rx.Parser(self.vars[s].eqn, {}).parse(), None)
            val = float(expr.subs({sp.Symbol(k): v for k, v in env.items()
                                   if not isinstance(v, np.ndarray)})) if expr.free_symbols else float(expr)
            state[s] = np.full(reps, val)
        out = []
        steps = int(round(24 / DT))
        for i in range(steps + 1):
            t = i * DT
            env = {"time": t, **state}
            self._eval_all(env, consts, series, t, reps, rng)
            if i % 240 == 0:
                out.append({k: np.array(env[k], dtype=float) * np.ones(reps)
                            for k in ("grass_frac", "bare_cells", "burning", "tokens", "water", "loss_index")})
                out[-1]["cum_burn"] = state.get("_cum_burn", np.zeros(reps)).copy()
                out[-1]["cum_ign"] = state.get("_cum_ign", np.zeros(reps)).copy()
            if i == steps:
                break
            for s in stocks:
                v = self.vars[s]
                delta = sum(env[f] for f in v.inflows) - sum(env[f] for f in v.outflows)
                state[s] = np.maximum(state[s] + delta * DT, 0.0)
            state["_cum_burn"] = state.get("_cum_burn", 0) + env["burnout"] * DT
            state["_cum_ign"] = state.get("_cum_ign", 0) + (env["ignition"] + env["spread"]) * DT
        return out

    def _eval_all(self, env, consts, series, t, reps, rng, initial=False):
        for n in self.order:
            if n in consts:
                env[n] = consts[n]
                continue
            if n in series:
                ts, vs = series[n]
                env[n] = float(np.interp(t, ts, vs))
                continue
            f, names = self.compiled[n]
            try:
                val = f(*[env.get(a, 0.0) for a in names])
            except (ZeroDivisionError, FloatingPointError):
                val = 0.0
            v = self.vars[n]
            if v.gf is not None:
                lo, hi = v.gf_x if hasattr(v, "gf_x") else (0.0, 1.0)
                xs = np.linspace(lo, hi, len(v.gf))
                val = np.interp(val, xs, v.gf)
            if not initial and self.stochastic and v.kind == "flow" and STOCHASTIC.match(n):
                lam = np.clip(np.asarray(val, dtype=float) * np.ones(reps) * DT, 0, None)
                val = rng.poisson(lam) / DT
            env[n] = val


def gf_ranges(path: Path, model: Model):
    """Attach each graphical function's x range (xscale) for interpolation."""
    import xml.etree.ElementTree as ET
    root = ET.parse(path).getroot()
    for el in root.iter():
        if el.tag.endswith("}aux") or el.tag.endswith("}flow"):
            g = el.find(f"{{{rx.NS['x']}}}gf")
            if g is not None:
                xs = g.find(f"{{{rx.NS['x']}}}xscale")
                model.vars[rx.canon(el.get("name"))].gf_x = (float(xs.get("min")), float(xs.get("max")))


def seed_params(inp: dict) -> dict:
    out = {}
    for k, v in inp.items():
        if hasattr(v, "index"):
            out[rx.canon(k)] = (np.asarray(v.index, dtype=float), np.asarray(v.values, dtype=float))
        else:
            out[rx.canon(k)] = float(v)
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--sim", type=Path, required=True, help="balance_sim dir (weather + terrain)")
    ap.add_argument("--reps", type=int, default=64)
    ap.add_argument("--seeds", type=int, default=12)
    ap.add_argument("--set", action="append", default=[], metavar="NAME=VALUE")
    ap.add_argument("--mean-field", action="store_true",
                    help="no Poisson draws: must reproduce run_xmile.py (the twin's self-check)")
    a = ap.parse_args()
    np.seterr(all="ignore")
    params = {rx.canon(k): float(v) for k, v in (s.split("=", 1) for s in a.set)}
    m = Model(rx.MODEL)
    m.stochastic = not a.mean_field
    if a.mean_field:
        a.reps = 2
    gf_ranges(rx.MODEL, m)
    seeds, inputs, _ = runx.load_sim([a.sim])
    rng = np.random.default_rng(0)
    spreads = {"grass_frac": [], "bare_cells": [], "daily_ign": []}
    means = {"grass_mean": [], "burnt": []}
    for s in seeds[: a.seeds]:
        days = m.run({**seed_params(inputs[s]), **params}, a.reps, rng)
        g = np.stack([d["grass_frac"] for d in days[1:]])       # day x rep
        b = np.stack([d["bare_cells"] for d in days[1:]])
        ci = np.stack([d["cum_ign"] for d in days])
        ign = np.diff(ci, axis=0)
        for k, arr in (("grass_frac", g), ("bare_cells", b), ("daily_ign", ign)):
            spreads[k].append(float(np.sqrt(np.mean(np.var(arr, axis=1, ddof=1)))))
        means["grass_mean"].append(float(g.mean()))
        means["burnt"].append(float(days[-1]["cum_burn"].mean()))
        print(f"seed {s}: grass mean {g.mean():.3f}  one run's spread: grass {spreads['grass_frac'][-1]:.3f}"
              f"  bare {spreads['bare_cells'][-1]:.1f}  daily ignitions {spreads['daily_ign'][-1]:.1f}")
    print("mean over seeds: " + ", ".join(f"{k} {statistics.mean(v):.3f}" for k, v in means.items())
          + " | one run's spread: " + ", ".join(f"{k} {statistics.mean(v):.3f}" for k, v in spreads.items()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
