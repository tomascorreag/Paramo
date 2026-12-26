# Fauna: the commonest mammals (12) and birds (14) of Chingaza's páramo

**Status: compiled 2026-12-16.** One entry per species: names, how to recognise it, where it lives, what it eats, what it does, one curious fact, and how people relate to it. This is the bitácora-shaped companion to [fauna.md](fauna.md). That file is the wide survey of all three mountains; this one goes deep on 24 species. Nothing here is in the game.

The scope is Chingaza, because level1 pins it and both source books are about Chingaza.

## Sources

Both books are local copies in `_docs/` (gitignored). Page numbers are the books'.

- **[MAM] Parra-Romero, A. & González-Maya, J. F. (Eds.) (2020). *Los rastros ocultos de Chingaza: guía de mamíferos del PNN Chingaza*.**
  - PNN & ProCAT, Bogotá. ISBN 978-958-8426-62-4. File: `_docs/guiamamiferosdigitalbaja.pdf`.
  - Each species sheet is reviewed by a named specialist. Every sheet has: identification, measurements, natural history, a *dato curioso*, an "En Chingaza" status, cultural relations, and drawings of tracks and dung.
  - The global IUCN category is printed as an icon; text extraction scrambles it, so categories below come from fauna.md.
- **[AVE] Linares-Romero, L. G., Stiles, F. G., Rosselli, L. et al. (2017). *La magia de las aves de Chingaza* (Guía de aves del PNN Chingaza).**
  - PNN Chingaza / Fundación Natura. ISBN 978-958-8426-54-9. File: `_docs/Linaresetal2017Aves-de-chingaza-digital.pdf`.
  - Covers 156 of the park's ~400 species. Spanish names follow Hilty & Brown (2001); national threat categories follow the *Libro rojo de aves de Colombia* (Renjifo et al. 2014/2016).
  - Each sheet has a QR code that links to the call on xeno-canto, which gives free reference recordings for the game's sound.
- **Altitude `h`** uses `h ≈ (m − 3000) / 37.5`, as in fauna.md. level1 spans about h 6–32. Chingaza's highest point is 4020 m (h 27); its páramo begins at about 3100 m (h 3) [AVE p. 20].
- **Pictures.** Every species has at least one photo in its book. Both books are "todos los derechos reservados" (all rights reserved). [AVE p. 4] explicitly forbids reproduction without written permission from PNN. **Use the photos as reference to paint from, never as assets.** Photographer credits are given per species so a licence could be requested.

### How "common" was decided

Each book states, per species, how often it is found in the park. I ranked on those sentences, quoted below, and only on species whose habitat includes the páramo.

- **Birds rank well.** The guide's páramo chapter (p. 20) names the characteristic páramo birds. Its species sheets say things like "el colibrí más común en las zonas de páramo" (the commonest hummingbird of the páramo) or "la rapaz más común del páramo" (the commonest raptor of the páramo).
- **Mammals rank poorly.** The mammal guide's habitat chapter (p. 24) lists what a patient walker sees in Chingaza's páramo: deer grazing the valleys by day, curíes and rodents at their burrows, the bear only "con algo de suerte" (with some luck), and rabbits and borugos at night. That covers five or six species.
  - Chingaza's high-altitude mammal fauna is only about fifteen species. So twelve mammals is nearly all of them, and the bottom of the list is rare animals that pass through, not common ones. The tier column says which is which.

### Abundance, measured (added 16 Dec 2026)

The guide sentences above are a judgement. These are the numbers. The published artifacts are ordered by them; the species sections further down keep the guide's order and numbering.

#### Mammals: encounter rate

No study measures all twelve mammals together in a páramo. The one comparable index is how often people record each species. Method: iNaturalist API, verifiable observations in the box 3.70–5.60° N, 74.40–73.30° W (eastern-Cordillera páramos around Bogotá: Chingaza, Sumapaz, Guerrero, Cruz Verde, Guasca). Each record's coordinates are looked up in SRTM 30 m (OpenTopoData), kept at ≥ 3000 m, and counted as distinct observer-days (one person, one day, one taxon). Genus level for *Odocoileus*, *Cavia*, *Sylvilagus*. Script: `inat_paramo.py` (session scratchpad, not in the repo).

GBIF's camera-trap datasets for Chingaza were checked and rejected for ranking: each targets the bear or a short priority list (the PNN bear-occupancy dataset holds 965 records, all bear).

| Rank | Species | Observer-days ≥ 3000 m | Share | Best population number in the literature |
|---|---|---|---|---|
| 1 | deer (*Odocoileus*) | 246 | 53% | 2.66/ha from dung counts, Páramo de Siscunsí (Rayo Avendaño 2017, thesis abstract only; implausibly high) |
| 2 | curí (*Cavia*) | 71 | 15% | none; runways make *Lilaeopsis* bog meadows look mown (Pérez-Torres & Correa 1997) |
| 3 | bear | 66 | 14% | 2.90/100 km² (95% CI 2.11–3.99), camera-trap SECR, Chingaza massif, 17,057 trap-days (Rodríguez et al. 2020, *Papéis Avulsos de Zoologia*) |
| 4 | coati (*Nasuella*) | 32 | 7% | none |
| 5 | rabbit (*Sylvilagus*) | 17 | 4% | ~50 seen in a 40-min night drive, Palacio–Chuza, Aug 1989 (Pérez-Torres & Correa 1997) |
| 6 | opossum | 11 | 2% | 16.4 on a detection index, PNN Tamá, mostly forest (Cáceres-Martínez et al. 2016, *Therya* 7(2); read in summary) |
| 7 | puma | 7 | 1.5% | none |
| 8 | brocket | 5 | 1.1% | none |
| 9 | shrew (*Cryptotis*) | 3 | 0.6% | 7/ha, Carpanta, dry season [MAM 110] |
| 10 | borugo | 2 | 0.4% | 13.3 on the same Tamá index (forest) |
| 11 | grass mouse | 2 | 0.4% | none |
| 12 | *Thomasomys laniger* | 1 | 0.2% | 3.44 captures/100 trap-nights, 10–18 known alive per month, Valle del Frailejón 3200 m, 1992 (Pérez-Torres 1994, *Universitas Scientiarum* 2(1)); "the highest abundance of all small mammals captured" (Pérez-Torres & Correa 1997) |

