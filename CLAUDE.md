# CLAUDE.md

Guidance for Claude Code when working in this repository.

**Tool reference and measured findings live in [`dev-notes/`](dev-notes/README.md).** Read the relevant file before touching a subsystem or proposing an optimisation. This file keeps the rules, the commands, and a one-line hook per finding.

## What the game is

Paramo is a real-time environmental stewardship game in Godot 4.8 / GDScript. It is not a tower defense: nothing marches down a lane and there is no base. The player is an NGO field coordinator who walks one procedurally generated Colombian páramo mountain over a six-season year (wet/dry alternating, 24 game days), identifying flora, planting it, building ladders / bridges / fences, dousing fires with water, and living with the visitors who pay tokens and trample vegetation. Two currencies: `water` (rain-fed, spent on planting and extinguishing) and `tokens` (visitor income, spent on unlocks). The design thesis is in `design/Paramo_GDD.md` (still labelled "tower defense"; the procedural-rhetoric section is the part that matters), the shipping scope in `design/remaining_roadmap.md`, and the 20 source species with their CC BY-NC-ND terms in `design/flora.md`.

**Art style:** isometric pixel art (diamond tiles, 2:1). Dome Keeper's density and tonal weight, reprojected into isometric. Locked projection; elevation is faked via tile stacking and Y-sort.

This codebase is read with a Unity/C# background. Explain Godot concepts where they differ from Unity (scenes-as-prefabs, signals vs events, `@export` vs `[SerializeField]`, `_ready()` vs `Start()`, `_process()` vs `Update()`).

## Engine & commands

Godot 4.8 Standard (not .NET), GDScript only. Point `GODOT` at your Godot 4.8 executable (on Windows, the `_console.exe` build so stdout reaches the shell); the fallback is a Windows build in a folder beside the project:

```bash
G="${GODOT:-../Godot_v4.6.1-stable_64/Godot_v4.8-stable_win64_console.exe}"

$G --path .                                              # run the project
$G --path . --scene res://path/to/scene.tscn             # run one scene
$G --path . --editor                                     # open the editor

GODOT="$G" bash tests/run_gut.sh                                          # all GUT tests, as CI runs them
GODOT="$G" bash tests/run_gut.sh -gtest=res://tests/test_x.gd             # one file
GODOT="$G" bash tests/run_gut.sh -gtest=res://tests/test_x.gd -gunit_test_name=test_m

$G --path . --headless --export-release "Windows Desktop"
$G --path . --headless --export-release "Web"            # -> docs/index.html
```

`run_gut.sh` also fails on a `SCRIPT ERROR`: GUT alone exits 0 when a test crashes before its first assert. It imports first, so don't run it while the editor has the project open. New `class_name` scripts need `$G --path . --headless --import` once before a headless run sees them. Preview / benchmark tools need a rendering context: do not pass `--headless` to them. Generator, indexing, sim and bake tools are headless.

### Tools (`scripts/tools/`, detail in `dev-notes/`)

A new tool takes its arguments, map setup and screenshots from `scripts/tools/lib/` (`ToolArgs`, `ToolStage`, `ToolShot`).

