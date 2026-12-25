class_name Words
extends RefCounted
## The game's words by key (locales/en.csv), for code that is no Node and so
## has no tr(): the text with its {fields} filled in.


static func say(key: String, fields: Dictionary = {}) -> String:
	return String(TranslationServer.translate(key)).format(fields)


## "1 turn", "3 turns": the key's ".one" form for one of them, else the key's
## own. `n` is filled in as {n}.
static func count(key: String, n: int, fields: Dictionary = {}) -> String:
	return say(key + ".one" if n == 1 else key, fields.merged({"n": n}))