Encounter rate is not population. The small mammals are numerous and almost never seen. Proposal (mine, not a finding): small mammals appear as signs, the deer, curí and bear as regular sightings, the puma and brocket as rare events.

The borugo's 2 observer-days sits badly with the guide calling it frequent at night. Nocturnal animals are under-recorded on iNaturalist, so this index understates it.

#### Birds: two independent indices

- **eBird reporting rate.** eBird Observation Dataset via the GBIF API (dataset `4fa7b334`), box 4.40–4.90° N, 73.95–73.60° W, all years. Each locality is placed at its SRTM 30 m elevation (OpenTopoData) and kept at ≥ 3100 m: 1,134 localities, 3,281 distinct checklists. Rate = checklists with the species ÷ all those checklists. Localities where none of the 17 species queried was ever logged are not counted. Birders favour roadsides, lakes and the treeline, so edge birds score high. Script: `ebird_paramo_rates.py` (session scratchpad).
- **Point counts.** Mills et al. 2023, *Biological Conservation* 286: 110298, Fig. 3, read from the rendered figure. Points out of 74 páramo stations (Chingaza, Iguaque, La Rusia; 3170–3880 m; four 10-min counts each). The study excluded flyovers and waterbirds.

| Rank | Species | eBird % | Points /74 | Monthly eBird % (J F M A M J J A S O N D) |
|---|---|---|---|---|
| 1 | *Turdus fuscater* | 57.1 | 60 (81%) | 59 59 66 55 59 55 59 51 53 62 55 51 |
| 2 | *Zonotrichia capensis* | 35.0 | 4 (5%) | 32 35 35 30 37 37 39 36 36 44 32 28 |
| 3 | *Metallura tyrianthina* | 32.7 | 0 | 35 39 40 35 34 24 27 27 27 29 34 38 |
| 4 | *Chalcostigma heteropogon* | 26.4 | 24 (32%) | 27 27 30 21 22 19 24 29 31 33 25 24 |
| 5 | *Geospizopsis unicolor* | 25.7 | 26 (35%) | 26 23 24 21 28 30 30 31 30 31 16 22 |
| 6 | *Asthenes fuliginosa* | 21.2 | 41 (55%) | 24 23 22 14 16 25 21 22 18 24 18 23 |
| 7 | *Cistothorus platensis* | 19.0 | 64 (86%) | 18 20 25 14 17 20 18 19 14 25 18 17 |
| 8 | *Geranoaetus melanoleucus* | 17.8 | not surveyed | 15 19 21 19 18 18 15 17 20 19 15 20 |
| 9 | *Pterophanes cyanopterus* | 15.0 | 0 | 16 20 18 23 16 19 14 10 11 14 14 8 |
| 10 | *Anas andium* | 13.8 | not surveyed | 9 12 16 16 16 17 18 16 14 14 10 13 |
| 11 | *Grallaria quitensis* (as *G. alticola*) | 10.3 | 10 (14%) | 8 11 14 15 13 15 12 10 8 9 8 7 |
| 12 | *Oxypogon guerinii* | 8.4 | 9 (12%) | 12 10 11 3 4 12 10 9 8 8 4 5 |
| added | *Scytalopus griseicollis* (tapaculo andino; ranks 2nd of 14) | 37.1 | 28 (38%) | 39 42 40 41 38 38 40 33 27 36 33 38 |
| added | *Diglossa lafresnayii* (pinchaflor lustrosa; ranks 4th of 14) | 33.5 | 24 (32%) | 40 34 40 33 29 29 32 35 37 36 28 27 |

Not on the list, same measures:

| Species | eBird % | Points /74 |
|---|---|---|
| *Ochthoeca fumicolor* (pitajo ahumado) | 22.7 | 27 |
| *Catamenia inornata* (semillero paramuno) | 6.5 | 8 |
| *Asthenes flammulata* (rastrojero multirrayado) | 5.5 | 50 |

Reading it:
- Where the indices disagree, the cause is where people stand. The copetón and metaltail are roadside and treeline birds (high on eBird, near zero in open-páramo points). The sedge wren, thistletail and many-striped canastero are open-páramo skulkers (the reverse).
- The helmetcrest is the rarest of the fourteen on both measures. Its eBird rate drops to 3–4% in April–May and is 10–12% in January–March and June–July. This does not match the guide's "abundant in July–August" exactly; the January–March high may partly be the dry-season birding peak.
- Teal: the most-counted bird in the park's 2007–2013 Christmas counts (96 individuals, GBIF `024a7203`) and the most abundant bird in every month at the Chisacá lakes, Sumapaz (Sierra 2015). Common wherever there is water, absent elsewhere.
- Inclusion: the tapaculo and the glossy flowerpiercer were added as #13 and #14 (16 Dec 2026), making the bird list fourteen. The many-striped canastero tops the open-páramo points (68%) and is the next candidate, for the bunchgrass. The helmetcrest stays for its frailejón link, not its numbers.

