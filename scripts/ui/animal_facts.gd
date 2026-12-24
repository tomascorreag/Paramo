class_name AnimalFacts
extends RefCounted

## An animal's game data as the phrases the bitácora prints: PlantFacts for the fauna. It
## says only what the data was authored from evidence to say. A species left on the default
## rain multiplier gets no rain line, because that default is an assumption.

## An activity this many times the other half's makes an animal nocturnal or diurnal.
const _LEANS: float = 2.0
## At or under this multiplier in full rain, "hides from rain" is true of the species.
const _HIDES_FROM_RAIN: float = 0.5
const _DAY_FROM: int = 6
const _DAY_TO: int = 18


static func lines(data: AnimalData, ecosystems: Array[EcosystemProfile]) -> PackedStringArray:
	var out := PackedStringArray()
	out.append(PlantFacts.sentence(_tr("JOURNAL_VAL_LENGTH").format(
			[data.length_cm.x, data.length_cm.y])))
	out.append(PlantFacts.sentence(_tr("JOURNAL_VAL_ALTITUDE_BELOW").format(
			[PlantFacts.metres(data.altitude_band.y)])))
	out.append(PlantFacts.sentence(_tr(_activity_key(data))))
	if data.rain_activity_scale <= _HIDES_FROM_RAIN:
		out.append(PlantFacts.sentence(_tr("JOURNAL_VAL_HIDES_FROM_RAIN")))
	var homes: Array[EcosystemProfile] = ecosystems.filter(
			func(eco: EcosystemProfile) -> bool:
				return eco != null and eco.fauna_scale_for(data.id) > 0.0)
	var where := PlantFacts.where_text(homes, ecosystems.size())
	if not where.is_empty():
		out.append(PlantFacts.sentence(where))
	return out


static func _activity_key(data: AnimalData) -> String:
	var day: float = 0.0
	var night: float = 0.0
	for hour: int in 24:
		var a: float = data.activity(float(hour), true, 0.0)
		if hour >= _DAY_FROM and hour < _DAY_TO:
			day += a
		else:
			night += a
	if night >= day * _LEANS:
		return "JOURNAL_VAL_ACTIVE_NIGHT"
	if day >= night * _LEANS:
		return "JOURNAL_VAL_ACTIVE_DAY"
	return "JOURNAL_VAL_ACTIVE_ANY"


static func _tr(key: String) -> String:
	return TranslationServer.translate(key)
