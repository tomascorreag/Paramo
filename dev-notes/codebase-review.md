# Codebase review, 2026-12-22

Reviewed: the uncommitted working tree on `dev` (after the occupant / blueprint
refactor). The review's experiments ran in scratch copies with Godot 4.6.1; stage 0
was then implemented on 4.8.

Status labels:

- **REPRODUCED / MEASURED**: a test, benchmark or sim run showed it.
- **CONFIRMED**: read in the source, not executed.
- **REPORTED**: found by a reviewing subagent, not re-checked. Check before acting.

## Summary

The structure is better than the size suggests: no runtime code depends on
`tools/` or `debug/`, every runtime function has a return type, and only 22 of
1722 pass 50 lines. The larger problem was that several checks did not check
what they claimed to (stage 0), and the refactors below rely on them.

## Decisions, 2026-12-22

- The engine is Godot 4.8 from here on.
- Right-click in a radial submenu goes back a level (done, stage 1).
- The HUD minimap and item picker can be deleted (stage 5).
- The low-res SubViewport branch will not be merged, so it does not hold up stage 4.

## Stage 0: make the checks trustworthy (done 2026-12-22)

### 0.1 The balance sim ran on a different mountain (MEASURED)

`sim_runner.gd` started from `TerrainGenerationParams.new()`; level1's `.tres` differs in
30 fields, and level1 pins `chingaza` where the sim drew an ecosystem per seed. Fires per
run: 2182 in the sim, 49 on level1. `--verify-paint` passed because it compared both
worlds using level1's params, which the runs never used. Numbers in
[balance-sim](balance-sim.md).

Done: `ShippingMap` is the one place tools read the shipping map from.
`balance_sim`, `measure_xmile_params` and `benchmark_sim_world` use it by default, and
`--map legacy` reproduces the old rows exactly (8 of 8 seeds).

Left: the balance findings and the XMILE fit still describe the legacy mountain.

### 0.2 Tests that crashed still passed (REPRODUCED)

GUT 9.4.0 does not fail a test on a script error, so 9 tests aborted without asserting,
the ink palette check stopped headless, and one regrowth test passed because of the error.