---

## Mammals

| # | es-CO (book name) | English | Species | Tier | Seen | h |
|---|---|---|---|---|---|---|
| 1 | venado de cola blanca | white-tailed deer | *Odocoileus goudotii* | common | day, grazing | ≤ 25 |
| 2 | curí | Brazilian guinea pig | *Cavia aperea* | common by sign | runways and burrows | ≤ 13 |
| 3 | borugo de páramo | mountain paca | *Cuniculus taczanowskii* | frequent | night, near roads | ≤ 30 |
| 4 | conejo de páramo | forest rabbit | *Sylvilagus apollinaris* | frequent by sign | night | ≤ 21 |
| 5 | ratón montañero | butcher oldfield mouse | *Thomasomys laniger* | common (trapped) | night | ≤ 16 |
| 6 | musaraña de Thomas | Thomas' small-eared shrew | *Cryptotis thomasi* | common (trapped) | hidden | ≤ 19 |
| 7 | ratón de campo bogotano | Bogotá grass mouse | *Neomicroxus bogotensis* | frequent | night | ≤ 24 |
| 8 | zarigüeya andina orejiblanca | white-eared opossum | *Didelphis pernigra* | frequent | night, round huts | ≤ 24 |
| 9 | oso andino | spectacled bear | *Tremarctos ornatus* | present everywhere, rarely seen | dawn and dusk | ≤ 27 |
| 10 | cusumbo de montaña | western mountain coati | *Nasuella olivacea* | uncommon | mostly night | ≤ 27 |
| 11 | puma | puma | *Puma concolor* | uncommon, rising | all hours | ≤ 25 |
| 12 | venado soche | dwarf red brocket | *Mazama rufina* | rare to see | mixed | ≤ 27 |

Left out:
- **Murcielaguito lengüilargo montano** (*Anoura geoffroyi*). Reported at Laguna de Chingaza and it drinks nectar, but its Colombian range tops out at 3200 m (h 5).
- **Tigrillo, comadreja.** The guide calls the tiger cat elusive and records the weasel only at 1600 m.

### 1. Venado de cola blanca: *Odocoileus goudotii* [MAM 42–43]
- **Taxonomy.** Long treated as a subspecies of *O. virginianus*; some studies make it its own high-Andean species.
- **Identification.** A large deer, light brown to grey. White patches on the muzzle and around large black, long-lashed eyes. Large, mobile ears, white inside. White belly; tail grey above, white below. Males have branched antlers.
- **Size.** Head-body 113–226 cm, 30–50 kg.
- **Habitat.** Open and gallery forest, scrub, páramo and high-Andean grassland.
- **Activity.** Day 82%, twilight 10%, night 8% (fauna.md).
- **Curious fact.** Raises its tail as an alarm to the group. Home range 59–520 ha.
- **In Chingaza.** "Uno de los mamíferos más representativos y conspicuos" (one of the most representative and conspicuous mammals). Fawns appear early in the year, spotted white for camouflage.
- **People.** Photographed by every visitor. Locals remember hunts by Bogotá politicians, and some use deer feet as hooks.
- **Visitor rule [MAM 158].** Feeding deer is harmful: they lose their fear of predators and hunters, and their diet changes. This is a direct hook for visitor behaviour.
- **Tracks.** Print about 4–5.5 cm; dung 14 cm.
- **Photo.** D. E. Hernández-Rodríguez.

### 2. Curí: *Cavia aperea* [MAM 134–135]
- **Identification.** A medium rodent, brown shot with black, belly paler. Small round ears, **no tail**, four toes.
- **Size.** 19–25 cm, 115–191 g.
- **Habitat.** Savanna, gallery forest and páramo, 400–3500 m. Eats herbs; burrows into vegetation.
- **Breeding.** Two young at any time of year; gestation 61 days.
- **Activity.** Day 51%, twilight 28%, night 22% (fauna.md).
- **Curious fact.** It uses runways worn by constant traffic, so its tracks and dung are easy to find.
- **In Chingaza.** "Uno de los mamíferos más escurridizos" (one of the most elusive), but its burrows and runways are easy to find in the páramo of Laguna de Chingaza, Valle del Frailejón, río La Playa, Laguna Seca and Carpanta. **Mass die-offs near Laguna de Chingaza since 2013, cause unknown.**
- **Predators.** Puma [MAM 49] and the páramo eagle [AVE 54] both hunt it.
- **People.** Hunted and eaten for decades, though not a favourite food.
- **Photo.** A. Parra-Romero.

### 3. Borugo de páramo: *Cuniculus taczanowskii* [MAM 148–149]
- **Identification.** A large rodent with a robust body, very short tail and fur over 10 mm thick against the cold. Big head and eyes, small naked ears. Fur reddish to grey, with **four rows of white spots** along each side.
- **Size.** 51 cm, 4–10 kg. IUCN NT.
- **Diet.** Mainly herbivorous: leaves, fruit, stems. It can tell ripe fruit from unripe.
- **Behaviour.** Digs burrows up to 2 m deep; breeds year-round.
- **Activity.** Day 2%, twilight 28%, night 70% (fauna.md).
- **Curious fact.** Solitary; travels at night to avoid predators; dens in natural hollows in mountain walls or under fallen trees.
- **In Chingaza.** **Recorded mostly eating the pith of frailejones**, occasionally the base of *Puya goudotiana*. Most often seen at night near roads. This is an animal that damages Espeletia, a direct link to the flora layer.
- **People.** "La carne más exquisita del páramo" (the finest meat of the páramo), and the park's most-hunted species. Some credit it with healing dogs wounded by skunks.
- **Photo.** Carolina Hortúa.

