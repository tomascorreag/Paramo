# Aggregate system model — `design/paramo_sim.xmile`

The run's simulation as an XMILE 1.0 stock-and-flow model: equations read from
the GDScript, player levers and designer constants tagged as groups, plus a
diagram view. It exists so the system can be read, argued about, swept in
seconds and opened in any SD tool (Stella reads XMILE; PySD runs it). It is
**not** the ground truth: `balance_sim.gd` runs the real per-cell rules, and
every claim the model makes about the game gets checked there (see Insights).

**Which mountain:** every constant, fit and insight below was measured on the sim's
`legacy` map, not on the one the game ships, which has about 1/45 of the fires
([balance-sim](balance-sim.md)). `measure_xmile_params.gd` on level1 gives
ignition_share 0.035 against 0.415, grass cells 770 against 1238 and spread
neighbours 2.83 against 3.42 (6 seeds). The model has not been refitted; to
reproduce the numbers here, pass `--map legacy` to both Godot tools.

Stocks: Dryness, Water, Tokens, Deficit, Trail, Fences, three fire stages
(Kindling, Flaming, Smouldering), a six-stage Charred chain and one Flora
stock per species (espeletia, calamagrostis, chusquea, cortaderia, hypericum,
arcytophyllum). The outcome is `loss_index` (see "Outcome: loss, not grass").

```bash
uv run scripts/tools/sim/run_xmile.py                                   # default inputs (seed 1000), daily table
uv run scripts/tools/sim/run_xmile.py --sim sim_out/xm_fit              # score per seed against balance_sim
uv run scripts/tools/sim/run_xmile.py --sim DIR [DIR...] --holdout DIR [DIR...] --grid NAME=v1,v2 ...   # fit
uv run scripts/tools/sim/run_xmile.py --sim sim_out/xm_fit --sweep player_douse_per_day=0,6,12      # dose-response
uv run scripts/tools/sim/run_xmile.py --sim sim_out/xm_fit --sensitivity 0.2                         # +/-20% screen
uv run scripts/tools/sim/fire_constants.py                              # DERIVED fire constants from FireDynamics
G="${GODOT:-../Godot_v4.6.1-stable_64/Godot_v4.8-stable_win64_console.exe}"
$G --path . --headless --script res://scripts/tools/sim/measure_xmile_params.gd -- --map legacy --runs 12 --seed0 1000   # terrain -> sim_out/xm_terrain.csv
$G --path . --headless --script res://scripts/tools/sim/balance_sim.gd -- --map legacy --runs 12 --seed0 1000 --scenario no_bot --per-day --trace 4 --out sim_out/xm_fit
$G ... balance_sim.gd -- ... --fire-salt 1 --out sim_out/xm_fit_r1      # same weather/terrain, different fire luck
$G ... balance_sim.gd -- ... --set RegrowthManager.trample_per_step=0.0 # any exported knob, no scenario needed
$G ... balance_sim.gd -- --scenario defaults ... --bot step_seconds=0.225   # any BotPolicy property
```

`sim_out/xm_terrain.csv` is the probe's stdout rows with its header; every
`--sim` directory needs `trace.csv` and `days.csv`.

## Inputs, not model: weather and terrain

The game's rain is a seeded state machine nothing in the run feeds back into
(`weather_model.gd`, `sim_weather_host.gd`), so the model takes it as an input.
`run_xmile.py` drives each seed with that seed's own rain series from
`trace.csv` (every 1/240 day) plus its day means, and that seed's terrain
constants (grass cells, grid cells, ignition share, spread neighbours, which
vary 1,089–1,348 / 0.33–0.47 / 3.27–3.47 across 24 seeds). The XMILE embeds
seed 1000's series so it runs standalone. The score therefore measures only
the model's structure.

What rain does in the code, all modelled exactly: ignition ignores rain;
spread is multiplied by `clamp(1 - rain/0.2, 0, 1)`; fires are put out at
`0.8/s * (rain - 0.33)/0.67` above 0.33; water, dryness and regrowth are
linear in it (dryness clamps at 0); visitors are counted from the day's mean
rain and walk the next day. The model never pays the last day's visitors, and the
game did not either until 2026-12-24 (the run ended before they were counted). It
does now: +11.5 tokens a run over 24 paired level1 seeds, nothing else moved.

