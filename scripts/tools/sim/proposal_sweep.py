# /// script
# requires-python = "==3.13.*"
# dependencies = ["pysd==3.14.0", "sympy==1.13.3", "networkx==3.4.2", "matplotlib==3.9.2"]
# ///
"""Sweep the design proposals in design/paramo_sim.xmile and score each one on
what they are for: does the player matter more than luck?

    uv run scripts/tools/sim/proposal_sweep.py --sim sim_out/xm_hold [--only loss_review] [--score grass]

For every configuration:
  - expected outcomes from the mean-field model (run_xmile.py), over the
    seeds' weather and terrain, with no player and with a bot-like player;
  - skill = mean loss_index without the player minus with (--score grass:
    grass mean with minus without);
  - luck = one run's spread of the same measure around its expectation, from
    the stochastic twin (stochastic_xmile.py) with no player, scaled by
    LUCK_SCALE to the balance sim's measured spread (the twin has no spatial
    luck: 0.053 vs the sim's 0.081 grass on the same seeds; LUCK_SCALE was
    measured on grass and is UNVERIFIED for loss);
  - skill / luck, the ratio the proposals aim to raise (today 0.84 on loss,
    0.41 on grass; target 2).

Every number is a model prediction; dev-notes/sim-model.md says which have
been checked in balance_sim.
"""
from __future__ import annotations

import argparse
import statistics
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import run_xmile as rx  # noqa: E402
import stochastic_xmile as sx  # noqa: E402

LUCK_SCALE = 0.081 / 0.053   # sim fire-luck spread / twin spread, held-out seeds
PLAYER = {  # the balance sim's bot, as fitted (dev-notes/sim-model.md)
    "player_douse_per_day": 12, "player_response_seconds": 60,
    "player_plant_per_day": 0.43, "player_unlock_tokens_per_day": 2.06,
}

SPARKS_X4_SPREAD = 0.279  # iso_burn_spread(x4) on the held-out seeds (sim_out/xm_sweep_sparks.txt)
MODERATE = {  # the "all moderate" proposal set, plus fences clearing their cell
    "kindling_seconds": 40, "douse_new_fires_first": 1, "flora_fog_water_per_point": 0.02,
    "flora_fire_per_point": 0.5, "burn_survival_on": 1, "flora_appeal_weight": 0.5,
    "dryness_spread_slope": 1, "cover_dryness_effect": 0.3, "fence_firebreak_reach": 3,
    "fence_clears_flora": 1, "fence_appeal_cells": 1,
}