### 4. Conejo de páramo: *Sylvilagus apollinaris* [MAM 114–115]
- **Taxonomy.** Unsettled. The guide uses *apollinaris*; fauna.md has *S. andinus* (after the Mammal Diversity Database). It is still under review, so it has no conservation status. Pick one name and cite its authority before shipping.
- **Identification.** Soft fur, reddish on the back of the head; back black, brown and red; white belly. Ears not very long, grey at the base. The tail doesn't show past the body.
- **Size.** 27–40 cm, 0.7–1.2 kg.
- **Habitat and diet.** Páramo and Andean forest, 100–3800 m. Eats leaves, twigs and bark. Hides by day in burrows, including other animals' burrows and cracks in the ground.
- **Curious fact.** Usually seen at night; said to be drawn to salt.
- **In Chingaza.** Hard to see. You find its runways, tracks and dung, and sometimes the animal itself on the roads at night.
- **Predators.** The páramo eagle hunts it [AVE 54].
- **People.** Hunted for meat, for lucky-foot key rings, and for fur for hats.
- **Photo.** Jackson Sepúlveda.

### 5. Ratón montañero: *Thomasomys laniger* [MAM 142–143]
- **Identification.** Small, with dense soft fur, grey to brown, paler below. Tail uniform and **longer than the body**. Black hairs on the hind feet.
- **Size.** 19–26 cm long, 25–40 g.
- **Habitat.** 2600–3600 m. Mainly Andean forest; nests in shallow hollows under shrubs.
- **Diet.** Insects, fruit and seeds, more in the rains.
- **Lifespan.** A Valle del Frailejón study found a 30-month life expectancy; females mature at 13–14 months.
- **Curious fact.** Most active from 18:30 to 05:30.
- **In Chingaza.** "La especie de roedor más común en el Parque" (the commonest rodent in the park), but the guide adds that this is because researchers chose it as their study species. So the rank is partly survey effort. Recorded at 12+ sites.
- **Photo.** Daniel A. Porras.

### 6. Musaraña de Thomas: *Cryptotis thomasi* [MAM 110–111]
- **Identification.** A tiny dark (brown, grey or black) cylindrical animal with a long snout, tiny eyes, and short furry ears. Short tail; broad five-toed feet. It is a shrew, not a rodent.
- **Size.** About 10 cm, 9–16 g.
- **Habitat.** Endemic to the high Andes of the Cordillera Oriental, 2700–3700 m. Montane forest and páramo, under vegetation, often near lakes and streams.
- **Behaviour and diet.** Solitary and burrowing; eats small invertebrates found in moss, leaf litter and under rocks. Prey for carnivores and birds. Very sensitive to land-use change and climate change.
- **Curious fact.** Breeds in the rainy season: two young per litter, twice a year. It was the first shrew described from South America, from ten specimens collected on the Sabana de Bogotá in 1895.
- **In Chingaza.** "Una de las musarañas que más se puede encontrar" (one of the shrews most often found); 7 per hectare in the dry season at Carpanta.
- **People.** Called "ratón ciego" (blind mouse).
- **Photo.** D. E. Hernández-Rodríguez.

### 7. Ratón de campo bogotano: *Neomicroxus bogotensis* [MAM 140–141]
- **Identification.** A small mouse, light to dark brown, paler below. Small eyes, pointed snout, tail shorter than the body.
- **Size.** 15 cm, 10–20 g.
- **Habitat.** East flank of the Cordillera Oriental, 2600–3900 m. Grassland, forest, páramo, *Polylepis* woods, **frailejonal**, even disturbed ground and crops.
- **Diet.** Insects and plant matter from the soil.
- **Curious fact.** Built for burrowing, it travels through grass tussocks and moss. Formerly classed in *Akodon*.
- **In Chingaza.** Highly tolerant of disturbance; found in páramo above 3000 m.
- **People.** **Locals say it lives in the dead-leaf litter of frailejones at night.** The best fit of any mammal for the frailejón stands.
- **Photo.** Daira Ximena Villagran.

### 8. Zarigüeya andina orejiblanca: *Didelphis pernigra* [MAM 102–103]
- **Identification.** A marsupial about the size of a house cat. Black head, white face with a black mask from the nose. Round, naked ears, white toward the tip. Double coat. Prehensile tail, black at the base and white toward the tip.
- **Size.** 30–44 cm plus a tail of similar length; 0.5–2 kg.
- **Habitat.** "Un mamífero común" (a common mammal) at 2000–3900 m: secondary forest, disturbed land, páramo.
- **Diet.** A generalist and mainly nocturnal: invertebrates, fruit, seeds, leaves, small vertebrates.
- **Curious fact.** Its eyes shine red in torchlight; it releases a foul smell when attacked; it carries its young on its back.
- **In Chingaza.** Seen on the La Calera–Fómeque road and at the Palacio, Monterredondo, La Paila and Piedras Gordas ranger huts.
- **People.** Disliked as a scavenger; killed from fear or as pest control, though it controls rodents.
- **Photo.** Gabriel Eisenband.