| Tool | Purpose | Notes |
|---|---|---|
| `verify_terrain_invariants.gd` | Scenario × seed sweep of grid invariants. **Run after touching `terrain_*.gd`.** | [terrain](dev-notes/terrain.md) |
| `dump_cells_around.gd` / `dump_scene_tiles.gd` / `dump_pathfinder.gd` | Print a generated cell, a scene's painted tiles, or reachability around ramps | [terrain](dev-notes/terrain.md) |
| `smoke_test_terrain.gd` / `generate_terrain_cli.gd` / `copy_atlas_setup.gd` | Generator stats, bake a scene to disk, copy tile defs between atlases | [terrain](dev-notes/terrain.md) |
| `verify_rain_equivalence.gd` / `verify_world_clock.gd` | Prove a rain-shader edit is pixel-identical; prove `world_time` reaches the GPU and freezes under pause | [vfx](dev-notes/vfx.md) |
| `benchmark_rain.gd` / `benchmark_fire.gd` / `benchmark_wind_plant.gd` | Price a shader edit (the **ratio** is the number). `--verify` on the wind one proves pixels actually move | [vfx](dev-notes/vfx.md) |
| `preview_fire_blobs.gd` / `preview_fire_aura.gd` / `preview_spawn_flash.gd` | Look at fire, the off-screen aura, the planting/building flash (exits 1 if a row never lights) | [vfx](dev-notes/vfx.md) |
| `profile_rain_onset.gd` (in `scripts/debug/`, it ships) | The frame it starts to rain on, first storm against second: `run_web_profile.py --extra "profile=rain&seed=26"`, `&nowarm` for the other arm | [vfx](dev-notes/vfx.md) |
| `profile_fire_reveal.gd` | Why revealing a fire stutters; `--cold` for a true cold shader cache | [vfx](dev-notes/vfx.md) |
| `preview_page_warp.gd` / `audit_page_blocks.gd` / `verify_journal_palette.gd` | Journal warp error per column; warp seams and how far a heading may move; every rendered pixel vs the ink palette | [journal](dev-notes/journal.md) |
| `preview_run_calendar.gd` / `preview_bitacora.gd` / `preview_language_gate.gd` | Journal pages, the bitácora (`--hires` for photographs), the title-screen language boxes. **Render both locales after touching any fact.** | [journal](dev-notes/journal.md) |
| `bake_flora_photos.gd` | Herbarium sheets + field photos → 216×216 polaroid PNGs. Re-run after swapping a photo, then `--import` | [flora](dev-notes/flora.md) |
| `report_flora_scatter.gd` / `preview_flora_scatter.gd` | Per ecosystem × species stats with research-ordering asserts. **Run after retuning `resources/objects/*.tres` or an ecosystem.** | [flora](dev-notes/flora.md) |
| `bake_bitmap_fonts.gd` / `verify_bitmap_fonts.gd` | TTF → the fixed-size bitmap fonts the game ships; prove they draw the same pixels (no `--headless`) | [web-engine](dev-notes/web-engine.md) |
| `preview_tutorial_strip.gd` / `preview_pause_menu.gd` | FTUE hint strip; pause modal, both locales | [ftue](dev-notes/ftue.md) / [ui](dev-notes/ui.md) |
| `measure_tile_ink.gd` / `preview_fence.gd` / `preview_grass_wear.gd` | Where a tile's art lands; a built fence; a wear ramp on real terrain | [tiles](dev-notes/tiles.md) / [vegetation](dev-notes/vegetation.md) |
| `bake_motion_sheet.gd` / `report_fauna.gd` / `preview_fauna.gd` | Sheet + JSON spec → trimmed atlas + root-motion `MotionSheet` (exits 1 if any source frame does not rebuild pixel-exact; **re-bake after any repaint**, then `--import`); animals per map per ecosystem; a rabbit hopping on a real map | [fauna](dev-notes/fauna.md) |
| `bake_trap_photos.gd` / `preview_camera_trap.gd` / `preview_journal_album.gd` | Camera-trap photographs, cropped per `assets/photos/fauna/sources.csv`, then `--import`; a trap tripping on a real map by day and night, then its viewer and the journal page a find opens, driven by real clicks (exits 1 if the flash lights nothing or a click does not do its job); an animal's page dealing out its polaroids, no map needed | [fauna](dev-notes/fauna.md) |
| `index_character_sheet.gd` / `verify_visitor_palette.gd` / `preview_visitor_palettes.gd` | Rebuild a visitor sheet (**after any repaint**); diff the recolour shader; wardrobe grid or a walking crowd | [visitors](dev-notes/visitors.md) |
| `profile_scene.gd` / `profile_systems.gd` / `profile_day_boundary.gd` | Frame time, per-system ranking on a loaded map, the one frame that stutters | [perf](dev-notes/performance.md) |
| `profile_web.gd` (in `scripts/debug/`, it ships) + `run_web_profile.py` | Where the web frame goes. Needs the `"Web Profile"` preset | [perf](dev-notes/performance.md) |
| `benchmark_pathfinder.gd` / `benchmark_visitors.gd` | Price routing / the visitor system | [perf](dev-notes/performance.md) |
| `sim/balance_sim.gd` | Monte Carlo balance runs. **Run after any balance change.** `--map level1` (default, the shipping mountain) or `legacy`; `--set Node.prop=v` / `--bot prop=v` try a knob without a scenario; `--fire-salt N` replays a seed with different fire luck; `--trace 4` writes the model's input | [sim](dev-notes/balance-sim.md) |
| `design/paramo_sim.xmile` + `sim/run_xmile.py` / `sim/fire_constants.py` / `sim/measure_xmile_params.gd` / `sim/render_xmile.py` / `sim/review_map.py` | Aggregate stock-and-flow model of the run (XMILE, PySD/Stella), driven by each seed's real rain; score/fit per seed against the sim, sweep levers in seconds, draw it with derived signs and loops (`review_map` groups them into a player-level loop map). Fit to the expected run, not one run's luck; check any insight in `balance_sim` before using it | [sim-model](dev-notes/sim-model.md) |
| `sim/stochastic_xmile.py` / `sim/proposal_sweep.py` | The model with Poisson fire flows (one run's luck; 65% of the sim's, no spatial luck); score design proposals on skill ÷ luck. Proposal constants default to today's code | [sim-model](dev-notes/sim-model.md) |
| `render_cinematic.py` + `scenes/cinematics/cinematic.tscn` (`-- --scout`) | Socials/demo footage: a dressed seed, scripted shot, looping MP4 via Movie Maker + ffmpeg. Excluded from export | [cinematics](dev-notes/cinematics.md) |
| `sync_music.gd` | Copy `music/*.strudel.js` into `docs/music/` before a web export | see Music |
| `voice_lab/index.html` + `voice_lab/tools/make_fixture.mjs` / `bench_voice.gd` | Tune the coordinator's voice (open from disk); rewrite the parity fixture **after touching the lab front end, the voice JSON or the inspect/narrative copy**; price the synth | [voice](dev-notes/voice.md) |

## What counts as proof

- A claim about the game is settled by a tool above, GUT, or a measurement on the web build. A model reading the code, or a subagent reviewing it, is a second opinion, not a check.
- The sim and the XMILE model say what the system does, not what a player understands. Whether the game teaches its thesis (trails are firebreaks, a burnt plant never comes back) is a hypothesis until a person plays it and is watched or asked.
- Species and ecology facts come from the primary sources behind `design/flora.md` and `dev-notes/flora.md` (GBIF occurrence data, the source book, Bernal et al. 2020), not memory. A new fact carries its source.

## Standing findings

One line each; the measurement and the rejected alternatives are in the linked note. Anything marked measured was really run.