SWEEPS: dict[str, list[tuple[str, dict]]] = {
    "kindling": [(f"kindling {k:g} s", {"kindling_seconds": k}) for k in (1, 10, 20, 40, 60)],
    "kindling_first": [(f"kindling {k:g} s, new fires first", {"kindling_seconds": k, "douse_new_fires_first": 1})
                       for k in (1, 10, 20, 40, 60)],
    "dryness": [(f"slope {s:g}, cover {c:g}", {"dryness_spread_slope": s, "cover_dryness_effect": c})
                for s in (0, 1, 2) for c in (0, 0.3)],
    "fog": [(f"fog/pt {f:g}, plant {p:g}/d", {"flora_fog_water_per_point": f, "player_plant_per_day": p})
            for f in (0, 0.01, 0.02, 0.04) for p in (0.43, 2)],
    "flora_fire": [(f"fire/pt {f:g}, survival {s}", {"flora_fire_per_point": f, "burn_survival_on": s})
                   for f in (0, 0.5, 1, 2) for s in (0, 1)],
    "appeal": [(f"appeal weight {w:g}", {"flora_appeal_weight": w}) for w in (0, 0.5, 1)],
    "fences": [(f"fence {n:g}/d, reach {r:g}", {"player_fence_per_day": n, "fence_firebreak_reach": r})
               for n in (0, 1, 3) for r in (1, 3, 10)],
    # Fences at reach 3, then their costs: clearing the cell (plants and grass
    # gone) and appeal lost per tile. Fences are the player's, so this sweep
    # sets them on the player, not on the no-player arm.
    "fence_costs": [(f"{n:g}/d, clear {c}, appeal {a:g}",
                     {"fence_firebreak_reach": 3, "fence_clears_flora": c, "fence_appeal_cells": a,
                      "_player": {"player_fence_per_day": n}})
                    for n in (1, 3) for c in (0, 1) for a in (0, 1, 3, 10)],
    # Tokens bind: fences clear their cell, reach 3, priced per tile. The player
    # wants 3/day, or puts every token into fences ("all"), so fence building
    # follows income and appeal feeds back on it.
    "token_bind": [(f"{'all' if n > 100 else f'{n:g}/d'}, {p:g} tok/tile, appeal {a:g}",
                    {"fence_firebreak_reach": 3, "fence_clears_flora": 1, "fence_appeal_cells": a,
                     "fence_token_cost": p, "_player": {"player_fence_per_day": n}})
                   for n in (3, 1000) for p in (1, 3, 5, 10) for a in (0, 3, 10)],
    # The proposals again, judged on loss_index. "plant" rows: the player also
    # plants (frailejones first), which only the flora and water losses see.
    "loss_review": [
        ("today", {}),
        ("today, plants 2/d", {"_player": {"player_plant_per_day": 2, "plant_share_espeletia": 1}}),
        ("today, plants 8/d", {"_player": {"player_plant_per_day": 8, "plant_share_espeletia": 1}}),
        ("1A kindling 60 s", {"kindling_seconds": 60}),
        ("1D sparks x4", {"base_ignition_p": 0.04, "spread_rate": SPARKS_X4_SPREAD}),
        ("dryness slope 1, cover 0.3", {"dryness_spread_slope": 1, "cover_dryness_effect": 0.3}),
        ("species fire 0.5 + survival", {"flora_fire_per_point": 0.5, "burn_survival_on": 1}),
        ("fog 0.02, plants 2/d", {"flora_fog_water_per_point": 0.02,
                                  "_player": {"player_plant_per_day": 2, "plant_share_espeletia": 1}}),
        ("fences 3/d r3, clear", {"fence_firebreak_reach": 3, "fence_clears_flora": 1,
                                  "_player": {"player_fence_per_day": 3}}),
        ("fences 3/d r3, no clear", {"fence_firebreak_reach": 3,
                                     "_player": {"player_fence_per_day": 3}}),
        ("fences all-in, 3 tok/tile", {"fence_firebreak_reach": 3, "fence_clears_flora": 1,
                                       "fence_token_cost": 3, "fence_appeal_cells": 3,
                                       "_player": {"player_fence_per_day": 1000}}),
        ("fences all-in, 1 tok/tile", {"fence_firebreak_reach": 3, "fence_clears_flora": 1,
                                       "fence_appeal_cells": 3,
                                       "_player": {"player_fence_per_day": 1000}}),
        ("moderate combined + plant 2/d", {**MODERATE, "_player": {"player_fence_per_day": 1,
                                           "player_plant_per_day": 2, "plant_share_espeletia": 1}}),
        ("strong combined + plant 2/d", {**MODERATE, "fence_firebreak_reach": 10,
                                         "base_ignition_p": 0.04, "spread_rate": SPARKS_X4_SPREAD,
                                         "_player": {"player_fence_per_day": 2,
                                                     "player_plant_per_day": 2, "plant_share_espeletia": 1}}),
    ],
}


def mean_field(model, seeds, inputs, params) -> dict[str, float]:
    return rx.ensemble(model, seeds, inputs, params)


SCORE = "loss"  # "loss": loss_index (lower is better), "grass": grass fraction


def luck(twin, seeds, inputs, params, reps, rng) -> float:
    """One run's outcome spread around its expectation, sim-scaled. LUCK_SCALE
    was measured on grass; applying it to loss_index assumes the twin misses
    the same share of spatial luck there (UNVERIFIED: the sim logs no flora)."""
    sds = []
    for s in seeds:
        days = twin.run({**sx.seed_params(inputs[s]), **{k: float(v) for k, v in params.items()}},
                        reps, rng)
        g = np.stack([d["loss_index" if SCORE == "loss" else "grass_frac"] for d in days[1:]])
        sds.append(float(np.sqrt(np.mean(np.var(g, axis=1, ddof=1)))))
    return statistics.mean(sds) * LUCK_SCALE


def evaluate(model, twin, seeds, inputs, params, reps, rng, with_luck=True):
    params = dict(params)
    extra = params.pop("_player", {})  # player-only settings: off in the no-player arm
    none = mean_field(model, seeds, inputs, params)
    player = {k: v for k, v in {**PLAYER, **extra}.items() if k not in params}
    played = mean_field(model, seeds, inputs, {**params, **player})
    out = {"grass": none["grass mean"], "burnt": none["burnt cells"],
           "water": played["water d24"], "tokens": played["tokens d24"],
           "loss": none["loss_index mean"], "loss_p": played["loss_index mean"],
           **{f"{k}_p": played[f"{k}_loss mean"] for k in ("grass", "flora", "water", "fertile")}}
    # Skill: how much the player improves the outcome (loss avoided, or grass kept).
    out["skill"] = (none["loss_index mean"] - played["loss_index mean"] if SCORE == "loss"
                    else played["grass mean"] - none["grass mean"])
    # Luck with the player's structures in place (fences change the fire), as the fences sweep had it.
    out["luck"] = luck(twin, seeds, inputs, {**params, **extra}, reps, rng) if with_luck else float("nan")
    out["ratio"] = out["skill"] / out["luck"] if with_luck else float("nan")
    return out