### 9. Oso andino: *Tremarctos ornatus* [MAM 76–77]
- **Identification.** A medium-sized bear, black to reddish, with the shortest skull of any bear. White face markings unique to each animal. Walks flat-footed; claws not retractile.
- **Size.** 112–220 cm, 140–175 kg. IUCN VU.
- **Diet.** A generalist and opportunist: fruit, plant hearts, wild and domestic animals. In Chingaza it eats *Puya* hearts and frailejón meristems (fauna.md M7).
- **Activity.** Day 91% (fauna.md).
- **Curious fact.** Females can pause an embryo's development (embryonic diapause) depending on food and stress. One to four cubs.
- **In Chingaza.** Monitored since 2007 with WCS. **It occupies almost 100% of the park's 41,000+ ha of high-Andean forest and páramo**, and at least 60 individuals pass through. Present everywhere, seen "con algo de suerte" (with some luck) [MAM 24]. That is why it is ninth here, not first.
- **People.** The symbol of the national parks and of Chingaza's own people, despite conflicts over cattle and crops.
- **Tracks.** Hand about 12 cm, foot about 20 cm; it also leaves feeding sites ("comederos").
- **Photo.** Daniel A. Porras.

### 10. Cusumbo de montaña: *Nasuella olivacea* [MAM 70–71]
- **Identification.** Like a small, dark coati: reddish-brown to olive-grey. Long black stripe between the eyes and two more running from the eyes to the long snout. Tail with 6–8 faint dark rings.
- **Size.** 36–39 cm plus a 20–24 cm tail; 1–1.5 kg.
- **Habitat.** 1800–4600 m in the Andes of Colombia, Ecuador and Peru.
- **Diet.** An opportunist: young eat arthropods and berries; adults add vertebrates and carrion.
- **Activity.** Leans nocturnal: day 23%, twilight 12%, night 65% (fauna.md).
- **Curious fact.** Adult males are solitary; females drive them off to prevent cannibalism of the young.
- **In Chingaza.** Seen in twos and threes (a mother and young). **Groups of 50+ recorded at neighbouring Carpanta.**
- **People.** Its fat is believed to prevent parasites in cattle and to cure arthritis and stomach pain; other beliefs tie it to fertility.
- **Photo.** Camilo Botero.

### 11. Puma: *Puma concolor* [MAM 48–49]
- **Identification.** A large slender cat, grey to orange-yellow; long J-shaped tail with a black tip; white muzzle patches; short dark ears.
- **Size.** 86–154 cm plus tail; 29–120 kg.
- **Range.** Needs 33–60 km², so one puma ranges far beyond one map.
- **Diet.** Prefers **borugos, curíes and deer**: three of the animals above.
- **Curious fact.** Cubs are born blue-eyed and spotted; the spots fade at 12–14 weeks, and cubs stay with the mother for about two years.
- **In Chingaza.** "Escasa" (scarce) in the 1990s, "más frecuente" (more frequent) since 2016. Camera traps record males and females; scats and tracks appear on the río La Playa, Golillas, Monterredondo and Palacio trails.
- **People.** The "león de montaña" (mountain lion). Unknown to most páramo people; older people remember attacks on cattle.
- **Photo.** Fernando Trujillo.

### 12. Venado soche: *Mazama rufina* [MAM 40–41]
- **Identification.** A small, robust deer, reddish to bright brown. Dark patch between the eyes and nose; white under the lower lip. Small tail with a white tip; small furry ears. Males have unbranched antlers up to 8 cm.
- **Size.** 85–90 cm, 10–15 kg. IUCN VU.
- **Habitat.** Andean forest and páramo, 1000–4000 m.
- **Diet.** 40+ plant species: grasses, young leaves, fruit, even fungi.
- **Curious fact.** Solitary, recorded in pairs only when breeding. Gestation is 7–9 months; the single fawn is spotted.
- **In Chingaza.** "Uno de los mamíferos más huidizos" (one of the most elusive mammals); met by chance on the road near forest, where it retreats.
- **People.** Called "cansaperros" (dog-tirer): one of the fastest animals in the páramo, it outran hunting dogs.
- **Photo.** Arley Muñoz.

---

## Birds

| # | es-CO [AVE] | English | Species | What the guide says | m (h) |
|---|---|---|---|---|---|
| 1 | barbudito paramuno | green-bearded helmetcrest | *Oxypogon guerinii* | abundant July–August, when the frailejones flower | 3200–4020 (5–27) |
| 2 | pico de tuna broncíneo | bronze-tailed thornbill | *Chalcostigma heteropogon* | the commonest hummingbird of páramo and subpáramo | 2900–3500 (≤ 13) |
| 3 | gorrión paramuno | plumbeous sierra-finch | *Geospizopsis unicolor* | among the commonest birds of the páramo; beside roads above 3300 m | 2700–4500 (≤ 40) |
| 4 | tororoi paramuno | tawny antpitta | *Grallaria quitensis* | very common in the páramo; the easiest antpitta to see | 2200–3700, usually > 3000 (≤ 19) |
| 5 | rastrojero andino | white-chinned thistletail | *Asthenes fuliginosa* | quite common in subpáramo and páramo | 2300–3600 (≤ 16) |
| 6 | ala de zafiro | great sapphirewing | *Pterophanes cyanopterus* | common in the páramo while *Puya* flowers | 2600–3600 (≤ 16) |
| 7 | cucarachero paramuno | sedge wren | *Cistothorus platensis* | common in boggy páramo with chusque | 2400–4000 (≤ 27) |
| 8 | águila paramuna | black-chested buzzard-eagle | *Geranoaetus melanoleucus* | the commonest raptor of the páramo | 1600–3700 (≤ 19) |
| 9 | pato paramuno | Andean teal | *Anas andium* | the commonest waterbird | 2600–4300 (≤ 35) |
| 10 | mirla común | great thrush | *Turdus fuscater* | common in every habitat | 1400–4100 (≤ 29) |
| 11 | copetón común | rufous-collared sparrow | *Zonotrichia capensis* | common at huts, roads, Valle del Frailejón | 1000–3700 (≤ 19) |
| 12 | metalura colirrojo | Tyrian metaltail | *Metallura tyrianthina* | very common in high-Andean forest; less so in páramo | 2600–3400 (≤ 11) |
| 13 | tapaculo andino | Matorral (pale-bellied) tapaculo | *Scytalopus griseicollis* | common in high-Andean forest with dense understorey | 2500–3200 (≤ 5) |
| 14 | pinchaflor lustrosa | glossy flowerpiercer | *Diglossa lafresnayii* | uncommon at forest and páramo edges | 2000–3700 (≤ 19) |