## Where the constants come from

Every constant's `<doc>` starts with one of:

- **CODE**: GDScript / `.tres` default, file named.
- **DERIVED** (`fire_constants.py`, integrates 20,000 fires at the 0.25 s
  tick): mean fire life **21.05 s** and per-neighbour catch probability as a
  function of the rain multiplier (**0.604** dry). The previous closed forms
  were wrong (18.3 s, 0.897); the old `spread_locality = 0.7` fit was partly
  cancelling that. Charred regrowth: `E[1/multiplier] = 1.077`.
- **MEASURED**: terrain, per seed (`measure_xmile_params.gd`).
- **FIT**, two stages, each on 12 seeds and checked on 12 held-out seeds:
  1. `no_fire` runs (trampling only): `steps_per_visitor_per_day = 55`,
     `trail_bare_share = 0.5`.
  2. `no_bot` runs, against the mean of 4 fire-luck replicates per seed:
     `flaming_seconds = 16`, `fire_crowding_cells = 80`,
     `spread_locality = 1.1`, `spread_fuel_exponent = 0.7`. These four trade
     off against each other (the optimum drifts along the grid edge with a
     flat objective); read them as one effective spread law, not as four
     physical numbers.
  3. Player: `player_response_seconds = 60`, douse capacity 12/day, on the
     sim's bot (default scenario), checked on held-out bot seeds.

## Structure, and why each piece is there (MEASURED 2026-12-01)

- **Two fire stages.** A fire spreads at a mean age of 6.7 s but lives 21 s,
  so one stock grows an isolated fire 2.8× too slowly (Euler-Lotka on the
  derived spread profile). The fit then lands at 16 s, not the isolated-fire
  7.55 s, because on the grid a front grows slower than an isolated fire.
- **Crowding, `1 / (1 + Burning / 80)`.** Measured per-fire spread against
  mean-field falls with the number of fires: 1.33× at 0–5 fires, 1.16× at
  5–15, 1.0× at 30–60, 0.94× at 60–100. A burning cell's neighbours are more
  often already alight or burnt in a big outbreak. Without it outbreaks peaked
  ~2× too high and ended too early.
- **Local fuel `fuel_fraction ^ 0.7`.** Fires survive where fuel survives.
- **Six-stage Charred.** A scar's time as dirt is a near-fixed delay (CV
  0.28). Fed the sim's own burnouts: first-order RMSE 106 cells, six stages 56,
  exact per-cell 52. PySD's `DELAYN` loses material when the delay varies
  (a pulse of 10 ended at −0.21), and PySD 3.14 cannot read XMILE arrays, so
  the stages are explicit stocks; the renderer draws them as one box.
- **Trail.** Feet bare cells too (~40 in a no-fire run), and bare cells are
  not fuel.

## How well it tracks the sim

Fire luck matters as much as anything here. Replaying a seed's weather,
terrain and crowd with different fire RNG (`--fire-salt`), one run's daily
grass fraction sits **0.08** from that seed's expectation, bare cells **121**,
daily ignitions **96–104**. A model of the expectation cannot beat that
against single runs, so it is scored against the 4-replicate mean.

Held-out seeds 2000–2011, no player, against the 4-replicate mean:

| metric | model error | target | one run's own spread |
|---|---|---|---|
| grass fraction, daily RMSE | 0.057 (≈0.040 after removing the mean's own noise) | 0.05 | 0.081 |
| bare cells, daily RMSE | 79 (≈48) | 60 | 126 |
| dryness, daily RMSE | 0.001 | 0.05 | 0 |
| water, day 24 | +0.0% | ±3% | 0 |
| tokens, day 24 | +2.0% | ±3% | |
| ignitions / burnouts, run total | +2.0% / +1.8% | ±10% | |
| ignitions by season | S0 −27%, S1 0, S2 +7, S3 +3, S4 +29, S5 +1 | ±15% | |

Known misses: fire in the first wet season is low and in the third wet season
high; after an outbreak the model holds 50–90 fewer bare cells than the sim
(grass ~0.04 high), most likely feet holding regrowing scars bare, which the
model does not have.

Player: with the bot's measured inputs (douse capacity fit 12/day, plant
0.43/day, unlocks 2.06 tokens/day) ignitions, burnouts and tokens are within
target on held-out bot seeds. The model gives the bot **+0.032** mean grass;
the sim gives **+0.046** (part of that is planting and building, which the
model does not let touch grass). Read player-lever magnitudes as ~70% of real.

