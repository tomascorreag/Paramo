class_name PlantFacts
extends RefCounted

## A species' game data as the phrases the bitácora prints ("Suelo seco", "Crece
## rápido"): words, not numbers, because `water_affinity` 0.005 and `growth_chance`
## 0.01 are tuning values in units nothing shows. They are bucketed at thresholds set
## from the authored range (dev-notes/flora.md, "Bitácora"), and the altitude band is
## turned back into metres with h ≈ (m − 3000)/37.5.

## Real elevation from a placement half-step: dev-notes/flora.md, "Altitude".
const _M_PER_STEP: float = 37.5
const _M_AT_ZERO: float = 3000.0
const _M_ROUND: int = 50

## Bucket thresholds, set from the authored ranges of the eight species.
const _TRAMPLE_STURDY_FROM: float = 0.7
const _TRAMPLE_TOUGH_FROM: float = 1.6
const _GROWTH_STEADY_FROM: float = 0.025
const _GROWTH_FAST_FROM: float = 0.05


## The facts, one phrase each, in print order. `ecosystems` is every mountain the
## game can draw, for "grows in".
static func lines(data: PlantObjectData, ecosystems: Array[EcosystemProfile]) -> PackedStringArray:
	var out := PackedStringArray()
	# Sentence case, put on here: the CSV keeps its phrases lowercase like the
	# rest of the chrome, and a notebook line starts with a capital ("Llega a
	# 3 m"). The field notes are authored in sentence case already.
	out.append(sentence(_height_text(data)))
	out.append(sentence(_altitude_text(data)))
	out.append(sentence(_tr(_water_key(data))))
	out.append(sentence(_tr(_trample_key(data))))
	out.append(sentence(_tr(_growth_key(data))))
	var where := _where_text(data, ecosystems)
	if not where.is_empty():
		out.append(sentence(where))
	return out


static func _height_text(data: PlantObjectData) -> String:
	# "3 m" not "3.0 m": the table these come from prints whole and half metres.
	var h: float = data.height_m
	var s: String = str(int(h)) if is_equal_approx(h, floorf(h)) else "%.1f" % h
	return _tr("JOURNAL_VAL_HEIGHT").format([s])


static func _altitude_text(data: PlantObjectData) -> String:
	var band: Vector2i = data.altitude_band
	return _tr("JOURNAL_VAL_ALTITUDE").format([metres(band.x), metres(band.y)])


static func metres(step: int) -> int:
	var m: float = _M_AT_ZERO + float(step) * _M_PER_STEP
	return int(roundf(m / float(_M_ROUND))) * _M_ROUND


static func _water_key(data: PlantObjectData) -> String:
	var a: float = data.water_affinity
	if a > 0.0:
		return "JOURNAL_VAL_WATER_NEAR"
	if a < 0.0:
		return "JOURNAL_VAL_WATER_DRY"
	return "JOURNAL_VAL_WATER_ANY"


static func _trample_key(data: PlantObjectData) -> String:
	var r: float = data.trample_resistance
	if r >= _TRAMPLE_TOUGH_FROM:
		return "JOURNAL_VAL_TRAMPLE_TOUGH"
	if r >= _TRAMPLE_STURDY_FROM:
		return "JOURNAL_VAL_TRAMPLE_STURDY"
	return "JOURNAL_VAL_TRAMPLE_FRAGILE"


static func _growth_key(data: PlantObjectData) -> String:
	var g: float = data.growth_chance
	if g >= _GROWTH_FAST_FROM:
		return "JOURNAL_VAL_GROWTH_FAST"
	if g >= _GROWTH_STEADY_FROM:
		return "JOURNAL_VAL_GROWTH_STEADY"
	return "JOURNAL_VAL_GROWTH_SLOW"


static func _where_text(data: PlantObjectData, ecosystems: Array[EcosystemProfile]) -> String:
	# A kind missing from a mountain's density table never spawns there.
	return where_text(ecosystems.filter(func(eco: EcosystemProfile) -> bool:
			return eco != null and eco.scale_for(data.id) > 0.0), ecosystems.size())


## "in chingaza and guerrero", for the mountains in `homes` out of `total`. Shared with
## AnimalFacts.
static func where_text(homes: Array[EcosystemProfile], total: int) -> String:
	var names := PackedStringArray()
	for eco: EcosystemProfile in homes:
		# Proper nouns: the mountains are capitalised whatever the chrome does.
		names.append(sentence(_tr(eco.display_key) if not eco.display_key.is_empty()
				else String(eco.id)))
	if names.is_empty():
		return ""
	# On every mountain the game has: one short phrase, not three names. The
	# list wrapped to three lines in Spanish and, with 8-row lines, ran the
	# facts into the note under them.
	if names.size() > 1 and names.size() == total:
		return _tr("JOURNAL_VAL_WHERE_ALL")
	# "a, b and c": the last joiner is a word.
	var listed: String = names[0]
	if names.size() > 1:
		listed = ", ".join(names.slice(0, names.size() - 1)) \
				+ _tr("JOURNAL_VAL_AND") + names[names.size() - 1]
	return _tr("JOURNAL_VAL_WHERE").format([listed])


static func sentence(text: String) -> String:
	return text.substr(0, 1).to_upper() + text.substr(1) if not text.is_empty() else text


# Object.tr() for a static function; the same server and domain.
static func _tr(key: String) -> String:
	return TranslationServer.translate(key)
