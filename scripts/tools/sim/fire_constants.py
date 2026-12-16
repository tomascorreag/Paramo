# /// script
# requires-python = ">=3.11"
# ///
"""Per-fire constants for design/paramo_sim.xmile, integrated from FireDynamics.

    uv run scripts/tools/sim/fire_constants.py

Steps one fire at the sim's 0.25 s tick exactly as FireManager._advance_burns
does (intensity ramp, ember tail, fuel burn, spread roll per tick), over the
fire's random draws: max intensity uniform in [0.25, 1], fuel 1 +/- 0.35
uniform (the hashed per-cell jitter). Prints:

- mean burn time in seconds (no rain, no douse),
- P(one given neighbour catches over the fire's life) as a function of
  x = m * SPREAD_RATE / 0.35, m the rain spread multiplier clamp(1 - rain/0.2,
  0, 1), as an XMILE gf table over x in [0, 2].

The spread probability per tick is linear in m, so a fire's chance to light a
neighbour is 1 - prod(1 - p_k * m) over its ticks. Constant m over a life is
the approximation: a fire lives ~18 s, rain changes over minutes.
"""
from __future__ import annotations

import math
import random

RAMP_SECONDS, EMBER_FUEL_FRAC, EMBER_INTENSITY = 3.0, 0.25, 0.35
MAX_I_MIN, MAX_I_MAX, FUEL_BURN_PER_SEC = 0.25, 1.0, 0.11
SPREAD_MIN, SPREAD_RATE, FUEL_VARIANCE, DT = 0.2, 0.35, 0.35, 0.25


def smoothstep(e0, e1, x):
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def one_fire(max_i: float, fuel: float):
    """Per-tick spread probabilities (at m = 1) and burn time in seconds."""
    age, f, ps = 0.0, fuel, []
    while True:
        age += DT
        frac = min(max(f / fuel, 0.0), 1.0)
        i = max_i * min(age / RAMP_SECONDS, 1.0) * (EMBER_INTENSITY + (1 - EMBER_INTENSITY)
                                                     * smoothstep(0, EMBER_FUEL_FRAC, frac))
        f -= max(i, 0.0) * FUEL_BURN_PER_SEC * DT
        if i >= SPREAD_MIN:
            s = min(max((i - SPREAD_MIN) / (1 - SPREAD_MIN), 0.0), 1.0)
            ps.append(SPREAD_RATE * s * s * DT)
        if f <= 0:
            return ps, age


def main() -> None:
    rng = random.Random(1)
    fires = [one_fire(rng.uniform(MAX_I_MIN, MAX_I_MAX),
                      max(1 + rng.uniform(-1, 1) * FUEL_VARIANCE, 0.05)) for _ in range(20000)]
    burn = sum(t for _, t in fires) / len(fires)
    print(f"mean burn seconds: {burn:.3f}")
    # x = rain multiplier * SPREAD_RATE / 0.35: the code multiplies the two,
    # so one table covers both rain and a retuned spread rate (up to 2x).
    ms = [i / 10 for i in range(21)]
    ys = []
    for m in ms:
        tot = 0.0
        for ps, _ in fires:
            q = 1.0
            for p in ps:
                q *= 1 - min(p * m, 1.0)
            tot += 1 - q
        ys.append(tot / len(fires))
    print("p_catch(m) xpts:", ",".join(f"{m:g}" for m in ms))
    print("p_catch(m) ypts:", ",".join(f"{y:.4f}" for y in ys))

    # When in a fire's life its spreading happens: the generation-time density
    # g(a), the expected new fires per neighbour at age a (m = 1, one neighbour
    # not yet caught). Its shape, not just the mean life, sets how fast a fire
    # front grows: Euler-Lotka, 1 = R * integral g(a) e^(-r a) da.
    nbins = int(60 / DT)
    g = [0.0] * nbins
    rng2 = random.Random(2)
    for _ in range(20000):
        max_i = rng2.uniform(MAX_I_MIN, MAX_I_MAX)
        fuel = max(1 + rng2.uniform(-1, 1) * FUEL_VARIANCE, 0.05)
        not_caught = 1.0  # a neighbour catches once: density of its catch time
        for age_idx, p in aged_spread(max_i, fuel):
            g[min(age_idx, nbins - 1)] += not_caught * p
            not_caught *= 1 - p
    tot = sum(g)
    g = [x / tot for x in g]
    tg = sum((i + 1) * DT * x for i, x in enumerate(g))
    print(f"mean generation time (s): {tg:.2f}")
    for R in (1.2, 1.44, 2.0):
        lo, hi = 0.0, 1.0
        for _ in range(60):
            r = (lo + hi) / 2
            v = R * sum(x * math.exp(-r * (i + 1) * DT) for i, x in enumerate(g))
            lo, hi = (r, hi) if v > 1 else (lo, r)
        print(f"growth rate at R={R}: {r:.4f} /s")


def aged_spread(max_i: float, fuel: float):
    """(tick index, spread probability at m = 1) for every tick of one fire."""
    age, f, k = 0.0, fuel, 0
    while True:
        age += DT
        frac = min(max(f / fuel, 0.0), 1.0)
        i = max_i * min(age / RAMP_SECONDS, 1.0) * (EMBER_INTENSITY + (1 - EMBER_INTENSITY)
                                                     * smoothstep(0, EMBER_FUEL_FRAC, frac))
        f -= max(i, 0.0) * FUEL_BURN_PER_SEC * DT
        if i >= SPREAD_MIN:
            s = min(max((i - SPREAD_MIN) / (1 - SPREAD_MIN), 0.0), 1.0)
            yield k, SPREAD_RATE * s * s * DT
        k += 1
        if f <= 0:
            return


if __name__ == "__main__":
    main()
