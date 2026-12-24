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

`AnimalData` (`resources/fauna/*.tres`), the flora painter's shape:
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
1 is the researched abundance and what ships (it was 5 for a playtest on
2026-12-23 and 24). MEASURED at 5× (desktop): 20–23 rabbits, 30–36 µs per frame.
`report_fauna` and GUT plan at 1.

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

`AnimalData.activity(hour, dry, rain)` is the fraction of the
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

### Appearing and disappearing: `AnimalData.appearance`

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

`CameraTrap` (`scripts/objects/camera_trap.gd`), a one-cell structure: 30 tokens to
unlock, like the fence, and 1 to place. (It was owned from the start on 2026-12-23 and
24, for playtests; `starts_unlocked` in `resources/structures/camera_trap.tres` brings
that back.) It polls `FaunaSpawner.live()` every 0.25 s and
photographs an animal that is out, within 5 tiles in a straight line (`covers`) and 4 half-steps
of altitude, in any direction; the drawn facing is cosmetic. One picture per
visit, 15 s between pictures, 12 on the card (the oldest is dropped). Range,
rest, card size and price are **design values**. It does not block its cell, so
it needs no traversal validation, and removing it discards its pictures.

Right-clicking the trap's tile outlines the ground it watches, for as long as the menu is
open. The cells are `CameraTrap.area_cells()`, the same rule that trips it (`covers`), so
ground too far above or below is left out. `CellOutline` draws a white line along the tile
edges, tilted on ramps and with an upright at a terrace step, fading over 4 px on both
sides, the whole at 60% opacity (`_STRENGTH`; 50% nearly vanished on dry grass at noon). It
bakes the line into one texture. Any `WorldOccupant` that returns `area_cells()` gets one.
A smooth circle draped over the terrain was tried and dropped: it filled the
cliff faces it ran along with white.

`CameraTrapViewer` pauses the tree. **New pictures come first**, one after another on a
monitor (`Screen.png`), and each has to be annotated before it has a polaroid; with nothing
new the monitor never comes up and the card opens on its polaroids. So "new" is
`found == false`, and a picture left alone (left/right skips it, Esc goes to the polaroids)
is back on the monitor the next time and keeps the trap's gold mark up.

Annotating is dragging a box round the animal, scored by intersection over union with
`TrapPhotoData.subject` (`match_of`). It has to reach `ENOUGH` = 0.25, a design choice:
twice the animal's width and height, or half, still counts. Right place but poor fit says
"almost", wrong place "not there", and neither costs anything. A click without a drag is
ignored. The box is lit in the green of the glass throughout: an opaque `P17` line with the same green
added over it and, fading, beside it (`BoxGlow`), which is how it gets brighter than any green
in the palette without a new colour. A right one snaps to the animal and lights up inside
once, its name shows for `REVEAL_TIME`, and the
polaroid prints from behind the casing into the fan (`PolaroidFan.print_card`; the monitor
has a higher `z_index`, which is all that hides it): out of the slot as blank film that
develops on the way, picked up before it has quite stopped, carried over the others with its
shadow falling away from it, and put down. A flash, an outline running out and a knock to its
neighbours on landing were tried and dropped as too much. Position, tilt and size are one function of time (`_print_step`), and a test
holds it to no jerk and no standstill. It takes 2.1 s; a click on the monitor during it brings
the next new picture at once. The first find of a species then opens
its page (`FieldJournal.present`), which closes the viewer; pictures still new wait on the card.

The photograph fills the glass. The glass is narrower than 16:9, so 15 px on either side are
behind the casing: keep `subject` inside `VISIBLE` (tested). Fitting the whole picture left a
dark band above and below, which looked worse; the large polaroid shows it whole. `trap_screen.gdshader` makes the art's pure black the glass, so
the art is the mask, and adds a green glow (`Palette.P17`): `middle` over the whole picture,
rising to `strength` at the rim. It is added light, so it shows on dark night frames and hardly
on a bright daytime one.
`scanline` darkens every other row of art texels by 10%; the lines are whole texels at any
window size (MEASURED: 4 px at 1080p, 2 px at 720p, no uneven ones) and do not move. What
moves is `grain`, one speck per texel redrawn 12 times a second, and `drift`, a brighter row
with a fading trail that crosses the glass in about 3 s, on two clocks of 7 and 11 s and with a
random brightness, so many passes are next to invisible. MEASURED at 1080p: grain within
±9 of 255, the line at most +19 on its row, the whole picture's brightness steady to 0.6.
The shader uses `TIME`, unlike the world's: the viewer is open while the world is paused.
A repaint that moves the black needs new `GLASS` / `MONITOR` rects; a test compares them. Over
the glass the pointer is hidden and a pixel reticle follows it. The monitor stands in the
middle of what the fan leaves free.

The polaroids fan down the right side of the screen over the undimmed world (`PolaroidFan`).
The one the mouse or the arrow keys are on comes out in front, upright and on whole pixels;
the others slide along the rim to make room. The mouse's height picks it, against resting
places that never move: asking which card is under the mouse flickers, because the cards move
with the answer. The papers are one flat colour, so each card has a dark edge.

