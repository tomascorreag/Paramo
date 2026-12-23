# Fauna

`...` = `$G --path .` (`$G`: [README](README.md))

One species so far: the conejo de páramo. Presentation only: animals trample
nothing, eat nothing and are not in the balance simulator, so no fauna change
can move a balance number. Research is in `design/fauna.md` (three mountains)
and `design/fauna_common12.md` (Chingaza, deep).

## Sprite sheets that move: root motion

The conejo was animated **travelling**: each hop lands 8 px further on, so a
sheet looped in place would snap back every cycle. The usual answers in 2D:

- **Draw in place, move in code** at a speed tuned to match (most walk cycles,
  the visitor sheets). Fine for walking; a hop's speed is not constant, so a
  constant-speed root slides under the crouch and lags the leap.
- **Root motion**: draw it travelling, extract the travel per frame, play the
  art around a fixed root and move the root by the extracted numbers. Fighting
  games ship per-frame movement tables; Spine/DragonBones use a root bone; in
  Aseprite people mark the root with a pivot slice or a one-pixel marker layer.

We do the second, automatically. `bake_motion_sheet.gd` reads a JSON spec
beside the sheet (`conejo.motion.json`) and writes a trimmed atlas plus a
`MotionSheet` .tres:

```bash
... --headless --script res://scripts/tools/bake_motion_sheet.gd -- --spec res://assets/sprites/fauna/conejo.motion.json
... --headless --import
```

- **Travel per cycle** is measured, not guessed: with `"closure": true` the last
  listed frame is the first frame landed one cycle on, and the tool finds the
  translation that makes them pixel-identical. Conejo: (±8, ±4) for all four
  hops, exact. A cycle that does not close is a hard failure.
- **Travel per frame** is the trimmed ink's centre along the travel axis,
  clamped to [0, 1], never backwards, snapped to the travel's own pixel lattice
  (8,4 moves in 2,1 steps). Conejo SE: 0, 0, 0, 4, 6, 8 px of x. Override with
  `root_fractions` if a hop reads wrong. **The art cannot drift whatever this
  says**: a frame is drawn at root + offset and offset was computed as art −
  pivot − root, so only the shadow, the y-sort and the logical position move
  with the guess. The tool rebuilds every source frame from the bake and exits 1
  on one differing pixel.
- **Trim + pack**: 1024×32 → 64×49 (9.6% of the texels), 28 frames, 26 unique
  rects (identical frames share). The quad drawn per rabbit is its ink (~9×9),
  not a 32×32 cell.
- `pivot` is the ground point inside a source cell ((16, 18) for the conejo:
  the bottom foot row). It lines the art up with the tile exactly as the
  visitor sheets' (0, −15) offset does.

### Runtime: `MotionSheetWalker`

A `GridWalker` that draws from a `MotionSheet` (Sprite2D in region mode: a frame
change writes `region_rect` + `offset`, ~12 times a second) and moves by root
motion. GridWalker still owns the step (cell, altitude lerp, y-sort snap,
shadow); two hooks hand it over:

- `_next_step_t`: the step's progress is the root's travel since the step began
  ÷ the step's screen length. The airborne frames move the shadow along the
  ground; the crouch holds it.
- `_step_done`: the step ends on **frame count** (whole cycles), not distance.
  A hop's last frame already sits at full travel (landed, crouching); ending on
  distance cut that frame and started the next step mid-cycle. Caught by
  `test_motion_sheet.gd`, which compares every drawn frame's position and rect
  to the artist's.
- A cell must be a whole number of cycles (conejo: two hops of (8, 4) per (16, 8)
  cell). Asserted per facing against a real isometric layer.