## Insights (MEASURED 2026-12-01, model over 12 seeds' weather unless noted)

Each one the sim could test was tested with `balance_sim --set/--bot`, paired
seeds, before writing it here.

1. **Almost all fire is spread.** 6–14 spontaneous ignitions per season per
   seed against 236–568 spread ones. Each spark that catches becomes tens of
   burnt cells, so every spark is expensive: see 3 (reach it early) and 7
   (the sim is more sensitive to the spark rate than the model is).
2. **Wet seasons are supercritical more often than dry ones.** A fire lights
   more than one new fire 45–60% of the time in wet seasons, 28–38% in dry:
   rain stops spread a third of the time, but the fuel is all there (0.77–0.93
   left). Dry seasons burn twice as much but are fuel-limited by then (~0.68
   fuel). The mountain is not tinder in the dry season because it is dry, but
   because the wet season left fuel standing.
3. **Reaching a fire fast beats carrying more water.** Douse capacity 6 → 12
   per day: +0.011 mean grass; response 60 → 30 s: +0.014, and capacity is
   water-capped beyond ~12/day. Sim check, bot walking twice as fast: mean
   grass **+0.022** (t 2.9), burnt cells **−216/run, −11%** (t −2.7); model
   predicted +0.014 / −8.6%. Ladders, bridges and spawn placement are fire
   levers, not just traversal.
4. **Dousing more than water allows makes the end worse.** Above ~12/day the
   reserve empties; day-24 grass drops 0.705 → 0.682 as early dousing leaves
   nothing for the last dry season.
5. **Trails are firebreaks.** Removing visitor wear on grass gains cover but
   burns more. Sim check, `trample_per_step = 0`, 48 paired runs: mean grass
   **+0.015** (t 4.3), burnt cells **+217/run, +9%** (t 7.1); model predicted
   +0.023 / +4.5%. Fences that keep visitors off grass trade firebreaks for
   cover.
   The renderer finds the loop: R2, appeal → walkers → trample → trail → fuel
   → fire damage → deficit → appeal, reinforcing.
6. **Faster regrowth burns more.** Regrowth speed is the designer constant
   grass is most sensitive to (±20% `base_recovery_per_day` or
   `regrow_threshold`: ∓0.013 mean grass), and it pushes fire the other way:
   regrown grass is fuel again. Sim check, `base_recovery_per_day` 0.15 →
   0.18, 48 paired runs: mean grass **+0.008** (t 2.0), burnt cells **+191,
   +8%** (t 4.5); model +0.012 / +6.4%.
7. **The model under-weights ignition: do not trust its ranking there.** In
   the model ±20% on ignition or dryness moves grass ±0.002–0.004. Sim check,
   both `ClimateController.ignition_mult_*` +20%: mean grass **−0.011**
   (t −3.3), burnt **+116, +4.9%** (t 3.3), 2.5× the model's −0.004 / +2%.
   In the sim, ignition matters about as much as regrowth. The model's low
   first-wet-season fire (S0 −27%) is the same gap. Dryness constants and the
   climate drift barely move the model; that claim is untested in the sim.
8. In today's code, tokens, water and planted flora sit on no feedback loop
   except douse → water spending → water → douse: planting changes nothing the
   run feels. The proposals below add the loops that tie them in (flora →
   fire, flora → appeal, tokens → fences); see the proposals render.

The ±20% designer-constant screen is `run_xmile.py --sensitivity 0.2`
(output kept in `sim_out/xm_sensitivity.txt`, not tracked).

## Proposals: player tools on loops, luck as risk (MEASURED in the model, 2026-12-02)

