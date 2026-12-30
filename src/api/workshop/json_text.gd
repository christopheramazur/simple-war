class_name JsonText
extends RefCounted
## Sets one value in a JSON text and leaves the rest as it was written
## (sw-ln92.2): the workshop saves into hand-formatted files, whose diffs
## should show the change and nothing else.


## A value as one line of JSON, spaced as the data files are; whole numbers
## without a decimal point.
static func of(v: Variant) -> String:
	match typeof(v):
		TYPE_FLOAT:
			return str(int(v)) if v == floorf(v) else str(v)
		TYPE_DICTIONARY:
			var parts := PackedStringArray()
			for k: Variant in v:
				parts.append("%s: %s" % [JSON.stringify(str(k)), of(v[k])])
			return "{" + ", ".join(parts) + "}"
		TYPE_ARRAY:
			return "[" + ", ".join(PackedStringArray((v as Array).map(of))) + "]"
	return JSON.stringify(v)


## `text` (a JSON object) with the value at `keys` set to `value`, the
## objects on the way made when missing.
static func set_at(text: String, keys: PackedStringArray, value: Variant) -> String:
	var open := text.find("{")
	for i in keys.size():
		var rest: Variant = value
		for j in range(keys.size() - 1, i, -1):
			rest = {keys[j]: rest}
		var members := _members(text, open)
		var hit: Dictionary = {}
		for m: Dictionary in members:
			if m["key"] == keys[i]:
				hit = m
		if hit.is_empty():
			return _insert(text, open, members, keys[i], rest)
		if i == keys.size() - 1 or text[hit["from"]] != "{":
			return text.substr(0, hit["from"]) + of(rest) + text.substr(hit["to"])
		open = hit["from"]
	return text


## A new last member, on its own line when the others are.
static func _insert(text: String, open: int, members: Array[Dictionary], key: String, value: Variant) -> String:
	var item := "%s: %s" % [JSON.stringify(key), of(value)]
	if members.is_empty():
		return text.insert(open + 1, item)
	var last: Dictionary = members[members.size() - 1]
	var at: int = last["at"]
	var line := text.rfind("\n", at) + 1
	var indent := text.substr(line, at - line)
	var own_line := line > open and indent.strip_edges().is_empty()
	return text.insert(last["to"], ",\n" + indent + item if own_line else ", " + item)


## The members of the object opening at `open`: [{key, at (its key), from, to
## (its value)}].
static func _members(text: String, open: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var i := _skip(text, open + 1)
	while i < text.length() and text[i] == "\"":
		var at := i
		i = _end(text, i)
		var key: Variant = JSON.parse_string(text.substr(at, i - at))
		var from := _skip(text, i)
		i = _end(text, from)
		out.append({"key": str(key), "at": at, "from": from, "to": i})
		i = _skip(text, i)
	return out


## Past white space and the marks between members.
static func _skip(text: String, i: int) -> int:
	while i < text.length() and text[i] in " \t\r\n,:":
		i += 1
	return i


## Just past the value starting at `i`.
static func _end(text: String, i: int) -> int:
	var depth := 0
	var in_string := false
	while i < text.length():
		var c := text[i]
		if in_string:
			if c == "\\":
				i += 1
			elif c == "\"":
				in_string = false
				if depth == 0:
					return i + 1
		elif c == "\"":
			in_string = true
		elif c in "{[":
			depth += 1
		elif c in "}]":
			if depth == 0:
				return i
			depth -= 1
			if depth == 0:
				return i + 1
		elif depth == 0 and c in ", \t\r\n":
			return i
		i += 1
	return i
