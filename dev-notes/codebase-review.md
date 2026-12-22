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
- Right-click in a radial submenu goes back a level (stage 1).
- The HUD minimap and item picker can be deleted (stage 5).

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

## Stage 1: bugs

| Bug | Where | Status | Fix |
|---|---|---|---|
| Reachable set is never cached, though its comments say it is: ~800 us per new anchor, ~1 us once fixed. GUT results unchanged, 0 asymmetric edges on 3 seeds | `pathfinder.gd:477` | MEASURED | `_register_component_set(reachable)` before the return |
| Closing the journal, then pausing within 0.14 s, unpauses the game under the menu | `field_journal.gd:375` | REPRODUCED | `paused = PauseMenu.is_blocking()` |
| Opening a radial submenu frees its parent level, so right-click cannot go back | `radial_menu.gd:58, 258` | REPRODUCED | Decided: restore "back" |
| A denied flash hides the lock marker if a valid click follows within 0.25 s | `ux_overlay.gd:265` | REPRODUCED | Kill `_denied_tween` on state change |
| Opening pan's "lake centre" includes the river: median 10 cells off, 24 of 24 seeds (default terrain) | `procedural_world.gd:469` | MEASURED | Test `water_flow == ZERO`; delete `river_width` |
| A burnt slope or cube is tracked as `FLAT`, so later wear paints flat dirt | `regrowth_manager.gd`, `_on_tile_burned` | CONFIRMED | Pass the cell's `tile_kind` |
| Slope direction inverted in the spawn fallback (rare path) | `procedural_world.gd:730, 734` | CONFIRMED | Swap the signs |
| LayerConfigurator's "Apply" would set the top 10 ground layers to altitude 0 | `procedural_base.tscn:103` + 3 scenes | CONFIRMED | Author 14..32 in the base only |
| `regenerate()` has no re-entrancy guard | `procedural_world.gd:201` | REPORTED | `_generating` flag |

## Stage 2: generalise

Ordered by value for effort.

1. **One species registry.** A new species should be a new `.tres`. It also
   takes edits in `object_painter.gd` (three tables), `tile_interaction_controller.gd:21`,
   `unlock_state.gd:54, 75`, `tutorial_controller.gd:305` and `field_journal.tscn`.
   Put icon, unlock price, water cost and tutorial key on `PlantObjectData`, and
   derive the scene from the type. Keep registry order: rng draws depend on it.
   Proof: `object_kind` hash over seeds.
2. **Typed references, enforced by the compiler.** Strict GDScript warnings flag
   1223 sites, 600 of them outside `tools/` and `debug/`. `TutorialController` alone
   holds seven peers as `Node`. Fix one file at a time, then set
   `unsafe_method_access` and `unsafe_property_access` to error.
   - The gain is safety, not speed: typed and untyped `get_tile` both measured
     600-700 ns.
   - `fire_manager.gd:136` says it is untyped "to avoid autoload class_name pin".
     Typing it compiled and ran. What broke was test stubs, which must extend
     `TileGrid` and `Pathfinder`.
   - `/root/TimeManager` lookups exist so `--script` tools compile
     (`fauna_spawner.gd:155`). Typing them through a preloaded script const is
     SPIKE-GATED.
3. **`SpawnPicker`.** ~285 lines of pure grid analysis in `ProceduralWorld`; the sim
   instantiates a whole `ProceduralWorld` to call one private method. Move to
   statics and share the populate order with `SimWorld`.
4. **`scripts/tools/lib/`.** About 730 lines of copied helpers: capture, settle,
   strip atmosphere, camera, args (REPORTED counts). `_install_autoloads` looks dead
   in 7 tools: the autoloads checked were already present under `--script`.
   Proof: same-seed PNG hashes.
5. **`tests/fixtures/`.** Grid builders and the rain / grid / tile stubs are
   rebuilt in ~15 files (REPORTED).
6. **`VisitorProfile` resource.** `VisitorSpawner` redeclares and copies 12 `Visitor`
   exports field by field. `AnimalSpeciesData` already shows the pattern.
7. **`BurnState` class.** Burn entries are string-keyed dictionaries read with
   `.get` defaults, and two test files copy the shape.
8. **Small shared rules.** `Pathfinder.cell_visual_center`,
   `TerrainCell.is_level_ground`, tileset source ids in one place, one page-warp
   uniform writer, one hit test in `JournalShopInput` (REPORTED).

## Stage 3: split where the seam is clean

| File | Move out | Lines |
|---|---|---|
| `tutorial_controller.gd` (1363) | `TutorialStrip`; scripted-fire picker | ~200 + ~110 |
| `terrain_painter.gd` (1362) | Variant picker, south skirt, typed `PaintJob` for the ctx dictionary | ~480 |
| `journal_species_plate.gd` (1044) | `PlantFacts`, `InkMeasure` | ~175 |
| `title_intro.gd` (908) | Language gate | ~150 |
| `player.gd` (699) | Opening camera pan | ~130 |

Do 2.2 first for the tutorial. Leave `terrain_generator`, `tile_grid`, `pathfinder`,
`regrowth_manager`, `run_calendar`, `field_journal` and `pause_menu` whole: they are
long because of ordered passes or recorded rationale, or their state is shared.

## Stage 4: folders

`scripts/systems/` has 46 files in one folder. Tested in a copy: 55 scripts moved, 26
files edited, 126 path references, GUT results identical. Web export not tested.

```
systems/world/        grid, generator, painters, pathfinder, structures, occupant
systems/interaction/  tile actions, placement, click-to-move, reticle
systems/ecology/      fire, regrowth, fauna, codex
systems/climate/      water, weather, climate, day/night, fog
systems/economy/      ledger, unlocks, visitor flow and spawner
systems/run/          season, time, world clock, day log, run controller
systems/app/          display, locale, debug
entities/player/      player.gd + light, footsteps, free camera
vfx/                  + shadow_cull, shadow_taper
```

With it: `scenes/tools/frailejon.tscn` (the runtime scene of every plant) to
`scenes/objects/`, `procedural_test_1.tres` to `level1.tres`, `traversal_base.gd` to
`traversal.gd`, `rain.gd` to `rain_layer.gd`. `.uid` files move with their scripts.

Godot's docs suggest [grouping assets close to scenes](https://docs.godotengine.org/en/4.6/tutorials/best_practices/project_organization.html).
Going fully feature-first would move nearly every file for little more than this
gives, so it is not recommended.

## Stage 5: delete

No callers outside their own file, tests or tools: `void_basin`,
`cliff_river_waterfall`, `grass_band_top`, `_river_reaches_south`,
`invalidate_tileset_cache`, the cell-penalty table, `JournalKnownSet.set_known`,
`PixelUI.solid_stylebox`, `TutorialGate.allowed_mask`, `name_row_px`,
`UXOverlay.hovered_cell_changed`. The river-end rock biome
(`terrain_generator.gd:1027`) is always overwritten.

Decided: delete the hidden HUD minimap and item picker (~270 lines).

Needs a call: `framed_panel.tscn` (never instanced, though `CLAUDE.md` presents it as the pattern),
unused sprites and `*_palette.png` files that ship, level1's baked tiles (cleared
on load), `SeasonProfile.allows_fire`.

Five doc comments sit on the wrong function: `fire_manager.gd:229`,
`tile_interaction_controller.gd:215`, `field_journal.gd:251`, `object_painter.gd:263`,
`fauna_spawner.gd:163`.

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