Done: all fixed. The suite is 1142 tests, no script errors, none risky. `tests/run_gut.sh`
fails on `SCRIPT ERROR` and is what CI runs. A deliberately crashing test exits 0 with bare
GUT and 1 with the script. GUT 9.5+
[tracks engine errors](https://gut.readthedocs.io/en/v9.5.0/Error-Tracking.html) and is the
longer-term fix, but it also counts `push_error`, which the suite triggers often.

Also found: `-gtest=` never ran one file. `.gutconfig.json` names `tests/`, and GUT adds
the two together.

### 0.3 Engine version disagreed with itself (CONFIRMED)

`project.godot` said 4.8; CI, the web template and the docs said 4.6.1.

Done: CI image, docs, build script and web engine moved to 4.8. On 4.8 the suite passes, sim rows are
identical to 4.6.1's (24 of 24), and the palette, font, world-clock and rain checks pass.
The web engine is rebuilt from 4.8 source and the game
runs in Chrome on it ([web-engine](web-engine.md)).

### 0.4 Smaller check failures

Done: the terrain sweep and `dump_cells_around` read `ShippingMap` instead of drifted
copies (460 grids, 0 failures); tests restore `SeasonManager` and `TimeManager` through
`tests/fixtures/season_snapshot.gd`; `test_export_exclusions` reads the real
`exclude_filter`; `run_gut.sh` imports before it tests.

## Stage 1: bugs (done 2026-12-22)

Each has a test that failed before the fix. The suite is 1158 tests; sim rows are unchanged
(level1 16 of 16, legacy 8 of 8), as are the terrain sweep and the paint parity check.

| Bug | Fix | Test |
|---|---|---|
| Reachable set was never cached, though its comments said it was: ~800 us per new anchor | The fill registers its component: 1.3 us | `test_pathfinder` |
| Closing the journal, then pausing within 0.14 s, unpaused the game under the menu | The journal hands back `PauseMenu.is_blocking()`, not `false` | `test_pause_hotkeys` |
| Opening a radial submenu freed its parent level, so right-click could not go back | Only `open()` clears the levels. A right-click on an item goes back too: items used to swallow it, and the wheel is 12 px across | `test_radial_menu` |
| A denied flash hid the lock marker if a valid click followed within 0.25 s | Every state change ends the flash first | `test_walk_reticle` |
| The opening pan's lake centre included the river. On level1, 8 to 15 cells off over 24 seeds | Still water only: at most 1.3 cells off. `river_width`, which nothing ever set, is deleted | `test_procedural_world` |
| A burnt slope or cube was tracked as `FLAT`, so later wear painted flat dirt | The ledger reads the shape off the grass tile, for feet, fire and colonisation alike | `test_regrowth_manager` |
| Slope direction inverted in the spawn fallback | Signs swapped | `test_procedural_world` |
| LayerConfigurator's Apply would have set the top 10 ground layers to altitude 0 | The zeros came from its own `layers` setter, which cut `altitudes` to the base scene's 7 entries on every load of an inherited scene. It now only grows. 14..32 authored in the base, three child overrides removed | `test_procedural_world` |
| Two overlapping `regenerate()` calls mixed two maps | The second is refused with a warning | `test_procedural_world` |

## Stages 2 to 5 (done 2026-12-22)

No change to how the game plays was intended, and these are the checks that would have
shown one. Before against after, on 4.8:

- 1158 tests pass, no script errors; the terrain sweep has 0 failures.
- 20 generated maps have the same painted tiles, objects and spawn; 16 balance-sim runs
  have the same rows; the paint parity check passes.
- 159 preview images are byte-identical. Eight more vary from run to run by themselves,
  and `gate_2_hover_en` by one level in some runs: its alpha ramp follows real time.
- The opening (language gate, pan, title, first tutorial line, scripted fire, hold to
  skip) traced at a fixed frame rate gives the same 129 samples.
- The web export packs the same files plus the new scripts, and plays in a browser up to
  the first tutorial line. Nothing past that was played on web.

### Stage 2: generalise

1. **Species registry.** `ObjectRegistry` (`scripts/data/object_registry.gd`). A new species
   is a `.tres`, one line there and an entry in the ecosystems that grow it. One visible
   difference: with no codex in the scene, the bitácora shows barclayana before hartwegiana.
2. **Typed references.** `unsafe_method_access` and `unsafe_property_access` are errors
   for shipped scripts; addons, tests, `tools/` and `debug/` are exempt. A few `.call`s stay
   loose, each with its reason: an autoload's NAME does not resolve in a class that a
   `--script` tool compiles, although its node exists by the tool's `_initialize`.
3. **`SpawnPicker`** and `ObjectPainter.begin_populate`: the order of rng draws that the
   game and the sim must share is written once.
4. **`scripts/tools/lib/`**: `ToolArgs`, `ToolStage`, `ToolShot`. About 1100 lines fewer. The
   seven `_install_autoloads` were dead. Two tools were already broken and work again:
   `preview_page_warp` and `profile_day_boundary`.
5. **`tests/fixtures/`**: real grids (`grids.gd`) in place of 14 files' stubs.
6. **`VisitorProfile`** (`resources/characters/visitor_profile.tres`). A sim scenario
   sets one with `"profile:wander_chance"`.
7. **`BurnState`** replaces the string-keyed burn dictionaries.
8. **Shared rules**: `Pathfinder.cell_visual_center`, `TerrainCell.is_level_ground`,
   `TileSlots.SOURCE_*`, `PageWarp.write_warp`, `JournalShopInput._entry_at`.

### Stage 3: splits

| File | Lines | Moved out |
|---|---|---|
| `tutorial_controller.gd` | 1359 → 938 | `TutorialStrip` (the panel), `TutorialFire` (picks and lights its fire) |
| `terrain_painter.gd` | 1349 → 633 | `TileVariantPicker`, `TerrainSkirt`. A paint job is an instance with `step()`, not a dictionary passed through ten-argument functions |
| `journal_species_plate.gd` | 1038 → 843 | `PlantFacts` (data to phrases), `JournalType` (line breaks, inked rows) |
| `title_intro.gd` | 913 → 735 | `LanguageChoice`, the script of the scene's box row |
| `player.gd` | 693 → 558 | `PlayerCamera`, on the player's `Camera2D` |

`terrain_generator`, `tile_grid`, `pathfinder`, `regrowth_manager`, `run_calendar`,
`field_journal` and `pause_menu` stay whole: they are long because of ordered passes or
recorded rationale, or their state is shared.

### Stage 4: folders

```
systems/world/        grid, generator, painters, pathfinder, structures, occupant
systems/interaction/  tile actions, placement, click-to-move, reticle
systems/ecology/      fire, regrowth, fauna, codex
systems/climate/      water, weather, climate, day/night, fog
systems/economy/      ledger, unlocks, visitor flow and spawner
systems/run/          season, time, world clock, day log, run controller
systems/app/          display, locale, debug
systems/voice/        unchanged
entities/player/      player, camera, light, footsteps, free camera
vfx/                  + shadow_cull, shadow_taper
```

Renamed with it: `scenes/tools/` → `scenes/objects/frailejon.tscn` (the runtime scene of
every plant), terrain params `procedural_test_1` → `level1`, `traversal_base` →
`traversal`, `rain` → `rain_layer`. The low-res SubViewport branch predates all of this
and will not be merged.

Grouping by feature all the way (scripts beside their scenes and art) would have moved
nearly every file for little more than this gives.

### Stage 5: deletions

Gone: `void_basin`, `cliff_river_waterfall`, `grass_band_top`, `_river_reaches_south`,
`invalidate_tileset_cache`, the cell-penalty table, `JournalKnownSet.set_known`,
`PixelUI.solid_stylebox`, `TutorialGate.allowed_mask`, `name_row_px`,
`UXOverlay.hovered_cell_changed`, the river-end rock biome, and the hidden HUD minimap and
item picker.

Unused assets, decided 2026-12-22: 25 deleted (the 16 palette-snapped photographs,
`framed_panel.tscn`, superseded sprites and resources). Base and source art stays in the
repo as reference and is named in `exclude_filter`, so it does not ship. level1's baked
tiles stay: they are what the editor shows, and cost 48 KB at most. `SeasonProfile.allows_fire` has no reader and stays, because the roadmap plans one.

## Open findings

- `preview_page_warp` fails now that it runs: at the shipped 18-row blocks a column sits up
  to 2 px from the art, against a tolerance of 1. The tolerance predates the row blocks.
- The balance findings and the XMILE fit still describe the legacy mountain (0.1).

## Standard practice considered and not recommended

- **Event bus, service locator or DI framework.** Groups plus typed references cover
  this size. A bus would hide the coupling the compiler could check.
- **Making `FireManager` scene-scoped.** Godot's docs
  [advise against autoloads that touch other objects' data](https://docs.godotengine.org/en/4.6/tutorials/best_practices/autoloads_versus_regular_nodes.html),
  and it does. But the wipe and re-attach logic works and is tested. Revisit only if a
  second world must exist at once.
- **`gdformat`, or gdlint's full rule set.** gdlint reports 527 problems, 341 of them
  declaration order. That is a large diff with no defect behind it.
- **A shared UI base class, or one base scene for the props.** `CellProp` and
  `JournalSection` already share the behaviour.
