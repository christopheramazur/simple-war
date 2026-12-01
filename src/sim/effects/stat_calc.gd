class_name StatCalc
extends RefCounted
## Computes a stat's effective value from its base and modifiers, in the
## fixed order of GDD 02 §2.13 (E2Q1):
##   base -> flat -> summed increased -> each more -> override -> clamp -> round
## Pure and deterministic: modifiers are taken in canonical order (source,
## then amount), so the result never depends on the order effects were
## applied in.
##
## Intermediate maths is Q47.16 with FPDR rounding. The stat's own rounding
## (whole numbers for integral stats) happens once, at the end.
##
## Several overrides: the last in canonical order (source, then amount) wins;
## the trace lists all of them.
##
## The fast path (sw-sepf) walks the two modifier lists in place: no copies,
## no sorting. Flats and increased are order-free sums; each more is applied
## in canonical order by picking the next-smallest key each time (the lists
## are short, so this is cheaper than sorting). The trace path builds its
## term lists only when a trace is asked for.

const HUNDRED: int = 100 * Fixed.ONE
## Empty modifier list for "no second list" (never mutated).
static var _NONE: Array = []


## Effective value only (the per-tick fast path). `mods` and `more` are the two
## lists that apply to the stat: a squad's and a unit's own. Either may be empty.
static func value(def: StatDef, base: int, mods: Array, more: Array = []) -> int:
	# One modifier (the common case on a hot read) needs no ordering or sums.
	if mods.size() + more.size() == 1:
		var m: StatModifier = mods[0] if not mods.is_empty() else more[0]
		var v := base
		match m.kind:
			StatModifier.Kind.FLAT:
				v += m.amount
			StatModifier.Kind.OVERRIDE:
				v = m.amount
			_:
				v = Fixed.mul_ratio(v, maxi(HUNDRED + m.amount, 0), HUNDRED)
		return _finish(def, v, null)
	return _run(def, base, mods, more, null)


## Effective value plus the step trace the inspection window shows. Each step
## is {"step": name, "value": raw fixed after the step, "terms": [[source,
## amount], ...]}; steps that changed nothing are left out, except base and
## the final "result".
static func with_trace(def: StatDef, base: int, mods: Array) -> Dictionary:
	var trace: Array[Dictionary] = []
	var v := _run(def, base, mods, _NONE, trace)
	return {"stat": def.id, "value": v, "trace": trace}


static func _run(def: StatDef, base: int, a: Array, b: Array, trace: Variant) -> int:
	var flat := 0
	var n_flat := 0
	var inc := 0
	var n_inc := 0
	var n_more := 0
	var n_over := 0
	for i in 2:
		var list: Array = a if i == 0 else b
		for m: StatModifier in list:
			match m.kind:
				StatModifier.Kind.FLAT:
					flat += m.amount
					n_flat += 1
				StatModifier.Kind.INCREASED:
					inc += m.amount
					n_inc += 1
				StatModifier.Kind.MORE:
					n_more += 1
				StatModifier.Kind.OVERRIDE:
					n_over += 1
	var v := base
	if trace != null:
		trace.append({"step": "base", "value": v, "terms": []})

	if n_flat > 0:
		v += flat
		_note(trace, "flat", v, a, b, StatModifier.Kind.FLAT)

	if n_inc > 0:
		v = Fixed.mul_ratio(v, maxi(HUNDRED + inc, 0), HUNDRED)
		_note(trace, "increased", v, a, b, StatModifier.Kind.INCREASED)

	if n_more == 1:
		# One more needs no ordering: apply it directly.
		v = Fixed.mul_ratio(v, maxi(HUNDRED + _only_amount(a, b, StatModifier.Kind.MORE), 0), HUNDRED)
		_note(trace, "more", v, a, b, StatModifier.Kind.MORE)
	elif n_more > 1:
		var prev: StatModifier = null
		var cur := _next(a, b, StatModifier.Kind.MORE, prev)
		while cur != null:
			for i in 2:
				var list: Array = a if i == 0 else b
				for m: StatModifier in list:
					if m.kind == StatModifier.Kind.MORE and m.source == cur.source and m.amount == cur.amount:
						v = Fixed.mul_ratio(v, maxi(HUNDRED + m.amount, 0), HUNDRED)
			prev = cur
			cur = _next(a, b, StatModifier.Kind.MORE, prev)
		_note(trace, "more", v, a, b, StatModifier.Kind.MORE)

	if n_over > 0:
		# The last override in canonical order is the largest key.
		var best: StatModifier = null
		for i in 2:
			var list: Array = a if i == 0 else b
			for m: StatModifier in list:
				if m.kind == StatModifier.Kind.OVERRIDE and (best == null or _after(m, best)):
					best = m
		v = best.amount
		_note(trace, "override", v, a, b, StatModifier.Kind.OVERRIDE)

	return _finish(def, v, trace)


## Clamp to the stat's bounds, then round an integral stat once.
static func _finish(def: StatDef, v: int, trace: Variant) -> int:
	var clamped := v
	if def.has_min:
		clamped = maxi(clamped, def.min_value)
	if def.has_max:
		clamped = mini(clamped, def.max_value)
	if clamped != v:
		v = clamped
		if trace != null:
			trace.append({"step": "clamp", "value": v, "terms": []})

	if def.integral:
		var rounded := Fixed.from_int(Fixed.to_int_round(v))
		if rounded != v:
			v = rounded
			if trace != null:
				trace.append({"step": "round", "value": v, "terms": []})

	if trace != null:
		trace.append({"step": "result", "value": v, "terms": []})
	return v


## Whether x comes after y in canonical order (source, then amount).
static func _after(x: StatModifier, y: StatModifier) -> bool:
	if x.source != y.source:
		return x.source > y.source
	return x.amount > y.amount


## The amount of the first modifier of `kind` (the caller knows there is one).
static func _only_amount(a: Array, b: Array, kind: StatModifier.Kind) -> int:
	for i in 2:
		var list: Array = a if i == 0 else b
		for m in list:
			if m.kind == kind:
				return m.amount
	return 0


## The smallest modifier of `kind` strictly after `prev` in canonical order
## (any, when `prev` is null), or null when there is none.
static func _next(a: Array, b: Array, kind: StatModifier.Kind, prev: StatModifier) -> StatModifier:
	var best: StatModifier = null
	for i in 2:
		var list: Array = a if i == 0 else b
		for m: StatModifier in list:
			if m.kind != kind or (prev != null and not _after(m, prev)):
				continue
			if best == null or _after(best, m):
				best = m
	return best


static func _note(trace: Variant, step: String, v: int, a: Array, b: Array, kind: StatModifier.Kind) -> void:
	if trace == null:
		return
	trace.append({"step": step, "value": v, "terms": _terms(a, b, kind)})


## [source, amount] of every modifier of `kind`, in canonical order.
static func _terms(a: Array, b: Array, kind: StatModifier.Kind) -> Array:
	var terms := []
	var prev: StatModifier = null
	var cur := _next(a, b, kind, prev)
	while cur != null:
		for i in 2:
			var list: Array = a if i == 0 else b
			for m: StatModifier in list:
				if m.kind == kind and m.source == cur.source and m.amount == cur.amount:
					terms.append([m.source, m.amount])
		prev = cur
		cur = _next(a, b, kind, prev)
	return terms
