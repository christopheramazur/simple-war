class_name SoundLimiter
extends RefCounted
## Which of the sounds asked for are started (GDD 08 §8.9): a whole line that
## fires in one moment is a few shots, not forty on top of each other. Each cue
## says how many of it may sound at once (`voices`) and how long after one the
## next may start (`gap`). Pure: the time is given.

## Cue ID -> when each of its sounding voices ends.
var _ends: Dictionary = {}
## Cue ID -> when the last one started.
var _last: Dictionary = {}


## Whether cue `id`, `length` seconds long, may start at `now`; if so it counts
## from now on.
func admit(id: String, cue: Dictionary, now: float, length: float) -> bool:
	if now - float(_last.get(id, -INF)) < float(cue["gap"]):
		return false
	var sounding := (_ends.get(id, []) as Array).filter(func(end: float) -> bool: return end > now)
	if sounding.size() >= int(cue["voices"]):
		return false
	sounding.append(now + length)
	_ends[id] = sounding
	_last[id] = now
	return true
