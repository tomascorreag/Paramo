# Cinematics (socials / demo renders)

Fake gameplay footage rendered offline with Godot's Movie Maker: a dressed
mountain, a frozen hour, a scripted player, and a loop seam blended out by
ffmpeg. Nothing here ships: `scripts/cinematics/*`, `scenes/cinematics/*`,
`resources/cinematics/*` and `cinematics_out/*` are in both presets'
`exclude_filter`.

## Pieces

| | |
|---|---|
| `scenes/cinematics/cinematic.tscn` | Inherits `procedural_base` (not level1). TitleIntro `play_intro=false`, Tutorial `enabled=false`, RunController dev keys off, plus a `CinematicDirector` |
| `CinematicSet` (`resources/cinematics/sets/`) | Generation params + seed + ecosystem, terrain overrides (`ground_cells`: cell → altitude, forced flat ground), then dressing: `clear_rects`, `placements` (cell → kind, spawned mature), `mature_rects` |
| `CinematicShot` (`resources/cinematics/shots/`) | Set, locale, `pixel_scale` (all shots 8: a 240×135 close-up at 1080p), frozen `time_of_day`, season look, rain, `wind`, visitors, `ladders` (foot → top, standing from frame 0), start cell/facing, beats, `clear_walk_route`, one scripted `animal` with its own `animal_beats`, crossfade length, `rng_seed` |
| `CinematicBeat` | `WALK_TO cell`, `WAIT seconds`, `FACE facing`, `INSPECT cell`, `OPEN_JOURNAL species`, `CLOSE_JOURNAL`, `SNAPSHOT`; `seconds` on any non-WAIT beat is a hold after it. `flee` on an animal's WALK_TO = its flee speed |
| `CinematicDirector` | Configures ProceduralWorld/VisitorSpawner/locale/scale in `_enter_tree` (before any sibling `_ready`), stages the world after `generation_finished`, runs beats, prints frame marks |
| `scripts/tools/render_cinematic.py` | Movie Maker render → trim → loop crossfade → MP4 |

Engine hooks added for this, all inert in the game: `ProceduralWorld.grid_generated(grid)`
(terrain overrides, before painting), `ProceduralWorld.objects_planned(grid, spawn_ctx)`
(the dressing writes `object_kind` / `spawn_ctx["mature"]` before the first spawn step),
`GridWalker.face()`, `Player.teleport()`, `DisplayManager.force_scale()`.

## Workflow

```bash
# 1. Find cells. Whole mountain, labels every 4 cells:
... --resolution 1920x1080 --scene res://scenes/cinematics/cinematic.tscn -- --scout --shot=res://resources/cinematics/shots/day_frailejon.tres
# Framed on a cell rect, labels with altitude (a10) to keep a walk on one terrace;
# every 2 cells, every cell when the rect is <= 100 cells. Always rendered at midday:
... --resolution 1920x1080 --scene res://scenes/cinematics/cinematic.tscn -- --scout=12,18,24,32
#    -> cinematics_out/<shot>_scout.png  (start ring white, walk targets gold, inspect red,
#       placements green, ladders blue line foot -> top)

# 2. Preview in a window; replays forever (add --once to quit after one pass):
... --scene res://scenes/cinematics/cinematic.tscn -- --shot=res://resources/cinematics/shots/lake_night.tres

# 3. Render:
uv run scripts/tools/render_cinematic.py day_frailejon            # -> cinematics_out/day_frailejon.mp4 (silent)
uv run scripts/tools/render_cinematic.py day_frailejon --audio    # with footsteps / voice
uv run scripts/tools/render_cinematic.py grass_midday --fps 60 --keep-frames
uv run scripts/tools/render_cinematic.py day_frailejon --encode-only   # re-encode kept frames
uv run scripts/tools/render_cinematic.py journal_still_en --still  # one pass, SNAPSHOT beats -> PNGs
```

Cell axes: x runs down-right (SE), y down-left (SW). Facing: 0 SW, 1 SE, 2 NE, 3 NW.