**Performance** ([perf](dev-notes/performance.md))
- Desktop cannot measure this project's canvas fill; the 3080 is pinned at every ballast level. Judge fill on the web build.
- 44% of the web frame is 18 ground `TileMapLayer`s. Overdraw, tile materials, draw-call submission and empty layers are excluded by measurement; the lever is fewer canvas items.
- Y-sort on the ground layers is ~15% of the web frame and must be A/B'd at paint time (`?ysort=0`), not by flipping the flag afterwards.
- Do not A/B a web change by exporting twice; sequential runs are not paired (5.00 vs 11.20 ms on the same seed). Add a probe row to `profile_web.gd`.
- Anything hanging off `Pathfinder.graph_changed` must be O(1) per frame, not per signal; a fence run emits it once per tile. Every occupant (plants, rocks, traversals, camera traps) re-claims on `grid_rebuilt`, never on `graph_changed`. A new grid is not a new world (a bridge rebuilds); that is `ProceduralWorld.grid_generated`.
- Judge "runs in any browser" on an integrated GPU, not the discrete one: rain at device resolution was 55-70% of the iGPU's web frame and invisible on an RTX card. A shader that snaps to logical pixels belongs in a logical-resolution buffer, as `RainLayer` does. Read `profile_web.gd`'s `load:` line (fires in view, rain) before any row; its runs before 2026-12-21 priced hidden rain and off-screen fires.
- Shader `instance uniform`s come from one fixed global pool (4096), so they are wrong for anything there are hundreds of. `MODEL_MATRIX` resolves per item under `gl_compatibility` and is the safe way to vary a shared material per instance.