- Ladders stay time-driven (their L-shaped path is not the art's line); animals
  refuse ladder paths anyway.
- Idle shows `idle_<facing>` (falls back to the move's first frame). The NE and
  NW standing poses differ from their hops' first frames by **one foot pixel**
  each, which is why idles are baked separately. Possibly unintended in the art.

**Visitors/player** could use the same bake for the trim alone (in-place, no
closure). Not migrated: their recolour shader reads an index sheet, so the
bake would have to pack the art and index sheets into identical rects.

### Cost (MEASURED, desktop, preview_fauna)

`FaunaSpawner.tick` over a live herd, 600 frames including wanders (A* +
bounded Dijkstra): 8.6–12.9 µs per frame for 4 rabbits, 2–3 µs each. Two
canvas items per animal (sprite, shadow). An animal in its burrow costs one
comparison: 3.5 µs per frame for 4 hidden rabbits, all of it the spawner
reading the clock, season and rain. Not yet measured on web.

## Placement

`AnimalSpeciesData` (`resources/fauna/*.tres`), the flora painter's shape:
`suitability = biome weight × altitude term × shelter term`, the altitude term
identical to `ObjectPainter._altitude_term` (plateau, σ 3 shoulders). Whether a
species is on a mountain is `EcosystemProfile.fauna_scale` (missing = absent).

Count = Σ suitability / 100 × `per_100_suitable_cells` × fauna_scale, rounded
stochastically, capped by `max_per_map`. Homes drawn ∝ suitability,
`min_home_spacing` apart. `FaunaSpawner` plans on `ProceduralWorld.objects_planned`
(the scatter's object kinds exist, so cover can be read) and spawns on
`generation_finished`, on its own rng stream (seed ^ `SEED_XOR_FAUNA`): drawing
from the object stream would reshuffle every plant.

`FaunaSpawner.abundance_scale` multiplies the count and the cap, for testing;
1 is the researched abundance. **It is 5 in `gameplay_base.tscn` since
2026-12-23, for a playtest: put it back to 1 before shipping.** MEASURED at 5×
(desktop): 20–23 rabbits, 30–36 µs per frame. `report_fauna` and GUT plan at 1.

### Conejo numbers and where they come from

| Field | Value | Source |
|---|---|---|
| present | all three mountains | fauna.md: Ch likely (the Chingaza mammal guide confirms it), Gu yes, Ne yes |
| altitude_band | h ≤ 21 | fauna.md: 2000–3800 m |
| biome_weight | grass 1.0, dirt 0.3 | habitat P (pajonal) F (frailejonal); dirt 0.3 is a **design guess** for runways and roads ("sometimes on the roads at night", MAM 114) |
| shelter | Espeletia within 2 cells, ×1.5 | habitat F; the bonus size is a design guess |
| per_100_suitable_cells | 0.6 | **design number**. No density exists for the genus in the páramo; tier "frequent", 4% of mammal observer-days (fauna_common12 table) |
| flee_distance | 3 cells | design |

`report_fauna.gd` (12 seeds, level1): 4–5 rabbits per map on every mountain
(expected 4.7–4.8), 80% on grass, ~30% in frailejón cover, altitude 0–20. At
1.5/100 every map hit the cap of 8, i.e. the cap was the abundance; check the
expected column stays under `max_per_map` after any retune.

```bash
... --headless --script res://scripts/tools/report_fauna.gd -- --seeds 12
... --script res://scripts/tools/preview_fauna.gd -- --out res://preview_out/fauna
```

## Activity: hour, season, rain

`AnimalSpeciesData.activity(hour, dry, rain)` is the fraction of the
population that wants to be out. Hour keyframes (`activity_dry`,
`activity_wet`; linear, wrapping midnight) times a rain multiplier
(`rain_activity_scale` at full intensity, linear from 1). Keyframes rather
than a `Curve` because they are written from papers that give hours, and a
Curve's per-point tangents are easy to leave non-linear in the inspector.

Each animal draws a threshold in [0, 1) at spawn and is out while activity
exceeds it, so the fraction out IS the activity value and each individual
keeps a stable temperament instead of re-rolling every frame. Out → in needs
activity to fall 0.05 below the threshold (hysteresis), so live rain noise
cannot bob it in and out. `FaunaSpawner.environment()` reads `TimeManager`,
`SeasonManager.current_profile().is_dry` and the day/night controller's rain
by node path, computed once per species per frame.

### Appearing and disappearing: `AnimalSpeciesData.appearance`

Out of the camera's view every animal simply appears and vanishes. The view is
`FaunaSpawner.view_rect()`: the viewport's canvas transform, not a camera node,
grown by 32 px; cells are tested with the altitude lift. In view it depends on
the species:

- **`FADE`** (default; the conejo): small animals. Going in, it walks home and
  fades out there over 0.5 s, or fades where it stands if there is no way home.
  Coming out, it fades in at home, but not while the player is within
  `flee_distance` of it. A fade out can turn back.
- **`OFF_SCREEN`**: large animals, whose fade would read as a glitch. Going in,
  it walks home if home is out of view, else to the cheapest-to-reach
  out-of-view cell within walk cost 14, and vanishes on leaving the frame.
  Nothing in reach: it stays out and retries every 2 s. Coming out, it waits
  until home is out of view, so the fraction out lags the curve near a burrow.
  No species uses it yet.

While heading in, an animal ignores the player; a flight already under way
finishes first. The fade is `modulate.a` on the animal and `shadow_color.a` on
its shadow: the shadow is a sibling, and `DayNightSceneController` owns its
`visible` and `shadow_opacity`.

Check: `preview_fauna` aims the view at the keenest animal's home through a
24-hour sweep and exits 1 if one pops in view (an `OFF_SCREEN` animal coming or
going at all, a `FADE` one jumping in opacity). Conejo, level1, two maps at 5×
abundance: 14 of 73 comings and goings in view, 0 pops. The `OFF_SCREEN` rules
are held by `test_fauna.gd` on a synthetic view.

### Conejo values

Source: Viteri-Basso & Zug 2026, *Avances en Ciencias e Ingenierías* 18(2)
e4063, doi:10.18272/aci.4063. Camera traps, *S. andinus*, Puembo (Quito
valley), 176 events in 304 trap-nights, at least 4 individuals. Periurban
ravine at ~2400 m, not páramo: the closest primary data found for this
species; none exist for Colombian páramo populations.

| Fact (paper) | Key in `conejo.tres` |
|---|---|
| Main activity 18:00–06:00 | ~0.05 from 07:00 to 17:00 in both seasons |
| Dry season peak 02:00–04:00 | `activity_dry` 1.0 at 02–04 |
| Rainy season peak 18:00–20:00, "decreasing its overall night activity" | `activity_wet` 1.0 at 19, 0.45 after midnight |
| Small peak 19:00, dip 20–21 (all data) | dry 0.6 at 19, 0.45 at 20:30 |

The keyframe values between those facts are a **design reading** of the
paper's figure 2, not numbers from it.

**Rain.** The default `rain_activity_scale` for every species is 0.75, a mild
design assumption that animals shelter from rain; set it per species where
there is evidence. The conejo's is 0.3 (dislikes rain): Payne & Provost
(*Proc. SE Assoc. Game & Fish Comm.*, S. Carolina, *S. floridanus* roadside
counts, https://seafwa.org/sites/default/files/journal-articles/PAYNE-173.pdf)
dropped 13 of 73 count periods "since rain, which drastically reduced
activity, was encountered", and saw one rabbit in rain in the whole study.
The direction is sourced; 0.3 is a **design value**. Caveats: another
species and climate, and a roadside count confounds activity with how well
observers see in rain. Johnson & Hendrickson 1958 (Mearns cottontail,
winter trapping) found no precipitation effect on trap success, so the
evidence is not unanimous.

The tests hold the curves to the paper's three claims (nocturnal both
seasons, dry peak late, wet peak early and lower overnight), not to the
keyframe values. Run in level1 (wet season, no rain, 4 rabbits),
`preview_fauna` counted out by hour: 3–4 from 17:00 to 05:00, 0 from 06:00
to 16:00.

### Not modelled

- Diet (leaves, twigs, bark), the páramo eagle as predator, salt.
- Burrows are the home cell, not a drawn burrow; going in is a fade.
- The game's seasons are wet/dry alternating, not Quito's calendar, so the
  paper's seasons map onto `SeasonProfile.is_dry` directly.
- No journal/bitácora entry, no inspect.

## Camera trap

`CameraTrap` (`scripts/objects/camera_trap.gd`), a one-cell structure: owned
from the start (`UnlockState.starts_unlocked`, set in `gameplay_base.tscn` since
2026-12-23; drop it there and it costs 30 tokens to unlock), 1 token to place.
The FTUE's planting step ignores a trap placed meanwhile. It polls `FaunaSpawner.live()` every 0.25 s and
photographs an animal that is out, within 3 cells (Chebyshev) and 4 half-steps
of altitude, in any direction; the drawn facing is cosmetic. One picture per
visit, 15 s between pictures, 12 on the card (the oldest is dropped). Range,
rest, card size and price are **design values**. It does not block its cell, so
it needs no traversal validation, and removing it discards its pictures.

`CameraTrapViewer` pauses the tree. Showing a picture marks it seen, and it
opens on the oldest new one. It scales itself like `FieldJournal.fit_to`: a
1080p window on a 1440p monitor has a 384x216 view, shorter than its panel.

The glow is additive and **unshaded**, because `CanvasModulate` is the night
tint and would dim it at the hours the animals are out. MEASURED with
`preview_camera_trap.gd` (desktop): crop luma +0.08 at noon, +0.06 at 01:00.
Not yet looked at in a browser; `CanvasItemMaterial` is in the stripped engine.

### The photographs

`AnimalSpeciesData.trap_photos`, real camera-trap frames under a licence that
allows redistribution; a species with none does not trip the trap. The conejo
has **one**, so every picture of it is the same frame: searching iNaturalist
(December 2026) turned up one openly licensed (CC BY) camera-trap frame of
*S. andinus*, observation 145843278. The others there are CC BY-NC-SA. LILA's
WCS set has 4,693 rabbit annotations, but every located one is in lowland
Bolivia or Paraguay (*S. brasiliensis*): the wrong animal. To add one: a row in
`assets/photos/fauna/sources.csv`, `bake_trap_photos.gd`, a `TrapPhotoData` in
the species' `.tres` with its credit, and a line in `THIRD-PARTY-NOTICES.md`.