Day shot (14.0 s): the a18 highland plateau (peat, moss, dry tussocks, below
the summit lake). From (24,12) walk NE, turn NW and identify the planted
frailejón at (23,8) (toast, flash), walk a loop home over
(26,8)/(26,10)/(24,10). No journal. At 8× the plateau's north-east side is
close to the map edge; the edge check below is what keeps it off screen.
Morning (`time_of_day 0.34`: shadow length ≈ −19 px at opacity ≈ 0.44, against
≈ −3 at noon) with `rain = 0.6`.
Grass shot (`grass_midday`): from the a6 riverside terrace, climb the ladder
(22,25) → (21,25) to a10, walk the edge by the waterfall to (22,21), come back
down and home. `time_of_day 0.48`. (Was `night_walk` at 0.92; swapped with the lake.)
Rabbit variant (`grass_midday_rabbit`, 18.9 s): the same player timeline with a
scripted conejo on the a10 terrace. It waits at (19,29) on the ledge above the
start, follows the player as far as (21,26), and bolts back when they turn round.
Its brain is off: at midday a wild one would be in its burrow. From (22,28) and
from (22,21) the view only shares the terrace's edge cells, so it stays on those.
The portfolio's grass clip is this file started at frame 377.
Lake shot (`lake_night`, set `summit_lake.tres`): the player stays on the a26
rim the whole shot. From (12,15), which is the top of a ladder from (12,16)
below (standing, never climbed), walk 7 steps along the rim to (15,11), turn
NW to the lake for 2 s, walk back. `time_of_day 0.92` (lantern), `wind = 1.6`.
`lake_night_portrait` is the same shot at `pixel_scale = 4` for the phone notice
(`docs/phone/`): 180×270 of world, 0 frames off the map. To rebuild its loop:

```bash
uv run scripts/tools/render_cinematic.py lake_night_portrait --resolution 720x1080 --fps 20
ffmpeg -i cinematics_out/lake_night_portrait.mp4 -an -c:v libx264 -preset veryslow -crf 28 -pix_fmt yuv420p -movflags +faststart docs/phone/lake.mp4
ffmpeg -i docs/phone/lake.mp4 -frames:v 1 -q:v 5 docs/phone/lake.jpg
```

The rim was not walkable as generated: its a26 cells touch only diagonally
(movement is 4-connected), so every rim stretch was an island of 1–2 cells.
`ground_cells` turns three lake-edge cells, (12,14), (14,13) and (14,10), into
a26 ground before painting, which joins (12,15) → (12,14) → (13,14) → (14,14)
→ (14,13) → (15,13) … (15,10) → (14,10) → (14,9). It reruns
`TerrainGenerator._assign_shore_masks` so the water beside them draws a shore.

A ladder reads as blocked when a taller cell stands SE or SW of its foot (in
front of it): the first one, (15,9) → (14,9), had the a26 rim cell (15,10)
directly in front. (12,16) under (12,15) has only a20 ground in front, but it
was ROCK biome, which paints the unwalkable scree tile, so `Ladder.validate`
refused it (NOT_WALKABLE_ORIGIN). `ground_cells` now never takes ROCK: a forced
cell copies a non-ROCK same-altitude neighbour's biome, else DIRT; (12,16) is
forced to a20 for the ladder foot.

**Map-edge check.** Every frame of a shot the director tests the view's four
corners and four edge midpoints against the painted columns (a point is covered
when some cell's column, top at `visual_top`, walls down to 0, projects onto
it) and prints `CinematicDirector: edge check, N frames off the map.` with a
warning when N > 0. MEASURED: the rainy shot's old loop (y 6–10) gave 215 frames,
the moved one (y 8–12, shifted by (−2, +2)) 0.