The question: today one run's fire luck (grass ±0.08) outweighs the player
(the bot gains +0.046). Every proposal is a `Proposal levers` constant in the
XMILE whose default reproduces today's code (calibration unchanged).

```bash
uv run scripts/tools/sim/proposal_sweep.py --sim sim_out/xm_hold --only loss_review > sim_out/xm_sweep_loss_review.txt
uv run scripts/tools/sim/proposal_sweep.py --sim sim_out/xm_hold --only fences --score grass   # the pre-loss measure
# one ad-hoc row: --only with no sweep name skips the sweeps; --player changes every player run
uv run scripts/tools/sim/proposal_sweep.py --sim sim_out/xm_hold --only none --combined fence_token_cost=1 --player player_fence_per_day=1000
uv run scripts/tools/sim/stochastic_xmile.py --sim sim_out/xm_hold --reps 64 --set kindling_seconds=20
```

Sweeps (`SWEEPS` in `proposal_sweep.py`): `kindling`, `kindling_first`,
`dryness`, `fog`, `flora_fire`, `appeal`, `fences`, `fence_costs`,
`token_bind`, `loss_review`, and `sparks` (1D, spread retuned per k). With no
`--only` all of them run. A sweep's `_player` key
holds settings for the player run only (fences the player builds), so the
no-player baseline stays today's. Each sweep runs a few minutes; run them one
at a time. Outputs in `sim_out/` are not tracked.

**Tools.** `proposal_sweep.py` reports, per configuration and over the 12
held-out seeds' weather and terrain: expected outcome with no player, *skill*
(grass gain of a bot-like player: douse 12/day, 60 s response, the bot's
planting and unlock spending), *luck* (one run's grass spread around its
expectation, from `stochastic_xmile.py`), and skill ÷ luck. Today: 0.41 for
the bot (0.36 for a player who also plants 2/day and builds a fence/day);
target 2.

`stochastic_xmile.py` is the same equations with every fire and scar flow
drawn as a Poisson count (tau-leaping, vectorised over replicates). Checks:
with draws off it reproduces PySD to 0.001% (2,315.58 vs 2,315.61 burnt).
With draws on its spread is 65% of the sim's fire-luck spread (grass 0.053 vs
0.081, held-out seeds): it has demographic luck, not spatial luck (where a
spark lands). `LUCK_SCALE = 1.53` scales it; use it to compare luck between
configurations, not for absolute numbers. Its mean is 19% less burning than
the mean-field model (small fires die out by chance; crowding is concave), so
expected outcomes come from the mean-field model.