#13 and #14 were added on 16 Dec 2026 because the abundance counts (see "Abundance, measured") put them second and fourth of the fourteen on eBird, although the guide does not single them out for the páramo.

Left out, though the guide also calls them common in the páramo:
- **pitajo ahumado** (*Ochthoeca fumicolor*, p. 123)
- **cucarachero común** (*Troglodytes aedon*, p. 139; "abundante en el páramo del valle del Frailejón")
- **pinchaflor negro** (*Diglossa humeralis*, p. 162; native scrub)
- **golondrina ahumada** (*Orochelidon murina*, p. 136; seen flying over almost every sector)

The pitajo ahumado is the strongest of these on the counts (22.7% of eBird checklists, 27 of 74 points).

**Name corrections to fauna.md**, from the guide (which follows Hilty & Brown):
- *Turdus fuscater* is "mirla común", not "mirla patinaranja".
- *Diglossa humeralis* is "pinchaflor negro", not "picaflor negro".
- *Geospizopsis unicolor* is "gorrión paramuno", which confirms fauna.md's earlier unverified "gorrión paramuno plomizo" in shortened form.
- *Metallura tyrianthina* is "metalura colirrojo".

### 1. Barbudito paramuno: *Oxypogon guerinii* [AVE 75]
- **Identification.** 11.4 cm, short bill, olive-green back. Striking **long black-and-white crest** and an iridescent green-to-purple-blue beard; white collar, buff belly; long tail, reddish bronze and white. The female has no beard or crest.
- **Behaviour.** Solitary. Lives in the páramo, tied to the flowering of **frailejones (*Espeletia*)** and árnicas (*Senecio*). **Hangs from the flower heads to drink.**
- **Range.** 3200–4020 m. **Endemic to Colombia's Cordillera Oriental** (marked E).
- **In Chingaza.** "Abundante en los meses de julio y agosto, en época de floración de los frailejones" (abundant in July and August, when the frailejones flower). Easy to see in Valle del Frailejón and at Lagunas de Buitrago, Seca and Siecha.
- **Game hook.** The strongest of all 24: a bird whose abundance follows the frailejón's flowering season.
- **Photos.** S. Chaparro-Herrera, L. Linares. The book also has an illustration by Camilo Lamprea (p. 32).

### 2. Pico de tuna broncíneo: *Chalcostigma heteropogon* [AVE 76]
- **Identification.** 10.2–13 cm, short bill. Bronze-green back, reddish-bronze rump and long tail. A **narrow iridescent green gorget that turns rosy violet** toward the chest; bronze-brown belly. The female has a small gorget or none.
- **Behaviour.** Solitary; prefers subpáramo or páramo with shrubs. Drinks from small **Ericaceae** flowers on banks, rock walls and open ground.
- **Range.** 2900–3500 m; only in Colombia and Venezuela (CE, near-endemic).
- **In Chingaza.** "El colibrí más común en las zonas de páramo y subpáramo" (the commonest hummingbird of páramo and subpáramo). Easy to see on the road from Laguna de Chingaza to La Paila.
- **Photos.** L. Linares, J. Candil.

### 3. Gorrión paramuno: *Geospizopsis unicolor* [AVE 157]
- **Identification.** 15 cm, short conical bill. Male: **all lead-grey**, paler below, faint eyebrow, black legs. Female: brown, finely streaked above; whitish below with bold black streaks; faint white eye-ring.
- **Behaviour.** In pairs. **Walks on the ground in open páramo** looking for seeds and small fruit. Flies low; flushes easily.
- **Range.** 2700–4500 m.
- **In Chingaza.** "De las aves más comunes en el páramo" (among the commonest birds of the páramo); "muy fácil de observar al lado de las vías por encima de los 3300 m" (very easy to see beside the roads above 3300 m). The one common bird that **gets more common higher up**.
- **Photo.** Luis C. García M.

### 4. Tororoi paramuno: *Grallaria quitensis* [AVE 108]
- **Identification.** 18 cm. Olive-brown above; buff throat, pale brown breast and flanks, whitish belly. Narrow eye-ring and a buff spot in front of the eye. **Long, thin grey legs**: an upright, round, long-legged ground bird.
- **Behaviour.** Solitary and ground-living, but **sings from a perch in shrubs or on dead frailejones**: "güit-weet tu-wiita". Forages low for earthworms and insect larvae.
- **Range.** 2200–3700 m, usually above 3000 m.
- **In Chingaza.** "Muy común en el páramo" (very common in the páramo); common in open páramo at every lake trail and both valleys. "El tororoi que se observa con mayor facilidad" (the easiest antpitta to see).
- **Photo.** Daniel Restrepo Marín.

