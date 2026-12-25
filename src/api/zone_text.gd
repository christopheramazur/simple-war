class_name ZoneText
extends RefCounted
## A battle's zones in words (GDD 02 §2.7, 08 §8.3): what a zone is called and
## who holds it, the same on the map, in the battle panel and in the feed.
## `obs`: a battle's observation; `z`: one of its zones (BattleProjection).


## The zone at the head of a line: "The crossroads".
static func title(z: Dictionary) -> String:
	return MapNames.sentence(String(z.get("name", String(z["id"]).capitalize())))


## Who holds it: "The crossroads · the enemy is taking it (7 of 10)". With
## `reserve`, also how much more than it needs its holder has there.
static func line(z: Dictionary, obs: Dictionary, reserve: bool = false) -> String:
	var viewer := int(obs.get("player", Perspective.NO_PLAYER))
	var owner := int(z["owner"])
	var amount := int(z["amount"])
	var needs := int(z["threshold"])
	var key := "zone.unheld"
	if bool(z.get("locked", false)):
		key = "zone.locked"
	elif owner > 0:
		key = ("zone.held" if amount >= needs else "zone.taking") + (".you" if owner == viewer else "")
	var out := Words.say(key, {"zone": title(z), "n": amount, "of": needs, "side": MapNames.side_of(owner, viewer, MapNames.sides_in(obs)),
		"whose": MapNames.whose_of(owner, viewer, MapNames.sides_in(obs))})
	return Words.say("zone.reserve", {"line": out, "n": amount - needs}) if reserve and owner > 0 and amount > needs else out


## A zone_captured event: "You took the crossroads."
static func captured(d: Dictionary, obs: Dictionary) -> String:
	for z: Dictionary in obs.get("zones", []):
		if z["id"] == d["zone"]:
			return MapNames.sentence(Words.say("zone.captured", {"zone": String(z.get("name", title(z))),
				"side": MapNames.side_of(int(d["player"]), int(obs.get("player", Perspective.NO_PLAYER)), MapNames.sides_in(obs))}))
	return ""