**VFX and shaders** ([vfx](dev-notes/vfx.md))
- No world shader may use `TIME`; it runs through pause. Animate off the `world_time` global, written by the pausable `WorldClock` autoload.
- Revealing a fire and igniting one are two different spikes. A culled item's shader never compiles until the camera reaches it; `FireShaderWarmup` pays that at load (6.10 → 2.83 ms). The ignition spike is 40 `BurningCellVFX` at once and staggered spawning is its lever. Deleting `.godot/shader_cache` does not get you back to cold; use `profile_fire_reveal --cold`.
- Anything hidden at load compiles on the frame it first shows, and the loading screen does not cover it. Rain did: a 316 ms frame on web at the run's first storm, until `RainLayer._warm_up` drew it dry during the load (under 4 ms).
- Plant sway is `wind.gdshader` itself. Per-fragment noise is the effect; per-plant sampling reads as teleporting. Only the alpha-probe mask differs per material (plants `dirt 0 / ramp 2`). Five species sway, one material each, +0 draw calls, under the web noise floor.
- `round()` puts a floor of ~0.6× under any sway strength; usable range 0.6×–1.2×. Scale in the strengths, and a new ground sway material must be in `DayNightSceneController.ground_wind_materials` or it ignores the day's wind (the plants' are collected from their data).
- Verify that a shader's pixels actually move; the first sway shipped static and passed every other check. Drive `WorldClock`, not the uniform, and count texels redrawn, not edge travel. Framebuffer read-back is in physical pixels.
- `SpawnFlash`: a planted/built thing arrives by 4×4 Bayer dither, flashes white by fade, an identified plant gets a camera flash and shutter sound after a short delay (the camera trap's `FlashGlow` around it, the plant itself white for longer than the light), weaker if the species is already known. Plants flash in a per-plant duplicate of their sway material. A structure overlay must add the layer's origin plus the tile's `y_sort_origin` to its own y or it draws behind the tile. A fence run flashes after the whole run is down.
- `FireProfile.max_concurrent_burning` is not a ceiling; spread bypasses `can_ignite`.
- Every fire rule number is in `FireProfile` (`resources/fire/fire_profile.tres`), so the sim can try one: `--set FireManager.profile:spread_rate=0.2`. `fire_constants.py` and `paramo_sim.xmile` hold copies.
- A shader that moves its quad away from the node (the shadow's `visual_y_offset` altitude lift) needs a custom cull rect, or Godot culls it by the unmoved rect: high-terrace shadows vanished. `ShadowCull` sets it for plants, rocks and walkers; anything new drawn with `shadow_oval.gdshader` must call it too ([cinematics](dev-notes/cinematics.md)).

**Flora and vegetation** ([flora](dev-notes/flora.md), [vegetation](dev-notes/vegetation.md))
- A run is one real páramo, not a blend: `ObjectPainter` draws an `EcosystemProfile` (`chingaza` / `guerrero` / `nevados`) as the first object-rng draw; the three *Espeletia* never share a mountain and the shop sells only what grows here. level1 pins `chingaza`. The draw reshuffles rock layouts, so before/after sim pairs are not paired.
- Water affinity must be measured, not guessed; two thirds of level1's ground is within 10 cells of water, so +0.02 empties the far half of the map.
- The patch gate's ramp width decides whether a stand has an interior; `patch_edge` is per species. Count is density × mean multiplier, so tightening a patch without raising `density_by_biome` deletes plants. `patch_frequency` only moves patch size.
- A cell's plant count and its cell count differ: one occupant per cell, and `individuals_per_cell` is a draw count on the node's own CanvasItem, so N individuals cost one item and `PLANT_BUDGET` still counts cells. The sprite must stay the frontmost individual; the burn material goes on the node too.
- Feet damage the plant and the grass on a cell independently. `RegrowthManager.trample` forwards to the occupant before touching the ledger; plants drop a growth stage per `trample_resistance` of damage and heal a flat 0.15/day.
- Generated dirt colonises, so the dirt band is no longer a free firebreak; `natural` on each regrowth record keeps bare dirt out of the scar/appeal numbers. Arm: `no_colonise`.
- A first identification, plant or animal, opens the journal on its page (`FieldJournal.present`; `ActionContext.opens_journal = false` for the cinematic).
- Discovery gates the shop: `ActionInspect` → `SpeciesCodex` (scene-scoped beside `UnlockState`), and only identified species can be bought or sown. Inspect does nothing else now.

**Fauna** ([fauna](dev-notes/fauna.md))
- Presentation only: animals trample and eat nothing and are not in the sim. `FaunaSpawner` plans homes on `objects_planned` (own rng stream, never the object stream) and spawns on `generation_finished`; abundance is `AnimalData` × `EcosystemProfile.fauna_scale`.
- Activity is per species: hour keyframes per wet/dry season × a rain multiplier = the fraction out; each animal has a fixed threshold. In view, `AnimalData.appearance` decides how one comes and goes: `FADE` (small animals, the conejo) fades at its home, `OFF_SCREEN` (large ones) only does so outside the frame. `FaunaSpawner.abundance_scale` is a testing knob, 1 to ship. The conejo's curves are from one camera-trap paper on *S. andinus* near Quito; rain defaults to ×0.75 for every species; the conejo's ×0.3 follows one cottontail study where rain "drastically reduced activity" (direction sourced, value a design choice).
- `CameraTrap` photographs animals within 5 tiles in a straight line, one picture per visit; right-clicking it outlines that ground (`WorldOccupant.area_cells` → `CellOutline`). `CameraTrapViewer` puts only new pictures on its monitor: the player drags a box round the animal (`TrapPhotoData.match_of`, overlap ≥ 0.25), the polaroid prints into the fan (`PolaroidFan`), and the first find of a species identifies it. Old pictures are only polaroids, and a picked one grows to show the whole picture (`PolaroidLarge`). `SpeciesCodex` keeps every annotated picture for the run: the first is the polaroid on the animal's page, and a click deals them all (`JournalAlbum`). Photographs are real and openly licensed, credited, like the plants', on the pause menu's photo credits page (those the run has shown) and in `THIRD-PARTY-NOTICES.md` (all), not on the pictures (a `PhotoCredit` each; CC BY requires it), listed per species in `AnimalData.trap_photos`; the picture matches the hour (`TrapPhotoData.daylight`, `CameraTrap.photo_for`), so a species wants some of each. Anything drawn to be seen at night must be unshaded, or `CanvasModulate` dims it.
- A sheet drawn travelling is baked to root motion: the art plays around a fixed root, `MotionSheetWalker` moves the root by the baked per-frame travel, so the drawn pixel is the artist's. A step ends on whole cycles, not distance (a hop's last frame is already landed); a cell must be a whole number of cycles.

**Journal** ([journal](dev-notes/journal.md))
- Two spreads on the same two pages; sections carry a `spread` tag and `FieldJournal.show_spread` flips `visible`. The bitácora is the second: one species per page, name + binomial, four growth stages in one row, then the page cut in four quadrants (phrases, herbarium polaroid, field-photo polaroid, one rotating field note; layout hashed from the species id by `arrangement()`). An animal has a second field note where a plant has its herbarium sheet.
- Polaroids are not drawn in the page; they are `JournalPhotoFloat`s over `BookArt` bent by `photo_warp.gdshader`, and exempt from the palette audit.
- Pages turn by their bent corners (`JournalPageCorners`), one fore-edge tab jumps to the other spread (`JournalForeEdge`), right-clicking a shop plant opens its page. With nothing identified the bitácora is closed (`FieldJournal.has_bitacora()`); `browsable_changed` is what tells the tab and corners about a find.
- The warp-block rule is about ink, not node tops: a run of height h spans `ceil(h/block)` blocks (`JournalBlocks`). `header_gap_px` is a request that snaps to a clean row. Measure with `audit_page_blocks.gd` before re-laying-out a page.
- The bitácora warps on 8-row blocks (one tight Tiny5 line each), the run spread on 18: `FieldJournal._apply_spread` sets each page's `row_block_px` from the shown sections' `block_px`. Type must cross the fewest seams it can; the growth stages may cross one more, so they sit centred on one line.
- The journal's ink is a constant-interpolation gradient map, because a desaturate or a modulate invents off-palette colours.
- The book fits any window down to 1 device px per texel: `FieldJournal.fit_to` scales `Book` by M/N, M the largest whole scale ≤ the world's N at which `FIT_RECT` (tabs + cover) fits. Exact under CANVAS_ITEMS; `get_global_rect()` ignores that scale, so screen-space readers use `get_global_transform_with_canvas()`.
- `toggle_journal` is Space, which the language gate also answers; the journal ignores it until the run is active and the cinematic is gone.
- `test_journal_bitacora.gd` measures every fact of every species on both page widths in both locales.

**FTUE** ([ftue](dev-notes/ftue.md))
- The run opens just after dawn with no spontaneous fire and 25 tokens: the tutorial's exact shopping list (frailejón 10+1, ladder 10+2) plus 2, and `TutorialGate.restrict_purchases` limits the shop to it. Unlocks are priced per type (ladder/frailejón 10, bridge 20, fence 30). Read the note before retuning any of these.
- Order: walk → identify a frailejón → read it → buy and plant it → identify a second species → buy and build a ladder → fire. The ladder steps are currently `"disabled"` in `_STEPS` (skipped, sell nothing). `ObjectPainter.ensure_flagship_near` guarantees a mature Espeletia 2–5 cells from the spawn, in both `ProceduralWorld` and `SimWorld`; it shifts later rng draws, so sim pairs across it are not paired.
- A verb does nothing until the step that teaches it: `TutorialGate` (static, five bits plus a shop allowlist) is checked in `ClickToMoveController`, `FieldJournal`, `JournalShopInput` and `TileInteractionController`. It shuts when the run starts, defaults open, reopens when the tutorial leaves the tree, and a refusal never consumes the event. Dousing a fire is never withheld.
- Every step that asks for something marks where (`TutorialController._pointer_for` → `TutorialPointer`: a gold circle on the tile, a pulsing plant, the bobbing journal button). A line types itself in: the first click on the card finishes it, the second moves a story line on or makes a task's mark beat harder; it never skips a task. The skip button shows only while the pointer is around the card.
- The FTUE lights its own fire once the last find's page has been shut, off-screen, `contained` and over-fuelled via optional `FireManager.ignite` args nothing else may use. It must stay inside `FireAuraOverlay.REACH` or nothing reports it, and it is the shortest walk off screen (`Pathfinder.walk_costs_from`, capped at 30), not the nearest cell: reachability alone lit fires across rivers.

**UI** ([ui](dev-notes/ui.md))
- Pausing the tree does not silence hotkeys on a `PROCESS_MODE_ALWAYS` node; ask `PauseMenu.is_blocking()` first, not `get_tree().paused`, which the journal also sets.
- The pause panel does not grow to its content; `custom_minimum_size` is the content box and the tallest view sets it.
- A Container resets a child's `rotation` and `scale` every layout pass; wrap a rotated glyph in a plain `Control`.

**Voice** ([voice](dev-notes/voice.md))
- **Off in the shipping game** (`CoordinatorVoice.enabled = false`, not at quality yet): the node never joins its group, so every `say` is a no-op. Flip it in `gameplay_base.tscn` to hear it.
- The coordinator speaks live: `CoordinatorVoice` (group `coordinator_voice`, `say(text)`) synthesizes tract-lite (Pink Trombone's glottis + tract shaper over a 6-section waveguide at 12 kHz, same tube length as the old 8 at 16 kHz) into an `AudioStreamGenerator`. 17.3 ms of GDScript per second of speech on the reference desktop (RTX 3080), 2.4× faster than the old 16 kHz synth on the same machine (41.3), same signal to −146 dB. Full Pink Trombone is ~490 ms and cannot.
- `scripts/systems/voice/` is a port of `voice_lab/js`; `test_voice.gd` holds it to the lab's plan for every voiced line. Tune in the lab, copy into `resources/voices/coordinator.tres`, re-run `make_fixture.mjs`.
- The generator plays as STREAM on web (sample mode can't play one); clean playback on the threadless web build is SPIKE-GATED. Never render lines into runtime `AudioStreamWAV`s: they leak on web.

**Balance** ([sim](dev-notes/balance-sim.md))
- The sim, the invariant sweep and the terrain probes read the shipping map from `ShippingMap` (`scripts/tools/shipping_map.gd`), and `test_shipping_map.gd` holds it to `level1.tscn`. Never copy level1's params into a tool. Sim numbers and the XMILE fit from before 2026-12-22 are from the `legacy` mountain, which has ~45× the fires; rerun one on level1 before designing on it.
- Compare arms seed by seed, 12+ paired seeds for anything downstream of fire. Never price code changes off the sim's wall clock (12% arm drift).
- Fire luck alone moves one run's daily grass fraction ±0.08 around its seed's expectation (`--fire-salt` replicates); a single run per arm cannot resolve effects smaller than that. Sim-checked levers (`legacy` map): trails are firebreaks (no trampling: +9% burnt), faster regrowth burns more (+8%), a faster player saves more than more water. On level1 the first two do not show: over 48 paired seeds ignitions moved -0.5 ± 7.3 and +4.8 ± 7.5 of 52 ([balance-sim](dev-notes/balance-sim.md)) ([sim-model](dev-notes/sim-model.md)).
- Design proposals are scored in the XMILE model on `loss_index` (grass, flora, water, fertile land), not grass alone: skill ÷ luck is 0.84 there vs 0.41 on grass, because a burnt plant never comes back. Every proposal number is model-only until checked in `balance_sim` ([sim-model](dev-notes/sim-model.md)).

## Architecture

Data-driven where it can be: new seasons, ecosystems and day/night looks are new `.tres`, not new code. A new species is a `.tres` in `resources/objects/` (its Shop group holds icon, price and tutorial key), one line in `ObjectRegistry.ALL` and an entry in the ecosystems that grow it. Registry order feeds the object rng: append, never reorder.

**Autoloads** (`project.godot`): `DisplayManager` (integer upscale), `TimeManager` (day/night clock), `WorldClock` (pausable shader time), `Debug`, `FireManager` (ignition, spread, burn), `ResourceLedger` (single accountant for water and tokens, tagged by source), `SeasonManager` (the run's spine: season clock, run phase, seasons roll straight over, no planning phase), `DayLog`, `LocaleManager`. Autoloads cannot carry `class_name`.

**Scene-scoped systems** (`scripts/systems/` by area: `world/`, `interaction/`, `ecology/`, `climate/`, `economy/`, `run/`, `app/`, `voice/`): `TileGrid` + `TerrainGenerator` / `TerrainPainter` / `ObjectPainter` (procedural mountain), `Pathfinder` + `ClickToMoveController`, `TileInteractionController` + `ActionRegistry` / `actions/*` (the verbs: plant, build, remove, inspect, extinguish), `StructureLayerManager` / `StructurePlacer` / `TraversalPlacementController`, `UnlockState` + `SpeciesCodex` (shop and discovery), `RegrowthManager` (one vegetation value per cell), `WaterCycle` / `WeatherModel` / `ClimateController`, `VisitorFlow` (the economy) + `VisitorSpawner` (the bodies), `FaunaSpawner` (animals), `RunController` (starts the run after generation).

**Where shared behaviour lives.** Extend these rather than copying a neighbour:
- Anything standing on a cell is a `WorldOccupant` (claims its cells, re-claims on `grid_rebuilt`, releases on exit). One-cell props (plants, rocks, camera traps) are `CellProp`, which adds the altitude lift and the y-sorted shadow; structures are `Traversal`.
- What feet and fire do to an occupant are `WorldOccupant` virtuals (`trample`, `apply_burn_material`, …), called on the type; never `has_method`.
- Placing objects and picking the spawn go through `ObjectPainter.begin_populate` (with `SpawnPicker`), in `ProceduralWorld` and `SimWorld` alike: the order of its rng draws is what keeps them the same map per seed.
- What every visitor shares is `VisitorProfile` (`resources/characters/visitor_profile.tres`); a sim knob on it is `"profile:prop"`.
- Anything the player can buy is an `ItemData` (id, icon, price, tutorial line), the parent of `WorldObjectData` / `PlantObjectData` and `StructureData`; look it up with `ItemRegistry.item_for(id)` and ask the item (`costs_water()`), not its type. No icon means not for sale. Structures are listed in `ItemRegistry.STRUCTURES`, never in `ObjectRegistry.ALL`, which feeds the object rng.
- A new structure is a `StructureData` `.tres` in `resources/structures/` (with `starts_unlocked`) and its line in `ItemRegistry.STRUCTURES`, an entry on the journal's `KnownBuildings` page, a `Traversal` subclass, a `TraversalBlueprint` (`scripts/traversals/*_blueprint.gd`: rules, ghost tiles, price span, nodes to build), a line in `TraversalPlacementController._blueprints` and one in `TileInteractionController._all_actions`. The controller never branches on the kind.
- Verbs: `ActionBuildTraversal` and `ActionRemove` take their kind as arguments; `reaches_own_cell` is the range rule. `TileInteractionController.remove_at` takes down whatever is on a cell. `TileGrid.gives_way` / `held_cells` answer "may this be built on": building clears any plant, planting only ground cover.
- Grid geometry: `TileGrid.chebyshev`, `TileGrid.block_around`, `DiamondCompass.FACE_DIRS`. Mouse to world: `Pathfinder.screen_to_world`.
- Game time: gate on `SeasonManager.is_clock_running()`, convert with `TimeManager.game_days(delta)`. Rain: `WeatherModel.rain_in(tree)`.
- A bitácora page draws a `SpeciesPage` (`of_plant` / `of_animal`), never a plant or an animal; the facts come from `PlantFacts` / `AnimalFacts`.
- Journal: right-page sections extend `JournalSection` (heading plus the warp-seam arithmetic), edge controls extend `JournalPageControl`, and `FieldJournal.of(node)` finds the book.

**Data** (`scripts/data/`, `resources/`): `SpeciesData` (names, field notes, photos: held by both `PlantObjectData` and `AnimalData` as `species`), `AnimalData` (`resources/fauna/`, listed in `AnimalRegistry.ALL`), `PhotoData` / `TrapPhotoData` (a photograph by path, loaded only while something shows it: never an `ext_resource` texture, [ui](dev-notes/ui.md)), `ItemData`, `WorldObjectData` / `PlantObjectData` (`resources/objects/`), `StructureData` (`resources/structures/`), `EcosystemProfile`, `SeasonProfile`, `DayNightProfile`, `FireProfile`, `TerrainGenerationParams`. `resources/threats/` and `resources/events/` are empty; those systems are roadmap, not code.

The GDD's fog-of-war, monitoring stations, three-resource economy, threat spawner and event system are not built. Check `remaining_roadmap.md` before assuming a system exists.

### Godot patterns

- Scenes are the composition unit (≈ prefabs, but full node trees with scripts). Resources (`.tres`) for all config (≈ ScriptableObjects). Signals between systems (≈ C# events). `class_name` so nothing needs `preload`.
- Static typing everywhere, enforced: `unsafe_method_access` and `unsafe_property_access` are errors in shipped scripts (tests, `scripts/tools/` and `scripts/debug/` are exempt). A class that names an autoload cannot be named by a `--script` tool, which compiles before those names exist; load it at runtime there. `@export` for inspector values, `@onready` for node refs. `snake_case` / `PascalCase` / `UPPER_SNAKE` per the GDScript style guide.

### Project structure

```
scenes/    entities/ maps/ objects/ templates/ tools/ traversals/ ui/ vfx/
scripts/   systems/ (by area, see Architecture) entities/ (+player/) objects/ traversals/ data/ ui/ (+core/)
           vfx/ cinematics/ tools/ (+lib/, sim/) debug/
resources/ objects/ structures/ ecosystems/ seasons/ day_night/ terrain/ tiles/ materials/ ui/ audio/ characters/
assets/    sprites/ (incl. UX/icons/, flora/photos/) audio/ fonts/ shaders/ palettes/ translations/
tests/     GUT (test_*.gd)      dev-notes/  findings      design/  GDD, roadmap, flora
```

### Maps

`scenes/templates/gameplay_base.tscn` wires every controller once; `procedural_base.tscn` inherits it and adds `ProceduralWorld` + `RunController`. `scenes/maps/level1.tscn` (the shipping map, loaded by `main.tscn`) inherits `procedural_base` and points at a `TerrainGenerationParams`. New maps are inherited scenes (≈ prefab variants): don't add controller nodes on a map, edit the base. A map with a different altitude-tier count must also override `Pathfinder.tile_map_layers` and `LayerConfigurator.layers`.

### Display: one integer upscale at window resolution

`DisplayManager` is the whole display boundary. There is no game-wide SubViewport (only the rain has a logical-resolution one, `RainLayer`); the window rasterizes everything else at its own resolution under CANVAS_ITEMS stretch, and the manager locks the scale to an integer N (1080p → 4×, 2160p → 8×) by setting `content_scale_size = window_size / N` on every resize. A window (or browser zoom) that would show less than `DisplayManager.MIN_VIEW` (320×200 logical) takes the largest N that fits it, so UI outside the journal must fit 320×200. 480×270 is only the design reference used to pick N. Consequences: fill scales with the window (1440×810 is 1.17M fragments per fullscreen pass, not 130k); `content_scale_factor` is inert.

## Colour palette

Every RGB value authored in this project (styleboxes, shader globals, `ColorRect`, modulates, tints, gizmos) comes from `assets/palettes/palette2.txt` (mirror of `palette2.aseprite`, 33 entries). Alpha is free. In code use `Palette.ACCENT` / `Palette.at(i)` / `Palette.with_alpha(c, a)` (`scripts/ui/core/palette.gd`), never a `Color(...)` literal; in `.tres`/`.tscn` paste a palette hex. If no entry fits, raise it: the palette is edited in Aseprite, not bypassed. A luminance desaturate or a modulate tint invents colours, so highlighted UI is a swapped authored stylebox, not a tint.

## UI

**Copy is lowercase in the CSV** (`paused`, `pausa`) in every language, guarded by `tests/test_localization.gd`. Journal headings and the species name are cased at draw time by `JournalTitle.cased`. The `NARRATIVE_` key prefix (FTUE prose, bitácora field notes) is the only exemption.

**Player-facing English is British English**: spelling (`colour`, `-ise`, `licence` as a noun), words (`towards`, `autumn`, `torch`) and metric units. This covers the `en_GB` column, any literal text in scenes and scripts, and the two pages the about screen links to (`README.md`, `THIRD-PARTY-NOTICES.md`; licence titles, file names and quotations keep their own spelling). `test_english_copy_is_british` checks the CSV against a list of common American spellings, not a dictionary: add a word when one slips through. Code identifiers follow Godot's API (`color`).

**Localization, es-CO and en-GB.** Strings live in `assets/translations/paramo.csv` (UTF-8, no BOM, `keys,en_GB,es_CO`); `project.godot`'s translation list is hand-maintained. Keys are `UPPER_SNAKE`; scenes and scripts store the key, never `tr()` output, or the label freezes in one language. Custom `_draw` must call `tr()` inside `_draw`. `LocaleManager` applies the locale in `_ready`, which runs after a `--script` tool's `_initialize` and overwrites a locale set there. The player picks every launch. Spanish runs ~25% longer and `draw_string` with width −1 overflows silently, so tests measure every journal title, calendar row and pause button in both locales; add to them when adding copy. The title face is FantasticBoogaloo-16 (Eggmode had no Spanish glyphs).

**Three ways to build UI:** scene-authored `.tscn` for static layouts (`hud`, `title_intro`, `pause_menu`); code-built for data-driven or animated UI (`radial_menu.gd`, `loading_overlay.gd`); `Node2D` overlays for world space (`ux_overlay.gd`).

**Styling:** `resources/ui/paramo_theme.tres` is the global theme (Tiny5 font, pixel-art `Button` / `Panel` / `HSlider` / `ProgressBar` / `Label`), backed by `resources/ui/styleboxes/*.tres` (`solid_*` fills, `frame_*` outlines, white masks tinted by `modulate_color`). Framed panels are a `Panel` fill plus a `frame_border` child, as in `scenes/ui/pause_menu.tscn`. `scripts/ui/core/`: `Palette`, `PixelUI` (runtime styleboxes for state-driven UI), `UILayers` (every `CanvasLayer.layer`; `.tscn` values must match, `tests/test_ui_layers.gd` guards it). No UI base classes, no `UIManager`; cross-system UI wiring uses groups.

**Icons:** every glyph is a `.tres` under `assets/sprites/UX/icons/` (`AtlasTexture` static, `AnimatedTexture` animated, one file per shared glyph), named by the glyph not the action. A test fails on a blank atlas region. Consumers take a `Texture2D`; no `Rect2` regions at the call site. `AnimatedTexture.current_frame` is shared by reference: lockstep playback unless `.duplicate()`d.

**Font sizes** must be a multiple of the face's native em (Tiny5 8, FantasticBoogaloo 16, Workbench 16 for the bitácora's species names). The shipped fonts are fixed-size bitmap bakes of the TTFs (`assets/fonts/bitmap/`, `bake_bitmap_fonts.gd`), because the web engine has no FreeType: any other size snaps to a lower multiple, nothing may load a TTF at runtime, and text has no outlines or kerning. Re-bake and run `verify_bitmap_fonts.gd` after touching a TTF ([web-engine](dev-notes/web-engine.md)).

## Web export and GitHub Pages

Live at https://tomascorreag.github.io/Paramo/. Single-threaded, Compatibility (WebGL2) renderer. `export_presets.cfg` has `"Web"` (ships) and `"Web Profile"` (same plus `custom_features="profiling"`, exports to `build/web-profile/`); keep them in lockstep or the profiler's numbers mean nothing.

- Threads disabled (no SharedArrayBuffer / COOP-COEP, which GitHub Pages cannot set). `ProceduralWorld` gates its `WorkerThreadPool` path on `OS.has_feature("threads")`.
- Both web presets export with a committed, size-stripped engine (`engine/templates/web_nothreads_release.zip`: no 3D, physics, navigation, svg, FreeType, advanced GUI, deprecated APIs; wasm 9.57 → ~4.35 MB gzip). A new engine class or a deprecated call may not exist on web; it fails at load ("Cannot get class", script parse error) while desktop and GUT pass. The template must be built from the editor's Godot version; the deploy checks. Check it against [web-engine](dev-notes/web-engine.md), run `engine/find_deprecated_uses.py`, and rebuild with `engine/build_web_template.sh` on any Godot upgrade, then start the game in a browser: a core class that became a module (`TileMapLayer` in 4.8) is stripped without a warning. `SubViewportContainer` is gone: use `ViewportPanel`.
- PWA on, `ensure_cross_origin_isolation_headers = false`. Nothing cross-origin is fetched any more; keep it off.
- A touch-only device is sent to `docs/phone/` before the game downloads, by the first script in both presets' `head_include`; `?play` skips it. Desktop must stay unaffected: any doubt gets the game ([web-engine](dev-notes/web-engine.md)).
- Godot's generated service worker can run one build's `index.js` against another's `index.wasm` for a returning player ("missing Wasm export", stuck at a full progress bar). CI patches it (`patch_service_worker.gd`, fails the deploy if the file changes shape), and a guard in `head_include` resets the cache and reloads once on that error. Never add `skipWaiting()`. Detail and measurements in [web-engine](dev-notes/web-engine.md).
- Every texture imports Lossless except the photographs: lossy 0.6, 384 wide (trap) or 192 (polaroid), held by a test ([web-engine](dev-notes/web-engine.md)). VRAM compression flags are inert.
- `exclude_filter` drops GUT, tests, screenshots, `assets/audio_all/`, and every output directory that sits under `res://` (`docs/`, `build/`, `preview_out/`, `sim_out/`, …). Godot imports what a tool writes under `res://` whether git tracks it or not, so a new output dir needs a line here as well as in `.gitignore`. Unused reference art (base tiles, source character sheets) is listed there file by file: remove a file's entry before the game uses it. It also drops `scripts/tools/*` and the three test scenes: nothing the game loads may live in `scripts/tools/` (the runtime scripts that used to sit there moved to `systems/`, `objects/` and `debug/`), or the web build fails to load it.
- Do not audit the pck with `strings`; `uid_cache.bin` names every path in the project. The authoritative list is `--export-release ... | grep 'Storing File:'`.
- Test shaders on web after changes; WebGL2 renders noise differently.

Deploying is a push to `main` or `staging`: `.github/workflows/deploy.yml` imports, runs GUT, syncs music, exports, patches the service worker and pushes the build to the `gh-pages` branch (main → root, staging → `/staging/`). A local export is only for previewing:

```bash
$G --path . --headless --script res://scripts/tools/sync_music.gd   # if music/*.strudel.js changed
$G --path . --headless --export-release "Web"                       # -> docs/, local preview only
``` If the site breaks after a re-export, clear caches and service workers in the console:

```js
caches.keys().then(keys => keys.forEach(k => caches.delete(k))).then(() => navigator.serviceWorker.getRegistrations().then(regs => regs.forEach(r => r.unregister()))).then(() => location.reload())
```

## Music (Strudel)

A vendored Strudel engine plays one `music/<song>.strudel.js` arrangement (paste-compatible with strudel.cc, deterministic because Strudel seeds by cycle position) with no dynamics; it autoplays on first interaction and loops. No autoload: the export's `head_include` injects only `docs/music/paramo-music.js`, which runs the 255 KB engine bundle and the `sync_music.gd` copy of the song on the first interaction, so none of it competes with the game's download. The files are fetched once the game itself is in (`title_intro.gd` calls `ParamoMusic.preload()`), from the `// files:` list `sync_music.gd` writes; re-run it after any change to the song, a test compares ([web-engine](dev-notes/web-engine.md)). Drum samples are lossless FLAC (`docs/music/samples/README.md`); only index 0 of each key ever plays. Preview via `docs/music/dev-music.html` over http. Drum samples and FluidR3 soundfonts are vendored and same-origin; adding any CDN fetch back is a licensing decision (read `THIRD-PARTY-NOTICES.md`, including its Removed section). The song pins its soundfont variant with `.n()`; index 0 is JCLive, whose licence could not be established, and dropping an `.n()` silently reverts to it (`docs/music/soundfonts/README.md`).
