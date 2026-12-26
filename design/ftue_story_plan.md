# FTUE story plan: the aunt, the camera, the bear

Status: draft plan, 2026-12-16. Nothing here is built. Direction items are proposals until the open questions at the end are answered; anything about how an engine system behaves is marked SPIKE-GATED.

## The pitch, as given

1. A teenager is sent to live with his aunt on the mountain.
2. She has to run an educational program she doesn't care about, hands him her old camera and sends him out to register a couple of flora species in the bitácora.
3. He comes back; she is angry he was gone, and sends him up-river: something upstream is contaminating the water.
4. Upstream he finds an Andean bear carcass left by a hunter.
5. That opens the storyline: raise money for camera traps, to catch hunters and to discover fauna.

## Decisions (2026-12-16)

1. The aunt is the coordinator; the teen inherits the role over the arc.
2. The hunter thread is not a villain hunt. The first person the traps catch is a neighbour, and arc 2 is about working with him, not against him (see "Arc 2" below).
3. Single-run arc (option A). Narrative-driven as a **story spine on procedural maps**: every beat is a system event with a character attached, placed procedurally (see "Narrative-driven" below).
4. Fire leaves the FTUE and becomes a later, higher-level threat. The run opens in a wet season and fire comes later (see "Fire, moved later").

## What it changes in the current design

Four conflicts with what is written down; the decisions above settle each. Kept for the reasoning.

