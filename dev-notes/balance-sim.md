# Monte Carlo balance simulator — `scripts/tools/sim/balance_sim.gd`

Runs N complete, **deterministic** headless game runs: real terrain + painted
layers (cell-for-cell parity with `ProceduralWorld`, checked by `--verify-paint`),
real Pathfinder/FireManager/weather/economy driven through the same
`advance`/`tick`/`sim_tick` functions a game frame calls, plus a scripted player
bot (walks to fires at the player's real step durations, douses at 1 water/cell in
ring order, buys unlocks and places ladders/frailejones in planning).

Writes `runs.csv` (+ `days.csv` with `--per-day`) for pandas; column docs in
`sim_runner.gd`'s header, scenarios + bot configs in `sim_scenarios.gd`.

**Run this after any balance change** (fire rates, weather profiles, economy
constants) — it is the cheapest way to see season-by-season consequences.

```bash
G="${GODOT:-../Godot_v4.6.1-stable_64/Godot_v4.8-stable_win64_console.exe}"
$G --path . --headless --script res://scripts/tools/sim/balance_sim.gd -- --runs 100
$G --path . --headless --script res://scripts/tools/sim/balance_sim.gd -- --runs 500 --seed0 1000 --scenario no_bot --per-day --out sim_out/no_bot
$G --path . --headless --script res://scripts/tools/sim/balance_sim.gd -- --verify-paint
```

Ecosystem health is a **continuum** by design: no loss rule exists in game or
sim. Read `grass_frac` / appeal / token trajectories, not a survival flag.

## Which mountain: `--map`

`level1` (default) is the map the game ships: its `.tres` and its pinned ecosystem,
through `ShippingMap`. `legacy` is `TerrainGenerationParams`' defaults with the
ecosystem drawn from the seed. Every run before 2026-12-22 used `legacy` without
saying so, because the sim built default params while `--verify-paint` compared
level1's. It now builds the game's side from `level1.tscn` and the sim's side from
`ShippingMap` separately, terrain and objects.

MEASURED, 16 paired seeds (1000-1015), default scenario, means per run:

| | legacy | level1 |
|---|---|---|
| fires ignited | 2182 | 49 |
| peak fires | 100 | 14 |
| bot douses | 144 | 7 |
| final grass fraction | 0.62 | 0.93 |
| final water | 4.6 | 142.6 |
| visitor tokens | 201 | 235 |

Grass sits at mean altitude 1.2 on `legacy` and 11.0 on level1, and ignition falls
as `exp(-alt / 4)`. The ecosystem pin alone changes almost nothing (2198 fires).
Godot 4.6.1 and 4.8 give identical rows for the same seed: 8 of 8 on `legacy`,
16 of 16 on level1.

**On level1, ignition luck is most of a run**: 52 ignitions a run, median 32, sd 44
(48 seeds, 3000-3047). Two levers the `legacy` runs settled, over those 48 pairs:

| Lever | ignitions (± se) | burnt-out cells | final grass |
|---|---|---|---|
| no trampling | -0.5 ± 7.3 | -1.3 ± 6.2 | +0.057 ± 0.006 |
| faster regrowth | +4.8 ± 7.5 | +3.0 ± 6.5 | +0.027 ± 0.004 |

Grass responds as before. The effects on fire (+9% and +8% on `legacy`) are smaller
than the noise here, so this neither confirms nor refutes them; 12 pairs are too few
for a fire metric on this map.

**Even 96 pairs can give a false fire result here.** Visitors took 23% longer per
step in the sim than in the game until 2026-12-23 (`GridWalker` dropped leftover step time, see
[visitors.md](visitors.md)). Fixing it moved ignitions -7.2 ± 3.4 on seeds 3000-3095
and +7.3 ± 3.1 on seeds 4000-4191: t = -2.1 and +2.3, opposite signs. Confirm a fire
effect near t = 2 on fresh seeds. Before and after the fix, means over all 288 pairs:

| | before | after | difference (± se) |
|---|---|---|---|
| fires ignited | 50.2 | 52.7 | +2.5 ± 2.4 |
| final grass fraction | 0.927 | 0.927 | +0.0001 ± 0.0011 |
| lowest grass fraction | 0.896 | 0.892 | -0.0034 ± 0.0019 |
| plants trampled | 87.2 | 88.3 | +1.1 ± 0.5 |
| visitor tokens | 234.5 | 234.4 | -0.07 ± 0.08 |

With fire off (48 pairs) the lowest grass fraction still falls, by 0.0012 ± 0.0004.
Nothing here needs a retune.

## Notes that save re-discovery

- Runs are seeded `seed0..seed0+runs-1`: shard sweeps across OS processes with
  disjoint `--seed0` ranges and concat the CSVs.
- Same (seed, scenario) ⇒ byte-identical rows (guarded by
  `tests/test_sim_determinism.gd`). Every stochastic system draws from its own
  injected `RandomNumberGenerator` (weather/fire/regrowth/bot, xor-derived from
  the run seed); VFX stays on the global stream and cannot perturb outcomes — in
  the game either, since the same refactor shipped there.
- The sim models `time_scale = 1` (normal play). The game's M-key fast-forward
  makes fire/economy run 60x faster than player movement — a different regime.
- Throughput on `legacy` is ~8 runs/min with the bot, because ~100 concurrent fires
  dominate; level1 is much faster (144 runs in 42 s over six processes). The
  continuous-regrowth change costs some of it (see [vegetation.md](vegetation.md)).
- `benchmark_sim_world.gd` times the per-phase costs if perf regresses.

## Reading results

- **Compare the arms seed by seed.** Both arms run the same `--seed0` range, so
  every metric is **paired** and the fire variance that swallows everything
  cancels. Unpaired, a real effect measured t=1.7 (nothing); paired it was t=8.4.
- **Anything downstream of fire needs 12+ paired seeds.** At 8 seeds the same
  comparison handed back a significant-looking result with a plausible mechanism
  attached, and it was noise.
- **Do not price code changes off the sim's wall clock.** The same arm varied 12%
  between slots on one machine; arms run sequentially, so drift maps entirely onto
  the arm and `sim_ms` looks paired when it is not. Use the interleaved
  benchmarks in [performance.md](performance.md).