| proposal | setting | expected grass | skill | luck | skill/luck | notes |
|---|---|---|---|---|---|---|
| today | | 0.788 | +0.033 | 0.081 | 0.41 | |
| 1A kindling window | 60 s | 0.803 | +0.038 | 0.084 | 0.46 | new-fires-first dousing changes nothing: the 60 s response, not the order, binds |
| 1D sparks ×k, spread retuned to today's burn | ×2 / ×4 / ×8 | 0.788 | +0.028 / +0.024 / +0.019 | 0.066 / 0.050 / 0.039 | 0.42 / 0.47 / 0.50 | luck halves at ×8 but many small fires swamp a water-capped player (water ends ~1) |
| dryness drives spread | slope 1 / 2 | 0.806 / 0.803 | +0.026 / +0.018 | 0.066 / 0.064 | 0.40 / 0.28 | fire concentrates in dry spells: less luck, less skill |
| bare ground dries | cover 0.3 | ~0 | | | | adds the loops burnt → drier → ignites / spreads more (two R loops), small effect |
| species fire scores | 0.5 / 1 per point | 0.777 / 0.767 | | 0.083 / 0.089 | 0.38 / 0.34 | the mountain's flora is net fuel (tussocks, Hypericum) |
| + plants survive burns | on | 0.765 / 0.743 | | 0.087 / 0.093 | 0.37 / 0.33 | the fuel species survive and burn again |
| frailejón fog water | 0.02 water/day/point | 0.788 | +0.036 | | | bot's day-24 water 5.6 → 47.5; planting 2/day becomes self-funding |
| flora appeal | weight 0.5 / 1 | 0.793 / 0.799 | | | | bot's tokens 168 → 137 / 98: fire kills flora, flora brings visitors |
| fences stop fire | 1/day, reach 3 | 0.800 | +0.034 | 0.077 | 0.60* | *total player effect incl. fences |
| | 3/day, reach 3 | 0.824 | +0.039 | 0.071 | 1.06* | |
| | 3/day, reach 10 | 0.896 | +0.029 | 0.046 | 3.0* | reach is a design assumption |
| fence costs, reach 3, fences on the player only | 3/day, clears its cell | 0.788 | +0.058 | 0.067 | 0.86 | vs +0.075 / 1.04 without clearing: a cleared cell counts as lost grass (72 cells by day 24) |
| | 3/day, appeal 10 cells per tile | 0.788 | +0.080 | 0.073 | 1.10 | appeal cost barely moves grass (fewer visitors also trample less); it costs tokens: 108 → 62 at day 24 |
| | 3/day, clear + appeal 10 | 0.788 | +0.063 | 0.068 | 0.93 | tokens 64. Tokens never bind in the model, so the appeal cost is not yet a trade-off |
| tokens bind: fences priced per tile, clear their cell, reach 3; `fence_building = MIN(wanted, Tokens / (price × token_spend_days))` | 3 tok/tile, wants 3/day or all | 0.788 | +0.054 | 0.066–0.069 | 0.78–0.83 | tokens end ~1: income, not intent, sets the fence count, so "3/day" and "all in" converge |
| | 5 / 10 tok/tile | 0.788 | +0.045 / +0.039 | 0.071–0.079 | 0.60–0.64 / 0.50 | |
| | 1 tok/tile, all in, appeal 0 / 3 / 10 | 0.788 | +0.057 / +0.075 / +0.089 | 0.039–0.047 | 1.46 / 1.83 / 1.88 | hundreds of fences; the appeal penalty *helps* grass |
| all moderate (1A 40 s, fog 0.02, fire 0.5 + survival, appeal 0.5, dryness 1 + cover 0.3, fences 1/day reach 3; player also plants 2/day) | | 0.785 | +0.041 | 0.079 | 0.51 | vs 0.36 for the same player today; water 0.7 → 86 |
| all strong (as above, fences 2/day reach 10, sparks ×4) | | 0.793 | +0.084 | 0.047 | 1.79 | |

What the model says:

1. **Fences that stop fire are the lever that moves skill over luck**, and the
   only one that reaches the target alone. Its size rests on
   `fence_firebreak_reach`, an assumption: measure it in `balance_sim` once
   `FireManager` refuses to spread across a fence edge.
2. **More, smaller fires (1D) is the lever on luck**: ×4–×8 sparks with
   gentler spread halves one run's spread at the same expected burn. Alone it
   hurts the player, who runs out of water and capacity; it pays off with
   fences or with frailejón fog water.
3. **Frailejón fog capture closes the plant → water → douse loop** and makes
   planting fund itself. It barely moves grass, because dousing is limited by
   how fast the player gets there, not by water.
4. **Research-based species fire scores make the mountain burn more**, because
   paja and chite are fuel. That is a reason to let planting change the mix
   (frailejones +1): 8 frailejones/day cut burning 11% and lift minimum
   appeal 0.59 → 0.93 at a token cost.
5. **Dryness-on-spread and the kindling window move the ratio little** in this
   model. Caveat for both: the model under-weights sparks (insight 7 above;
   the sim was 2.5× more sensitive), so 1A is a lower bound here and needs a
   sim check before it is dropped.

6. **A fence appeal penalty is never a cost to grass.** With tokens binding,
   the model gains the loops appeal → visitors → tokens → fences → appeal
   (B, through the penalty and through cleared flora) and → fuel → deficit →
   appeal (R). The balancing one is weak: a 5% appeal loss is 5% fewer
   fences. And visitors only harm grass (trampling) while their tokens buy
   little grass back, so fewer visitors is always good for grass. The penalty
   becomes a trade-off only if the run values visitors themselves (score,
   mission) or tokens buy grass more efficiently.

### Outcome: loss, not grass