### 5. Rastrojero andino: *Asthenes fuliginosa* [AVE 115]
- **Identification.** 18 cm, with a **very long, pointed, ragged tail**. Dark chestnut-brown crown and back, rufous tail. White throat and eye-stripe; **striking white eye**. Face and underparts ash-grey.
- **Behaviour.** Solitary. Low in forest edges and subpáramo; forages actively in dense scrub for insects. You hear it before you see it: a short, high call.
- **Range.** 2300–3600 m.
- **In Chingaza.** "Bastante común" (quite common) in subpáramo and páramo; easy at roadsides toward Monterredondo and La Paila.
- **Photo.** Pedro Camargo M.

### 6. Ala de zafiro: *Pterophanes cyanopterus* [AVE 87]
- **Identification.** 16 cm, **the giant of the páramo hummingbirds, with a slow, distinctive wingbeat**. Straight black bill, forked dull-bronze tail, reddish legs, white spot behind the eye. Male dark green with **shining dark-blue wings**. Female with a dull cinnamon belly, paler blue wings, white-tipped tail.
- **Behaviour.** Solitary, frequent in open páramo. Tied to **cardo (*Puya*) flowering, especially *P. goudotiana***. Territorial: defends flowers from its own and other species.
- **Range.** 2600–3600 m.
- **In Chingaza.** Common in the páramo when *Puya santosii* and *P. goudotiana* flower.
- **Game hook.** Pair it with the helmetcrest: one follows the frailejón, the other the puya.
- **Photos.** L. Linares, Ramiro Ramírez.

### 7. Cucarachero paramuno: *Cistothorus platensis* [AVE 140]
- **Identification.** 10.2 cm. Buff-brown, paler below; **back streaked white and black**; wings and tail barred black; faint buff eyebrow.
- **Behaviour.** Alone or in pairs. **A specialist of chusque tussocks (*Chusquea tessellata*), *Cortaderia* grass and rodamonte (*Escallonia*) thickets in boggy páramo.** Its song is a dry rattle, harsher than the house wren's.
- **Range.** 2400–4000 m.
- **In Chingaza.** Common in boggy páramo with chusque: Lagunas de Buitrago, Las Ciervas, Valle del Frailejón.
- **Game hook.** *Chusquea tessellata* is already in the game; this is its bird. (fauna.md's Apolinar's wren is the rarer chusque specialist.)
- **Photo.** Ramiro Ramírez.

### 8. Águila paramuna: *Geranoaetus melanoleucus* [AVE 54]
- **Identification.** 61–69 cm, robust, **broad wings and a very short tail**. Slate-black head, breast and back against a white belly finely barred black. In flight: white underwings, black tail. Yellow bill and legs. Juveniles are buff below with black-streaked breasts.
- **Behaviour.** Alone or in pairs. **Perches on rocks, frailejones, sometimes the ground.** Hunts small and medium mammals.
- **Range.** 1600–3700 m.
- **In Chingaza.** "La rapaz más común del páramo" (the commonest raptor of the páramo). **"Caza frecuentemente curíes y conejos"** (often hunts curíes and rabbits) in the Frailejón, La Playa and Río Frío valleys. This links the two halves of this report.
- **Photo.** Manuela Cano. The book also has a Camilo Lamprea illustration.

### 9. Pato paramuno: *Anas andium* [AVE 35]
- **Identification.** 38–43 cm, a slim, dark duck. Dark brown above; grey below and on the head; paler breast spotted black; dark grey bill. **Green wing patch with a buff rear edge, seen in flight.**
- **Behaviour.** In pairs or groups, on páramo wetlands from large lakes to small seasonal ponds. **Up-ends**: plunges its bill deep with its tail raised, after plants and insects.
- **Range.** 2600–4300 m; only in Colombia, Venezuela and Ecuador.
- **In Chingaza.** "El ave acuática más común" (the commonest waterbird): Lagunas de Chingaza, Seca, Verde, Buitrago and Siecha, and Chuza reservoir.
- **Game hook.** Seasonal ponds: a bird for the water system and the lake apron.
- **Photo.** Juan Antonio Alonso de Juan.

### 10. Mirla común: *Turdus fuscater* [AVE 145]
- **Identification.** 33 cm, big and strong, long-tailed. Blackish, with **orange bill and legs**; one sex has a yellow eye-ring (the sex symbol was lost in extraction).
- **Behaviour.** Alone or in groups, in every habitat: páramo, forest edge, scrub. A rambling song of squeaky phrases and trills, quiet for its size, **sung before and at dawn** with loud alarm calls.
- **Range.** 1400–4100 m.
- **In Chingaza.** "Común en todos los hábitats" (common in every habitat).
- **Photo.** L. Linares.

### 11. Copetón común: *Zonotrichia capensis* [AVE 170]
- **Identification.** 14 cm. Grey head with black stripes and a **short crest**; **rufous nape collar**; brown back streaked black; two white wing bars. White throat with black side-marks like a "corbatín" (bow tie).
- **Behaviour.** Usually in pairs; prefers open ground, especially around houses; sometimes very tame. Eats insects and seeds, hopping on the ground. **Males sing one to three high whistles then a trill from a low, exposed perch.**
- **Range.** 1000–3700 m.
- **In Chingaza.** Common at the Palacio, Piedras Gordas, Monterredondo and La Paila ranger posts, in Valle del Frailejón, and along roads. **The bird of the trails and huts**, so a natural companion to visitors.
- **Photo.** L. Linares.

