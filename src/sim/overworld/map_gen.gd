class_name MapGen
extends RefCounted
## Runs a map template's passes in order (R3Q13). Seeds exist only for
## content generation (GDD 02 §2.1): the state's RNG drives scatter, so the
## same template and seed always give the same map. On a mirror map every
## pass but fill also lands on the partner hex, owned by the partner player.


static func generate(s: OverworldState) -> void:
	var r := s.rules
	for p: Dictionary in r.passes:
		match OverworldRules.PASSES[p["op"]]:
			"fill":
				s.add_features(PackedInt64Array(range(r.plot_count())), p["feature"], p["owner"])
			"rect":
				for row in range(p["row"], p["row"] + p["h"]):
					for col in range(p["col"], p["col"] + p["w"]):
						_add(s, Hex.plot(col, row, r.width), p)
			"place":
				_add(s, Hex.plot(p["col"], p["row"], r.width), p)
			"line":
				var a := Hex.plot(p["col"], p["row"], r.width)
				var b := Hex.plot(p["to_col"], p["to_row"], r.width)
				for plot in Hex.line(a, b, r.width, r.height):
					if plot >= 0:
						_add(s, plot, p)
			"scatter":
				_scatter(s, p)


## Adds a pass's feature on plot, and on its partner on a mirror map.
static func _add(s: OverworldState, plot: int, p: Dictionary) -> void:
	s.names.name_place(s.rules, plot, p["feature"], p["called"])
	s.add_feature(plot, p["feature"], p["owner"])
	if s.rules.mirror:
		var m := s.rules.mirror_plot(plot)
		if m != plot:
			s.add_feature(m, p["feature"], OverworldRules.mirror_player(p["owner"]))


static func _scatter(s: OverworldState, p: Dictionary) -> void:
	var r := s.rules
	var f: int = p["feature"]
	var avoid: PackedInt64Array = p["avoid"]
	var candidates := PackedInt64Array()
	for row in range(p["row"], p["row"] + p["h"]):
		for col in range(p["col"], p["col"] + p["w"]):
			var plot := Hex.plot(col, row, r.width)
			var blocked := false
			for fr in s.features_at(plot):
				var t := s.features.tmpl[fr]
				if t == f or avoid.has(t):
					blocked = true
					break
			if not blocked:
				candidates.append(plot)
	for _i in p["count"]:
		if candidates.is_empty():
			return
		var plot := candidates[s.rng.next_below(candidates.size())]
		_add(s, plot, p)
		var partner := r.mirror_plot(plot) if r.mirror else plot
		# Candidates stay ascending, so the few too close are found by search
		# rather than by measuring every candidate.
		for centre in [plot, partner]:
			for near in Hex.within(centre, p["spacing"], r.width, r.height):
				var at := candidates.bsearch(near)
				if at < candidates.size() and candidates[at] == near:
					candidates.remove_at(at)