Journal stills (`journal_still_en` / `journal_still_es`, `--still`): the
bitácora open on frailejón | piojo over the a10 frailejón terrace at midday,
4× (the game's own scale, so the book fits as it does in play). `known_species`
identifies both through `SpeciesCodex.discover` at staging (no toast, no flash);
the spread order is the journal's authored `bitacora_species` order, which puts
frailejón first. A `SNAPSHOT` beat writes `cinematics_out/<name>[_<species>].png`
after `frame_post_draw`. The field note rotates per showing, so it is not the
one `preview_bitacora.gd` prints.

`CinematicSet` refuses a plant placement on SNOW (warning, skipped): every
species' `density_by_biome` for SNOW is 0, so the game never grows anything
there and a set shouldn't either. The lake set lost four rim placements to it.

Each shot names its own `CinematicSet`, so a new place gets its own dressing
file. `wind` (0–2, −1 = profile) is written straight to every
`DayNightSceneController.wind_materials` entry; it holds because the controller
only rewrites `wind_intensity` when the clock moves. The director also sets
`RegrowthManager.player_trample_fraction = 0`, since worn grass is a tile swap
that would differ between a loop's first and last frame.

**Ladders** are built after spawning from the `LadderBlueprint` the player's own
placement uses, unpaid and without the spawn flash. Routes are planned before they exist by lending the pathfinder the
ladder's traversal edge for the planning pass only.

**Walk routes are kept clear of vegetation** (`CinematicShot.clear_walk_route`,
on by default): a plant on the player's cell shares its sort position and the
depth fights. At `objects_planned` the director runs `find_path` for every
WALK_TO leg on the graph ProceduralWorld has already rebuilt, then empties
those cells of plants and rocks. A placement on the route is removed with a
warning. After spawning it checks no route cell has an occupant and that the
legs still route the same way (`CinematicDirector: route N cells, 0 with
occupants`). It holds because rocks aren't occupants yet at plan time and
plants only add walk cost, so emptied cells only get cheaper.
A locale variant is a duplicated shot `.tres` with `locale = "es_CO"` and a new `name`.

## Findings (MEASURED)

- **Frame size comes from `override.cfg`.** `project.godot`'s `window_width_override=1440` beats `--resolution`, and Movie Maker fixes the frame size at startup, so a script cannot change it. The render script writes `override.cfg` for one render and deletes it in a `finally`; it refuses to run if one already exists. Gitignored.
- **N follows the monitor unless pinned.** On a 2560×1440 screen a 1920×1080 window got 5× (384×216 of world). `DisplayManager.force_scale(shot.pixel_scale)` pins it; the scout pins 1.
- **Written frame index == `Engine.get_process_frames()`.** End mark 356 with 357 frames written. The render script trims on the marks directly.
- **The follow camera must be still at both marks.** One `reset_smoothing()` right after `place_at` runs against a stale transform and the view eases for ~7 frames; the last step home also leaves it trailing. A crossfade over a moving view ghosts the whole frame. The director teleports twice and waits for the camera's screen centre to stay within 0.05 px for 3 frames (cap 5 s) before `start` and before `loop`.
- **What the seam still differs by is shader phase only.** Seam vs opening frame: 21.6 dB RGB PSNR; two opening frames 1 s apart: 22.0 dB; consecutive frames: 37.5 dB. Shifting one by 4 px changes nothing, so the camera is aligned. The differing pixels are grass sway and water, which are not periodic in `world_time`, hence the crossfade (`crossfade_seconds`, 0 = hard cut).
- **The open journal pauses the tree, and the toast tween with it.** Opening the book within 2.85 s of an inspect left the toast to come back after the book closed; a shot that opens the book after INSPECT should hold 3.2 s first. The director and its timers run `PROCESS_MODE_ALWAYS`.
- **Shadows on high ground were being culled (a game bug, fixed in `ShadowCull`).** A shadow's node stays at the altitude-0 position and `shadow_oval.gdshader` lifts the quad by `visual_y_offset` (−8 px per half-step), so Godot culled it by a rect `alt × 8` px below the drawn shadow. On the a18 plateau at 8×, toggling all 167 shadows changed 448 sampled pixels; with `RenderingServer.canvas_item_set_custom_rect` covering the lift, 22,264 at 0.64 and 9,944 at 0.45. Plants and rocks get a rect at their fixed lift, walkers one spanning 0 to 40 half-steps. Also affected the game at 4× whenever a high-terrace shadow was in the upper part of the view.
- **The follow camera is faster in renders.** The player camera's `position_smoothing_speed` is 1.0 in `player.tscn`, which trails a walk by about a second; shots set `camera_follow_speed` (default 4.0) on it. At 4 the player stays within a few texels of frame centre mid-walk (ladder included), and the loop-point settle is shorter, so both shots lost ~2 s.
- **The clock is frozen with `TimeManager.time_scale = 0`, not `paused`.** `DayNightSceneController._process` returns early while TimeManager is paused, so `set_rain_override` never lands and the boot weather roll stays: the night shot rendered with rain at `rain = 0`.
- **Locale goes through `TranslationServer`**, not `LocaleManager.set_locale`, which writes the player's saved language. Setting it in `_enter_tree` alone is overwritten by the default locale later in boot (the first `journal_still_es.png` was byte-identical in size to the English one and was English); the director sets it again at staging.
- **`CoordinatorVoice.say` logs `Condition "active" is true` (`AudioStreamGenerator.clear_buffer`)** on the inspect line. It comes from the voice code, not the director. Renders are silent by default now; with `--audio` the track exists (max −12.4 dB) but whether the line is audible in it is UNVERIFIED.

## Limits

- Terrain is procedural apart from `ground_cells`, which only forces single cells to flat ground (no slopes, no cliffs, no water). Larger shape changes need a different seed.
- The bitácora's right page is blank while one species is identified (OPEN_JOURNAL is still a beat, no shot uses it now).
- Visitors are off by default: their spawns are not periodic, so a shot with them will not loop.
- Strudel music is web-only and is not in the render.