### 12. Metalura colirrojo: *Metallura tyrianthina* [AVE 84]
- **Identification.** 8.3 cm, tiny, with a short straight bill and a fairly long **dark coppery-purple tail**; white spot behind the eye. Male bronze-green above, dull green below, **bright emerald gorget**. Female cinnamon throat and breast spotted bronze-green, whitish belly, shorter bluish tail.
- **Behaviour.** Solitary. Very common inside and at the edge of high-Andean forest, **less frequent in páramo**. Males are aggressive and territorial around small-flowered shrubs.
- **Range.** 2600–3400 m.
- **In Chingaza.** "Muy común y fácil de observar" (very common and easy to see) in high-Andean forest and páramo on the Siecha, Suasie and Plantas del Camino trails.
- **Photo.** Jhon Jairo Manrique.

### 13. Tapaculo andino: *Scytalopus griseicollis* [AVE 110]
- **Identification.** 10 cm, small and plump. Dark grey above, rufous lower belly and rump, pale grey belly; short grey-brown wings and tail; dusky legs.
- **Behaviour.** Solitary, in the densest understorey and on the floor of scrub and forest. Very hard to see, far easier to detect by its song: a long dry trill given often, and shorter emphatic trills when disturbed.
- **Range.** 2500–3200 m. Eastern Venezuela and Colombia's Cordillera Oriental; marked CE (nearly endemic).
- **In Chingaza.** "Común en borde y en el interior del bosque altoandino con sotobosque denso" (common at the edge and inside high-Andean forest with dense understorey): Palacio, Monterredondo, Chuza, Alto de Cóndores, La Paila; Suasie, Buitrago lakes and Plantas del Camino trails.
- **Abundance.** 37.1% of eBird checklists at ≥ 3100 m (second of fourteen); 28 of 74 points (Mills et al. 2023). Its páramo records come from the treeline and subpáramo, since the guide's range stops at 3200 m.
- **Photo.** Daniel Uribe.

### 14. Pinchaflor lustrosa: *Diglossa lafresnayii* [AVE 160]
- **Identification.** 15 cm. Glossy black body with blue-grey shoulders; the tip of the upper bill is hooked.
- **Behaviour.** Alone or in pairs, through native scrub, forest edge and canopy. Holds a flower with the hooked upper bill, pierces its base with the sharp lower one and drinks the nectar without passing through the corolla, **so it does not pollinate**. Aggressive: defends large patches of epiphytic heath flowers against other flowerpiercers and hummingbirds. Also eats insects.
- **Range.** 2000–3700 m, north-eastern Venezuela to southern Peru; all three Colombian Andes.
- **In Chingaza.** "Poco común en bordes de bosque y páramo" (uncommon at forest and páramo edges), at heath flowers and fruit (uvos de monte) in Valle del Frailejón and Las Ciervas, and on the Siecha, Buitrago, Suasie and Plantas del Camino trails.
- **Abundance.** 33.5% of eBird checklists at ≥ 3100 m (fourth of fourteen); 24 of 74 points. The guide's "uncommon" undersells it.
- **Photo.** Lucho Linares.

---

## What this means for the game

- **Altitude.** The common birds and mammals thin out above about h 16 (3600 m). In the upper third of level1, only these range high:
  - helmetcrest, sierra-finch, sedge wren, teal, thrush
  - deer, borugo, bear, coati, opossum and the grass mouse

  The sierra-finch is the one species the guide says gets *easier* to see higher up.
- **Flora to fauna, all from the two guides:**
  - The borugo eats frailejón pith.
  - The helmetcrest's abundance follows frailejón flowering.
  - The sapphirewing follows *Puya* flowering.
  - The sedge wren lives in *Chusquea tessellata*.
  - The thornbill feeds on Ericaceae.
  - The grass mouse lives in frailejón litter.
  - The antpitta sings from dead frailejones.
  - The eagle perches on frailejones.
- **Food chain, all from the guides:**
  - The eagle hunts curíes and rabbits [AVE 54].
  - The puma prefers borugos, curíes and deer [MAM 49].
  - Feral dogs take deer, then borugos (fauna.md).
- **Visitors.** Feeding deer is harmful [MAM 158]; the 40 km/h speed limit exists because of roadkill of deer, brocket, borugos, rabbits and opossums [MAM 158]; the copetón is the tame bird of the huts.
- **Seasons.**
  - Helmetcrest abundant in July–August.
  - Deer fawns early in the year.
  - Shrews breed in the rains.
  - The mouse eats more seed in the rains.
  - Curí die-offs since 2013 (cause unknown).

## Gaps

- Neither guide was read for diet or habitat icons, or for the mammal camera-trap activity clocks: they are images. Read them from the PDFs; the deer clock is on MAM p. 42 and the borugo's on p. 148.
- The sex symbols (♂/♀) were lost in text extraction. Where a bird description says "male" or "female" above, it was inferred from context; check against the page.
- The rabbit's binomial needs a call.
- Mammal IUCN categories are from fauna.md, because the guide's icons don't extract. National bird categories were not read for the twelve; none of the twelve shows VU/EN/CR in the extracted text.
- Amphibians, reptiles and insects are not in either guide. fauna.md still covers them; the earlier draft of this file had two frogs, cut to keep this to mammals and birds as asked.