`Polaroid` is one node at any size. As a card it is square and cuts the picture to its full
height, slid sideways to the animal (`crop_of`); cropping to the middle left the rabbit off
three of seven cards. Picking a card grows that same polaroid to the middle of the screen,
and the crop follows its shape, so the picture is uncovered, not stretched, until all of it
shows. Clicking the animal there opens its page; anywhere else, or
Esc, puts it back. Space closes everything.

The fan fits the 384x216 view of a 1080p window on a 1440p monitor, the monitor does not; a
view that does not fit is scaled down like `FieldJournal.fit_to`. The photographs import with
mipmaps, because a card shows them at a fraction of their size. The large polaroid's picture is
256x144, 80% of what it was (user's choice, 2026-12-24); the monitor is now the largest view.

The glow is additive and **unshaded**, because `CanvasModulate` is the night
tint and would dim it at the hours the animals are out. MEASURED with
`preview_camera_trap.gd` (desktop): crop luma +0.10 at noon, +0.07 at 01:00, over
a glow of 168x96 (the identified plant's stays 112x64).
Not yet looked at in a browser; `CanvasItemMaterial` is in the stripped engine.

### The photographs

`AnimalData.trap_photos`, real camera-trap frames under a licence that
allows redistribution; a species with none does not trip the trap. The conejo has
seven, three by night and four by day. `CameraTrap.photo_for` picks from the half of the
day it is (`TrapPhotoData.daylight`, 06:00 to 18:00), least shown first, so a trap tripped
at 01:00 never shows sunlight. A species with none for that half falls back on the rest.

- `conejo_trap_0`: iNaturalist observation 145843278 (CC BY), the only open camera-trap
  frame of *S. andinus* seen there (December 2026); the others are NC.
- `conejo_trap_1` to `_6`: CC0, Wildlife Insights project 2013434, Reserva Siete Montañas
  (Fundación Wild Colombia), two cameras at about 3,650 m (elevation model at the published
  coordinates). Tagged *S. brasiliensis*; that it is the Andean rabbit is **inferred** from
  the altitude. Not confirmed by a mammalogist. The site serves public images at 500 px
  wide only, so they are softer than `_0`; originals would have to come from the foundation.
- All 98 images of that project (puma, margay, opossum, mouse and birds too, CC0 as well)
  are in the untracked `_docs/wildlife-insights/`, for when those species exist.
- LILA's WCS set has 4,693 rabbit annotations, but every located one is in lowland
  Bolivia or Paraguay: the wrong animal.

Those cameras' burned-in clocks put 32 of 39 rabbit pictures between 06:00 and 18:00, in
visible daylight. The activity curves above have the conejo nearly absent then (0.05).
Two cameras, one of them at a burrow, on another mountain are not enough to retune it, but
they do not support "nocturnal" there.

To add one: a row in `assets/photos/fauna/sources.csv`, `bake_trap_photos.gd`, a
`TrapPhotoData` in the species' `.tres` with its `PhotoCredit`, `daylight` and `subject` around
the animal, the `[params]` of an existing `.import`, and a line in `THIRD-PARTY-NOTICES.md`. A test
holds each one to the size and quality in [web-engine](web-engine.md#photographs).

## The journal page

An animal has a bitácora page after the plants (`AnimalRegistry.ALL`, `SpeciesPage.of_animal`):

- **Poses** are `AnimalData.page_frames` cut from the baked sheet; a test holds that sheet to the scene's.
- **Facts** (`AnimalFacts`) are length, altitude, when it is out (from the activity
  curves), rain and mountains. The rain line prints only at a multiplier of 0.5 or
  less, so the default 0.75, an assumption, is never stated as a fact.
- **One polaroid: the first picture of it the player annotated** (`SpeciesPage.pictures`),
  cut square round the animal (`JournalSpeciesPlate.printed_part`). `SpeciesCodex.keep_picture`
  keeps every annotated picture for the run, so it outlives the trap and the 12 its card holds.
  `species.field` (`conejo_field` in `sources.csv`) is only the fallback for a page with none.
- **Two field notes**, under the facts and under the polaroid, where a plant has its sheet.
- **Under the mouse** (`JournalPagePolaroid`) the polaroid lifts off its tape and up to two
  more look out from behind. The rect that answers the mouse stays still, or an edge leaving
  the pointer would flicker.
- **A click deals the pictures out** (`JournalAlbum`): the same `PolaroidFan` as the trap's,
  as a hand of cards (`Shape.HAND`), from where the polaroid was, oldest on the left. Picking
  one grows it (`PolaroidLarge`, shared with the trap's viewer). Esc or a click beside goes one
  step back, Space closes the book. A single picture skips the hand. `preview_journal_album.gd`
  plays it with 1, 5 and 45 and compares the page before and after, pixel by pixel.

Photographers are not named on the pictures but on the pause menu's credits page
([ui](ui.md)).

- The conejo's notes are from `design/fauna_common12.md` ([MAM 114-115], [AVE 54]).
  The photograph's record says *S. andinus*, the page *S. apollinaris*: the split is contested.