The run is judged on `loss_index`, the mean of four losses, each 0 at the
start, 1 when all of it is gone, and never below 0 (planting restores, it does
not score a gain): `grass_loss` (1 − grass_frac), `flora_loss` (each species'
share of its starting plants lost, averaged over the species present, so rare
species weigh as much as paja), `water_loss` (living plants' water scores vs
the start: the mountain's water regulation, not the player's purse; DESIGN
ASSUMPTION) and `fertile_loss` (scars, trails and cleared fence cells over
grass cells). `proposal_sweep.py` scores on it by default (`--score grass` for
the old measure). Its luck reuses LUCK_SCALE, measured on grass: UNVERIFIED,
the sim logs no flora counts.

Re-scored (`sim_out/xm_sweep_loss_review.txt`, held-out seeds, mean loss over
the run):

| configuration | loss, no player | skill | luck | skill/luck | player's grass / flora / water / soil loss |
|---|---|---|---|---|---|
| today | 0.368 | +0.072 | 0.086 | 0.84 | 0.18 / 0.40 / 0.41 / 0.20 |
| today, plants 2 / 8 frailejones a day | | +0.095 / +0.108 | 0.087 / 0.075 | 1.08 / 1.45 | water 0.32 / 0.23 |
| 1A kindling 60 s | 0.343 | +0.085 | 0.098 | 0.87 | |
| 1D sparks ×4 | 0.370 | +0.057 | 0.049 | 1.16 | |
| dryness 1 + cover 0.3 | 0.335 | +0.066 | 0.069 | 0.95 | |
| species fire 0.5 + survival | 0.223 | +0.047 | 0.064 | 0.74 | flora 0.16, water 0.11 |
| fog 0.02 + plants 2/day | | +0.110 | 0.087 | 1.26 | |
| fences 3/day reach 3, clear / no clear | | +0.126 / +0.130 | 0.079 / 0.086 | 1.60 / 1.51 | |
| fences all in, 3 / 1 tok per tile | | +0.119 / +0.201 | 0.080 / 0.060 | 1.49 / 3.34 | |
| moderate combined + plants 2/day | 0.198 | +0.071 | 0.052 | 1.37 | 0.18 / 0.13 / 0.01 / 0.19 |
| strong combined + plants 2/day | 0.191 | +0.096 | 0.024 | 4.04 | 0.14 / 0.11 / 0.00 / 0.13 |

7. **On loss the player already matters twice as much as on grass** (0.84 vs
   0.41): dousing saves plants, and a burnt plant is gone for good.
8. **Flora is the loss nothing heals.** Plants never come back in the code
   (grass colonises, occupants do not), so flora and water loss only grow;
   planting is the only repair and today's bot plants 0.43/day. That makes
   planting a real outcome lever (8 frailejones/day: skill/luck 1.45) without
   any proposal.
9. **Fence clearing barely costs on loss** (+0.126 vs +0.130): the fuel it
   removes nearly pays for the plants it removes.
10. **Burn survival halves the no-player loss** (0.368 → 0.223) while burning
    more cells: the loss index values what survives, not how much burns.

Untested in the sim: everything in this section. The next check is the
GDScript change for fences-as-firebreaks and 1D, then `balance_sim` with the
bot, paired seeds, fire-luck replicates.

## Species effects (research, 2026-12-02)

Per-species scores in the XMILE (`Species scores` group), condensed from three
literature passes. Species-level data exist for few of these plants; the
table says where a value comes from a congener or growth form.