**1. Whose perspective the rules encode.** The GDD (Procedural Rhetoric, "Be honest about whose perspective the rules encode") fixes the player as an institutional NGO field coordinator, and `NARRATIVE_*` copy and `CoordinatorVoice` are written in that voice. A teen outsider is a different perspective.
- Pros: an outsider who knows nothing is the most natural FTUE frame there is; the player's ignorance and the character's match. Discovery-gates-the-shop already says "you don't know this place yet".
- Cons: the coordinator framing is what justifies the shop, tokens and building. A teen buying fences needs a reason.
- Proposal: the aunt is the coordinator (or the park's local contact). The teen does the fieldwork she won't. Over the arc he takes over her role, so the systems' institutional frame survives and the teen is the way in.

**2. "Catch the hunters" against the thesis.** Two GDD lines push against it: "Give surveillance and evidence a procedural cost" and "Fortress conservation is self-defeating". A camera-trap network that frictionlessly finds villains is the drone-patrol example the GDD calls out by name. The project's own sources add the material for a better version: Chingaza bears "take cattle and carrion in the wet season" and "bears take calves" (`design/fauna.md`, citing the PNN Chingaza management plan [M1]). Retaliatory killing by ranchers is the likely reading of a bear shot and left; that inference is mine, not from a source read here (UNVERIFIED until a source on Andean bear conflict killings in Chingaza is opened).
- Proposal: the "hunter" is a neighbour who lost a calf. The traps find him, and also find what the bear actually did. Reporting him costs community support; not reporting him leaves the next bear exposed. The traps are a tradeoff tool, not a win button. This is the GDD's "desperate, not enemies" category applied to a mammal.

**3. Run structure.** The FTUE runs every run (skip button), the map is procedural per run, and nothing persists between runs. A storyline that continues after the carcass (fundraising, traps, catching someone) is a campaign, and the game has no campaign layer.
- Option A: the whole arc lives inside one run (24 game days). Traps bought with tokens mid-run, the hunter thread resolves by the last season. No meta-progression needed.
- Option B: the FTUE is run 1 of a campaign; later runs continue the story. Needs save state, persistent unlocks, and a reason the mountain is a new one each run.
- Recommendation (mine): A. It fits the one-year run the sim and balance are built around, and B is a new game layer before Phase 2 exists.

**4. What the FTUE stops teaching.** The current FTUE teaches walk, identify, read, buy, plant, (ladder, disabled), fire. The pitch replaces buy/plant and the fire arc with a return trip and an investigation. Fire is the one way to lose the run that the FTUE currently shows (`dev-notes/ftue.md`, "The fire arc"). Dropping it means the first fire is met untaught.
- Proposal: keep planting and the fire, move them after the carcass beat (see the beat table). Or teach fire on the walk upriver, which is longer and off-screen anyway.

## Arc 2: the neighbour

Source for most of this is the Chingaza guardian interview (`dev-notes/interviews/lecciones-guardian-1.md`, Agua Somos, Aug 2026). It is one person's account: direction, not ecology.

- **Agreement, not education.** The interview's word for the fix is *gobernanza*: "acuerdos entre público, privado y comunidad. No 'ganarse a la gente', sino negociar" (line 29). A teen "educating" a rancher who knows exactly what took his calf is one-directional. The arc should end in an agreement where both sides give something, and that can fail.
- **The help is a fence.** The guardian accepts cattle if "muy cercado (que no sea desmedido)" (line 39): managed vs unmanaged, not cattle vs no cattle. The fence already exists as a structure. Fencing the neighbour's herd at night is a concrete, buildable term of the deal, and it resolves the open tension the interview flags (line 116): a fence breeds resentment or coexistence depending on who put it up and who is left outside.
- **Who the traps keep finding after him.** Hunting dogs, feral dogs, hunters (line 36). Feral dogs are "la versión que ni siquiera tiene un dueño a quien negociarle" (line 45): a hunting-pressure threat that keeps the traps useful after the neighbour is a partner, without making the next human a villain.
- **Traps pay for themselves through tourism.** Trap photos are used to show visitors the animals they won't see live (lines 31, 82). In-game: each fauna page a trap fills raises visitor `appeal`, so traps feed tokens back. That closes the "money for camera traps" loop in the rules, not only the story. It also costs something: the GDD's surveillance guideline still applies (dense traps should be felt by the community).
- **The teen as a local guide.** The guardian's complaint: SENA certification for guides "deja por fuera a los niños y jóvenes de las comunidades" (line 110). The teen is exactly that person. A later beat where he cannot guide visitors he knows more than the certified guide is the "decision with no good side" the interview offers as event material.

## Narrative-driven: story spine (decided 2026-12-16)

Leaning narrative-driven pulls against two things already decided:
- The GDD's thesis is procedural rhetoric: "if the prose were stripped and the player still arrived at the proposition through play, the argument is procedural." A story-led game argues through the story.
- Procedural maps per run, which the guardian interview validates ("37 páramos, todos diferentes", line 15). Authored beats want authored places.

Options:
- **Systems game with a story spine.** Every beat is a system event with a character attached, placed procedurally the way the tutorial fire is (the carcass, the calf, the first feral-dog photo). The run's systems decide when and where; the story decides who and why.
  - Pros: keeps the procedural argument, the sim and the per-run maps; the FTUE above already works this way.
  - Cons: beats can't be staged precisely; writing has to survive any map.
- **Story game on authored maps.** Fixed map per chapter, scripted beats, systems as verbs.
  - Pros: control over pacing, places that mean something, easier to write.
  - Cons: drops the procedural-map decision and most of what `balance_sim` and the XMILE model can tell us; the thesis moves into the prose.
- Recommendation (mine): the story spine. It is the version where the story and the rules make the same argument.

## Fire, moved later

State of the code (read 2026-12-16):
- The run **already opens wet**. `SeasonManager._load_default_cycle_if_empty` sets `[wet, dry, wet, dry, wet, dry]` (balance decision 2026-08-06: a dry opening charred ~45% of the map before the player could matter). `remaining_roadmap.md`'s "Dry-Wet-Dry-Wet" is stale.
- **Wet does not mean no fire.** `wet.tres` has `allows_fire = false`, but nothing reads it (`season_profile.gd:32`: "FireManager gating hooks here in a later step"). Fire in a wet season is only damped by dryness (`dryness_equilibrium` 0.3).
- `FireProfile.first_ignition_day` (1) gates spontaneous ignition only; spread and `ignite()` are untouched.

Two ways to keep fire out until later:
- **Raise `first_ignition_day` to the first dry season** (`days_per_season`, 4 at N=24).
  - Pros: changes only the opening; one number.
  - Cons: the story can't move it.
- **Wire `allows_fire` into `spontaneous_ignition_allowed()`.**
  - Pros: uses a flag that already exists for this.
  - Cons: removes spontaneous fire from all three wet seasons, not just the first. Much bigger balance change.
- Recommendation (mine): the first, with the day set from the story spine (a beat can unlock fire earlier or later than the dry boundary; the dry boundary is the default). Either way it is a balance change: rerun `sim/balance_sim.gd`, 12+ paired seeds, against today's arm.
- Candidate: the first fire arrives through arc 2, as a pasture burn. `design/fauna.md` lists "burning for pasture regrowth" as a threat to the rufous-fronted parakeet, but from Wikipedia (secondary). Whether Chingaza ranchers burn páramo for regrowth needs a primary source before it carries a beat. UNVERIFIED.
- The teaching the FTUE gave fire (off-screen aura, follow, douse) has to move with it, as its own scripted first meeting.

## Beats mapped onto what exists

| # | Beat | Teaches | Built today | New |
|---|---|---|---|---|
| 1 | Arrival at the aunt's (house = spawn) | nothing; framing | narrative bracket, `TutorialGate` all closed | aunt NPC + dialogue presentation; a house on the map |
| 2 | Aunt hands over the camera | inspect = take a photo | `ActionInspect` → `SpeciesCodex`; polaroids in the bitácora | re-skin inspect as the camera (verb name, icon, shutter feedback) |
| 3 | Register a frailejón, then a second species | walk, identify, journal, bitácora | steps 3–6 and `discover_more`; `ensure_flagship_near` | none beyond copy |
| 4 | Return to the aunt | navigation home; a goal pointer | `walk_costs_from`; `FireAuraOverlay`-style edge cue | "go to NPC" step (polled like `fire_follow`); a home marker |
| 5 | Aunt angry, sends you upriver | reading the water: up = higher altitude | rivers in `TileGrid` | "contamination" readout on the water (see beat 6) |
| 6 | Walk upriver | traversal (the ladder steps could return here) | ladder/bridge, disabled ladder steps | placement of a carcass site upstream by walk cost |
| 7 | Find the carcass | inspect a non-plant | inspect menu | carcass object + its bitácora/report page |
| 8 | Hook: camera traps | a token goal | shop, `UnlockState`, tokens from `VisitorFlow` | camera-trap unlock + structure; fauna discovery codex |
| 9 | (moved) plant | buy + plant | steps 7–9 | none; fire moves out of the FTUE (see "Fire, moved later") |

Beats 2–3 cost almost nothing: the bitácora already pages photographs per species. The camera is the existing inspect verb with a new name and the field-photo polaroid as its payoff. That is the strongest fit in the pitch.

## New systems, smallest version of each

- **Aunt NPC.** A static walker at the spawn with a speech panel. Reuse the tutorial strip's narrative step for her lines (it already dwells and click-advances) with a portrait/name tag, rather than building a dialogue system. `CoordinatorVoice` could become her voice later; it is off in shipping.
- **Home and goal markers.** One off-screen edge cue pointing at a cell, generalised from `FireAuraOverlay`. The fire arc already shows the rule: the target must be inside the aura's `REACH` or nothing points at it.
- **Carcass site.** Picked like the tutorial fire: a cell on a river, upstream of the house, within a walk-cost cap, with a non-detour rule. SPIKE-GATED: whether level1's generator reliably gives a river with a reachable upstream reach near the spawn. Measure across 40 seeds the way `ensure_flagship_near` was (`SimWorld`, all three ecosystems); if it fails, guarantee one the same way the frailejón is guaranteed.
- **Contamination.** Presentation only at first: a tint on the water tiles downstream of the carcass, removable when the carcass is reported. A real water-quality stock is GDD sub-argument 2 (laguna purity), not built; don't build it for the FTUE.
- **Camera traps.** A placeable structure (fits `StructurePlacer`), sold in the shop, that reveals fauna in a radius over days. Fauna is presentation-only now (`dev-notes/fauna.md`); traps are the first thing that makes it gameplay. Built: finding the animal in the picture identifies it and opens its bitácora page (`SpeciesCodex` holds plants and animals).
- **Hunter.** A threat. Phase 3 (threat spawner) is not built. For the FTUE, the hunter is off-screen and only exists as evidence (the carcass, later a trap photo).

## Ecosystem constraint

The bear is not on every mountain. `design/fauna.md`: Guerrero has 0 GBIF bear records and its large mammals are listed as lost; Chingaza has it ("uncommon"), Nevados ("rare"). level1 pins `chingaza`, so the FTUE map is fine. Any other mountain that runs this FTUE needs a different carcass or a different hook, and on Guerrero the absence of the bear is itself the story.

## Facts the copy will need sourced

From `design/fauna.md` (already sourced): bear eats frailejón meristems and *Puya* [M7]; takes cattle/calves and carrion in the wet season [M1]; 33 individuals camera-trapped in Chingaza since 2011 [M1]; home range ♂ ~59 km² [M7]; borugo is the most-hunted game species [M1].

Not yet sourced, needed before writing copy:
- How a carcass in a páramo stream affects water quality, and whether a household would notice downstream. UNVERIFIED; could be replaced by vultures/smell as the cue.
- Andean bear killings in Chingaza: retaliation for cattle vs hunting for meat/parts. Drives the hunter's characterisation.
- What a real camera-trap kit costs and who funds them in Colombian parks (sets the token price's story, not its number).

## Risks

- **Savior arc.** "Teen catches the hunters" is the story the GDD's umbrella claim says the game must not tell ("no amount of competence makes the player a savior"). The calf proposal under conflict 2 is the mitigation.
- **Prose length.** The current FTUE cut a third opening line for being too long a hold (`dev-notes/ftue.md`). Two NPC conversations plus a discovery scene is far more prose. Keep the bracket rule: lines frame tasks, never interleave with them.
- **Every-run repetition.** A story-heavy FTUE replayed each run is worse to skip past than an instruction strip. Option A plus "skip story, keep tutorial" may be needed.
- **Balance.** Moving the fire later and adding a token goal changes the day-0 economy. Rerun `sim/balance_sim.gd`, 12+ paired seeds, against the current arm.
- **Tone.** An aunt who "couldn't give a damn" and a sulking teen is a register the game doesn't have yet. All existing narrative is in the park's sober voice.

## How we'd know it works

- Mechanical: `test_tutorial.gd` extended to the new steps (signal or polled, order, gate mask); a 40-seed sweep for the carcass site; `preview_tutorial_strip.gd` in both locales for all new copy.
- Whether it teaches: no tool settles it. A watched playtest: does the player read "upstream" as uphill, find the aunt without help, connect the carcass to the water, and understand what the traps are for. That is the outside check; the sim cannot answer it.

## Suggested order

1. Answer the open questions below.
2. Re-skin inspect as the camera, aunt lines in the narrative bracket (beats 1–3). Cheap, testable now.
3. Return-home step + generic edge cue (beat 4).
4. Carcass site spike and placement, contamination tint (beats 5–7).
5. Camera traps + fauna codex (beat 8), with a balance-sim pass.
6. Hunter/neighbour thread, after Phase 2's community support exists, because its tradeoff runs on it.

## Open questions

1. Does the story play every run, or only the first, with a "tutorial only" skip?
2. Who writes the dialogue, and in which language first?
3. Can the neighbour agreement fail, and what does failure cost?
4. First fire: the first dry season by default, or a story beat?

Answered 2026-12-16: aunt is the coordinator; neighbour, not villain; single run; story spine on procedural maps; open wet, fire later.