def row(label, r):
    return (f"  {label:<30} {r['loss']:>6.3f} {r['burnt']:>7.0f} {r['skill']:>+7.3f} "
            f"{r['luck']:>6.3f} {r['ratio']:>6.2f} {r['loss_p']:>6.3f} {r['grass_p']:>6.3f}"
            f" {r['flora_p']:>+6.3f} {r['water_p']:>+6.3f} {r['fertile_p']:>6.3f}"
            f" {r['water']:>6.1f} {r['tokens']:>6.1f}")


HEAD = (f"  {'configuration':<30} {'loss':>6} {'burnt':>7} {'skill':>7} {'luck':>6} {'ratio':>6}"
        f" {'loss':>6} {'grass':>6} {'flora':>6} {'h2o':>6} {'soil':>6} {'water':>6} {'tokens':>6}\n"
        f"  {'':<30} {'(no player)':>14} {'(none-pl)':>9} {'(1 run)':>7} {'':>6}"
        f" {'(player: mean losses over the run)':>34} {'(player, d24)':>13}")



def iso_burn_spread(model, seeds, inputs, spark_mult, target, base_p=0.01):
    """1D: the spread_rate that keeps expected burnt cells at `target` when
    sparks are multiplied by spark_mult (bisection on the mean-field model)."""
    lo, hi = 0.05, 0.7
    for _ in range(14):
        mid = (lo + hi) / 2
        b = mean_field(model, seeds, inputs, {"base_ignition_p": base_p * spark_mult,
                                              "spread_rate": mid})["burnt cells"]
        lo, hi = (mid, hi) if b < target else (lo, mid)
    return (lo + hi) / 2


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--sim", type=Path, required=True)
    ap.add_argument("--reps", type=int, default=32)
    ap.add_argument("--only", nargs="*", default=None)
    ap.add_argument("--combined", action="append", default=[], metavar="NAME=VALUE",
                    help="one extra configuration built from these settings")
    ap.add_argument("--player", action="append", default=[], metavar="NAME=VALUE",
                    help="add to or override the bot-like player (e.g. fences, planting)")
    ap.add_argument("--score", choices=("loss", "grass"), default="loss",
                    help="outcome skill and luck are measured on (default: loss_index)")
    a = ap.parse_args()
    global SCORE
    SCORE = a.score
    PLAYER.update({k: float(v) for k, v in (s.split("=", 1) for s in a.player)})
    np.seterr(all="ignore")
    model = rx.load_model()
    twin = sx.Model(sx.rx.MODEL)
    sx.gf_ranges(sx.rx.MODEL, twin)
    seeds, inputs, _ = rx.load_sim([a.sim])
    rng = np.random.default_rng(0)
    print(f"{len(seeds)} seeds' weather and terrain; luck = twin x {LUCK_SCALE:.2f}")
    print(HEAD)
    base = evaluate(model, twin, seeds, inputs, {}, a.reps, rng)
    print(row("today's code", base))
    sweeps = {k: v for k, v in SWEEPS.items() if not a.only or k in a.only}
    for name, configs in sweeps.items():
        print(f"\n{name}")
        for label, params in configs:
            print(row(label, evaluate(model, twin, seeds, inputs, params, a.reps, rng,
                                      with_luck=name in ("kindling", "dryness", "flora_fire", "fences",
                                                         "fence_costs", "token_bind", "loss_review"))))
    if not a.only or "sparks" in a.only:
        print("\nsparks x k, spread rate retuned to today's expected burn (1D)")
        for k in (1, 2, 4, 8):
            sr = iso_burn_spread(model, seeds, inputs, k, base["burnt"])
            params = {"base_ignition_p": 0.01 * k, "spread_rate": sr}
            print(row(f"sparks x{k}, spread {sr:.3f}", evaluate(model, twin, seeds, inputs, params,
                                                              a.reps, rng)))
    if a.combined:
        params = {k: float(v) for k, v in (s.split("=", 1) for s in a.combined)}
        print("\ncombined: " + ", ".join(f"{k}={v:g}" for k, v in params.items()))
        print(row("combined", evaluate(model, twin, seeds, inputs, params, a.reps, rng)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