| species | water (fog/soil) | fire (+ slows, − fuel) | survives a burn | appeal (0–3) |
|---|---|---|---|---|
| *Espeletia* (one per mountain) | +2: highest fog capture per biomass, 16.8% vs pasture 14.5% (Tobón and Gil 2007, Guerrero; full text) but LAI 0.124, so little per m² | +1: tightly packed dead leaves "not enough oxygen to sustain burning" (Zomer and Ramsay preprint); genus | 0.7: adult mortality 8% (low intensity) to 56% (very high) after fire, *E. pycnophylla* (Ramsay 2014, abstract) | 3: "especie emblemática" (Minambiente); named attractions (Valle de los Frailejones) |
| *Calamagrostis effusa* | +1: least rain interception, more reaches soil (Valencia-Leguizamón and Tobón 2017, full text) | −2: the main fuel, two thirds dead mass (Hofstede et al. 1995, abstract) | 0.95: resprouts; only very intense fire kills | 1: backdrop in tourism copy |
| *Chusquea tessellata* | +1: interception near frailejonal; fog unmeasured | −1: dieback is fuel (Horn 1990, congener) | 0.99: 99% of clumps resprouted (Horn 1990, congener) | 0.5 |
| *Cortaderia nitida* | +1: no source, tussock | −1: no source, tussock | 0.9: growth form | 1 (inference) |
| *Hypericum juniperinum* | +1: wet-soil species, qualitative fog harvesting (Ayarza-Páez et al. 2022, abstract) | −1: oil/resin cavities, used for kindling (Mejía-Agudelo et al. 2019); flammability unmeasured | 0.06: 80 of 85 died, 6% resprouted (Horn 1990, *H. irazuense*) | 1.5 (yellow flowers, inference) |
| *Arcytophyllum nitidum* | +0.5: no source | 0: no source | 0.5: shrubs rose after intense fire (Zomer and Ramsay, growth form) | 0.5 (inference) |

Well supported: paja is the fuel; Espeletia survival falls with fire
intensity; bamboo resprouts and Hypericum mostly dies; Espeletia is the
flagship. Speculative: every value for *E. barclayana*, *Cortaderia* and
*Arcytophyllum*; Chusquea's fuel role; Hypericum flammability; whether any
stand slows spread (no study measured spread by species). Canopy rain
interception is under 4% for every cover; the páramo's water regulation is
mostly its soils and fog, not any one species. Sources:
[Tobón and Gil 2007](https://revistas.unal.edu.co/index.php/arh/article/download/9324/9967/0),
[Valencia-Leguizamón and Tobón 2017](https://revistaecosistemas.net/index.php/ecosistemas/article/download/1361/1051/5291),
[Hofstede et al. 1995](https://link.springer.com/article/10.1007/BF00047370),
[Horn 1990](https://tropicalstudies.org/rbt/attachments/volumes/vol38-2A/14_Horn_Vegetation_recovery.pdf),
[Zomer and Ramsay](https://www.biorxiv.org/content/10.1101/2020.04.25.061051),
[Ramsay 2014](https://redi.cedia.edu.ec/document/258864),
[Mejía-Agudelo et al. 2019](https://www.redalyc.org/articulo.oa?id=44965908005),
[Minambiente](https://www.minambiente.gov.co/?p=47317).

## XMILE and PySD notes

- Polarity is not in XMILE 1.0; it follows from the equations and the renderer
  derives it. No custom elements (no `xs:any`): levers are `<group>`s.
- Validates against the OASIS schema.
- PySD 3.14 limits, all worked around: `AND` fails (nested `IF`), no `PI`, no
  `DT` in equations (`one_game_second`), `MOD` is infix in the spec, `SUM` and
  arrays fail, `DELAYN` with a varying delay is not conservative. A
  `pd.Series` passed in `params` becomes a time series (linear interpolation).
- PySD writes its translated `.py` next to the model, overwriting a same-named
  file there; `run_xmile.py` translates a temp copy, and calls `reload()`
  before each run because `run(params=...)` persists.
- Needs Python 3.13 (`requires-python` pins): pandas 2.2.3 and matplotlib
  3.9.2 have no wheels for newer CPython here.
- The view's x/y are object centres. That reading of the spec is SPIKE-GATED
  until the file is opened in Stella.

## The diagram — `render_xmile.py`

```bash
uv run scripts/tools/sim/render_xmile.py            # -> preview_out/paramo_sim.{png,svg}
uv run scripts/tools/sim/render_xmile.py --report   # also print every derived link sign
uv run scripts/tools/sim/render_xmile.py --tangle   # also list every crossing and overlap
```

Draws the file's `<view>`. What XMILE cannot hold is derived, never
hand-written:

- **Link sign**: each equation is parsed into sympy and differentiated; the
  sign is sampled every quarter day of two PySD runs (no player; every lever
  on). A graphical function's sign is its input's sign times the table's slope
  sign. `±` if it flips, `0` if never non-zero.
- **Aging chains**: stocks `X_1..X_n` joined by flows, plus an aux `X` holding
  their total, are drawn and analysed as one stock "X (n-stage delay)".
- **Loops**: simple cycles up to length 10 through a stock, on the collapsed
  graph. Two-node balancing drains are omitted, and so are allocation links (a
  total of stocks feeding a flow that drains one of them by its share, like
  the douse split between fire stages): alone they make identity loops.
  A link only counts as allocation when the flow's derivative in it is
  negative (evaluated at 0.5, inside every 0–1 switch and share). Before that
  check, `burnout → burnt_<species>` was dropped as "another stock's drain"
  and hid the flora–fire loop: burnout → flora → flora_spread_factor →
  offspring_per_fire → spread → flaming → dies_down → smouldering → burnout
  (R). The loop exists only with the species-fire proposal on
  (`flora_fire_per_point` > 0); today's code has no Flora → fire link, so the
  default render does not show it. Render the proposals with
  `--set flora_fire_per_point=0.5 ... --out preview_out/proposals`.
- **Lint**: exits 1 if a connector has no equation behind it; lists missing
  connectors between drawn variables.
- **Tangle count**: crossings, links through nodes, label overlaps and lines
  through labels, on the drawn geometry. Judge a layout edit by it.

## The loop map for review — `review_map.py`

```bash
# the published map: proposals on, a player who fences as much as tokens allow
uv run scripts/tools/sim/review_map.py --set kindling_seconds=40 --set flora_fog_water_per_point=0.02 \
  --set flora_fire_per_point=0.5 --set burn_survival_on=1 --set flora_appeal_weight=0.5 \
  --set dryness_spread_slope=1 --set cover_dryness_effect=0.3 --set fence_firebreak_reach=3 \
  --set fence_clears_flora=1 --set fence_appeal_cells=3 --set fence_token_cost=5 \
  --set player_fence_per_day=1000 [--print]      # -> preview_out/paramo_review.html
uv run scripts/tools/sim/review_map.py --search 20000 --seed 1   # coarse-grid layout search
uv run scripts/tools/sim/review_map.py --tutte                    # planar starting layouts
```

The signs are taken at that setting: with no `--set` (today's code) the
proposal links are zero and their loops vanish. `--print` lists the drawn
links, rain line, tabs and loops. Every run writes the concept links to
`preview_out/paramo_review_edges.json`, which a layout experiment can load
without re-deriving the model (about a minute).

The same derived links grouped into 13 player-level concepts (`CONCEPTS`),
with player inputs as tabs on the concept they act on, losses as tabs below,
and rain as a line inside each box it moves. A concept link's sign is
member sign × link sign × member sign; drains are skipped. Each concept loop
is checked against the model loop it came from (`exact`), and loops that pass
a concept twice are left out. Page: `review_map_template.html`, loop names in
`LOOP_NOTES` (keyed by the chain, so a new loop shows untitled until named).

The concept graph is not planar. `LAYOUT` + `BEND` (curved links) came from
an anneal over positions and bends started from a planar drawing, with a
link through a box priced at 3× a crossing (otherwise links hide crossings
inside boxes). Result: 2 crossings, both on burn scars → fuel (±), 0 through
boxes. Straight links alone could not do better than 3. The run prints the
tangle; after the model gains or loses a concept link, re-check it and
re-search if it grew. The search script was a one-off and was not kept;
`tangle(edges, pos, bend)` is the cost to rebuild it on.

At this setting: 14 loops (4 R, 10 B) plus 2 inside Fire. The flora–fire
loop (R2) and the fence loops exist only because of the proposals.

## Re-running

After any change to fire rules, `FireProfile`, `FireDynamics`, terrain generation, weather
profiles or economy constants: update the CODE constants, re-run
`fire_constants.py` if fire changed, re-run the probe and the sim runs
(no_fire, no_bot ×4 salts, defaults; fit and held-out seed sets), refit in the
two stages above, and copy the values back. Then rerun the insight checks.
